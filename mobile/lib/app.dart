import 'dart:async';

import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/di/app_dependencies.dart';
import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/router/app_router.dart';
import 'package:ecotrack_mobile/core/sync/sync_status_cubit.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/features/auth_fz152/domain/auth_models.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/auth_bloc.dart';
import 'package:ecotrack_mobile/features/home_mascot/presentation/home_cubit.dart';
import 'package:ecotrack_mobile/features/map_activity/domain/map_models.dart';
import 'package:ecotrack_mobile/features/map_activity/presentation/map_activity_bloc.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/friends_cubit.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/profile_settings_cubit.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/vehicle_cubit.dart';
import 'package:ecotrack_mobile/features/shop/domain/shop_models.dart';
import 'package:ecotrack_mobile/features/shop/presentation/shop_bloc.dart';
import 'package:ecotrack_mobile/features/stats/domain/stats_models.dart';
import 'package:ecotrack_mobile/features/stats/presentation/stats_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final class const EcoTrackApp({
  required final AppDependencies dependencies,
  final AuthBloc? overrideAuthBloc,
  super.key,
}) extends StatefulWidget {
  static String? resolveDeepLinkLocation(String rawUri) =>
      AppRouter.resolveDeepLinkLocation(rawUri);

  @override
  State<EcoTrackApp> createState() => _EcoTrackAppState();
}

