import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/result.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_appauth/flutter_appauth.dart';

final class const OAuthPkcePayload({
  required final AuthProviderType provider,
  required final String authorizationCode,
  required final String codeVerifier,
  required final String redirectUri,
  final String? deviceId,
  final String? state,
});

final class const OAuthProviderConfig({
  required final String clientId,
  required final AuthorizationServiceConfiguration serviceConfig,
  required final List<String> scopes,
});

final class OAuthPkceClient({
  final FlutterAppAuth? appAuth,
  final Map<AuthProviderType, String> clientIdOverrides =
      const <AuthProviderType, String>{},
  final Future<Result<OAuthPkcePayload, AppError>> Function(
    AuthProviderType provider,
  )?
  overrideAuthorizer,
}) {
  static const String redirectUri = 'ecotrack://auth/callback';
  static const MethodChannel _oauthChannel = MethodChannel(
    'ru.vyatsu.ecotrack/oauth',
  );
  static const String _pkceCharset =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  static const List<int> _sha256K = <int>[
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];

  static const String _yandexRedirectUri = String.fromEnvironment(
    'YANDEX_OAUTH_REDIRECT_URI',
    defaultValue: redirectUri,
  );
  static const String _vkRedirectUri = String.fromEnvironment(
    'VK_OAUTH_REDIRECT_URI',
    defaultValue: redirectUri,
  );
  static const String _googleRedirectUri = String.fromEnvironment(
    'GOOGLE_OAUTH_REDIRECT_URI',
    defaultValue: redirectUri,
  );
  static const String _yandexClientId = String.fromEnvironment(
    'YANDEX_OAUTH_CLIENT_ID',
    defaultValue: 'ecotrack-yandex-client',
  );
  static const String _vkClientId = String.fromEnvironment(
    'VK_OAUTH_CLIENT_ID',
    defaultValue: 'ecotrack-vk-client',
  );
  static const String _googleClientId = String.fromEnvironment(
    'GOOGLE_OAUTH_CLIENT_ID',
    defaultValue: 'ecotrack-google-client',
  );

  FlutterAppAuth get _effectiveAppAuth => appAuth ?? const FlutterAppAuth();

  static String redirectUriFor(
    AuthProviderType provider, {
    String? clientIdOverride,
  }) => switch (provider) {
    .google => _resolveGoogleRedirectUri(clientIdOverride ?? _googleClientId),
    .yandex => _yandexRedirectUri,
    .vk => _vkRedirectUri,
  };

  static String _resolveGoogleRedirectUri(String clientId) {
    final trimmedOverride = _googleRedirectUri.trim();
    if (trimmedOverride.isNotEmpty && trimmedOverride != redirectUri) {
      return trimmedOverride;
    }
    const suffix = '.apps.googleusercontent.com';
    final trimmedClient = clientId.trim();
    if (trimmedClient.endsWith(suffix) &&
        trimmedClient.length > suffix.length) {
      final prefix = trimmedClient.substring(
        0,
        trimmedClient.length - suffix.length,
      );
      return 'com.googleusercontent.apps.$prefix:/oauth2redirect';
    }
    return redirectUri;
  }

  static bool isClientConfiguredFor(AuthProviderType provider) {
    final clientId = configFor(provider).clientId.trim();
    if (clientId.isEmpty || clientId.startsWith('mock_')) {
      return false;
    }
    return clientId != 'ecotrack-yandex-client' &&
        clientId != 'ecotrack-vk-client' &&
        clientId != 'ecotrack-google-client';
  }

  static String _envKeyFor(AuthProviderType provider) => switch (provider) {
    .yandex => 'YANDEX_OAUTH_CLIENT_ID',
    .vk => 'VK_OAUTH_CLIENT_ID',
    .google => 'GOOGLE_OAUTH_CLIENT_ID',
  };

  static OAuthProviderConfig configFor(AuthProviderType provider) =>
      switch (provider) {
        .yandex => const OAuthProviderConfig(
          clientId: _yandexClientId,
          serviceConfig: AuthorizationServiceConfiguration(
            authorizationEndpoint: 'https://oauth.yandex.ru/authorize',
            tokenEndpoint: 'https://oauth.yandex.ru/token',
          ),
          scopes: ['login:email', 'login:info'],
        ),
        .vk => const OAuthProviderConfig(
          clientId: _vkClientId,
          serviceConfig: AuthorizationServiceConfiguration(
            authorizationEndpoint: 'https://id.vk.ru/authorize',
            tokenEndpoint: 'https://id.vk.ru/oauth2/auth',
          ),
          scopes: ['vkid.personal_info', 'email'],
        ),
        .google => const OAuthProviderConfig(
          clientId: _googleClientId,
          serviceConfig: AuthorizationServiceConfiguration(
            authorizationEndpoint:
                'https://accounts.google.com/o/oauth2/v2/auth',
            tokenEndpoint: 'https://oauth2.googleapis.com/token',
          ),
          scopes: ['openid', 'email', 'profile'],
        ),
      };

  Future<Result<OAuthPkcePayload, AppError>> authorize(
    AuthProviderType provider,
  ) async {
    final override = overrideAuthorizer;
    if (override != null) {
      return await override(provider);
    }

    final overrideClientId = clientIdOverrides[provider]?.trim();
    final hasOverrideClientId =
        overrideClientId != null && overrideClientId.isNotEmpty;
    if (!hasOverrideClientId && !isClientConfiguredFor(provider)) {
      return Err(
        AppError(
          code: 'OAUTH_CODE_EXCHANGE_FAILED',
          httpStatus: 400,
          domain: 'auth',
          retryable: false,
          clientAction: .showBanner,
          uiMessageRu:
              'OAuth для ${provider.displayNameRu} не настроен в этой сборке: передайте --dart-define=${_envKeyFor(provider)}=...',
        ),
      );
    }

    final baseCfg = configFor(provider);
    final cfg = hasOverrideClientId
        ? OAuthProviderConfig(
            clientId: overrideClientId,
            serviceConfig: baseCfg.serviceConfig,
            scopes: baseCfg.scopes,
          )
        : baseCfg;
    final effectiveRedirect = redirectUriFor(
      provider,
      clientIdOverride: cfg.clientId,
    );
    final injectedAppAuth = appAuth;
    if (injectedAppAuth != null) {
      return await _authorizeWithAppAuth(
        injectedAppAuth,
        provider,
        cfg,
        effectiveRedirect,
      );
    }

    if (defaultTargetPlatform == .android || provider == .vk) {
      try {
        return await _authorizeViaPlatformChannel(
          provider,
          cfg,
          effectiveRedirect,
        );
      } on MissingPluginException {
        if (provider == .vk) {
          return Err(AppError.fromCode('OAUTH_PKCE_VERIFICATION_FAILED'));
        }
      }
    }

    return await _authorizeWithAppAuth(
      _effectiveAppAuth,
      provider,
      cfg,
      effectiveRedirect,
    );
  }

  Future<Result<OAuthPkcePayload, AppError>> _authorizeViaPlatformChannel(
    AuthProviderType provider,
    OAuthProviderConfig cfg,
    String effectiveRedirect,
  ) async {
    final codeVerifier = _generateRandomToken(64);
    final codeChallenge = _computeCodeChallenge(codeVerifier);
    final generatedState = _generateRandomToken(32);
    final authUri = Uri.parse(cfg.serviceConfig.authorizationEndpoint).replace(
      queryParameters: <String, String>{
        'response_type': 'code',
        'client_id': cfg.clientId,
        'redirect_uri': effectiveRedirect,
        'scope': cfg.scopes.join(' '),
        'code_challenge': codeChallenge,
        'code_challenge_method': 'S256',
        'state': generatedState,
      },
    );

    try {
      final result = await _oauthChannel.invokeMapMethod<String, String>(
        'authorize',
        <String, String>{
          'url': authUri.toString(),
          'redirectUri': effectiveRedirect,
          'expectedState': generatedState,
        },
      );
      if (result == null) {
        return Err(AppError.fromCode('OAUTH_PKCE_VERIFICATION_FAILED'));
      }
      final returnedState = result['state'];
      final code = result['code'];
      final rawDeviceId = result['device_id'];
      final deviceId = rawDeviceId != null && rawDeviceId.isNotEmpty
          ? rawDeviceId
          : null;
      if (returnedState != generatedState || code == null || code.isEmpty) {
        return Err(AppError.fromCode('OAUTH_PKCE_VERIFICATION_FAILED'));
      }
      if (provider == .vk && deviceId == null) {
        return Err(AppError.fromCode('OAUTH_PKCE_VERIFICATION_FAILED'));
      }
      return Ok(
        OAuthPkcePayload(
          provider: provider,
          authorizationCode: code,
          codeVerifier: codeVerifier,
          redirectUri: effectiveRedirect,
          deviceId: deviceId,
          state: returnedState,
        ),
      );
    } on PlatformException catch (error) {
      if (error.code == 'OAUTH_CANCELLED') {
        return const Err(
          AppError(
            code: 'OAUTH_CANCELLED',
            httpStatus: 400,
            domain: 'auth',
            retryable: false,
            clientAction: .showBanner,
            uiMessageRu: 'Авторизация отменена пользователем',
          ),
        );
      }
      if (error.code == 'OAUTH_STATE_MISMATCH' ||
          error.code == 'OAUTH_PKCE_VERIFICATION_FAILED') {
        return Err(AppError.fromCode('OAUTH_PKCE_VERIFICATION_FAILED'));
      }
      return Err(AppError.fromCode('OAUTH_CODE_EXCHANGE_FAILED'));
    }
  }

  Future<Result<OAuthPkcePayload, AppError>> _authorizeWithAppAuth(
    FlutterAppAuth client,
    AuthProviderType provider,
    OAuthProviderConfig cfg,
    String effectiveRedirect,
  ) async {
    try {
      final response = await client.authorize(
        AuthorizationRequest(
          cfg.clientId,
          effectiveRedirect,
          serviceConfiguration: cfg.serviceConfig,
          scopes: cfg.scopes,
        ),
      );
      final code = response.authorizationCode;
      final verifier = response.codeVerifier;
      if (code == null ||
          code.isEmpty ||
          verifier == null ||
          verifier.isEmpty) {
        return Err(AppError.fromCode('OAUTH_PKCE_VERIFICATION_FAILED'));
      }
      final Map<Object?, Object?>? additional =
          response.authorizationAdditionalParameters;
      final rawState = additional?['state'];
      final rawDeviceId = additional?['device_id'];
      final state = rawState is String && rawState.isNotEmpty ? rawState : null;
      final deviceId = rawDeviceId is String && rawDeviceId.isNotEmpty
          ? rawDeviceId
          : null;
      if (provider == .vk && (state == null || deviceId == null)) {
        return Err(AppError.fromCode('OAUTH_PKCE_VERIFICATION_FAILED'));
      }
      return Ok(
        OAuthPkcePayload(
          provider: provider,
          authorizationCode: code,
          codeVerifier: verifier,
          redirectUri: effectiveRedirect,
          deviceId: deviceId,
          state: state,
        ),
      );
    } on FlutterAppAuthUserCancelledException {
      return Err(AppError.fromCode('OAUTH_CODE_EXCHANGE_FAILED'));
    } on PlatformException {
      return Err(AppError.fromCode('OAUTH_CODE_EXCHANGE_FAILED'));
    }
  }

  static String _generateRandomToken(int length) {
    final rng = Random.secure();
    return List<String>.generate(
      length,
      (_) => _pkceCharset[rng.nextInt(_pkceCharset.length)],
      growable: false,
    ).join();
  }

  static String _computeCodeChallenge(String codeVerifier) {
    final digest = _sha256(utf8.encode(codeVerifier));
    return base64Url.encode(digest).replaceAll('=', '');
  }

  static Uint8List _sha256(List<int> input) {
    final bitLength = input.length * 8;
    final paddedLength = ((input.length + 9 + 63) ~/ 64) * 64;
    final padded = Uint8List(paddedLength)
      ..setRange(0, input.length, input)
      ..[input.length] = 0x80;
    final paddedView = ByteData.sublistView(padded)
      ..setUint64(paddedLength - 8, bitLength);

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final w = Uint32List(64);
    for (var offset = 0; offset < paddedLength; offset += 64) {
      for (var i = 0; i < 16; i += 1) {
        w[i] = paddedView.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i += 1) {
        final s0 =
            _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 =
            _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i += 1) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + ch + _sha256K[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final out = Uint8List(32);
    ByteData.sublistView(out)
      ..setUint32(0, h0)
      ..setUint32(4, h1)
      ..setUint32(8, h2)
      ..setUint32(12, h3)
      ..setUint32(16, h4)
      ..setUint32(20, h5)
      ..setUint32(24, h6)
      ..setUint32(28, h7);
    return out;
  }

  static int _rotr(int value, int shift) =>
      ((value >>> shift) | (value << (32 - shift))) & 0xffffffff;
}
