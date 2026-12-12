import 'dart:async';

import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/result.dart';
import 'package:ecotrack_mobile/core/network/dio_client.dart';
import 'package:ecotrack_mobile/core/network/token_store.dart';
import 'package:ecotrack_mobile/core/push/push_provider.dart';
import 'package:ecotrack_mobile/features/auth_fz152/data/oauth_pkce_client.dart';
import 'package:ecotrack_mobile/features/auth_fz152/domain/auth_models.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class AuthRepositoryImpl(
  final DioClient _dioClient,
  final TokenStore _tokenStore,
  final ProfileRepository _profileRepo,
  final OAuthPkceClient _pkceClient,
  final PushProvider _pushProvider, [
  final AnalyticsService? analyticsService,
]) implements AuthRepository, AuthSessionNotifier {
  static const String _onboardingSeenKey = 'ecotrack_onboarding_seen';
  static const String _policyVersion = '1.0.0-2026';

  final StreamController<void> _sessionEndedController =
      StreamController<void>.broadcast();

  @override
  Stream<void> get onSessionEnded => _sessionEndedController.stream;

  Future<void> dispose() => _sessionEndedController.close();

  @override
  Future<Result<AuthSession?, AppError>> restoreSession() async {
    final accessToken = await _tokenStore.getAccessToken();
    final refreshToken = await _tokenStore.getRefreshToken();
    if (accessToken == null ||
        accessToken.isEmpty ||
        refreshToken == null ||
        refreshToken.isEmpty) {
      return const Ok(null);
    }

    final cachedProfile = await _profileRepo.getCachedProfileSnapshot();
    final storedProviderRaw = await _tokenStore.getAuthProvider();
    final storedProvider = storedProviderRaw != null
        ? AuthProviderType.fromWire(storedProviderRaw)
        : null;
    final storedLabMode = await _tokenStore.getIsForeignLabMode();
    final storedExpiresIn = await _tokenStore.getExpiresInSeconds();
    int? profileExpiresIn;

    final profileRes = await _dioClient.get<UserProfile>(
      '/api/v1/users/me',
      parser: (data) => _parseOrThrow(data, (map) {
        if (map['expires_in_seconds'] case final num rawExpires) {
          profileExpiresIn = rawExpires.toInt();
        }
        final hasServerProvider = map['auth_provider'] is String;
        final hasServerLabMode = map['is_foreign_provider_lab_mode'] is bool;
        return UserProfile.fromJson(
          map,
          authProviderOverride: hasServerProvider
              ? null
              : (cachedProfile?.authProvider ?? storedProvider),
          isForeignLabModeOverride: hasServerLabMode
              ? null
              : (cachedProfile?.isForeignProviderLabMode ?? storedLabMode),
        );
      }),
    );

    switch (profileRes) {
      case Ok(:final value):
        await _tokenStore.saveSessionMetadata(
          expiresInSeconds: profileExpiresIn,
          authProvider: value.authProvider.wireName,
          isForeignProviderLabMode: value.isForeignProviderLabMode,
        );
        final latestAccessToken = await _tokenStore.getAccessToken();
        final latestRefreshToken = await _tokenStore.getRefreshToken();
        if (latestAccessToken == null ||
            latestAccessToken.isEmpty ||
            latestRefreshToken == null ||
            latestRefreshToken.isEmpty) {
          return Err(AppError.fromCode('AUTH_TOKEN_EXPIRED'));
        }
        final latestExpiresIn =
            profileExpiresIn ??
            await _tokenStore.getExpiresInSeconds() ??
            storedExpiresIn ??
            900;
        await _profileRepo.cacheProfile(
          value,
          authProvider: value.authProvider,
          isForeignLabMode: value.isForeignProviderLabMode,
        );
        await analyticsService?.setConsentActive(value.is152fzConsentActive);
        return Ok(
          AuthSession(
            accessToken: latestAccessToken,
            refreshToken: latestRefreshToken,
            expiresInSeconds: latestExpiresIn,
            isForeignProviderLabMode: value.isForeignProviderLabMode,
            labModeWarningBanner: value.isForeignProviderLabMode
                ? _defaultGoogleLabBanner
                : null,
            user: value,
          ),
        );
      case Err(:final error):
        if (_isOfflineError(error) && cachedProfile != null) {
          final currentAccess = await _tokenStore.getAccessToken();
          final currentRefresh = await _tokenStore.getRefreshToken();
          if (currentAccess == null ||
              currentAccess.isEmpty ||
              currentRefresh == null ||
              currentRefresh.isEmpty) {
            return Err(error);
          }
          final offlineLabMode =
              cachedProfile.isForeignProviderLabMode ||
              (storedLabMode ?? false);
          await analyticsService?.setConsentActive(
            cachedProfile.is152fzConsentActive,
          );
          return Ok(
            AuthSession(
              accessToken: currentAccess,
              refreshToken: currentRefresh,
              expiresInSeconds:
                  await _tokenStore.getExpiresInSeconds() ??
                  storedExpiresIn ??
                  900,
              isForeignProviderLabMode: offlineLabMode,
              labModeWarningBanner: offlineLabMode
                  ? _defaultGoogleLabBanner
                  : null,
              user: cachedProfile,
            ),
          );
        }
        return Err(error);
    }
  }

  @override
  Future<Result<AuthSession, AppError>> signInWithOAuth({
    required AuthProviderType provider,
    required ConsentScopeObject consentScope,
  }) async {
    if (!consentScope.personalData152fz) {
      return Err(AppError.fromCode('FZ152_CONSENT_REQUIRED'));
    }

    final pkceResult = await _pkceClient.authorize(provider);
    final OAuthPkcePayload pkcePayload;
    switch (pkceResult) {
      case Ok(:final value):
        pkcePayload = value;
      case Err(:final error):
        return Err(error);
    }

    final deviceId = pkcePayload.deviceId;
    final state = pkcePayload.state;
    if (provider == .vk &&
        (deviceId == null ||
            deviceId.isEmpty ||
            state == null ||
            state.isEmpty)) {
      return Err(AppError.fromCode('OAUTH_PKCE_VERIFICATION_FAILED'));
    }

    final fingerprint = await _tokenStore.getOrCreateDeviceFingerprint();
    final exchangeRes = await _dioClient.post<AuthSession>(
      '/api/v1/auth/oauth/exchange',
      data: <String, Object?>{
        'provider': provider.wireName,
        'authorization_code': pkcePayload.authorizationCode,
        'code_verifier': pkcePayload.codeVerifier,
        'redirect_uri': pkcePayload.redirectUri,
        'device_fingerprint': fingerprint,
        'policy_version': _policyVersion,
        'consent_scope': consentScope.toJson(),
        if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
        if (state != null && state.isNotEmpty) 'state': state,
      },
      parser: (data) => _parseOrThrow(
        data,
        (map) => AuthSession.fromJson(map, authProviderOverride: provider),
      ),
    );

    if (exchangeRes case Ok(:final value)) {
      await _tokenStore.saveTokens(
        accessToken: value.accessToken,
        refreshToken: value.refreshToken,
        expiresInSeconds: value.expiresInSeconds,
        authProvider: provider.wireName,
        isForeignProviderLabMode: value.isForeignProviderLabMode,
        startNewSession: true,
      );
      await _profileRepo.cacheProfile(
        value.user,
        authProvider: provider,
        isForeignLabMode: value.isForeignProviderLabMode,
      );
      await markOnboardingStepSeen();
      await analyticsService?.setConsentActive(value.user.is152fzConsentActive);
      analyticsService?.trackAuthOAuthCompleted(provider.wireName);
      if (!value.user.requiresFormalPhone && value.user.is152fzConsentActive) {
        unawaited(_registerPushTokenBestEffort(fingerprint));
      }
      return Ok(value);
    }
    return exchangeRes;
  }

  @override
  Future<Result<UserProfile, AppError>> submitGoogleFormalPhone(
    String phoneE164,
  ) async {
    if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(phoneE164)) {
      return Err(AppError.fromCode('INVALID_FORMAL_PHONE_E164'));
    }
    final cached = await _profileRepo.getCachedProfileSnapshot();
    final result = await _dioClient.post<UserProfile>(
      '/api/v1/auth/google-phone',
      data: {'formal_phone_e164': phoneE164},
      parser: (data) => _parseOrThrow(
        data,
        (map) => UserProfile.fromJson(
          map,
          authProviderOverride: .google,
          isForeignLabModeOverride: true,
        ),
      ),
    );

    if (result case Ok(:final value)) {
      await _profileRepo.cacheProfile(
        value,
        authProvider: cached?.authProvider ?? .google,
        isForeignLabMode: true,
      );
      if (!value.requiresFormalPhone && value.is152fzConsentActive) {
        final fingerprint = await _tokenStore.getOrCreateDeviceFingerprint();
        unawaited(_registerPushTokenBestEffort(fingerprint));
      }
    }
    return result;
  }

  @override
  Future<Result<ConsentHistoryListResponse, AppError>> getConsentHistory() =>
      _dioClient.get<ConsentHistoryListResponse>(
        '/api/v1/users/me/consents',
        parser: (data) =>
            _parseOrThrow(data, ConsentHistoryListResponse.fromJson),
      );

  @override
  Future<Result<ConsentJournalEntry, AppError>> recordConsent({
    required String policyVersion,
    required String action,
    required ConsentScopeObject scope,
  }) async {
    final result = await _dioClient.post<ConsentJournalEntry>(
      '/api/v1/users/me/consents',
      data: {
        'policy_version': policyVersion,
        'action': action,
        'consent_scope': scope.toJson(),
      },
      parser: (data) => _parseOrThrow(data, ConsentJournalEntry.fromJson),
    );
    if (result case Ok()) {
      final consentGranted = action != 'revoked' && scope.personalData152fz;
      await _profileRepo.updateLocalConsentActive(isActive: consentGranted);
      await analyticsService?.setConsentActive(consentGranted);
      if (consentGranted) {
        analyticsService?.trackConsent152FzAccepted(
          gpsEnabled: scope.backgroundGeolocation,
        );
        final fingerprint = await _tokenStore.getOrCreateDeviceFingerprint();
        unawaited(_registerPushTokenBestEffort(fingerprint));
      }
    }
    return result;
  }

  @override
  Future<Result<void, AppError>> logout() async {
    final accessToken = await _tokenStore.getAccessToken();
    final refreshToken = await _tokenStore.getRefreshToken();
    final hasValidAccess = accessToken != null && accessToken.isNotEmpty;
    String? detachedPushToken;
    if (hasValidAccess) {
      if (_pushProvider case final DetachedPushTokenUnregistrar detached) {
        detachedPushToken = await detached
            .takeRegisteredTokenForDetachedUnregister();
      } else {
        unawaited(_pushProvider.unregisterCurrentToken());
      }
    }
    await _clearLocalSession();
    if (!_sessionEndedController.isClosed) {
      _sessionEndedController.add(null);
    }
    if (hasValidAccess) {
      unawaited(
        _revokeRemoteSessionInBackground(
          accessToken: accessToken,
          refreshToken: refreshToken,
          pushToken: detachedPushToken,
        ),
      );
    }
    return const Ok(null);
  }

  Future<void> _revokeRemoteSessionInBackground({
    required String accessToken,
    String? refreshToken,
    String? pushToken,
  }) async {
    if (pushToken != null && pushToken.length >= 8) {
      await _dioClient.sendDetachedWithToken(
        method: 'DELETE',
        path: '/api/v1/push/tokens/${Uri.encodeComponent(pushToken)}',
        accessToken: accessToken,
      );
    }
    if (refreshToken != null && refreshToken.length >= 32) {
      await _dioClient.sendDetachedWithToken(
        method: 'POST',
        path: '/api/v1/auth/logout',
        accessToken: accessToken,
        data: <String, Object?>{'refresh_token': refreshToken},
      );
    }
  }

  @override
  Future<void> clearLocalSessionOnly() => _clearLocalSession();

  @override
  Future<bool> hasCompletedOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingSeenKey) ?? false;
  }

  @override
  Future<void> markOnboardingStepSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingSeenKey, true);
  }

  Future<void> _clearLocalSession() async {
    await analyticsService?.syncExperimentAssignment(null);
    await analyticsService?.setConsentActive(true);
    await _tokenStore.clearTokens();
    final prefs = await SharedPreferences.getInstance();
    final onboardingSeen = prefs.getBool(_onboardingSeenKey) ?? false;
    await prefs.clear();
    if (onboardingSeen) {
      await prefs.setBool(_onboardingSeenKey, true);
    }
    await _profileRepo.clearAllLocalUserData();
  }

  Future<void> _registerPushTokenBestEffort(String deviceId) async {
    try {
      await _pushProvider.registerCurrentToken(deviceId: deviceId);
    } on Exception {
      return;
    }
  }

  bool _isOfflineError(AppError error) =>
      error.clientAction == ClientErrorAction.queueRetry ||
      error.httpStatus == 0 ||
      error.httpStatus == 503;

  T _parseOrThrow<T>(
    Object? data,
    Result<T, AppError> Function(Map<String, Object?>) parser,
  ) {
    if (data is Map<String, Object?>) {
      return switch (parser(data)) {
        Ok(:final value) => value,
        Err(:final error) => throw error,
      };
    }
    throw AppError.fromCode('VALIDATION_ERROR');
  }

  static const String _defaultGoogleLabBanner =
      'Внимание: регистрация и вход через иностранный провайдер (Google OAuth) не соответствуют требованиям 406-ФЗ РФ. Данный способ входа включён исключительно для академического / лабораторного тестирования.';
}