final class _EcoTrackAppState()
    extends State<EcoTrackApp>
    with WidgetsBindingObserver {
  static const Duration _gateCheckCooldown = Duration(seconds: 5);

  late final AuthBloc _authBloc;
  late final bool _ownsAuthBloc;
  late AuthRouterListenable _routerListenable;
  late GoRouter _router;
  late final SyncStatusCubit _syncStatusCubit;
  final List<({GoRouter router, AuthRouterListenable listenable})>
  _retiredRouters = <({GoRouter router, AuthRouterListenable listenable})>[];
  StreamSubscription<String>? _deepLinkSub;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<AuthState>? _authStateSub;
  bool _isCheckingGateSession = false;
  bool _pendingEpochReset = false;
  DateTime? _lastGateCheckAt;
  String? _lastUserId;
  int _sessionEpoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final deps = widget.dependencies;
    final overrideAuth = widget.overrideAuthBloc;
    _ownsAuthBloc = overrideAuth == null;
    _authBloc =
        overrideAuth ??
        AuthBloc(
          deps.authRepository,
          deps.profileRepository,
          onSessionActivated: () => _onSessionActivated(deps),
          onSessionPaused: () => _onSessionPaused(deps),
          onSessionCleared: () => _onSessionCleared(deps),
        );

    _lastUserId = _extractUserId(_authBloc.state);
    _authStateSub = _authBloc.stream.listen(
      (nextState) => _onAuthStateChanged(deps, nextState),
    );

    deps.sessionCallbacks.onForceLogout = () {
      _authBloc.add(const AuthForceLogoutRequested());
    };
    deps.sessionCallbacks.onGateError = (error) {
      if (error.clientAction == ClientErrorAction.openConsentScreen ||
          error.clientAction == ClientErrorAction.openPhoneModal) {
        _handleGateResolutionError(error);
      } else {
        EcoTopBannerOverlay.instance.show(error);
      }
    };
    deps.sessionCallbacks.onPermanentError = EcoTopBannerOverlay.instance.show;

    _syncStatusCubit = SyncStatusCubit(
      deps.outboxDispatcher,
      deps.stepSensorBridge,
    );

    final (:listenable, :router) = _buildRouter(deps);
    _routerListenable = listenable;
    _router = router;

    _deepLinkSub = deps.pushProvider.onNotificationTapDeepLink.listen((uri) {
      final target = EcoTrackApp.resolveDeepLinkLocation(uri);
      if (target != null) {
        _router.go(target);
      }
    });

    _tokenRefreshSub = deps.pushProvider.onTokenRefresh.listen((_) {
      if (_authBloc.state is AuthAuthenticated) {
        unawaited(_syncPushTokenBestEffort(deps));
      }
    });

    if (_ownsAuthBloc) {
      _authBloc.add(const AuthSessionChecked());
    }
  }

  void _handleGateResolutionError(AppError error) {
    final currentState = _authBloc.state;
    if (currentState is AuthConsentResolutionRequired ||
        currentState is AuthGooglePhoneRequired ||
        currentState is AuthAuthenticating ||
        currentState is AuthUnauthenticated ||
        currentState is AuthOnboardingRequired) {
      return;
    }
    if (currentState is! AuthAuthenticated) {
      EcoTopBannerOverlay.instance.show(error);
      return;
    }
    final now = DateTime.now();
    final lastCheck = _lastGateCheckAt;
    final inCooldown =
        lastCheck != null && now.difference(lastCheck) < _gateCheckCooldown;
    if (_isCheckingGateSession || inCooldown) {
      return;
    }
    _isCheckingGateSession = true;
    _lastGateCheckAt = now;
    _authBloc.add(const AuthSessionChecked());
  }

  Future<void> _onSessionActivated(AppDependencies deps) {
    deps.outboxDispatcher.resumeQueue();
    deps.outboxDispatcher.startWorker();
    deps.stepSensorBridge.startLivePedometer();
    unawaited(_syncPushTokenBestEffort(deps));
    unawaited(_syncAnalyticsSession(deps));
    return Future<void>.value();
  }

  Future<void> _syncAnalyticsSession(AppDependencies deps) async {
    try {
      await deps.profileRepository.getExperimentAssignment();
    } on Exception {
      return;
    }
  }

  Future<void> _syncPushTokenBestEffort(AppDependencies deps) async {
    try {
      final deviceId = await deps.tokenStore.getOrCreateDeviceFingerprint();
      await deps.pushProvider.registerCurrentToken(deviceId: deviceId);
    } on Exception {
      return;
    }
  }

  Future<void> _onSessionPaused(AppDependencies deps) async {
    deps.outboxDispatcher.pauseForGate();
    await deps.stepSensorBridge.stopLivePedometer();
    await deps.gpsForegroundService.stopTracking(
      flushPending: false,
      syncStepsOnStop: false,
    );
  }

  ({AuthRouterListenable listenable, GoRouter router}) _buildRouter(
    AppDependencies deps, {
    String initialLocation = '/home',
  }) {
    final listenable = AuthRouterListenable(_authBloc);
    final router = AppRouter.createRouter(
      authBloc: _authBloc,
      refreshListenable: listenable,
      initialLocation: initialLocation,
      onRequestStepsPermission: deps.stepSensorBridge.requestPermissions,
      onRequestGpsPermission:
          deps.gpsForegroundService.checkAndRequestPermission,
    );
    return (listenable: listenable, router: router);
  }

  static String? _extractUserId(AuthState state) => switch (state) {
    AuthAuthenticated(:final profile) => profile.id,
    AuthGooglePhoneRequired(:final profile) => profile.id,
    AuthConsentResolutionRequired(:final profile) => profile.id,
    AuthInitial() ||
    AuthOnboardingRequired() ||
    AuthUnauthenticated() ||
    AuthAuthenticating() ||
    AuthError() => null,
  };

  void _onAuthStateChanged(AppDependencies deps, AuthState nextState) {
    _isCheckingGateSession = false;
    if (nextState is AuthConsentResolutionRequired) {
      unawaited(deps.analyticsService.setConsentActive(false));
    } else if (nextState is AuthAuthenticated) {
      unawaited(
        deps.analyticsService.setConsentActive(
          nextState.profile.is152fzConsentActive,
        ),
      );
      if (nextState.profile.is152fzConsentActive) {
        unawaited(_syncAnalyticsSession(deps));
      }
    }
    final nextUserId = _extractUserId(nextState);
    final userChanged =
        nextUserId != null && _lastUserId != null && nextUserId != _lastUserId;
    if (nextUserId != null) {
      _lastUserId = nextUserId;
    }

    final isSignedOut =
        nextState is AuthUnauthenticated || nextState is AuthOnboardingRequired;
    final shouldResetEpoch = (_pendingEpochReset && isSignedOut) || userChanged;
    if (!shouldResetEpoch) {
      return;
    }
    _pendingEpochReset = false;
    if (isSignedOut) {
      _lastUserId = null;
    }
    _resetSessionRouterAndEpoch(
      deps,
      initialLocation: isSignedOut ? '/onboarding?step=3' : '/home',
    );
  }

  void _resetSessionRouterAndEpoch(
    AppDependencies deps, {
    required String initialLocation,
  }) {
    if (!mounted) {
      return;
    }
    final retired = (router: _router, listenable: _routerListenable);
    _retiredRouters.add(retired);
    final (:listenable, :router) = _buildRouter(
      deps,
      initialLocation: initialLocation,
    );
    _routerListenable = listenable;
    _router = router;
    setState(() => _sessionEpoch += 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_retiredRouters.remove(retired)) {
        retired.router.dispose();
        retired.listenable.dispose();
      }
    });
  }

  void _disposeRetiredRouters() {
    for (final entry in _retiredRouters) {
      entry.router.dispose();
      entry.listenable.dispose();
    }
    _retiredRouters.clear();
  }

  Future<void> _onSessionCleared(AppDependencies deps) async {
    _pendingEpochReset = true;
    await deps.stepSensorBridge.stopLivePedometer();
    await deps.gpsForegroundService.stopTracking(
      flushPending: false,
      syncStepsOnStop: false,
    );
    await deps.outboxDispatcher.pauseAndDrain();
    deps.outboxDispatcher.pauseForGate();
    deps.stepSensorBridge.resetSessionState();
    await deps.gpsForegroundService.resetSessionState();
    _syncStatusCubit.reset();
    unawaited(deps.analyticsService.syncExperimentAssignment(null));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _authBloc.state is AuthAuthenticated) {
      unawaited(_syncStatusCubit.refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_deepLinkSub?.cancel());
    unawaited(_tokenRefreshSub?.cancel());
    unawaited(_authStateSub?.cancel());
    unawaited(_syncStatusCubit.close());
    _disposeRetiredRouters();
    _router.dispose();
    _routerListenable.dispose();
    if (_ownsAuthBloc) {
      unawaited(_authBloc.close());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deps = widget.dependencies;
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AnalyticsService>.value(
          value: deps.analyticsService,
        ),
        RepositoryProvider<AuthRepository>.value(value: deps.authRepository),
        RepositoryProvider<ProfileRepository>.value(
          value: deps.profileRepository,
        ),
        RepositoryProvider<FriendsRepository>.value(
          value: deps.friendsRepository,
        ),
        RepositoryProvider<MapActivityRepository>.value(
          value: deps.mapActivityRepository,
        ),
        RepositoryProvider<StatsRepository>.value(value: deps.statsRepository),
        RepositoryProvider<ShopRepository>.value(value: deps.shopRepository),
      ],
      child: MultiBlocProvider(
        key: ValueKey<int>(_sessionEpoch),
        providers: [
          BlocProvider<AuthBloc>.value(value: _authBloc),
          BlocProvider<SyncStatusCubit>.value(value: _syncStatusCubit),
          BlocProvider<HomeCubit>(
            create: (_) => HomeCubit(
              deps.profileRepository,
              deps.mapActivityRepository,
              deps.analyticsService,
            ),
          ),
          BlocProvider<StatsCubit>(
            create: (_) => StatsCubit(
              deps.statsRepository,
              deps.friendsRepository,
              deps.mapActivityRepository,
              () => deps.lastStatsOfflineCachedAtMs,
              deps.analyticsService,
            ),
          ),
          BlocProvider<MapActivityBloc>(
            create: (_) => MapActivityBloc(
              deps.mapActivityRepository,
              deps.profileRepository,
              deps.analyticsService,
            ),
          ),
          BlocProvider<ShopBloc>(
            create: (_) => ShopBloc(
              deps.shopRepository,
              deps.profileRepository,
              deps.analyticsService,
              () => deps.lastShopOrdersFromCache,
            ),
          ),
          BlocProvider<ProfileSettingsCubit>(
            create: (_) => ProfileSettingsCubit(
              deps.profileRepository,
              deps.authRepository,
              onLogoutRequested: () async =>
                  _authBloc.add(const AuthLogoutRequested()),
              onLocalSessionCleared: () async =>
                  _authBloc.add(const AuthExternalLogoutObserved()),
              onGpsTrackingChanged: (enabled, {intervalSeconds}) =>
                  deps.mapActivityRepository.setGpsTrackingEnabled(
                    enabled,
                    intervalSeconds: intervalSeconds,
                  ),
            ),
          ),
          BlocProvider<FriendsCubit>(
            create: (_) =>
                FriendsCubit(deps.friendsRepository, deps.analyticsService),
          ),
          BlocProvider<VehicleCubit>(
            create: (_) => VehicleCubit(deps.profileRepository),
          ),
        ],
        child: BlocBuilder<AuthBloc, AuthState>(
          builder: (context, authState) {
            final lifetimeCo2Grams = switch (authState) {
              AuthAuthenticated(:final profile) =>
                profile.lifetimeCo2SavedGrams,
              AuthGooglePhoneRequired(:final profile) =>
                profile.lifetimeCo2SavedGrams,
              AuthConsentResolutionRequired(:final profile) =>
                profile.lifetimeCo2SavedGrams,
              AuthInitial() ||
              AuthOnboardingRequired() ||
              AuthUnauthenticated() ||
              AuthAuthenticating() ||
              AuthError() => 0,
            };
            final stage = EcoStage.fromLifetimeCo2Grams(lifetimeCo2Grams);
            return MaterialApp.router(
              title: 'EcoTrack',
              debugShowCheckedModeBanner: false,
              theme: EcoTheme.themeForStage(stage),
              themeAnimationDuration: EcoTheme.motionDuration,
              themeAnimationCurve: EcoTheme.motionCurve,
              routerConfig: _router,
              locale: const Locale('ru', 'RU'),
              supportedLocales: const [Locale('ru', 'RU')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              builder: (context, child) =>
                  EcoTopBannerHost(child: child ?? const SizedBox.shrink()),
            );
          },
        ),
      ),
    );
  }
}
