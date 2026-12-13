import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:ecotrack_mobile/app.dart';
import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/database/sqlite_database.dart';
import 'package:ecotrack_mobile/core/di/app_dependencies.dart';
import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/result.dart';
import 'package:ecotrack_mobile/core/network/token_store.dart';
import 'package:ecotrack_mobile/core/push/push_provider.dart';
import 'package:ecotrack_mobile/core/router/app_router.dart';
import 'package:ecotrack_mobile/core/router/floating_bottom_nav_bar.dart';
import 'package:ecotrack_mobile/core/theme/eco_theme.dart';
import 'package:ecotrack_mobile/features/auth_fz152/domain/auth_models.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/auth_bloc.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/onboarding_screen.dart';
import 'package:ecotrack_mobile/features/home_mascot/presentation/home_cubit.dart';
import 'package:ecotrack_mobile/features/map_activity/domain/map_models.dart';
import 'package:ecotrack_mobile/features/map_activity/presentation/screens/map_activity_screen.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/shop/domain/shop_models.dart';
import 'package:ecotrack_mobile/features/shop/presentation/shop_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

UserProfile _sampleProfile({
  String id = 'usr-test-1',
  String displayName = 'Тестовый Пользователь',
  int pointsBalance = 150,
  int currentStreakDays = 3,
  bool requiresFormalPhone = false,
  bool is152fzConsentActive = true,
}) => UserProfile(
  id: id,
  email: '$id@vyatsu.ru',
  displayName: displayName,
  friendCode: 'ECO-TEST-2026',
  requiresFormalPhone: requiresFormalPhone,
  pointsBalance: pointsBalance,
  lifetimePointsEarned: 300,
  lifetimeCo2SavedGrams: 1200,
  currentStreakDays: currentStreakDays,
  longestStreakDays: 5,
  streakFreezeCount: 1,
  isGpsTrackingEnabled: false,
  isStatsVisibleToFriends: true,
  is152fzConsentActive: is152fzConsentActive,
  mascot: const .new(mood: .happy, dailyGoalProgressRatio: 0.6),
  createdAt: '2026-11-24T10:00:00Z',
);

final class _FakeDioAdapter() implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final Object body;
    if (path.contains('/users/me')) {
      body = _sampleProfile().toJson();
    } else if (path.contains('/activity/daily/')) {
      body = {
        'summary': {
          'id': 'sum-1',
          'activity_date': '2026-11-24',
          'raw_sensor_steps': 0,
          'validated_steps': 0,
          'stride_length_cm': 74,
          'total_step_distance_m': 0.0,
          'allocated_gps_distance_m': 0.0,
          'unallocated_step_distance_m': 0.0,
          'allocated_co2_saved_grams': 0,
          'auto_default_co2_saved_grams': 0,
          'total_co2_saved_grams': 0,
          'points_awarded_for_day': 0,
          'points_delta_applied': 0,
          'points_balance': 150,
          'is_auto_calculated': true,
          'antifraud_flagged': false,
        },
        'is_editable': true,
        'total_gps_walking_distance_m': 0.0,
        'track_points': const <Object?>[],
        'allocations': const <Object?>[],
        'co2_delta_applied_grams': 0,
      };
    } else {
      body = const <String, Object?>{'ok': true};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {
    return;
  }
}

final class _StubAuthRepo() implements AuthRepository {
  Result<AuthSession?, AppError>? restoreResultOverride;
  UserProfile? signInUserOverride;
  Duration logoutDelay = Duration.zero;

  @override
  Future<Result<AuthSession?, AppError>> restoreSession() async =>
      restoreResultOverride ?? const Ok(null);

  @override
  Future<Result<AuthSession, AppError>> signInWithOAuth({
    required AuthProviderType provider,
    required ConsentScopeObject consentScope,
  }) async => Ok(
    AuthSession(
      accessToken: 'tok',
      refreshToken: 'ref',
      expiresInSeconds: 900,
      isForeignProviderLabMode: provider == AuthProviderType.google,
      user:
          signInUserOverride ??
          _sampleProfile(
            requiresFormalPhone: provider == AuthProviderType.google,
          ),
    ),
  );

  @override
  Future<Result<UserProfile, AppError>> submitGoogleFormalPhone(
    String phoneE164,
  ) async => Ok(_sampleProfile());

  @override
  Future<Result<ConsentHistoryListResponse, AppError>>
  getConsentHistory() async => const Ok(
    ConsentHistoryListResponse(is152fzConsentActive: true, entries: []),
  );

