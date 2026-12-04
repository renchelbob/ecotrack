import 'dart:async';
import 'dart:convert';

import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

final class SqliteTileCacheStore({
  final String dbFileName = defaultDbFileName,
  Database? overrideDb,
  final Future<String> Function()? _dbPathResolver,
}) extends CacheStore {
  static const String defaultDbFileName = 'ecotrack_tile_cache.db';
  static const String defaultSchemaAssetPath =
      'assets/db/tile_cache_schema.sql';
  static const String tableName = 'tile_cache';
  static const int _schemaVersion = 1;
  static const int maxCachedTiles = 2500;
  static const int maxCacheSizeBytes = 64 * 1024 * 1024;

  Database? _db = overrideDb;
  Future<Database?>? _openingFuture;
  bool _unavailable = false;

  Future<Database?> _resolveDatabase() async {
    if (_unavailable) return null;
    final existing = _db;
    if (existing != null && existing.isOpen) {
      return existing;
    }
    final inFlight = _openingFuture;
    if (inFlight != null) {
      return await inFlight;
    }
    final future = _openDatabaseSafely();
    _openingFuture = future;
    final opened = await future;
    _openingFuture = null;
    return opened;
  }

  Future<Database?> _openDatabaseSafely() async {
    try {
      final dbPath = await _resolveDbPath();
      final db = await openDatabase(
        dbPath,
        version: _schemaVersion,
        onConfigure: _configurePragmas,
        onCreate: (db, _) => _createSchema(db),
        onOpen: (db) async {
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_tile_cache_response_date '
            'ON tile_cache (response_date_ms);',
          );
        },
      );
      _db = db;
      return db;
    } on MissingPluginException {
      _unavailable = true;
      return null;
    } on PlatformException {
      _unavailable = true;
      return null;
    } on DatabaseException {
      _unavailable = true;
      return null;
    }
  }

  Future<String> _resolveDbPath() async {
    final resolver = _dbPathResolver;
    if (resolver != null) {
      return await resolver();
    }
    try {
      final supportDir = await getApplicationSupportDirectory();
      return p.join(supportDir.path, dbFileName);
    } on MissingPluginException {
      final dbDir = await getDatabasesPath();
      return p.join(dbDir, dbFileName);
    } on PlatformException {
      final dbDir = await getDatabasesPath();
      return p.join(dbDir, dbFileName);
    }
  }

  static Future<void> _configurePragmas(Database db) async {
    await db.rawQuery('PRAGMA journal_mode = WAL;');
    await db.execute('PRAGMA synchronous = NORMAL;');
    await db.rawQuery('PRAGMA busy_timeout = 5000;');
  }

  static Future<void> _createSchema(Database db) async {
    final schemaSql = await rootBundle.loadString(defaultSchemaAssetPath);
    final batch = db.batch();
    for (final rawStatement in schemaSql.split(';')) {
      final statement = rawStatement
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('--'))
          .join('\n')
          .trim();
      if (statement.isNotEmpty) {
        batch.execute(statement);
      }
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<bool> exists(String key) async {
    final db = await _resolveDatabase();
    if (db == null) return false;
    final rows = await db.query(
      tableName,
      columns: const ['cache_key'],
      where: 'cache_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  @override
  Future<CacheResponse?> get(String key) async {
    final db = await _resolveDatabase();
    if (db == null) return null;
    final rows = await db.query(
      tableName,
      where: 'cache_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _rowToCacheResponse(rows.first);
  }

  @override
  Future<List<CacheResponse>> getFromPath(
    RegExp pathPattern, {
    Map<String, String?>? queryParams,
  }) async {
    final db = await _resolveDatabase();
    if (db == null) return const [];
    final rows = await db.query(tableName);
    final out = <CacheResponse>[];
    for (final row in rows) {
      final response = _rowToCacheResponse(row);
      if (response != null &&
          pathExists(response.url, pathPattern, queryParams: queryParams)) {
        out.add(response);
      }
    }
    return out;
  }

  @override
  Future<void> set(CacheResponse response) async {
    final db = await _resolveDatabase();
    if (db == null) return;
    await db.insert(
      tableName,
      _responseToRow(response),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _evictIfNeeded(db);
  }

  @override
  Future<void> delete(String key, {bool staleOnly = false}) async {
    final db = await _resolveDatabase();
    if (db == null) return;
    if (!staleOnly) {
      await db.delete(tableName, where: 'cache_key = ?', whereArgs: [key]);
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.delete(
      tableName,
      where: 'cache_key = ? AND max_stale_ms IS NOT NULL AND max_stale_ms < ?',
      whereArgs: [key, nowMs],
    );
  }

  @override
  Future<void> deleteFromPath(
    RegExp pathPattern, {
    Map<String, String?>? queryParams,
  }) async {
    final db = await _resolveDatabase();
    if (db == null) return;
    final rows = await db.query(tableName, columns: const ['cache_key', 'url']);
    final keysToDelete = <String>[];
    for (final row in rows) {
      final key = row['cache_key'];
      final url = row['url'];
      if (key is String &&
          url is String &&
          pathExists(url, pathPattern, queryParams: queryParams)) {
        keysToDelete.add(key);
      }
    }
    if (keysToDelete.isEmpty) return;
    final batch = db.batch();
    for (final key in keysToDelete) {
      batch.delete(tableName, where: 'cache_key = ?', whereArgs: [key]);
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> clean({
    CachePriority priorityOrBelow = .high,
    bool staleOnly = false,
  }) async {
    final db = await _resolveDatabase();
    if (db == null) return;
    final maxPriorityIndex = priorityOrBelow.index;
    if (!staleOnly) {
      await db.delete(
        tableName,
        where: 'priority <= ?',
        whereArgs: [maxPriorityIndex],
      );
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.delete(
      tableName,
      where: 'priority <= ? AND max_stale_ms IS NOT NULL AND max_stale_ms < ?',
      whereArgs: [maxPriorityIndex, nowMs],
    );
  }

  @override
  Future<void> close() async {
    final existing = _db;
    _db = null;
    if (existing != null && existing.isOpen) {
      await existing.close();
    }
  }

  static Future<void> _evictIfNeeded(Database db) async {
    final stats = await db.rawQuery(
      'SELECT COUNT(*) AS cnt, COALESCE(SUM(LENGTH(content)), 0) AS total_bytes '
      'FROM $tableName',
    );
    if (stats.isEmpty) return;
    final totalCount = (stats.first['cnt'] as num?)?.toInt() ?? 0;
    var totalBytes = (stats.first['total_bytes'] as num?)?.toInt() ?? 0;
    if (totalCount <= maxCachedTiles && totalBytes <= maxCacheSizeBytes) {
      return;
    }

    if (totalCount > maxCachedTiles) {
      final excess = totalCount - maxCachedTiles;
      await db.rawDelete(
        'DELETE FROM $tableName WHERE cache_key IN '
        '(SELECT cache_key FROM $tableName '
        'ORDER BY response_date_ms ASC, cache_key ASC LIMIT ?)',
        [excess],
      );
      final updatedStats = await db.rawQuery(
        'SELECT COALESCE(SUM(LENGTH(content)), 0) AS total_bytes '
        'FROM $tableName',
      );
      totalBytes = updatedStats.isEmpty
          ? 0
          : (updatedStats.first['total_bytes'] as num?)?.toInt() ?? 0;
    }

    if (totalBytes <= maxCacheSizeBytes) {
      return;
    }

    final rows = await db.rawQuery(
      'SELECT cache_key, COALESCE(LENGTH(content), 0) AS content_bytes '
      'FROM $tableName ORDER BY response_date_ms ASC, cache_key ASC',
    );
    final keysToDelete = <String>[];
    var remainingBytes = totalBytes;
    for (final row in rows) {
      if (remainingBytes <= maxCacheSizeBytes) break;
      final key = row['cache_key'];
      final size = (row['content_bytes'] as num?)?.toInt() ?? 0;
      if (key is String) {
        keysToDelete.add(key);
        remainingBytes -= size;
      }
    }
    if (keysToDelete.isEmpty) return;
    final batch = db.batch();
    for (final key in keysToDelete) {
      batch.delete(tableName, where: 'cache_key = ?', whereArgs: [key]);
    }
    await batch.commit(noResult: true);
  }

  static Map<String, Object?> _responseToRow(CacheResponse r) =>
      <String, Object?>{
        'cache_key': r.key,
        'url': r.url,
        'status_code': r.statusCode,
        'priority': r.priority.index,
        'request_date_ms': r.requestDate.millisecondsSinceEpoch,
        'response_date_ms': r.responseDate.millisecondsSinceEpoch,
        'date_ms': r.date?.millisecondsSinceEpoch,
        'expires_ms': r.expires?.millisecondsSinceEpoch,
        'max_stale_ms': r.maxStale?.millisecondsSinceEpoch,
        'etag': r.eTag,
        'last_modified': r.lastModified,
        'content': _toBlob(r.content),
        'headers': _toBlob(r.headers),
        'cc_max_age': r.cacheControl.maxAge,
        'cc_max_stale': r.cacheControl.maxStale,
        'cc_min_fresh': r.cacheControl.minFresh,
        'cc_must_revalidate': r.cacheControl.mustRevalidate ? 1 : 0,
        'cc_no_cache': r.cacheControl.noCache ? 1 : 0,
        'cc_no_store': r.cacheControl.noStore ? 1 : 0,
        'cc_privacy': r.cacheControl.privacy,
        'cc_other_json': r.cacheControl.other.isEmpty
            ? null
            : jsonEncode(r.cacheControl.other),
      };

  static Uint8List? _toBlob(List<int>? bytes) => switch (bytes) {
    final Uint8List u => u,
    final List<int> list => Uint8List.fromList(list),
    null => null,
  };

  static DateTime? _dtFromMs(int? ms) =>
      ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;

  static CacheResponse? _rowToCacheResponse(Map<String, Object?> row) {
    final key = row['cache_key'];
    final url = row['url'];
    final statusCode = row['status_code'];
    final reqMs = row['request_date_ms'];
    final respMs = row['response_date_ms'];
    if (key is! String ||
        url is! String ||
        statusCode is! int ||
        reqMs is! int ||
        respMs is! int) {
      return null;
    }
    final priorityIdx =
        ((row['priority'] as int?) ?? CachePriority.normal.index).clamp(
          0,
          CachePriority.values.length - 1,
        );
    return CacheResponse(
      key: key,
      url: url,
      statusCode: statusCode,
      priority: CachePriority.values[priorityIdx],
      requestDate: DateTime.fromMillisecondsSinceEpoch(reqMs),
      responseDate: DateTime.fromMillisecondsSinceEpoch(respMs),
      date: _dtFromMs(row['date_ms'] as int?),
      expires: _dtFromMs(row['expires_ms'] as int?),
      maxStale: _dtFromMs(row['max_stale_ms'] as int?),
      eTag: row['etag'] as String?,
      lastModified: row['last_modified'] as String?,
      content: _decodeBlob(row['content']),
      headers: _decodeBlob(row['headers']),
      cacheControl: CacheControl(
        maxAge: (row['cc_max_age'] as int?) ?? -1,
        maxStale: (row['cc_max_stale'] as int?) ?? -1,
        minFresh: (row['cc_min_fresh'] as int?) ?? -1,
        mustRevalidate: ((row['cc_must_revalidate'] as int?) ?? 0) != 0,
        noCache: ((row['cc_no_cache'] as int?) ?? 0) != 0,
        noStore: ((row['cc_no_store'] as int?) ?? 0) != 0,
        privacy: row['cc_privacy'] as String?,
        other: _decodeOther(row['cc_other_json']),
      ),
    );
  }

  static List<int>? _decodeBlob(Object? raw) => switch (raw) {
    final Uint8List bytes => bytes,
    final List<int> bytes => bytes,
    _ => null,
  };

  static List<String> _decodeOther(Object? raw) {
    if (raw is! String || raw.isEmpty) return const <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List<Object?>) {
        return decoded.whereType<String>().toList();
      }
    } on FormatException {
      return const <String>[];
    }
    return const <String>[];
  }
}
