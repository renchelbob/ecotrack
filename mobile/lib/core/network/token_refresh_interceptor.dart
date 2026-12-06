import 'package:dio/dio.dart';
import 'package:ecotrack_mobile/core/network/token_store.dart';

final class TokenRefreshInterceptor({
  required final TokenStore tokenStore,
  required final Dio retryDio,
  required final Dio bareRefreshDio,
  final void Function()? onForceLogout,
}) extends QueuedInterceptorsWrapper {
  static const String forceLogoutNotifiedKey = '_forceLogoutNotified';
  static const String sessionGenerationKey = '_authSessionGeneration';
  static const String staleSessionKey = '_staleSessionResponse';
  static const String _retriedFlag = '_retriedAfterRefresh';
  static const String _refreshPath = '/api/v1/auth/refresh';
  static const String _exchangePath = '/api/v1/auth/oauth/exchange';
  static const Set<String> _confirmedRefreshRejectCodes = <String>{
    'REFRESH_TOKEN_EXPIRED_OR_REVOKED',
    'DEVICE_FINGERPRINT_MISMATCH',
    'AUTH_TOKEN_INVALID',
    'AUTH_TOKEN_MISSING',
  };

  @override
  void onResponse(
    Response<Object?> response,
    ResponseInterceptorHandler handler,
  ) {
    if (response.requestOptions.extra[sessionGenerationKey]
        case final int requestGen
        when requestGen != tokenStore.sessionGeneration) {
      handler.reject(
        _tagStaleSessionError(
          DioException(
            requestOptions: response.requestOptions,
            response: response,
            type: .cancel,
          ),
        ),
      );
      return;
    }
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final rawGeneration = err.requestOptions.extra[sessionGenerationKey];
    final int requestGeneration;
    if (rawGeneration is int) {
      if (rawGeneration != tokenStore.sessionGeneration) {
        handler.next(_tagStaleSessionError(err));
        return;
      }
      requestGeneration = rawGeneration;
    } else {
      requestGeneration = tokenStore.sessionGeneration;
    }

    final statusCode = err.response?.statusCode;
    final requestPath =
        Uri.tryParse(err.requestOptions.path)?.path ?? err.requestOptions.path;
    final errorCode = _extractErrorCode(err.response?.data);

    if (statusCode == 401 && errorCode == null) {
      handler.next(
        _buildSyntheticUnavailableException(
          err.requestOptions,
          err.response?.requestOptions ?? err.requestOptions,
        ),
      );
      return;
    }

    if (statusCode != 401 ||
        requestPath == _refreshPath ||
        requestPath == _exchangePath ||
        err.requestOptions.extra[_retriedFlag] == true) {
      handler.next(err);
      return;
    }
    if (errorCode != 'AUTH_TOKEN_EXPIRED') {
      handler.next(await _forceLogoutAndTag(err));
      return;
    }

    final currentAccess = await tokenStore.getAccessToken();
    if (requestGeneration != tokenStore.sessionGeneration) {
      handler.next(_tagStaleSessionError(err));
      return;
    }
    final sentBearer = _extractBearerToken(
      err.requestOptions.headers['Authorization'],
    );
    if (currentAccess != null &&
        currentAccess.isNotEmpty &&
        sentBearer != null &&
        currentAccess != sentBearer) {
      await _retryOriginalRequest(
        err: err,
        newAccessToken: currentAccess,
        sessionGeneration: requestGeneration,
        handler: handler,
      );
      return;
    }

    final refreshToken = await tokenStore.getRefreshToken();
    if (requestGeneration != tokenStore.sessionGeneration) {
      handler.next(_tagStaleSessionError(err));
      return;
    }
    if (refreshToken == null || refreshToken.isEmpty) {
      handler.next(await _forceLogoutAndTag(err));
      return;
    }

    final fingerprint = await tokenStore.getOrCreateDeviceFingerprint();
    if (requestGeneration != tokenStore.sessionGeneration) {
      handler.next(_tagStaleSessionError(err));
      return;
    }
    try {
      final refreshResponse = await bareRefreshDio.post<Object?>(
        _refreshPath,
        data: <String, Object?>{
          'refresh_token': refreshToken,
          'device_fingerprint': fingerprint,
        },
      );
      if (requestGeneration != tokenStore.sessionGeneration) {
        handler.next(_tagStaleSessionError(err));
        return;
      }
      final tokens = _parseSessionTokens(refreshResponse.data);
      if (tokens == null) {
        handler.next(
          _buildSyntheticUnavailableException(
            err.requestOptions,
            refreshResponse.requestOptions,
          ),
        );
        return;
      }

      await tokenStore.saveTokens(
        accessToken: tokens.accessToken,
        refreshToken: tokens.refreshToken,
        expiresInSeconds: tokens.expiresInSeconds,
        authProvider: tokens.authProvider,
        isForeignProviderLabMode: tokens.isForeignProviderLabMode,
      );
      if (requestGeneration != tokenStore.sessionGeneration) {
        handler.next(_tagStaleSessionError(err));
        return;
      }
      await _retryOriginalRequest(
        err: err,
        newAccessToken: tokens.accessToken,
        sessionGeneration: requestGeneration,
        handler: handler,
      );
    } on DioException catch (refreshErr) {
      if (requestGeneration != tokenStore.sessionGeneration) {
        handler.next(_tagStaleSessionError(err));
        return;
      }
      if (_isConfirmedAuthRejection(refreshErr)) {
        handler.next(
          await _forceLogoutAndTag(err, overrideResponse: refreshErr.response),
        );
        return;
      }
      if (refreshErr.response?.statusCode == 401 &&
          _extractErrorCode(refreshErr.response?.data) == null) {
        handler.next(
          _buildSyntheticUnavailableException(
            err.requestOptions,
            refreshErr.response?.requestOptions ?? err.requestOptions,
          ),
        );
        return;
      }
      handler.next(
        DioException(
          requestOptions: err.requestOptions,
          response: refreshErr.response,
          type: refreshErr.type,
          error: refreshErr.error,
          stackTrace: refreshErr.stackTrace,
          message: refreshErr.message,
        ),
      );
    }
  }

  static DioException _buildSyntheticUnavailableException(
    RequestOptions originalOptions,
    RequestOptions responseOptions,
  ) => DioException(
    requestOptions: originalOptions,
    type: .badResponse,
    response: Response<Object?>(
      requestOptions: responseOptions,
      statusCode: 503,
      data: const <String, Object?>{'error_code': 'DATABASE_UNAVAILABLE'},
    ),
  );

  static DioException _tagStaleSessionError(DioException err) {
    final nextExtra = Map<String, Object?>.of(err.requestOptions.extra)
      ..[forceLogoutNotifiedKey] = true
      ..[staleSessionKey] = true;
    return err.copyWith(
      requestOptions: err.requestOptions.copyWith(extra: nextExtra),
    );
  }

  Future<void> _retryOriginalRequest({
    required DioException err,
    required String newAccessToken,
    required int sessionGeneration,
    required ErrorInterceptorHandler handler,
  }) async {
    final original = err.requestOptions;
    final retryHeaders = Map<String, Object?>.of(original.headers);
    retryHeaders['Authorization'] = 'Bearer $newAccessToken';
    final retryExtra = Map<String, Object?>.of(original.extra);
    retryExtra[_retriedFlag] = true;
    retryExtra[sessionGenerationKey] = sessionGeneration;

    final retryOptions = original.copyWith(
      headers: retryHeaders,
      extra: retryExtra,
    );
    try {
      final response = await retryDio.fetch<Object?>(retryOptions);
      if (sessionGeneration != tokenStore.sessionGeneration) {
        handler.next(_tagStaleSessionError(err));
        return;
      }
      handler.resolve(response);
    } on DioException catch (retryErr) {
      if (sessionGeneration != tokenStore.sessionGeneration) {
        handler.next(_tagStaleSessionError(retryErr));
        return;
      }
      if (retryErr.response?.statusCode == 401 &&
          _extractErrorCode(retryErr.response?.data) == null) {
        handler.next(
          _buildSyntheticUnavailableException(
            original,
            retryErr.response?.requestOptions ?? original,
          ),
        );
        return;
      }
      handler.next(retryErr);
    }
  }

  Future<DioException> _forceLogoutAndTag(
    DioException err, {
    Response<Object?>? overrideResponse,
  }) async {
    await tokenStore.clearTokens();
    if (err.requestOptions.extra[forceLogoutNotifiedKey] != true) {
      onForceLogout?.call();
    }
    final nextExtra = Map<String, Object?>.of(err.requestOptions.extra);
    nextExtra[forceLogoutNotifiedKey] = true;
    return err.copyWith(
      requestOptions: err.requestOptions.copyWith(extra: nextExtra),
      response: overrideResponse ?? err.response,
    );
  }

  static bool _isConfirmedAuthRejection(DioException refreshErr) {
    if (refreshErr.response?.statusCode != 401) {
      return false;
    }
    final errorCode = _extractErrorCode(refreshErr.response?.data);
    return errorCode != null &&
        _confirmedRefreshRejectCodes.contains(errorCode);
  }

  static String? _extractErrorCode(Object? data) {
    if (data is Map<Object?, Object?>) {
      final raw = data['error_code'];
      if (raw is String && raw.isNotEmpty) {
        return raw;
      }
    }
    return null;
  }

  static String? _extractBearerToken(Object? header) {
    if (header is! String) {
      return null;
    }
    const prefix = 'Bearer ';
    return header.startsWith(prefix) ? header.substring(prefix.length) : null;
  }

  static ({
    String accessToken,
    String refreshToken,
    int? expiresInSeconds,
    String? authProvider,
    bool? isForeignProviderLabMode,
  })?
  _parseSessionTokens(Object? data) {
    if (data is! Map<Object?, Object?>) {
      return null;
    }
    final access = data['access_token'];
    final refresh = data['refresh_token'];
    if (access is String &&
        access.isNotEmpty &&
        refresh is String &&
        refresh.isNotEmpty) {
      final expiresRaw = data['expires_in_seconds'];
      final labRaw = data['is_foreign_provider_lab_mode'];
      final userRaw = data['user'];
      String? provider;
      if (userRaw case {'auth_provider': final String rawProvider}) {
        provider = rawProvider;
      }
      return (
        accessToken: access,
        refreshToken: refresh,
        expiresInSeconds: expiresRaw is num ? expiresRaw.toInt() : null,
        authProvider: provider,
        isForeignProviderLabMode: labRaw is bool ? labRaw : null,
      );
    }
    return null;
  }
}