  @override
  Future<Result<ConsentJournalEntry, AppError>> recordConsent({
    required String policyVersion,
    required String action,
    required ConsentScopeObject scope,
  }) async => const Ok(
    ConsentJournalEntry(
      id: 'c-1',
      policyVersion: '1.0.0-2026',
      action: .granted,
      consentScope: .new(
        personalData152fz: true,
        healthStepsSensor: true,
        backgroundGeolocation: false,
      ),
      recordedAt: '2026-11-24T10:00:00Z',
    ),
  );

  @override
  Future<Result<void, AppError>> logout() async {
    if (logoutDelay > Duration.zero) {
      await Future<void>.delayed(logoutDelay);
    }
    return const Ok(null);
  }

  @override
  Future<bool> hasCompletedOnboarding() async => true;

  @override
  Future<void> markOnboardingStepSeen() => Future<void>.value();
}

final class _StubPushProvider() implements PushProvider {
  @override
  Future<void> initialize() => Future<void>.value();

  @override
  Future<String?> getDevicePushToken() async => null;

  @override
  Stream<String> get onTokenRefresh => const Stream.empty();

  @override
  Stream<PushMessagePayload> get onForegroundMessage => const Stream.empty();

  @override
  Stream<String> get onNotificationTapDeepLink => const Stream.empty();

  @override
  Future<void> registerCurrentToken({
    required String deviceId,
    String? platform,
  }) => Future<void>.value();

  @override
  Future<void> unregisterCurrentToken() => Future<void>.value();

  @override
  Future<void> dispose() => Future<void>.value();
}

final class _StubProfileRepo() implements ProfileRepository {
  UserProfile activeProfile = _sampleProfile();
  Duration clearDelay = Duration.zero;

  @override
  Stream<UserProfile> watchUserProfile() => const Stream.empty();

  @override
  Future<Result<UserProfile, AppError>> getProfile({
    bool forceRefresh = false,
  }) async => Ok(activeProfile);

  @override
  Future<Result<ExperimentAssignment, AppError>>
  getExperimentAssignment() async => const Ok(
    ExperimentAssignment(
      anonUserId: '11111111-1111-1111-1111-111111111111',
      abGroup: .a,
    ),
  );

  @override
  Future<Result<UserProfile, AppError>> updateProfile(
    UpdateUserProfileRequest req,
  ) async => Ok(activeProfile);

  @override
  Future<Result<UserVehicle, AppError>> getMyVehicle() async =>
      Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<Result<UserVehicle, AppError>> upsertVehicle(
    String vehicleName,
    FuelType fuel,
    double consumptionPer100km,
  ) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<Result<void, AppError>> deleteVehicle() async => const Ok(null);

  @override
  Future<Result<List<TransportPresetItem>, AppError>>
  listTransportPresets() async => const Ok([]);

  @override
  Future<Result<BadgesListResponse, AppError>> listBadges() async =>
      const Ok(BadgesListResponse(unlockedCount: 0, totalCount: 0, badges: []));

  @override
  Future<Result<MascotInventoryResponse, AppError>>
  listMascotAccessories() async =>
      const Ok(MascotInventoryResponse(accessories: []));

  @override
  Future<Result<UserProfile, AppError>> equipMascotAccessory(
    String? accessoryCode,
  ) async => Ok(_sampleProfile());

  @override
  Future<Result<AccountDeletionReceipt, AppError>> deleteAccount(
    String reason,
    String confirmationPhrase,
  ) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<void> cacheProfile(
    UserProfile profile, {
    AuthProviderType? authProvider,
    bool? isForeignLabMode,
  }) => Future<void>.value();

  @override
  Future<UserProfile?> getCachedProfileSnapshot() async => activeProfile;

  @override
  Future<void> updateLocalConsentActive({required bool isActive}) =>
      Future<void>.value();

  @override
  Future<void> clearAllLocalUserData() async {
    if (clearDelay > Duration.zero) {
      await Future<void>.delayed(clearDelay);
    }
  }
}

final class _StubMapActivityRepo() implements MapActivityRepository {
  @override
  Stream<DailyActivitySummary> watchDailySummary(String activityDate) =>
      const Stream.empty();

  @override
  Future<Result<DailyActivitySummary, AppError>> getTodaySummary() async =>
      Ok(DailyActivitySummary.emptyForDate('2026-11-24', pointsBalance: 150));

  @override
  Future<Result<DailyActivitySummary, AppError>> syncDailySteps({
    required String activityDate,
    required int rawSensorSteps,
    bool manualRefresh = false,
  }) async =>
      Ok(DailyActivitySummary.emptyForDate(activityDate, pointsBalance: 150));

