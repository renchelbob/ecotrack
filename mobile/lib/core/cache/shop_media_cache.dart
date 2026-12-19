import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final class ShopMediaCache._() {
  static final ShopMediaCache instance = ShopMediaCache._();

  static const int _maxMemoryEntries = 128;

  final Map<String, Uint8List> _memory = <String, Uint8List>{};
  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  Directory? _cacheDir;

  Uint8List? getCachedBytesSync(String url) => _memory[url];

  Future<Uint8List?> loadBytes(String url) {
    final cached = _memory[url];
    if (cached != null) {
      return Future<Uint8List?>.value(cached);
    }
    final active = _inFlight[url];
    if (active != null) {
      return active;
    }
    final future = _resolveBytes(url).whenComplete(() {
      _inFlight.remove(url);
    });
    _inFlight[url] = future;
    return future;
  }

  Future<Uint8List?> _resolveBytes(String url) async {
    final file = await _fileForUrl(url);
    if (file != null) {
      try {
        if (await file.exists()) {
          final bytes = await file.readAsBytes();
          if (bytes.isNotEmpty) {
            _putMemory(url, bytes);
            return bytes;
          }
        }
      } on FileSystemException {
        return await _downloadAndStore(url, null);
      }
    }
    return await _downloadAndStore(url, file);
  }

  Future<Uint8List?> _downloadAndStore(String url, File? targetFile) async {
    final uri = Uri.tryParse(url);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      return null;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 10));
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (bytes.isEmpty) {
        return null;
      }
      _putMemory(url, bytes);
      if (targetFile != null) {
        try {
          final tmp = File('${targetFile.path}.tmp');
          await tmp.writeAsBytes(bytes, flush: true);
          await tmp.rename(targetFile.path);
        } on FileSystemException {
          return bytes;
        }
      }
      return bytes;
    } on TimeoutException {
      return null;
    } on SocketException {
      return null;
    } on HttpException {
      return null;
    } on HandshakeException {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void _putMemory(String url, Uint8List bytes) {
    if (_memory.length >= _maxMemoryEntries && !_memory.containsKey(url)) {
      _memory.remove(_memory.keys.first);
    }
    _memory[url] = bytes;
  }

  Future<File?> _fileForUrl(String url) async {
    final dir = await _ensureCacheDir();
    if (dir == null) {
      return null;
    }
    final key = _stableHash(url);
    return File(p.join(dir.path, '$key.img'));
  }

  Future<Directory?> _ensureCacheDir() async {
    final existing = _cacheDir;
    if (existing != null) {
      return existing;
    }
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(p.join(support.path, 'shop_media_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      return dir;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  static String _stableHash(String input) {
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final byte in utf8.encode(input)) {
      h1 = ((h1 ^ byte) * 0x01000193) & 0xffffffff;
      h2 = ((h2 ^ (byte + 31)) * 0x01000193) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}'
        '${h2.toRadixString(16).padLeft(8, '0')}';
  }
}

@immutable
final class const CachedShopImageProvider(final String url)
    extends ImageProvider<CachedShopImageProvider> {
  @override
  Future<CachedShopImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<CachedShopImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    CachedShopImageProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _loadAsync(key, decode),
    scale: 1.0,
    debugLabel: key.url,
  );

  Future<ui.Codec> _loadAsync(
    CachedShopImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await ShopMediaCache.instance.loadBytes(key.url);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Failed to load cached shop image: ${key.url}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return await decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CachedShopImageProvider && other.url == url);

  @override
  int get hashCode => url.hashCode;
}