  @override
  Future<Result<DailyActivityDetail, AppError>> getDailyActivityDetail(
    String activityDate,
  ) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<Result<DailyActivityDetail, AppError>> saveRouteAllocations({
    required String activityDate,
    required List<RouteSegmentAllocationInput> allocations,
  }) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<Result<DailyActivityDetail, AppError>> deleteRouteAllocation({
    required String activityDate,
    required String allocationId,
  }) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<Result<WastePointsBboxResponse, AppError>> queryWastePoints({
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
    required int zoom,
    List<WasteFractionCode> fractions = const <WasteFractionCode>[],
    bool? includeUnverified,
  }) async => const Ok(
    WastePointsBboxResponse(
      attributionBannerRu: WastePointsBboxResponse.defaultAttributionBannerRu,
      totalReturned: 0,
      points: [],
    ),
  );

  @override
  Future<Result<WastePointDetail, AppError>> getWastePointDetail(
    String pointId,
  ) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<Result<WastePointReportCreatedResponse, AppError>>
  submitWastePointReport({
    required String pointId,
    required ReportType reportType,
    String? comment,
    required double userLat,
    required double userLon,
  }) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<Result<WastePointDetail, AppError>> suggestWastePoint(
    SuggestWastePointRequest req,
  ) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<void> setGpsTrackingEnabled(bool enabled, {int? intervalSeconds}) =>
      Future<void>.value();

  @override
  Stream<({double lat, double lon, double accuracy})>
  get currentPositionStream => const Stream.empty();

  @override
  Stream<bool> get gpsTrackingStateStream => const Stream.empty();

  @override
  Future<({double lat, double lon, double accuracy})?>
  getLastKnownOrCurrentPosition() async => null;
}

final class _StubShopRepo() implements ShopRepository {
  @override
  Future<Result<ShopCatalogResponse, AppError>> getCatalog({
    String? category,
    ShopItemType? itemType,
    String? search,
  }) async => const Ok(
    ShopCatalogResponse(
      fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
      categories: ['Все'],
      items: [],
    ),
  );

  @override
  Future<Result<ShopOrderDetail, AppError>> createOrder(
    List<({String shopItemId, int quantity})> items, {
    String? idempotencyKey,
  }) async => Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));

  @override
  Future<Result<ShopOrderListResponse, AppError>> getMyOrders({
    int limit = 20,
    int offset = 0,
  }) async => const Ok(ShopOrderListResponse(totalCount: 0, orders: []));

  @override
  Future<Result<PointLedgerListResponse, AppError>> getPointLedger({
    int limit = 20,
    int offset = 0,
  }) async => const Ok(
    PointLedgerListResponse(
      pointsBalance: 150,
      lifetimePointsEarned: 300,
      totalCount: 0,
      items: [],
    ),
  );

  @override
  Future<Result<UserProfile, AppError>> activateStreakFreeze() async =>
      Ok(_sampleProfile());
}

void main() {
  late AppDependencies deps;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    ErrorCatalogRegistry.instance.loadFromJsonString('''
{
  "errors": {
    "INTERNAL_SERVER_ERROR": {
      "code": "INTERNAL_SERVER_ERROR",
      "http_status": 500,
      "domain": "infrastructure",
      "retryable": true,
      "client_action": "show_banner",
      "ui_message_ru": "Ошибка сервера"
    }
  }
}
''');
    final tokenStore = InMemoryTokenStore();
    final schemaSql = File('assets/db/client_sqlite_schema.sql')
        .readAsStringSync();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await SqliteDatabase.instance.initialize(
      overrideDb: db,
      schemaSqlOverride: schemaSql,
    );
    final dio = Dio(.new(baseUrl: 'http://127.0.0.1:8000'))
      ..httpClientAdapter = _FakeDioAdapter();
    deps = await AppDependencies.create(
      overrideDb: .instance,
      overrideTokenStore: tokenStore,
      overrideDioClient: .new(tokenStore: tokenStore, dio: dio),
      overridePkceClient: .new(),
      overridePushProvider: _StubPushProvider(),
    );
  });

  tearDownAll(() async {
    await deps.dispose();
  });

  group('AppRouter & 5-Tab Shell Navigation Tests', () {
    testWidgets(
      'Onboarding Step 3 renders in-place OAuth buttons disabled until 152-FZ checked',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final authBloc = AuthBloc(_StubAuthRepo(), _StubProfileRepo());

        await tester.pumpWidget(
          MaterialApp(
            theme: EcoTheme.lightTheme,
            home: BlocProvider<AuthBloc>.value(
              value: authBloc,
              child: const OnboardingScreen(initialStep: 3),
            ),
          ),
        );
        await tester.pump();

        expect(find.textContaining('персональных данных'), findsOneWidget);
        expect(find.text('Войти через Яндекс ID'), findsNothing);
        expect(find.text('Войти через VK ID'), findsOneWidget);
        expect(find.text('Войти через Google'), findsOneWidget);

        final checkboxFinder = find.byType(Checkbox);
        expect(tester.widget<Checkbox>(checkboxFinder).value, isFalse);

        final vkBtnFinder = find.widgetWithText(
          OutlinedButton,
          'Войти через VK ID',
        );
        expect(tester.widget<OutlinedButton>(vkBtnFinder).onPressed, isNull);

        await tester.ensureVisible(checkboxFinder);
        await tester.pump();
        await tester.tap(checkboxFinder);
        await tester.pump();
        expect(tester.widget<OutlinedButton>(vkBtnFinder).onPressed, isNotNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(authBloc.close);
      },
    );

    testWidgets(
      'AppRouter redirects AuthAuthenticated to /home and renders 5-tab FloatingBottomNavBar',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final stubProfileRepo = _StubProfileRepo();
        final testDeps = AppDependencies(
          core: deps.core,
          platform: deps.platform,
          repositories: .new(
            authRepository: _StubAuthRepo(),
            profileRepository: stubProfileRepo,
            friendsRepository: deps.friendsRepository,
            mapActivityRepository: _StubMapActivityRepo(),
            statsRepository: deps.statsRepository,
            shopRepository: _StubShopRepo(),
          ),
        );
        final authBloc = AuthBloc(_StubAuthRepo(), stubProfileRepo)
          ..emit(AuthAuthenticated(_sampleProfile(), false));

        await tester.pumpWidget(
          EcoTrackApp(dependencies: testDeps, overrideAuthBloc: authBloc),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(FloatingBottomNavBar), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(FloatingBottomNavBar),
            matching: find.byTooltip('Статистика'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(FloatingBottomNavBar),
            matching: find.byTooltip('Карта'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(FloatingBottomNavBar),
            matching: find.byTooltip('Главная'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(FloatingBottomNavBar),
            matching: find.byTooltip('Магазин'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(FloatingBottomNavBar),
            matching: find.byTooltip('Профиль'),
          ),
          findsOneWidget,
        );

        final navContext = tester.element(find.byType(FloatingBottomNavBar));
        GoRouter.of(navContext).go('/shop/cart');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Корзина'), findsOneWidget);
        expect(find.byType(FloatingBottomNavBar).hitTestable(), findsNothing);

        final listenable = AuthRouterListenable(authBloc);
        final router = AppRouter.createRouter(
          authBloc: authBloc,
          refreshListenable: listenable,
        );
        expect(router.routeInformationProvider.value.uri.path, equals('/home'));

        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        listenable.dispose();
        await tester.runAsync(authBloc.close);
      },
    );

    testWidgets(
      'AppRouter normalizes /map?date=today and EcoTrackApp recreates BLoCs across session epoch reset',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const stepCountChannel = EventChannel('step_count');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(
              stepCountChannel,
              MockStreamHandler.inline(
                onListen: (_, _) {
                  return;
                },
                onCancel: (_) {
                  return;
                },
              ),
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockStreamHandler(stepCountChannel, null),
        );

        final stubAuthRepo = _StubAuthRepo()
          ..restoreResultOverride = Ok(
            AuthSession(
              accessToken: 'tok-1',
              refreshToken: 'ref-1',
              expiresInSeconds: 900,
              isForeignProviderLabMode: false,
              user: _sampleProfile(),
            ),
          );
        final stubProfileRepo = _StubProfileRepo();
        final testDeps = AppDependencies(
          core: deps.core,
          platform: deps.platform,
          repositories: .new(
            authRepository: stubAuthRepo,
            profileRepository: stubProfileRepo,
            friendsRepository: deps.friendsRepository,
            mapActivityRepository: _StubMapActivityRepo(),
            statsRepository: deps.statsRepository,
            shopRepository: _StubShopRepo(),
          ),
        );

        await tester.pumpWidget(EcoTrackApp(dependencies: testDeps));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));

        final navContext = tester.element(find.byType(FloatingBottomNavBar));
        final homeCubitBefore = BlocProvider.of<HomeCubit>(navContext);
        final shopBlocBefore = BlocProvider.of<ShopBloc>(navContext);

        GoRouter.of(navContext).go('/map?mode=routes&date=today');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final mapScreen = tester.widget<MapActivityScreen>(
          find.byType(MapActivityScreen),
        );
        final now = DateTime.now();
        final expectedToday =
            '${now.year.toString().padLeft(4, '0')}-'
            '${now.month.toString().padLeft(2, '0')}-'
            '${now.day.toString().padLeft(2, '0')}';
        expect(mapScreen.initialDateIso, equals(expectedToday));

        // Logout clears session and increments _sessionEpoch, recreating BLoCs on next sign-in.
        BlocProvider.of<AuthBloc>(navContext).add(const AuthLogoutRequested());
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final onboardingCtx = tester.element(find.byType(OnboardingScreen));
        BlocProvider.of<AuthBloc>(onboardingCtx).add(
          const AuthOAuthRequested(
            .yandex,
            ConsentScopeObject(
              personalData152fz: true,
              healthStepsSensor: true,
              backgroundGeolocation: false,
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final navAfterContext = tester.element(
          find.byType(FloatingBottomNavBar),
        );
        final homeCubitAfter = BlocProvider.of<HomeCubit>(navAfterContext);
        final shopBlocAfter = BlocProvider.of<ShopBloc>(navAfterContext);
        expect(identical(homeCubitBefore, homeCubitAfter), isFalse);
        expect(identical(shopBlocBefore, shopBlocAfter), isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 20));
        deps.outboxDispatcher.stopWorker();
        await tester.runAsync(deps.stepSensorBridge.stopLivePedometer);
      },
    );

    testWidgets(
      'Async logout cleanly transitions from /home to onboarding and loads new user on re-login',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const stepCountChannel = EventChannel('step_count');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(
              stepCountChannel,
              MockStreamHandler.inline(
                onListen: (_, _) {
                  return;
                },
                onCancel: (_) {
                  return;
                },
              ),
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockStreamHandler(stepCountChannel, null),
        );

        final user1 = _sampleProfile(
          id: 'usr-1',
          displayName: 'Анна Первая',
          pointsBalance: 111,
        );
        final user2 = _sampleProfile(
          id: 'usr-2',
          displayName: 'Иван Второй',
          pointsBalance: 9876,
          currentStreakDays: 42,
        );

        final stubAuthRepo = _StubAuthRepo()
          ..logoutDelay = const Duration(milliseconds: 40)
          ..restoreResultOverride = Ok(
            AuthSession(
              accessToken: 'tok-1',
              refreshToken: 'ref-1',
              expiresInSeconds: 900,
              isForeignProviderLabMode: false,
              user: user1,
            ),
          );
        final stubProfileRepo = _StubProfileRepo()
          ..activeProfile = user1
          ..clearDelay = const Duration(milliseconds: 40);
        final testDeps = AppDependencies(
          core: deps.core,
          platform: deps.platform,
          repositories: .new(
            authRepository: stubAuthRepo,
            profileRepository: stubProfileRepo,
            friendsRepository: deps.friendsRepository,
            mapActivityRepository: _StubMapActivityRepo(),
            statsRepository: deps.statsRepository,
            shopRepository: _StubShopRepo(),
          ),
        );

        await tester.pumpWidget(EcoTrackApp(dependencies: testDeps));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump(const Duration(milliseconds: 80));

        expect(find.byType(FloatingBottomNavBar), findsOneWidget);
        expect(find.text('111'), findsOneWidget);

        final homeCtx = tester.element(find.byType(FloatingBottomNavBar));
        BlocProvider.of<AuthBloc>(homeCtx).add(const AuthLogoutRequested());
        // Pump while async cleanup is still running to ensure no router/BLoC race crash.
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(OnboardingScreen), findsOneWidget);

        stubAuthRepo.signInUserOverride = user2;
        stubProfileRepo.activeProfile = user2;
        final onboardingCtx = tester.element(find.byType(OnboardingScreen));
        BlocProvider.of<AuthBloc>(onboardingCtx).add(
          const AuthOAuthRequested(
            .yandex,
            ConsentScopeObject(
              personalData152fz: true,
              healthStepsSensor: true,
              backgroundGeolocation: false,
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(FloatingBottomNavBar), findsOneWidget);
        expect(find.text('9\u00A0876'), findsOneWidget);
        expect(find.textContaining('42'), findsOneWidget);
        expect(find.text('111'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 20));
        deps.outboxDispatcher.stopWorker();
        await tester.runAsync(deps.stepSensorBridge.stopLivePedometer);
      },
    );
  });
}
