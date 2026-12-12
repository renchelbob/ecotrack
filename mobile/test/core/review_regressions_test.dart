import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/analytics/appmetrica_analytics_service.dart';
import 'package:ecotrack_mobile/core/database/outbox_dispatcher.dart';
import 'package:ecotrack_mobile/core/database/sqlite_database.dart';
import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/result.dart';
import 'package:ecotrack_mobile/core/network/dio_client.dart';
import 'package:ecotrack_mobile/core/network/token_store.dart';
import 'package:ecotrack_mobile/core/push/push_provider.dart';
import 'package:ecotrack_mobile/core/router/app_router.dart';
import 'package:ecotrack_mobile/core/sensors/gps_foreground_service.dart';
import 'package:ecotrack_mobile/core/sensors/step_sensor_bridge.dart';
import 'package:ecotrack_mobile/features/auth_fz152/data/auth_repository_impl.dart';
import 'package:ecotrack_mobile/features/auth_fz152/data/oauth_pkce_client.dart';
import 'package:ecotrack_mobile/features/auth_fz152/domain/auth_models.dart';
import 'package:ecotrack_mobile/features/auth_fz152/presentation/auth_bloc.dart';
import 'package:ecotrack_mobile/features/home_mascot/presentation/home_cubit.dart';
import 'package:ecotrack_mobile/features/home_mascot/presentation/home_screen.dart';
import 'package:ecotrack_mobile/features/map_activity/domain/map_models.dart';
import 'package:ecotrack_mobile/features/map_activity/presentation/map_activity_bloc.dart';
import 'package:ecotrack_mobile/features/profile_social/data/friends_sqlite_dao.dart';
import 'package:ecotrack_mobile/features/profile_social/data/profile_repository_impl.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/profile_social/presentation/friends_cubit.dart';
import 'package:ecotrack_mobile/features/shop/data/shop_repository_impl.dart';
import 'package:ecotrack_mobile/features/shop/domain/shop_models.dart';
import 'package:ecotrack_mobile/features/shop/presentation/shop_bloc.dart';
import 'package:ecotrack_mobile/features/shop/presentation/shop_screen.dart';
import 'package:ecotrack_mobile/features/stats/data/stats_sqlite_dao.dart';
import 'package:ecotrack_mobile/features/stats/domain/stats_models.dart';
import 'package:ecotrack_mobile/features/stats/presentation/stats_cubit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final class _FakeAdapter(
  final Future<ResponseBody> Function(RequestOptions options) _handler,
) implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);

  @override
  void close({bool force = false}) {
    return;
  }
}

ResponseBody _jsonResponseBody(int statusCode, Map<String, Object?> payload) =>
    ResponseBody.fromString(
      jsonEncode(payload),
      statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );

UserProfile _testUserProfile({bool isGpsTrackingEnabled = false}) =>
    UserProfile(
      id: 'u-self',
      displayName: 'Self',
      friendCode: 'ECO-SELF-9999',
      requiresFormalPhone: false,
      pointsBalance: 500,
      lifetimePointsEarned: 1000,
      lifetimeCo2SavedGrams: 5000,
      currentStreakDays: 3,
      longestStreakDays: 5,
      streakFreezeCount: 1,
      isGpsTrackingEnabled: isGpsTrackingEnabled,
      isStatsVisibleToFriends: true,
      is152fzConsentActive: true,
      mascot: MascotVisualState.initial(),
      createdAt: '2026-11-01T00:00:00Z',
    );

final class _FakeProfileRepo() implements ProfileRepository {
  final StreamController<UserProfile> _profileCtrl =
      StreamController<UserProfile>.broadcast();

  UserProfile profile = _testUserProfile();
  Result<ExperimentAssignment, AppError> experimentResult = const Ok(
    ExperimentAssignment(
      anonUserId: '11111111-1111-1111-1111-111111111111',
      abGroup: .a,
    ),
  );
  int clearDataCalls = 0;

  @override
  Stream<UserProfile> watchUserProfile() => _profileCtrl.stream;

  @override
  Future<Result<UserProfile, AppError>> getProfile({
    bool forceRefresh = false,
  }) async => Ok(profile);

  @override
  Future<Result<ExperimentAssignment, AppError>>
  getExperimentAssignment() async => experimentResult;

  @override
  Future<Result<List<TransportPresetItem>, AppError>>
  listTransportPresets() async => const Ok(<TransportPresetItem>[]);

  @override
  Future<Result<UserProfile, AppError>> updateProfile(
    UpdateUserProfileRequest req,
  ) async => Ok(profile);

  @override
  Future<Result<UserVehicle, AppError>> getMyVehicle() async =>
      Err(AppError.fromCode('VEHICLE_NOT_CONFIGURED'));

  @override
  Future<Result<UserVehicle, AppError>> upsertVehicle(
    String vehicleName,
    FuelType fuel,
    double consumptionPer100km,
  ) async => Err(AppError.fromCode('VALIDATION_ERROR'));

  @override
  Future<Result<void, AppError>> deleteVehicle() async => const Ok(null);

  @override
  Future<Result<BadgesListResponse, AppError>> listBadges() async =>
      Err(AppError.fromCode('NOT_FOUND'));

  @override
  Future<Result<MascotInventoryResponse, AppError>>
  listMascotAccessories() async => Err(AppError.fromCode('NOT_FOUND'));

  @override
  Future<Result<UserProfile, AppError>> equipMascotAccessory(
    String? accessoryCode,
  ) async => Ok(profile);

  @override
  Future<Result<AccountDeletionReceipt, AppError>> deleteAccount(
    String reason,
    String confirmationPhrase,
  ) async => Err(AppError.fromCode('VALIDATION_ERROR'));

  @override
  Future<void> cacheProfile(
    UserProfile profile, {
    AuthProviderType? authProvider,
    bool? isForeignLabMode,
  }) async {
    return;
  }

  @override
  Future<UserProfile?> getCachedProfileSnapshot() async => profile;

  @override
  Future<void> updateLocalConsentActive({required bool isActive}) async {
    return;
  }

  @override
  Future<void> clearAllLocalUserData() async {
    clearDataCalls += 1;
  }

  Future<void> close() => _profileCtrl.close();
}

final class _FakeMapRepo() implements MapActivityRepository {
  final StreamController<DailyActivitySummary> _summaryCtrl =
      StreamController<DailyActivitySummary>.broadcast();
  final StreamController<bool> _gpsCtrl = StreamController<bool>.broadcast();
  final StreamController<({double lat, double lon, double accuracy})> _posCtrl =
      StreamController<({double lat, double lon, double accuracy})>.broadcast();

  Map<String, Result<DailyActivityDetail, AppError>> detailsByDate =
      <String, Result<DailyActivityDetail, AppError>>{};
  Future<Result<DailyActivityDetail, AppError>> Function(String activityDate)?
  detailOverride;
  Future<Result<DailyActivityDetail, AppError>> Function(
    String activityDate,
    List<RouteSegmentAllocationInput> allocations,
  )?
  saveAllocOverride;
  int queryWasteCalls = 0;
  bool? lastIncludeUnverified;
  ({double lat, double lon, double accuracy})? knownPosition;

  void emitSummary(DailyActivitySummary summary) => _summaryCtrl.add(summary);

  @override
  Stream<DailyActivitySummary> watchDailySummary(String activityDate) =>
      _summaryCtrl.stream;

  @override
  Future<Result<DailyActivitySummary, AppError>> getTodaySummary() async =>
      Ok(DailyActivitySummary.emptyForDate('2026-11-30'));

  @override
  Future<Result<DailyActivitySummary, AppError>> syncDailySteps({
    required String activityDate,
    required int rawSensorSteps,
    bool manualRefresh = false,
  }) async => Ok(DailyActivitySummary.emptyForDate(activityDate));

  @override
  Future<Result<DailyActivityDetail, AppError>> getDailyActivityDetail(
    String activityDate,
  ) async {
    if (detailOverride case final handler?) {
      return await handler(activityDate);
    }
    return detailsByDate[activityDate] ??
        Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));
  }

  @override
  Future<Result<DailyActivityDetail, AppError>> saveRouteAllocations({
    required String activityDate,
    required List<RouteSegmentAllocationInput> allocations,
  }) async {
    if (saveAllocOverride case final handler?) {
      return await handler(activityDate, allocations);
    }
    return Err(AppError.fromCode('INTERNAL_SERVER_ERROR'));
  }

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
  }) async {
    queryWasteCalls += 1;
    lastIncludeUnverified = includeUnverified;
    return const Ok(
      WastePointsBboxResponse(
        attributionBannerRu: WastePointsBboxResponse.defaultAttributionBannerRu,
        totalReturned: 0,
        points: <WastePointMapItem>[],
      ),
    );
  }

  Future<Result<WastePointDetail, AppError>> Function(String pointId)?
  pointDetailOverride;
  Future<Result<WastePointReportCreatedResponse, AppError>> Function()?
  reportOverride;

  @override
  Future<Result<WastePointDetail, AppError>> getWastePointDetail(
    String pointId,
  ) async {
    if (pointDetailOverride case final handler?) {
      return await handler(pointId);
    }
    return Err(AppError.fromCode('WASTE_POINT_NOT_FOUND'));
  }

  @override
  Future<Result<WastePointReportCreatedResponse, AppError>>
  submitWastePointReport({
    required String pointId,
    required ReportType reportType,
    String? comment,
    required double userLat,
    required double userLon,
  }) async {
    if (reportOverride case final handler?) {
      return await handler();
    }
    return Err(AppError.fromCode('VALIDATION_ERROR'));
  }

  @override
  Future<Result<WastePointDetail, AppError>> suggestWastePoint(
    SuggestWastePointRequest req,
  ) async => Err(AppError.fromCode('VALIDATION_ERROR'));

  @override
  Future<void> setGpsTrackingEnabled(
    bool enabled, {
    int? intervalSeconds,
  }) async {
    return;
  }

  @override
  Stream<bool> get gpsTrackingStateStream => _gpsCtrl.stream;

  @override
  Stream<({double lat, double lon, double accuracy})>
  get currentPositionStream => _posCtrl.stream;

  @override
  Future<({double lat, double lon, double accuracy})?>
  getLastKnownOrCurrentPosition() async => knownPosition;

  Future<void> close() async {
    await _summaryCtrl.close();
    await _gpsCtrl.close();
    await _posCtrl.close();
  }
}

final class _FakeShopRepo() implements ShopRepository {
  ShopCatalogResponse catalog = const ShopCatalogResponse(
    fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
    categories: <String>['Все'],
    items: <ShopCatalogItem>[],
  );
  Future<Result<ShopOrderDetail, AppError>> Function(
    List<({String shopItemId, int quantity})> items,
  )?
  createOrderOverride;
  final List<String?> capturedIdempotencyKeys = <String?>[];

  @override
  Future<Result<ShopCatalogResponse, AppError>> getCatalog({
    String? category,
    ShopItemType? itemType,
    String? search,
  }) async => Ok(catalog);

  @override
  Future<Result<ShopOrderDetail, AppError>> createOrder(
    List<({String shopItemId, int quantity})> items, {
    String? idempotencyKey,
  }) async {
    capturedIdempotencyKeys.add(idempotencyKey);
    if (createOrderOverride case final handler?) {
      return await handler(items);
    }
    return Err(AppError.fromCode('VALIDATION_ERROR'));
  }

  @override
  Future<Result<ShopOrderListResponse, AppError>> getMyOrders({
    int limit = 20,
    int offset = 0,
  }) async => const Ok(
    ShopOrderListResponse(totalCount: 0, orders: <ShopOrderDetail>[]),
  );

  @override
  Future<Result<PointLedgerListResponse, AppError>> getPointLedger({
    int limit = 20,
    int offset = 0,
  }) async => const Ok(
    PointLedgerListResponse(
      pointsBalance: 500,
      lifetimePointsEarned: 1000,
      totalCount: 0,
      items: <PointLedgerItem>[],
    ),
  );

  @override
  Future<Result<UserProfile, AppError>> activateStreakFreeze() async =>
      Ok(_testUserProfile());
}

final class _FakePushProvider() implements PushProvider {
  int registerCalls = 0;

  @override
  Future<void> dispose() async {
    return;
  }

  @override
  Future<String?> getDevicePushToken() async => null;

  @override
  Future<void> initialize() async {
    return;
  }

  @override
  Stream<PushMessagePayload> get onForegroundMessage =>
      const Stream<PushMessagePayload>.empty();

  @override
  Stream<String> get onNotificationTapDeepLink => const Stream<String>.empty();

  @override
  Stream<String> get onTokenRefresh => const Stream<String>.empty();

  @override
  Future<void> registerCurrentToken({
    required String deviceId,
    String? platform,
  }) async {
    registerCalls += 1;
    return;
  }

  @override
  Future<void> unregisterCurrentToken() async {
    return;
  }
}

final class _FakeFriendsRepo() implements FriendsRepository {
  FriendsOverviewResponse overview = const FriendsOverviewResponse(
    myFriendCode: 'ECO-SELF-9999',
    friends: <FriendProfileSummary>[],
    incomingRequests: <FriendProfileSummary>[],
    outgoingRequests: <FriendProfileSummary>[],
  );
  bool failRemoveFriend = false;
  Future<Result<WakeupNudgeResponse, AppError>> Function(String friendUserId)?
  nudgeOverride;

  @override
  Future<Result<FriendsOverviewResponse, AppError>>
  getFriendsOverview() async => Ok(overview);

  @override
  Future<Result<FriendshipRecord, AppError>> sendFriendRequest(
    String friendCode,
  ) async => Err(AppError.fromCode('FRIEND_CODE_NOT_FOUND'));

  @override
  Future<Result<FriendshipRecord, AppError>> respondToRequest(
    String friendshipId,
    String action,
  ) async => Err(AppError.fromCode('VALIDATION_ERROR'));

  @override
  Future<Result<void, AppError>> removeFriend(String friendUserId) async =>
      failRemoveFriend
      ? Err(AppError.fromCode('VALIDATION_ERROR'))
      : const Ok(null);

  @override
  Future<Result<WakeupNudgeResponse, AppError>> sendWakeupNudge(
    String friendUserId,
  ) async {
    if (nudgeOverride case final handler?) {
      return await handler(friendUserId);
    }
    return Err(AppError.fromCode('VALIDATION_ERROR'));
  }
}

final class _FakeStatsRepo() implements StatsRepository {
  EmissionsStatisticsResponse Function(String period)? emissionsBuilder;

  @override
  Future<Result<EmissionsStatisticsResponse, AppError>> getEmissionsStatistics(
    String period, {
    String? referenceDate,
  }) async {
    if (emissionsBuilder case final builder?) {
      return Ok(builder(period));
    }
    return Ok(
      EmissionsStatisticsResponse(
        period: period,
        periodTotalCo2SavedGrams: 1200,
        periodTotalSteps: 6000,
        periodTotalDistanceM: 4440,
        buckets: const <EmissionsBucketItem>[],
        equivalents: EcoEquivalentsMetrics.fromCo2Grams(1200),
      ),
    );
  }

  @override
  Future<Result<PaginatedActivityHistoryResponse, AppError>>
  getActivityHistory({int limit = 20, int offset = 0}) async => const Ok(
    PaginatedActivityHistoryResponse(
      totalCount: 0,
      limit: 20,
      offset: 0,
      items: <DailyActivitySummary>[],
    ),
  );

  @override
  Future<Result<EcoEquivalentsResponse, AppError>> getEcoEquivalents() async =>
      Ok(
        EcoEquivalentsResponse(
          lifetime: EcoEquivalentsMetrics.fromCo2Grams(1200),
          currentWeek: EcoEquivalentsMetrics.fromCo2Grams(600),
        ),
      );

  @override
  Future<Result<FriendsLeaderboardResponse, AppError>>
  getWeeklyLeaderboard() async => const Ok(
    FriendsLeaderboardResponse(
      isoYear: 2026,
      isoWeek: 49,
      weekStartDate: '2026-11-30',
      weekEndDate: '2026-12-06',
      entries: <LeaderboardEntry>[],
    ),
  );

  @override
  Future<Result<SharedForestChallengeResponse, AppError>>
  getCurrentSharedForest() async => Err(AppError.fromCode('NOT_FOUND'));
}

void main() {
  late String schemaSql;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    schemaSql = File('assets/db/client_sqlite_schema.sql').readAsStringSync();
    final catalogJson = File('assets/errors/error_catalog.json')
        .readAsStringSync();
    ErrorCatalogRegistry.instance.loadFromJsonString(catalogJson);
  });

  Future<Database> openMemoryDb() async {
    await SqliteDatabase.instance.close();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await SqliteDatabase.instance.initialize(
      overrideDb: db,
      schemaSqlOverride: schemaSql,
    );
    return db;
  }

  tearDown(() async {
    await SqliteDatabase.instance.close();
  });

  group('TokenRefreshInterceptor resilience', () {
    test(
      'preserves tokens and avoids forceLogout on refresh timeout or 503',
      () async {
        final tokenStore = InMemoryTokenStore();
        await tokenStore.saveTokens(
          accessToken: 'expired-access',
          refreshToken: 'valid-refresh',
        );
        var forceLogoutCount = 0;

        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
          ..httpClientAdapter = _FakeAdapter((options) async {
            if (options.path.contains('/auth/refresh')) {
              throw DioException.connectionTimeout(
                requestOptions: options,
                timeout: const Duration(seconds: 5),
              );
            }
            return _jsonResponseBody(401, <String, Object?>{
              'error_code': 'AUTH_TOKEN_EXPIRED',
            });
          });

        final client = DioClient(
          tokenStore: tokenStore,
          dio: dio,
          onForceLogout: () => forceLogoutCount += 1,
        );

        final res = await client.get<Object?>(
          '/api/v1/users/me',
          parser: (d) => d,
        );
        expect(res.isErr, isTrue);
        expect(res.errorOrNull?.code, equals('DATABASE_UNAVAILABLE'));
        expect(
          res.errorOrNull?.clientAction,
          equals(ClientErrorAction.queueRetry),
        );
        expect(forceLogoutCount, equals(0));
        expect(await tokenStore.getAccessToken(), equals('expired-access'));
        expect(await tokenStore.getRefreshToken(), equals('valid-refresh'));

        dio.httpClientAdapter = _FakeAdapter((options) async {
          if (options.path.contains('/auth/refresh')) {
            return _jsonResponseBody(503, <String, Object?>{
              'error_code': 'DATABASE_UNAVAILABLE',
            });
          }
          return _jsonResponseBody(401, <String, Object?>{
            'error_code': 'AUTH_TOKEN_EXPIRED',
          });
        });

        final res503 = await client.get<Object?>(
          '/api/v1/users/me',
          parser: (d) => d,
        );
        expect(res503.isErr, isTrue);
        expect(res503.errorOrNull?.code, equals('DATABASE_UNAVAILABLE'));
        expect(forceLogoutCount, equals(0));
        expect(await tokenStore.getRefreshToken(), equals('valid-refresh'));
      },
    );

    test('triggers forceLogout and clears tokens on confirmed 401 refresh rejection', () async {
      final tokenStore = InMemoryTokenStore();
      await tokenStore.saveTokens(
        accessToken: 'expired-access',
        refreshToken: 'revoked-refresh',
      );
      var forceLogoutCount = 0;

      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
        ..httpClientAdapter = _FakeAdapter((options) async {
          if (options.path.contains('/auth/refresh')) {
            return _jsonResponseBody(401, <String, Object?>{
              'error_code': 'REFRESH_TOKEN_EXPIRED_OR_REVOKED',
            });
          }
          return _jsonResponseBody(401, <String, Object?>{
            'error_code': 'AUTH_TOKEN_EXPIRED',
          });
        });

      final client = DioClient(
        tokenStore: tokenStore,
        dio: dio,
        onForceLogout: () => forceLogoutCount += 1,
      );

      final res = await client.get<Object?>(
        '/api/v1/users/me',
        parser: (d) => d,
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, equals('REFRESH_TOKEN_EXPIRED_OR_REVOKED'));
      expect(forceLogoutCount, equals(1));
      expect(await tokenStore.getAccessToken(), isNull);
      expect(await tokenStore.getRefreshToken(), isNull);
    });
  });

  group('OutboxDispatcher coalesce ordering', () {
    test('does not coalesce upsert behind a newer pending delete for the same date', () async {
      await openMemoryDb();
      final outbox = OutboxDispatcher();
      addTearDown(outbox.dispose);

      await outbox.enqueue(
        operationType: 'upsert_segment_allocation',
        httpMethod: 'PUT',
        endpointPath: '/api/v1/activity/daily/2026-11-30/allocations',
        payloadJson: jsonEncode(<String, Object?>{
          'activity_date': '2026-11-30',
          'allocations': <Object?>[
            <String, Object?>{'id': 'a1'},
          ],
        }),
      );
      await outbox.enqueue(
        operationType: 'delete_segment_allocation',
        httpMethod: 'DELETE',
        endpointPath: '/api/v1/activity/daily/2026-11-30/allocations/a1',
        payloadJson: jsonEncode(<String, Object?>{
          'activity_date': '2026-11-30',
        }),
      );
      await outbox.enqueue(
        operationType: 'upsert_segment_allocation',
        httpMethod: 'PUT',
        endpointPath: '/api/v1/activity/daily/2026-11-30/allocations',
        payloadJson: jsonEncode(<String, Object?>{
          'activity_date': '2026-11-30',
          'allocations': <Object?>[
            <String, Object?>{'id': 'a2'},
          ],
        }),
      );

      final items = await outbox.getPendingItems();
      expect(items.length, equals(3));
      expect(
        items.map((item) => item.operationType).toList(),
        equals(<String>[
          'upsert_segment_allocation',
          'delete_segment_allocation',
          'upsert_segment_allocation',
        ]),
      );

      // Consecutive upsert with no intervening delete DOES coalesce into item #3.
      await outbox.enqueue(
        operationType: 'upsert_segment_allocation',
        httpMethod: 'PUT',
        endpointPath: '/api/v1/activity/daily/2026-11-30/allocations',
        payloadJson: jsonEncode(<String, Object?>{
          'activity_date': '2026-11-30',
          'allocations': <Object?>[
            <String, Object?>{'id': 'a3'},
          ],
        }),
      );
      final coalesced = await outbox.getPendingItems();
      expect(coalesced.length, equals(3));
      expect(coalesced.last.payloadJson, contains('"a3"'));
    });
  });

  group('Stats & Friends shared leaderboard table', () {
    test('saveLeaderboard avoids empty friend_code and null last_nudge_date and preserves friends', () async {
      final db = await openMemoryDb();
      final outbox = OutboxDispatcher();
      addTearDown(outbox.dispose);
      final statsDao = StatsSqliteDao(SqliteDatabase.instance);
      final friendsDao = FriendsSqliteDao(SqliteDatabase.instance, outbox);

      await db.insert('local_user_profile', <String, Object?>{
        'user_id': 'u-self',
        'auth_provider': 'yandex',
        'display_name': 'Self',
        'friend_code': 'ECO-SELF-9999',
        'updated_at_ms': 1000,
      });

      await friendsDao.replaceCachedFriends(
        const FriendsOverviewResponse(
          myFriendCode: 'ECO-SELF-9999',
          friends: <FriendProfileSummary>[
            FriendProfileSummary(
              friendshipId: 'fs-1',
              userId: 'u-friend-1',
              displayName: 'Friend One',
              friendCode: 'ECO-FRND-1111',
              status: .accepted,
              currentStreakDays: 3,
              isStatsVisibleToFriends: true,
              canSendWakeupNudgeToday: false,
              weeklyCo2SavedGrams: 500,
              weeklySteps: 5000,
            ),
          ],
          incomingRequests: <FriendProfileSummary>[],
          outgoingRequests: <FriendProfileSummary>[],
        ),
      );

      await statsDao.saveLeaderboard(
        const FriendsLeaderboardResponse(
          isoYear: 2026,
          isoWeek: 48,
          weekStartDate: '2026-11-23',
          weekEndDate: '2026-11-29',
          entries: <LeaderboardEntry>[
            LeaderboardEntry(
              rank: 1,
              userId: 'u-self',
              displayName: 'Self',
              isCurrentUser: true,
              isStatsVisible: true,
              weeklyCo2SavedGrams: 900,
              weeklySteps: 9000,
              currentStreakDays: 2,
            ),
            LeaderboardEntry(
              rank: 2,
              userId: 'u-friend-1',
              displayName: 'Friend One',
              isCurrentUser: false,
              isStatsVisible: true,
              weeklyCo2SavedGrams: 600,
              weeklySteps: 6000,
              currentStreakDays: 3,
            ),
            LeaderboardEntry(
              rank: 3,
              userId: 'u-friend-2',
              displayName: 'Friend Two',
              isCurrentUser: false,
              isStatsVisible: true,
              weeklyCo2SavedGrams: 400,
              weeklySteps: 4000,
              currentStreakDays: 1,
            ),
          ],
        ),
      );

      final rows = await db.query('cached_friends_leaderboard');
      final byId = <String, Map<String, Object?>>{
        for (final row in rows)
          if (row['friend_user_id'] case final String uid) uid: row,
      };
      expect(byId['u-self']?['friend_code'], equals('ECO-SELF-9999'));
      expect(byId['u-self']?['last_nudge_date'], isNotNull);
      expect(byId['u-friend-1']?['friend_code'], equals('ECO-FRND-1111'));
      expect(byId['u-friend-2']?['friend_code'], equals('ECO-0000-0000'));
      expect(byId['u-friend-2']?['last_nudge_date'], isNotNull);

      final overview = await friendsDao.getCachedOverview('ECO-SELF-9999');
      expect(overview, isNotNull);
      expect(
        overview?.friends.map((f) => f.userId).toSet(),
        equals(<String>{'u-friend-1', 'u-friend-2'}),
      );

      // Refreshing friends preserves self's leaderboard row saved by StatsSqliteDao.
      await friendsDao.replaceCachedFriends(
        const FriendsOverviewResponse(
          myFriendCode: 'ECO-SELF-9999',
          friends: <FriendProfileSummary>[
            FriendProfileSummary(
              friendshipId: 'fs-3',
              userId: 'u-friend-3',
              displayName: 'Friend Three',
              friendCode: 'ECO-FRND-3333',
              status: .accepted,
              currentStreakDays: 4,
              isStatsVisibleToFriends: true,
              canSendWakeupNudgeToday: true,
              weeklyCo2SavedGrams: 700,
              weeklySteps: 7000,
            ),
          ],
          incomingRequests: <FriendProfileSummary>[],
          outgoingRequests: <FriendProfileSummary>[],
        ),
      );
      final afterRows = await db.query('cached_friends_leaderboard');
      final afterById = <String, Map<String, Object?>>{
        for (final row in afterRows)
          if (row['friend_user_id'] case final String uid) uid: row,
      };
      expect(afterById.containsKey('u-self'), isTrue);
      expect(afterById['u-self']?['weekly_co2_saved_grams'], equals(900));
      expect(afterById.containsKey('u-friend-3'), isTrue);
      expect(afterById.containsKey('u-friend-1'), isFalse);
      expect(afterById.containsKey('u-friend-2'), isFalse);
    });
  });

  group('StepSensorBridge boot counter & lifecycle', () {
    test('concurrent readPersistedBootCounter calls resolve stored value cleanly and stopLivePedometer allows restart', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ecotrack_pedometer_prev_boot_counter': 4321,
      });
      final db = await openMemoryDb();
      await db.insert('local_user_profile', <String, Object?>{
        'user_id': 'u-self',
        'auth_provider': 'yandex',
        'display_name': 'Self',
        'friend_code': 'ECO-SELF-9999',
        'updated_at_ms': 1000,
      });
      const stepCountChannel = EventChannel('step_count');
      var listenCount = 0;
      MockStreamHandlerEventSink? activeSink;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
            stepCountChannel,
            MockStreamHandler.inline(
              onListen: (arguments, events) {
                listenCount += 1;
                activeSink = events;
                if (listenCount >= 2) {
                  events.success(4421);
                }
              },
              onCancel: (_) => activeSink = null,
            ),
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockStreamHandler(stepCountChannel, null),
      );

      final bridge = StepSensorBridge();
      addTearDown(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await bridge.dispose();
      });

      final results = await Future.wait<int?>(<Future<int?>>[
        bridge.readPersistedBootCounter(),
        bridge.readPersistedBootCounter(),
      ]);
      expect(results, equals(<int?>[4321, 4321]));

      bridge.startLivePedometer();
      expect(listenCount, equals(1));
      await bridge.stopLivePedometer();

      final initialCompleter = Completer<int>();
      final stepCompleter = Completer<int>();
      bridge.startLivePedometer(
        onStepUpdate: (liveSteps) {
          if (!initialCompleter.isCompleted) {
            initialCompleter.complete(liveSteps);
            activeSink?.success(4521);
          } else if (liveSteps >= 100 && !stepCompleter.isCompleted) {
            stepCompleter.complete(liveSteps);
          }
        },
      );
      expect(listenCount, equals(2));
      await initialCompleter.future.timeout(const Duration(seconds: 2));
      final updatedSteps = await stepCompleter.future.timeout(
        const Duration(seconds: 2),
      );
      expect(updatedSteps, greaterThanOrEqualTo(100));
      expect(bridge.authoritativeBootStepsOrNull, equals(4521));

      await bridge.stopLivePedometer();
    });
  });

  group('MapActivityBloc date selection & error clearing', () {
    test('MapDateSelected clears previous detail while loading and on non-offline error', () async {
      final mapRepo = _FakeMapRepo();
      final profileRepo = _FakeProfileRepo();
      addTearDown(() async {
        await mapRepo.close();
        await profileRepo.close();
      });

      const dateA = '2026-11-30';
      const dateB = '2026-11-29';
      final detailA = DailyActivityDetail(
        summary: DailyActivitySummary.emptyForDate(dateA),
        isEditable: true,
        totalGpsWalkingDistanceM: 1200.0,
        trackPoints: const <GpsTrackPointClassified>[],
        allocations: const <RouteSegmentAllocationItem>[],
        co2DeltaAppliedGrams: 0,
      );
      mapRepo.detailsByDate[dateA] = Ok(detailA);
      mapRepo.detailsByDate[dateB] = Err(
        AppError.fromCode('INTERNAL_SERVER_ERROR'),
      );

      final bloc = MapActivityBloc(mapRepo, profileRepo);
      addTearDown(bloc.close);

      bloc.add(const MapStarted(initialDateIso: dateA));
      await bloc.stream.firstWhere(
        (s) => s is MapActivityReady && s.routeView.detail != null,
      );

      final emitted = <MapActivityState>[];
      final sub = bloc.stream.listen(emitted.add);
      addTearDown(sub.cancel);

      bloc.add(const MapDateSelected(dateB));
      await bloc.stream.firstWhere(
        (s) =>
            s is MapActivityReady &&
            s.routeView.selectedDateIso == dateB &&
            !s.routeView.isLoading,
      );

      expect(emitted.length, greaterThanOrEqualTo(2));
      final loadingReady = emitted.first as MapActivityReady;
      expect(loadingReady.routeView.selectedDateIso, equals(dateB));
      expect(loadingReady.routeView.isLoading, isTrue);
      expect(loadingReady.routeView.detail, isNull);

      final failedReady = emitted.last as MapActivityReady;
      expect(failedReady.routeView.selectedDateIso, equals(dateB));
      expect(failedReady.routeView.isLoading, isFalse);
      expect(failedReady.routeView.detail, isNull);
      expect(failedReady.bannerError?.code, equals('INTERNAL_SERVER_ERROR'));
    });
  });

  group('ShopBloc cart reconciliation & cap feedback', () {
    test('reconciles cart on catalog refresh and emits cap message when limit reached', () async {
      final shopRepo = _FakeShopRepo();
      final profileRepo = _FakeProfileRepo();
      addTearDown(profileRepo.close);

      const itemCoffee = ShopCatalogItem(
        id: 'item-coffee',
        sku: 'COFFEE-1',
        itemType: .partnerCoupon,
        title: 'Кофе',
        subtitle: 'Эко-кофейня',
        description: 'Скидка',
        pricePoints: 100,
        stockQuantity: 5,
        maxPerUserPerDay: 2,
        imageAssetKey: 'coffee',
      );
      const itemBottle = ShopCatalogItem(
        id: 'item-bottle',
        sku: 'BOTTLE-1',
        itemType: .partnerQr,
        title: 'Бутылка',
        subtitle: 'Спорт',
        description: 'Многоразовая',
        pricePoints: 200,
        stockQuantity: 3,
        maxPerUserPerDay: 3,
        imageAssetKey: 'bottle',
      );
      shopRepo.catalog = const ShopCatalogResponse(
        fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
        categories: <String>['Все'],
        items: <ShopCatalogItem>[itemCoffee, itemBottle],
      );

      final bloc = ShopBloc(shopRepo, profileRepo);
      addTearDown(bloc.close);

      bloc.add(const ShopCatalogRequested());
      await bloc.stream.firstWhere((s) => s is ShopLoaded);

      bloc.add(const ShopItemAddedToCart(itemCoffee));
      final afterFirst = await bloc.stream.firstWhere(
        (s) => s is ShopLoaded && s.cartItemCount == 1,
      ) as ShopLoaded;
      expect(afterFirst.feedbackMessage, equals('«Кофе» добавлен в корзину'));

      bloc.add(const ShopItemAddedToCart(itemCoffee));
      final afterSecond = await bloc.stream.firstWhere(
        (s) => s is ShopLoaded && s.cartItemCount == 2,
      ) as ShopLoaded;
      expect(afterSecond.feedbackMessage, equals('«Кофе» добавлен в корзину'));

      bloc.add(const ShopItemAddedToCart(itemCoffee));
      final afterCap = await bloc.stream.firstWhere(
        (s) =>
            s is ShopLoaded &&
            s.feedbackMessage == 'Достигнут лимит для «Кофе» (2 шт.)',
      ) as ShopLoaded;
      expect(afterCap.cart.single.quantity, equals(2));

      bloc.add(const ShopItemAddedToCart(itemBottle));
      await bloc.stream.firstWhere(
        (s) => s is ShopLoaded && s.cart.length == 2,
      );

      const updatedCoffee = ShopCatalogItem(
        id: 'item-coffee',
        sku: 'COFFEE-1',
        itemType: .partnerCoupon,
        title: 'Кофе',
        subtitle: 'Эко-кофейня',
        description: 'Скидка',
        pricePoints: 150,
        stockQuantity: 1,
        maxPerUserPerDay: 2,
        imageAssetKey: 'coffee',
      );
      shopRepo.catalog = const ShopCatalogResponse(
        fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
        categories: <String>['Все'],
        items: <ShopCatalogItem>[updatedCoffee],
      );

      bloc.add(const ShopCatalogRequested());
      final reconciled = await bloc.stream.firstWhere(
        (s) =>
            s is ShopLoaded &&
            s.catalog.items.length == 1 &&
            s.catalog.items.first.pricePoints == 150,
      ) as ShopLoaded;

      expect(reconciled.cart.length, equals(1));
      expect(reconciled.cart.single.item.id, equals('item-coffee'));
      expect(reconciled.cart.single.item.pricePoints, equals(150));
      expect(reconciled.cart.single.quantity, equals(1));
    });
  });

  group('TokenRefreshInterceptor deadlock & 403/200 safety', () {
    test('retried request failing with 422 completes without QueuedInterceptor deadlock', () async {
      final tokenStore = InMemoryTokenStore();
      await tokenStore.saveTokens(
        accessToken: 'expired-access',
        refreshToken: 'valid-refresh',
      );
      var forceLogoutCount = 0;

      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
        ..httpClientAdapter = _FakeAdapter((options) async {
          if (options.path.contains('/auth/refresh')) {
            return _jsonResponseBody(200, <String, Object?>{
              'access_token': 'fresh-access',
              'refresh_token': 'fresh-refresh',
              'expires_in_seconds': 900,
            });
          }
          if (options.headers['Authorization'] == 'Bearer fresh-access') {
            return _jsonResponseBody(422, <String, Object?>{
              'error_code': 'VALIDATION_ERROR',
            });
          }
          return _jsonResponseBody(401, <String, Object?>{
            'error_code': 'AUTH_TOKEN_EXPIRED',
          });
        });

      final client = DioClient(
        tokenStore: tokenStore,
        dio: dio,
        onForceLogout: () => forceLogoutCount += 1,
      );

      final res = await client
          .get<Object?>('/api/v1/users/me', parser: (d) => d)
          .timeout(const Duration(seconds: 3));
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, equals('VALIDATION_ERROR'));
      expect(forceLogoutCount, equals(0));
      expect(await tokenStore.getAccessToken(), equals('fresh-access'));
      expect(await tokenStore.getRefreshToken(), equals('fresh-refresh'));
    });

    test(
      'preserves tokens on 403 gate/proxy and HTTP 200 refresh without tokens',
      () async {
        final tokenStore = InMemoryTokenStore();
        await tokenStore.saveTokens(
          accessToken: 'expired-access',
          refreshToken: 'valid-refresh',
        );
        var forceLogoutCount = 0;

        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
        final client = DioClient(
          tokenStore: tokenStore,
          dio: dio,
          onForceLogout: () => forceLogoutCount += 1,
        );

        for (final scenario in <(int status, Map<String, Object?> body)>[
          (403, <String, Object?>{'error_code': 'FZ152_CONSENT_REVOKED'}),
          (403, <String, Object?>{'message': 'proxy blocked'}),
          (200, <String, Object?>{'html': 'captive_portal'}),
        ]) {
          dio.httpClientAdapter = _FakeAdapter((options) async {
            if (options.path.contains('/auth/refresh')) {
              return _jsonResponseBody(scenario.$1, scenario.$2);
            }
            return _jsonResponseBody(401, <String, Object?>{
              'error_code': 'AUTH_TOKEN_EXPIRED',
            });
          });

          final res = await client.get<Object?>(
            '/api/v1/users/me',
            parser: (d) => d,
          );
          expect(res.isErr, isTrue);
          expect(forceLogoutCount, equals(0));
          expect(await tokenStore.getAccessToken(), equals('expired-access'));
          expect(await tokenStore.getRefreshToken(), equals('valid-refresh'));
        }
      },
    );
  });

  group('OutboxDispatcher FIFO barrier & forceLogout pause', () {
    test('blocks newer delete behind retry_wait upsert and avoids coalescing behind in_flight', () async {
      final db = await openMemoryDb();
      final executedOps = <String>[];
      var forceLogoutCalls = 0;
      const baseNowMs = 1700000000000;

      final outbox = OutboxDispatcher(
        onForceLogout: () => forceLogoutCalls += 1,
        networkSender: (item) async {
          executedOps.add(item.operationType);
          return const OutboxSendSuccess(<String, Object?>{});
        },
      );
      addTearDown(outbox.dispose);

      await db.insert(OutboxDispatcher.tableName, <String, Object?>{
        'idempotency_key': '01930000-0000-7000-8000-000000000001',
        'operation_type': 'upsert_segment_allocation',
        'http_method': 'PUT',
        'endpoint_path': '/api/v1/activity/daily/2026-12-01/allocations',
        'payload_json': jsonEncode(<String, Object?>{
          'activity_date': '2026-12-01',
          'allocations': <Object?>[],
        }),
        'retry_count': 1,
        'max_retries': 12,
        'next_retry_at_ms': baseNowMs + 60000,
        'status': OutboxDispatcher.statusPending,
        'created_at_ms': baseNowMs,
      });
      await db.insert(OutboxDispatcher.tableName, <String, Object?>{
        'idempotency_key': '01930000-0000-7000-8000-000000000002',
        'operation_type': 'delete_segment_allocation',
        'http_method': 'DELETE',
        'endpoint_path': '/api/v1/activity/daily/2026-12-01/allocations/a1',
        'payload_json': jsonEncode(<String, Object?>{
          'activity_date': '2026-12-01',
        }),
        'retry_count': 0,
        'max_retries': 12,
        'next_retry_at_ms': baseNowMs,
        'status': OutboxDispatcher.statusPending,
        'created_at_ms': baseNowMs + 1,
      });

      await outbox.flush(nowMsOverride: baseNowMs);
      expect(executedOps, isEmpty);

      // Once the earlier upsert becomes ready, FIFO order executes upsert then delete.
      await outbox.flush(nowMsOverride: baseNowMs + 60000);
      expect(
        executedOps,
        equals(<String>[
          'upsert_segment_allocation',
          'delete_segment_allocation',
        ]),
      );

      // Coalesce check: pending row before an in_flight upsert must not be overwritten.
      await db.insert(OutboxDispatcher.tableName, <String, Object?>{
        'idempotency_key': '01930000-0000-7000-8000-000000000003',
        'operation_type': 'upsert_segment_allocation',
        'http_method': 'PUT',
        'endpoint_path': '/api/v1/activity/daily/2026-12-02/allocations',
        'payload_json': jsonEncode(<String, Object?>{
          'activity_date': '2026-12-02',
          'allocations': <Object?>[
            <String, Object?>{'id': 'older'},
          ],
        }),
        'retry_count': 0,
        'max_retries': 12,
        'next_retry_at_ms': baseNowMs,
        'status': OutboxDispatcher.statusPending,
        'created_at_ms': baseNowMs,
      });
      await db.insert(OutboxDispatcher.tableName, <String, Object?>{
        'idempotency_key': '01930000-0000-7000-8000-000000000004',
        'operation_type': 'upsert_segment_allocation',
        'http_method': 'PUT',
        'endpoint_path': '/api/v1/activity/daily/2026-12-02/allocations',
        'payload_json': jsonEncode(<String, Object?>{
          'activity_date': '2026-12-02',
          'allocations': <Object?>[
            <String, Object?>{'id': 'inflight'},
          ],
        }),
        'retry_count': 0,
        'max_retries': 12,
        'next_retry_at_ms': baseNowMs,
        'status': OutboxDispatcher.statusInFlight,
        'created_at_ms': baseNowMs + 1,
      });

      await outbox.enqueue(
        operationType: 'upsert_segment_allocation',
        httpMethod: 'PUT',
        endpointPath: '/api/v1/activity/daily/2026-12-02/allocations',
        payloadJson: jsonEncode(<String, Object?>{
          'activity_date': '2026-12-02',
          'allocations': <Object?>[
            <String, Object?>{'id': 'newest'},
          ],
        }),
      );
      final rows = await db.query(
        OutboxDispatcher.tableName,
        orderBy: 'outbox_id ASC',
      );
      expect(rows.length, equals(3));
      expect(rows.first['payload_json'], contains('"older"'));
      expect(rows.last['payload_json'], contains('"newest"'));
      expect(forceLogoutCalls, equals(0));
    });

    test(
      'forceLogout gate pauses dispatcher before invoking callback',
      () async {
        await openMemoryDb();
        var forceLogoutCalls = 0;
        late OutboxDispatcher outbox;
        outbox = OutboxDispatcher(
          onForceLogout: () {
            forceLogoutCalls += 1;
            expect(outbox.isPaused, isTrue);
          },
          networkSender: (_) async => OutboxSendRequiresGate(
            AppError.fromCode('REFRESH_TOKEN_EXPIRED_OR_REVOKED'),
          ),
        );
        addTearDown(outbox.dispose);

        await outbox.enqueue(
          operationType: 'sync_daily_steps',
          httpMethod: 'PUT',
          endpointPath: '/api/v1/activity/steps/daily',
          payloadJson: jsonEncode(<String, Object?>{
            'activity_date': '2026-12-02',
            'raw_sensor_steps': 500,
          }),
        );
        await outbox.flush();
        expect(forceLogoutCalls, equals(1));
        expect(outbox.isPaused, isTrue);
      },
    );
  });

  group('Sensor session reset on logout', () {
    test('StepSensorBridge and GpsForegroundService resetSessionState clear cached session data', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ecotrack_pedometer_prev_boot_counter': 2500,
        'ecotrack_gps_seeded_boot_offsets_v1': jsonEncode(<String, int>{
          '2026-12-02': 2500,
        }),
      });
      await openMemoryDb();
      final bridge = StepSensorBridge();
      final gps = GpsForegroundService(stepBridge: bridge);
      addTearDown(bridge.dispose);
      addTearDown(gps.dispose);

      await bridge.readPersistedBootCounter();
      bridge.resetSessionState();
      expect(bridge.latestLiveSteps, equals(0));
      expect(bridge.authoritativeBootStepsOrNull, isNull);

      await gps.resetSessionState();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ecotrack_gps_seeded_boot_offsets_v1'), isNull);
    });
  });

  group('VK OAuth PKCE & AuthBloc restoreSession lifecycle', () {
    test(
      'VK PKCE requires state and device_id and sends both in /oauth/exchange',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        const oauthChannel = MethodChannel('ru.vyatsu.ecotrack/oauth');
        var scenario = 'missing_device_id';
        Map<String, Object?>? capturedExchangeBody;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(oauthChannel, (call) async {
              final args = call.arguments as Map<Object?, Object?>?;
              final expectedState = args?['expectedState'] as String?;
              if (scenario == 'missing_device_id') {
                return <String, String>{
                  'code': 'vk-auth-code',
                  'state': expectedState ?? '',
                  'device_id': '',
                };
              }
              return <String, String>{
                'code': 'vk-auth-code',
                'state': expectedState ?? '',
                'device_id': 'vk-device-987',
              };
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(oauthChannel, null),
        );

        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
          ..httpClientAdapter = _FakeAdapter((options) async {
            if (options.path == '/api/v1/auth/oauth/exchange') {
              capturedExchangeBody = (options.data as Map<Object?, Object?>)
                  .cast<String, Object?>();
              return _jsonResponseBody(200, <String, Object?>{
                'access_token': 'vk-access',
                'refresh_token': 'vk-refresh',
                'token_type': 'Bearer',
                'expires_in_seconds': 900,
                'is_foreign_provider_lab_mode': false,
                'user': _testUserProfile().toJson(),
              });
            }
            return _jsonResponseBody(204, <String, Object?>{});
          });

        final tokenStore = InMemoryTokenStore();
        final profileRepo = _FakeProfileRepo();
        final push = _FakePushProvider();
        addTearDown(profileRepo.close);

        final repo = AuthRepositoryImpl(
          DioClient(tokenStore: tokenStore, dio: dio),
          tokenStore,
          profileRepo,
          OAuthPkceClient(
            clientIdOverrides: const <AuthProviderType, String>{
              AuthProviderType.vk: 'test-vk-app-id',
            },
          ),
          push,
        );
        addTearDown(repo.dispose);

        const consent = ConsentScopeObject(
          personalData152fz: true,
          healthStepsSensor: true,
          backgroundGeolocation: false,
        );

        final badRes = await repo.signInWithOAuth(
          provider: .vk,
          consentScope: consent,
        );
        expect(badRes.isErr, isTrue);
        expect(
          badRes.errorOrNull?.code,
          equals('OAUTH_PKCE_VERIFICATION_FAILED'),
        );
        expect(capturedExchangeBody, isNull);

        scenario = 'ok';
        final okRes = await repo.signInWithOAuth(
          provider: .vk,
          consentScope: consent,
        );
        expect(okRes.isOk, isTrue);
        expect(capturedExchangeBody?['provider'], equals('vk'));
        expect(capturedExchangeBody?['device_id'], equals('vk-device-987'));
        expect(
          capturedExchangeBody?['state'],
          allOf(isA<String>(), isNotEmpty),
        );
      },
    );

    test('restoreSession preserves cleanup hook ordering via AuthBloc on forceLogout', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ecotrack_onboarding_seen': true,
      });
      final tokenStore = InMemoryTokenStore();
      await tokenStore.saveTokens(
        accessToken: 'invalid-access',
        refreshToken: 'valid-refresh',
      );
      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
        ..httpClientAdapter = _FakeAdapter(
          (_) async => _jsonResponseBody(401, <String, Object?>{
            'error_code': 'AUTH_TOKEN_INVALID',
          }),
        );
      final profileRepo = _FakeProfileRepo();
      final push = _FakePushProvider();
      addTearDown(profileRepo.close);

      final authRepo = AuthRepositoryImpl(
        DioClient(tokenStore: tokenStore, dio: dio),
        tokenStore,
        profileRepo,
        OAuthPkceClient(),
        push,
      );
      addTearDown(authRepo.dispose);

      final events = <String>[];
      final bloc = AuthBloc(
        authRepo,
        profileRepo,
        onSessionCleared: () async {
          events.add('onSessionCleared:${profileRepo.clearDataCalls}');
        },
      );
      addTearDown(bloc.close);

      bloc.add(const AuthSessionChecked());
      await bloc.stream.firstWhere((s) => s is AuthUnauthenticated);

      expect(events, equals(<String>['onSessionCleared:0']));
      expect(profileRepo.clearDataCalls, equals(1));
      expect(await tokenStore.getAccessToken(), isNull);
    });

    test('proxy 401 without error_code maps to 503 DATABASE_UNAVAILABLE without forceLogout', () async {
      final tokenStore = InMemoryTokenStore();
      await tokenStore.saveTokens(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
      );
      var forceLogoutCalls = 0;
      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
        ..httpClientAdapter = _FakeAdapter(
          (_) async => _jsonResponseBody(401, <String, Object?>{
            'message': 'Upstream gateway returned empty 401',
          }),
        );
      final client = DioClient(
        tokenStore: tokenStore,
        dio: dio,
        onForceLogout: () => forceLogoutCalls += 1,
      );

      final res = await client.get<Object?>(
        '/api/v1/users/me',
        parser: (d) => d,
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, equals('DATABASE_UNAVAILABLE'));
      expect(
        res.errorOrNull?.clientAction,
        equals(ClientErrorAction.queueRetry),
      );
      expect(forceLogoutCalls, equals(0));
      expect(await tokenStore.getAccessToken(), equals('access-1'));
    });
  });

  group(
    'Map date normalization & concurrency, Shop 404 & Friends inline error',
    () {
      test('normalizeActivityDate resolves today and concurrent MapDateSelected ignores stale response', () async {
        final today = DateTime.now();
        final expectedToday =
            '${today.year.toString().padLeft(4, '0')}-'
            '${today.month.toString().padLeft(2, '0')}-'
            '${today.day.toString().padLeft(2, '0')}';
        expect(
          MapActivityBloc.normalizeActivityDate('today'),
          equals(expectedToday),
        );
        expect(
          MapActivityBloc.normalizeActivityDate('2026-11-30'),
          equals('2026-11-30'),
        );

        final mapRepo = _FakeMapRepo();
        final profileRepo = _FakeProfileRepo();
        addTearDown(() async {
          await mapRepo.close();
          await profileRepo.close();
        });

        const dateInitial = '2026-11-28';
        const dateSlow = '2026-11-29';
        const dateFast = '2026-11-30';
        final slowCompleter =
            Completer<Result<DailyActivityDetail, AppError>>();

        mapRepo.detailOverride = (date) async {
          if (date == dateSlow) {
            return await slowCompleter.future;
          }
          return Ok(
            DailyActivityDetail(
              summary: DailyActivitySummary.emptyForDate(date),
              isEditable: true,
              totalGpsWalkingDistanceM: 0,
              trackPoints: const <GpsTrackPointClassified>[],
              allocations: const <RouteSegmentAllocationItem>[],
              co2DeltaAppliedGrams: 0,
            ),
          );
        };

        final bloc = MapActivityBloc(mapRepo, profileRepo);
        addTearDown(bloc.close);

        bloc.add(const MapStarted(initialDateIso: dateInitial));
        await bloc.stream.firstWhere((s) => s is MapActivityReady);

        bloc
          ..add(const MapDateSelected(dateSlow))
          ..add(const MapDateSelected(dateFast));

        final readyFast = await bloc.stream.firstWhere(
          (s) =>
              s is MapActivityReady &&
              s.routeView.selectedDateIso == dateFast &&
              !s.routeView.isLoading,
        ) as MapActivityReady;
        expect(
          readyFast.routeView.detail?.summary.activityDate,
          equals(dateFast),
        );

        slowCompleter.complete(
          Ok(
            DailyActivityDetail(
              summary: DailyActivitySummary.emptyForDate(dateSlow),
              isEditable: true,
              totalGpsWalkingDistanceM: 0,
              trackPoints: const <GpsTrackPointClassified>[],
              allocations: const <RouteSegmentAllocationItem>[],
              co2DeltaAppliedGrams: 0,
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final latest = bloc.state as MapActivityReady;
        expect(latest.routeView.selectedDateIso, equals(dateFast));
        expect(latest.routeView.detail?.summary.activityDate, equals(dateFast));
      });

      test('ShopBloc reconciles cart when checkout fails with 404 SHOP_ITEM_NOT_FOUND', () async {
        final shopRepo = _FakeShopRepo();
        final profileRepo = _FakeProfileRepo();
        addTearDown(profileRepo.close);

        const missingItem = ShopCatalogItem(
          id: 'item-missing',
          sku: 'MISS-1',
          itemType: .partnerCoupon,
          title: 'Снятый товар',
          subtitle: 'Тест',
          description: 'Тест',
          pricePoints: 50,
          stockQuantity: 3,
          maxPerUserPerDay: 2,
          imageAssetKey: 'coffee',
        );
        const activeItem = ShopCatalogItem(
          id: 'item-active',
          sku: 'ACT-1',
          itemType: .partnerQr,
          title: 'Активный товар',
          subtitle: 'Тест',
          description: 'Тест',
          pricePoints: 80,
          stockQuantity: 5,
          maxPerUserPerDay: 2,
          imageAssetKey: 'bottle',
        );
        shopRepo
          ..catalog = const ShopCatalogResponse(
            fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
            categories: <String>['Все'],
            items: <ShopCatalogItem>[missingItem, activeItem],
          )
          ..createOrderOverride = (_) async {
            shopRepo.catalog = const ShopCatalogResponse(
              fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
              categories: <String>['Все'],
              items: <ShopCatalogItem>[activeItem],
            );
            return Err(AppError.fromCode('SHOP_ITEM_NOT_FOUND'));
          };

        final bloc = ShopBloc(shopRepo, profileRepo);
        addTearDown(bloc.close);

        bloc.add(const ShopCatalogRequested());
        await bloc.stream.firstWhere((s) => s is ShopLoaded);

        bloc
          ..add(const ShopItemAddedToCart(missingItem))
          ..add(const ShopItemAddedToCart(activeItem));
        await bloc.stream.firstWhere(
          (s) => s is ShopLoaded && s.cart.length == 2,
        );

        bloc.add(const ShopCheckoutSubmitted());
        final reconciled = await bloc.stream.firstWhere(
          (s) =>
              s is ShopLoaded &&
              !s.isCheckingOut &&
              s.bannerError?.code == 'SHOP_ITEM_NOT_FOUND',
        ) as ShopLoaded;

        expect(reconciled.cart.length, equals(1));
        expect(reconciled.cart.single.item.id, equals('item-active'));
        expect(reconciled.catalog.items.length, equals(1));
      });

      test('FriendsCubit.clearBanner preserves inlineErrorText while clearing activeError', () async {
        final repo = _FakeFriendsRepo()..failRemoveFriend = true;
        final cubit = FriendsCubit(repo);
        addTearDown(cubit.close);

        await cubit.load();
        await cubit.sendRequest('bad-code');
        final withInline = cubit.state as FriendsLoaded;
        expect(withInline.inlineErrorText, isNotNull);

        await cubit.removeFriend('u-missing');
        final withBoth = cubit.state as FriendsLoaded;
        expect(withBoth.activeError, isNotNull);
        expect(withBoth.inlineErrorText, isNotNull);

        cubit.clearBanner();
        final afterBannerClear = cubit.state as FriendsLoaded;
        expect(afterBannerClear.activeError, isNull);
        expect(afterBannerClear.inlineErrorText, isNotNull);

        cubit.clearError(clearInline: true);
        final afterInlineClear = cubit.state as FriendsLoaded;
        expect(afterInlineClear.inlineErrorText, isNull);
      });

      test('ShopBloc reconciles owned accessory from cart on 409 SHOP_ACCESSORY_ALREADY_OWNED', () async {
        final shopRepo = _FakeShopRepo();
        final profileRepo = _FakeProfileRepo();
        addTearDown(profileRepo.close);

        const capItem = ShopCatalogItem(
          id: 'item-cap',
          sku: 'ACC-CAP',
          itemType: .mascotAccessory,
          title: 'Эко-кепка',
          subtitle: 'Аксессуар',
          description: 'Кепка для лиса',
          pricePoints: 100,
          stockQuantity: 10,
          maxPerUserPerDay: 1,
          accessoryCode: 'eco_cap',
          imageAssetKey: 'cap',
        );
        const bottleItem = ShopCatalogItem(
          id: 'item-bottle',
          sku: 'BOTTLE-1',
          itemType: .partnerQr,
          title: 'Бутылка',
          subtitle: 'Спорт',
          description: 'Многоразовая',
          pricePoints: 50,
          stockQuantity: 3,
          maxPerUserPerDay: 2,
          imageAssetKey: 'bottle',
        );

        shopRepo
          ..catalog = const ShopCatalogResponse(
            fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
            categories: <String>['Все'],
            items: <ShopCatalogItem>[capItem, bottleItem],
          )
          ..createOrderOverride = (_) async {
            profileRepo.profile = profileRepo.profile.copyWith(
              mascot: const MascotVisualState(
                mood: .happy,
                dailyGoalProgressRatio: 0.5,
                unlockedAccessoryCodes: <String>['eco_cap'],
              ),
            );
            return Err(AppError.fromCode('SHOP_ACCESSORY_ALREADY_OWNED'));
          };

        final bloc = ShopBloc(shopRepo, profileRepo);
        addTearDown(bloc.close);

        bloc.add(const ShopCatalogRequested());
        await bloc.stream.firstWhere((s) => s is ShopLoaded);

        bloc
          ..add(const ShopItemAddedToCart(capItem))
          ..add(const ShopItemAddedToCart(bottleItem));
        await bloc.stream.firstWhere(
          (s) => s is ShopLoaded && s.cart.length == 2,
        );

        bloc.add(const ShopCheckoutSubmitted());
        final reconciled = await bloc.stream.firstWhere(
          (s) =>
              s is ShopLoaded &&
              !s.isCheckingOut &&
              s.bannerError?.code == 'SHOP_ACCESSORY_ALREADY_OWNED',
        ) as ShopLoaded;

        expect(reconciled.cart.length, equals(1));
        expect(reconciled.cart.single.item.id, equals('item-bottle'));
      });

      test('MapActivityBloc ignores late saveRouteAllocations response after date change', () async {
        final mapRepo = _FakeMapRepo();
        final profileRepo = _FakeProfileRepo();
        addTearDown(() async {
          await mapRepo.close();
          await profileRepo.close();
        });

        const dateA = '2026-11-29';
        const dateB = '2026-11-30';
        final saveCompleter =
            Completer<Result<DailyActivityDetail, AppError>>();
        mapRepo
          ..detailOverride = ((d) async => Ok(
            DailyActivityDetail(
              summary: DailyActivitySummary.emptyForDate(d),
              isEditable: true,
              totalGpsWalkingDistanceM: 500.0,
              trackPoints: const <GpsTrackPointClassified>[],
              allocations: const <RouteSegmentAllocationItem>[],
              co2DeltaAppliedGrams: 0,
            ),
          ))
          ..saveAllocOverride = (_, _) => saveCompleter.future;

        final bloc = MapActivityBloc(mapRepo, profileRepo);
        addTearDown(bloc.close);

        bloc.add(const MapStarted(initialDateIso: dateA));
        await bloc.stream.firstWhere((s) => s is MapActivityReady);

        bloc
          ..add(
            const MapAllocationsSaved(<RouteSegmentAllocationInput>[
              RouteSegmentAllocationInput(
                idempotencyKey: '01930000-0000-7000-8000-000000000099',
                startSeqNo: 0,
                endSeqNo: 1,
                replacedTransportMode: .bus,
              ),
            ]),
          )
          ..add(const MapDateSelected(dateB));

        await bloc.stream.firstWhere(
          (s) =>
              s is MapActivityReady &&
              s.routeView.selectedDateIso == dateB &&
              !s.routeView.isLoading,
        );

        saveCompleter.complete(
          Ok(
            DailyActivityDetail(
              summary: DailyActivitySummary.emptyForDate(dateA),
              isEditable: true,
              totalGpsWalkingDistanceM: 999.0,
              trackPoints: const <GpsTrackPointClassified>[],
              allocations: const <RouteSegmentAllocationItem>[],
              co2DeltaAppliedGrams: 42,
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final ready = bloc.state as MapActivityReady;
        expect(ready.routeView.selectedDateIso, equals(dateB));
        expect(ready.routeView.detail?.summary.activityDate, equals(dateB));
      });

      test('proxy 401 without error_code on /auth/refresh and retried request maps to 503 without forceLogout', () async {
        final tokenStore = InMemoryTokenStore();
        await tokenStore.saveTokens(
          accessToken: 'expired-access',
          refreshToken: 'valid-refresh',
        );
        var forceLogoutCalls = 0;

        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
          ..httpClientAdapter = _FakeAdapter((options) async {
            if (options.path.contains('/auth/refresh')) {
              return _jsonResponseBody(401, <String, Object?>{
                'message': 'Upstream gateway 401 without catalog code',
              });
            }
            return _jsonResponseBody(401, <String, Object?>{
              'error_code': 'AUTH_TOKEN_EXPIRED',
            });
          });
        final client = DioClient(
          tokenStore: tokenStore,
          dio: dio,
          onForceLogout: () => forceLogoutCalls += 1,
        );

        final refreshEmptyRes = await client.get<Object?>(
          '/api/v1/users/me',
          parser: (d) => d,
        );
        expect(refreshEmptyRes.isErr, isTrue);
        expect(
          refreshEmptyRes.errorOrNull?.code,
          equals('DATABASE_UNAVAILABLE'),
        );
        expect(forceLogoutCalls, equals(0));
        expect(await tokenStore.getRefreshToken(), equals('valid-refresh'));

        dio.httpClientAdapter = _FakeAdapter((options) async {
          if (options.path.contains('/auth/refresh')) {
            return _jsonResponseBody(200, <String, Object?>{
              'access_token': 'fresh-access',
              'refresh_token': 'fresh-refresh',
              'expires_in_seconds': 900,
            });
          }
          if (options.headers['Authorization'] == 'Bearer fresh-access') {
            return _jsonResponseBody(401, <String, Object?>{
              'message': 'Proxy 401 on retried request',
            });
          }
          return _jsonResponseBody(401, <String, Object?>{
            'error_code': 'AUTH_TOKEN_EXPIRED',
          });
        });

        final retryEmptyRes = await client.get<Object?>(
          '/api/v1/users/me',
          parser: (d) => d,
        );
        expect(retryEmptyRes.isErr, isTrue);
        expect(retryEmptyRes.errorOrNull?.code, equals('DATABASE_UNAVAILABLE'));
        expect(forceLogoutCalls, equals(0));
        expect(await tokenStore.getAccessToken(), equals('fresh-access'));
      });

      test('ProfileRepositoryImpl.deleteAccount keeps outbox paused on forceLogout failure and wipe resets personal_car', () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final db = await openMemoryDb();
        await db.update(
          'local_transport_catalog',
          const <String, Object?>{
            'co2_grams_per_km': 250.0,
            'co2_grams_per_meter': 0.25000,
          },
          where: 'mode_code = ?',
          whereArgs: const <Object?>['personal_car'],
        );

        final outbox = OutboxDispatcher();
        addTearDown(outbox.dispose);
        outbox.startWorker();

        final tokenStore = InMemoryTokenStore();
        await tokenStore.saveTokens(
          accessToken: 'revoked-access',
          refreshToken: 'revoked-refresh',
        );
        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
          ..httpClientAdapter = _FakeAdapter(
            (_) async => _jsonResponseBody(401, <String, Object?>{
              'error_code': 'AUTH_TOKEN_INVALID',
            }),
          );
        final repo = ProfileRepositoryImpl(
          DioClient(tokenStore: tokenStore, dio: dio),
          SqliteDatabase.instance,
          tokenStore,
          outbox,
        );
        addTearDown(repo.dispose);

        final delRes = await repo.deleteAccount(
          'Leaving test',
          'DELETE_MY_DATA_152FZ',
        );
        expect(delRes.isErr, isTrue);
        expect(
          delRes.errorOrNull?.clientAction,
          equals(ClientErrorAction.forceLogout),
        );
        expect(outbox.isPausedForGate, isTrue);

        await SqliteDatabase.instance.wipeAllUserData();
        final rows = await db.query(
          'local_transport_catalog',
          where: 'mode_code = ?',
          whereArgs: const <Object?>['personal_car'],
        );
        expect(rows.single['co2_grams_per_km'], equals(192.0));

        expect(
          const UpdateUserProfileRequest(clearAvatarUrl: true).toJson(),
          equals(<String, Object?>{'avatar_url': null}),
        );
      });

      test('AuthBloc deduplicates concurrent logout and forceLogout cleanup before emitting AuthUnauthenticated', () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'ecotrack_onboarding_seen': true,
        });
        final tokenStore = InMemoryTokenStore();
        await tokenStore.saveTokens(
          accessToken: 'acc-1',
          refreshToken: 'ref-12345678901234567890123456789012',
        );
        final cleanupGate = Completer<void>();
        final remoteLogoutCalled = Completer<void>();
        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
          ..httpClientAdapter = _FakeAdapter((options) async {
            if (options.path.contains('/auth/logout')) {
              if (!remoteLogoutCalled.isCompleted) {
                remoteLogoutCalled.complete();
              }
              return ResponseBody.fromString('', 204);
            }
            return _jsonResponseBody(200, _testUserProfile().toJson());
          });
        final profileRepo = _FakeProfileRepo();
        final push = _FakePushProvider();
        addTearDown(profileRepo.close);

        final authRepo = AuthRepositoryImpl(
          DioClient(tokenStore: tokenStore, dio: dio),
          tokenStore,
          profileRepo,
          OAuthPkceClient(),
          push,
        );
        addTearDown(authRepo.dispose);

        var sessionClearedCount = 0;
        final bloc = AuthBloc(
          authRepo,
          profileRepo,
          onSessionCleared: () async {
            sessionClearedCount += 1;
            await cleanupGate.future;
          },
        );
        addTearDown(bloc.close);

        bloc.add(const AuthSessionChecked());
        await bloc.stream.firstWhere((s) => s is AuthAuthenticated);

        bloc.add(const AuthLogoutRequested());
        await Future<void>.delayed(const Duration(milliseconds: 20));
        bloc.add(const AuthForceLogoutRequested());
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(bloc.state, isA<AuthAuthenticated>());
        expect(sessionClearedCount, equals(1));

        cleanupGate.complete();
        await bloc.stream.firstWhere((s) => s is AuthUnauthenticated);
        await remoteLogoutCalled.future;
        expect(sessionClearedCount, equals(1));
        expect(await tokenStore.getAccessToken(), isNull);
      });

      test('Google login defers push token registration until formal phone gate clears', () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'ecotrack_onboarding_seen': true,
        });
        final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
          ..httpClientAdapter = _FakeAdapter((options) async {
            if (options.path.contains('/auth/oauth/exchange')) {
              final user = _testUserProfile().toJson()
                ..['auth_provider'] = 'google'
                ..['requires_formal_phone'] = true
                ..['formal_phone_e164'] = null;
              return _jsonResponseBody(200, <String, Object?>{
                'access_token': 'acc-google',
                'refresh_token': 'ref-google-123456789012345678901234567890',
                'token_type': 'Bearer',
                'expires_in_seconds': 3600,
                'user': user,
                'is_foreign_provider_lab_mode': true,
              });
            }
            if (options.path.contains('/auth/google-phone')) {
              final user = _testUserProfile().toJson()
                ..['auth_provider'] = 'google'
                ..['requires_formal_phone'] = false
                ..['formal_phone_e164'] = '+79123456789';
              return _jsonResponseBody(200, user);
            }
            return _jsonResponseBody(204, <String, Object?>{});
          });
        final tokenStore = InMemoryTokenStore();
        final profileRepo = _FakeProfileRepo();
        final push = _FakePushProvider();
        addTearDown(profileRepo.close);

        final authRepo = AuthRepositoryImpl(
          DioClient(tokenStore: tokenStore, dio: dio),
          tokenStore,
          profileRepo,
          OAuthPkceClient(
            overrideAuthorizer: (provider) async => Ok(
              OAuthPkcePayload(
                provider: provider,
                authorizationCode: 'code-123',
                codeVerifier: 'verifier-123',
                redirectUri: 'com.googleusercontent.apps.test:/oauth2redirect',
                state: 'state-123',
              ),
            ),
          ),
          push,
        );
        addTearDown(authRepo.dispose);

        const consent = ConsentScopeObject(
          personalData152fz: true,
          healthStepsSensor: true,
          backgroundGeolocation: false,
        );
        final loginRes = await authRepo.signInWithOAuth(
          provider: AuthProviderType.google,
          consentScope: consent,
        );
        expect(loginRes.isOk, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(push.registerCalls, equals(0));

        final phoneRes = await authRepo.submitGoogleFormalPhone('+79123456789');
        expect(phoneRes.isOk, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(push.registerCalls, equals(1));
      });
    },
  );

  group('Code review MAJOR regression guards', () {
    test('AppRouter.resolveDeepLinkLocation resolves custom schemes and rejects unsafe paths', () {
      expect(
        AppRouter.resolveDeepLinkLocation('ecotrack://friend/ECO-123'),
        equals('/profile/friends?code=ECO-123'),
      );
      expect(
        AppRouter.resolveDeepLinkLocation('ecotrack://shop/orders/qr'),
        equals('/shop/orders/qr'),
      );
      expect(
        AppRouter.resolveDeepLinkLocation('ecotrack://stats'),
        equals('/stats'),
      );
      final mapLoc = AppRouter.resolveDeepLinkLocation(
        'ecotrack://map?mode=routes',
      );
      expect(mapLoc, startsWith('/map?mode=routes&r='));
      expect(
        AppRouter.resolveDeepLinkLocation('/evil/unknown'),
        equals('/home'),
      );
      expect(
        AppRouter.resolveDeepLinkLocation('ecotrack://evil/unknown'),
        isNull,
      );
    });

    test('FriendsCubit.sendNudge re-reads fresh state and preserves concurrent removal', () async {
      const friendA = FriendProfileSummary(
        friendshipId: 'fr-a',
        userId: 'friend-a',
        displayName: 'Аня',
        friendCode: 'ECO-AAAA-1111',
        status: .accepted,
        currentStreakDays: 3,
        isStatsVisibleToFriends: true,
        canSendWakeupNudgeToday: true,
        weeklyCo2SavedGrams: 120,
      );
      const friendB = FriendProfileSummary(
        friendshipId: 'fr-b',
        userId: 'friend-b',
        displayName: 'Борис',
        friendCode: 'ECO-BBBB-2222',
        status: .accepted,
        currentStreakDays: 5,
        isStatsVisibleToFriends: true,
        canSendWakeupNudgeToday: true,
        weeklyCo2SavedGrams: 240,
      );
      final nudgeGate = Completer<Result<WakeupNudgeResponse, AppError>>();
      final friendsRepo = _FakeFriendsRepo()
        ..overview = const FriendsOverviewResponse(
          myFriendCode: 'ECO-SELF-9999',
          friends: <FriendProfileSummary>[friendA, friendB],
          incomingRequests: <FriendProfileSummary>[],
          outgoingRequests: <FriendProfileSummary>[],
        )
        ..nudgeOverride = (_) => nudgeGate.future;

      final cubit = FriendsCubit(friendsRepo);
      addTearDown(cubit.close);

      await cubit.load();
      final nudgeFuture = cubit.sendNudge('friend-a');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Simulate concurrent deletion of friend-b while nudge is in flight.
      friendsRepo.overview = const FriendsOverviewResponse(
        myFriendCode: 'ECO-SELF-9999',
        friends: <FriendProfileSummary>[friendA],
        incomingRequests: <FriendProfileSummary>[],
        outgoingRequests: <FriendProfileSummary>[],
      );
      await cubit.removeFriend('friend-b');

      nudgeGate.complete(
        const Ok(
          WakeupNudgeResponse(
            nudgeId: 'nudge-1',
            receiverId: 'friend-a',
            nudgeDate: '2026-12-06',
            pushDelivered: true,
            sentAt: '2026-12-06T08:00:00Z',
          ),
        ),
      );
      await nudgeFuture;

      final loaded = cubit.state as FriendsLoaded;
      expect(
        loaded.overview.friends.map((f) => f.userId).toList(),
        equals(<String>['friend-a']),
      );
      expect(loaded.overview.friends.single.canSendWakeupNudgeToday, isFalse);
    });

    test('HomeCubit updates pointsBalance downward when summary stream decreases balance', () async {
      final profileRepo = _FakeProfileRepo()
        ..profile = _testUserProfile().copyWith(pointsBalance: 500);
      final mapRepo = _FakeMapRepo();
      addTearDown(() async {
        await profileRepo.close();
        await mapRepo.close();
      });

      final cubit = HomeCubit(profileRepo, mapRepo);
      addTearDown(cubit.close);
      await cubit.loadHome();

      final now = DateTime.now();
      final todayIso =
          '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final lowerSummary = DailyActivitySummary.emptyForDate(
        todayIso,
        pointsBalance: 320,
      );
      mapRepo.emitSummary(lowerSummary);
      final updated = await cubit.stream.firstWhere(
        (s) => s is HomeReady && s.profile.pointsBalance == 320,
      ) as HomeReady;
      expect(updated.profile.pointsBalance, equals(320));
    });

    test('MapActivityBloc queries unverified points on mode switch and rejects report without GPS', () async {
      final mapRepo = _FakeMapRepo()..knownPosition = null;
      final profileRepo = _FakeProfileRepo();
      addTearDown(() async {
        await mapRepo.close();
        await profileRepo.close();
      });

      final bloc = MapActivityBloc(mapRepo, profileRepo);
      addTearDown(bloc.close);

      bloc.add(const MapStarted(initialMode: .recyclingMap));
      await bloc.stream.firstWhere((s) => s is MapActivityReady);

      bloc.add(
        const MapWastePointsBboxChanged(
          minLat: 58.55,
          minLon: 49.55,
          maxLat: 58.65,
          maxLon: 49.70,
          zoom: 14,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 420));
      expect(mapRepo.lastIncludeUnverified, isTrue);

      bloc.add(const MapModeToggled(.myRoutes));
      await bloc.stream.firstWhere(
        (s) => s is MapActivityReady && s.mode == .myRoutes,
      );

      final prevCalls = mapRepo.queryWasteCalls;
      bloc.add(const MapModeToggled(.recyclingMap));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(mapRepo.queryWasteCalls, greaterThan(prevCalls));
      expect(mapRepo.lastIncludeUnverified, isTrue);

      bloc.add(
        const MapWasteReportSubmitted(pointId: 'wp-1', reportType: .missingBin),
      );
      final tooFar = await bloc.stream.firstWhere(
        (s) =>
            s is MapActivityReady &&
            s.bannerError?.code == 'REPORT_USER_TOO_FAR_FROM_POINT' &&
            !s.isSubmitting,
      ) as MapActivityReady;
      expect(tooFar.isSubmitting, isFalse);
    });

    test(
      'StatsCubit preserves 7-day overviewEmissions across period changes',
      () async {
        final statsRepo = _FakeStatsRepo()
          ..emissionsBuilder = (period) => EmissionsStatisticsResponse(
            period: period,
            periodTotalCo2SavedGrams: period == 'months' ? 9800 : 1400,
            periodTotalSteps: period == 'months' ? 42000 : 6000,
            periodTotalDistanceM: period == 'months' ? 31000 : 4440,
            buckets: const <EmissionsBucketItem>[],
            equivalents: EcoEquivalentsMetrics.fromCo2Grams(
              period == 'months' ? 9800 : 1400,
            ),
          );
        final friendsRepo = _FakeFriendsRepo();
        final cubit = StatsCubit(statsRepo, friendsRepo);
        addTearDown(cubit.close);

        await cubit.loadStats();
        final initial = cubit.state as StatsLoaded;
        expect(initial.overview7DayEmissions.period, equals('days'));
        expect(
          initial.overview7DayEmissions.periodTotalCo2SavedGrams,
          equals(1400),
        );

        await cubit.changePeriod('months');
        final afterPeriod = cubit.state as StatsLoaded;
        expect(afterPeriod.selectedPeriod, equals('months'));
        expect(afterPeriod.emissions.period, equals('months'));
        expect(afterPeriod.emissions.periodTotalCo2SavedGrams, equals(9800));
        expect(afterPeriod.overview7DayEmissions.period, equals('days'));
        expect(
          afterPeriod.overview7DayEmissions.periodTotalCo2SavedGrams,
          equals(1400),
        );
      },
    );
  });

  group('PR #7 blocking fixes & partner artwork', () {
    test('AuthRepositoryImpl.restoreSession preserves rotated tokens and never overwrites with stale tokens', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final tokenStore = InMemoryTokenStore();
      await tokenStore.saveTokens(
        accessToken: 'access-expired',
        refreshToken: 'refresh-old-123456789012345678901234',
        expiresInSeconds: 600,
        startNewSession: true,
      );
      final observedMeHeaders = <String?>[];
      final dioClient = DioClient(
        tokenStore: tokenStore,
        baseUrl: 'http://127.0.0.1:8000',
        dio: Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
          ..httpClientAdapter = _FakeAdapter((options) async {
            if (options.path.contains('/auth/refresh')) {
              expect(
                options.data,
                containsPair(
                  'refresh_token',
                  'refresh-old-123456789012345678901234',
                ),
              );
              return _jsonResponseBody(200, <String, Object?>{
                'access_token': 'access-rotated',
                'refresh_token': 'refresh-rotated-12345678901234567890123',
                'expires_in_seconds': 900,
              });
            }
            if (options.path.contains('/users/me')) {
              final authHeader = options.headers['Authorization'] as String?;
              observedMeHeaders.add(authHeader);
              if (authHeader == 'Bearer access-expired') {
                return _jsonResponseBody(401, <String, Object?>{
                  'error_code': 'AUTH_TOKEN_EXPIRED',
                });
              }
              return _jsonResponseBody(200, _testUserProfile().toJson());
            }
            return _jsonResponseBody(404, <String, Object?>{});
          }),
      );
      final profileRepo = _FakeProfileRepo();
      final push = _FakePushProvider();
      addTearDown(profileRepo.close);

      final authRepo = AuthRepositoryImpl(
        dioClient,
        tokenStore,
        profileRepo,
        OAuthPkceClient(),
        push,
      );
      addTearDown(authRepo.dispose);

      final restored = await authRepo.restoreSession();
      expect(restored.isOk, isTrue);
      final session = restored.valueOrNull!;
      expect(session.accessToken, equals('access-rotated'));
      expect(
        session.refreshToken,
        equals('refresh-rotated-12345678901234567890123'),
      );
      expect(await tokenStore.getAccessToken(), equals('access-rotated'));
      expect(
        await tokenStore.getRefreshToken(),
        equals('refresh-rotated-12345678901234567890123'),
      );

      // Subsequent authenticated request must send the rotated access token, never the expired one.
      await dioClient.get<Object?>('/api/v1/users/me', parser: (d) => d);
      expect(observedMeHeaders.last, equals('Bearer access-rotated'));
    });

    test('TokenRefreshInterceptor rejects late 401/200 responses from ended session without cross-session retry or logout', () async {
      final tokenStore = InMemoryTokenStore();
      await tokenStore.saveTokens(
        accessToken: 'acc-user1',
        refreshToken: 'ref-user1-12345678901234567890123456',
        startNewSession: true,
      );
      var forceLogoutCount = 0;
      var refreshCalls = 0;
      final sentHeaders = <String?>[];
      final inflightMeGate = Completer<void>();

      final dioClient = DioClient(
        tokenStore: tokenStore,
        baseUrl: 'http://127.0.0.1:8000',
        onForceLogout: () => forceLogoutCount += 1,
        dio: Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
          ..httpClientAdapter = _FakeAdapter((options) async {
            if (options.path.contains('/auth/refresh')) {
              refreshCalls += 1;
              return _jsonResponseBody(200, <String, Object?>{
                'access_token': 'acc-refreshed',
                'refresh_token': 'ref-refreshed-123456789012345678901234',
                'expires_in_seconds': 900,
              });
            }
            sentHeaders.add(options.headers['Authorization'] as String?);
            await inflightMeGate.future;
            return _jsonResponseBody(401, <String, Object?>{
              'error_code': 'AUTH_TOKEN_EXPIRED',
            });
          }),
      );

      final staleRequestFuture = dioClient.get<Object?>(
        '/api/v1/users/me',
        parser: (d) => d,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Account switch occurs while user1 request is still in flight.
      await tokenStore.clearTokens();
      await tokenStore.saveTokens(
        accessToken: 'acc-user2',
        refreshToken: 'ref-user2-12345678901234567890123456',
        startNewSession: true,
      );

      inflightMeGate.complete();
      final staleRes = await staleRequestFuture;

      expect(staleRes.isErr, isTrue);
      expect(sentHeaders, equals(<String?>['Bearer acc-user1']));
      expect(refreshCalls, equals(0));
      expect(forceLogoutCount, equals(0));
      expect(await tokenStore.getAccessToken(), equals('acc-user2'));
    });

    test('ShopBloc reuses Idempotency-Key across ambiguous timeout/503 retries and resets after cart change or definite rejection', () async {
      final shopRepo = _FakeShopRepo();
      final profileRepo = _FakeProfileRepo()
        ..profile = _testUserProfile().copyWith(pointsBalance: 1000);
      addTearDown(profileRepo.close);

      const coffee = ShopCatalogItem(
        id: 'item-coffee',
        sku: 'COFFEE-1',
        itemType: .partnerCoupon,
        title: 'Кофе',
        subtitle: 'Эко-кофейня',
        description: 'Скидка',
        pricePoints: 100,
        stockQuantity: 10,
        maxPerUserPerDay: 3,
        imageAssetKey: '/media/coffee.webp',
      );
      shopRepo.catalog = const ShopCatalogResponse(
        fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
        categories: <String>['Все'],
        items: <ShopCatalogItem>[coffee],
      );

      var mode = 'timeout';
      shopRepo.createOrderOverride = (_) async {
        if (mode == 'timeout') {
          return Err(AppError.fromCode('DATABASE_UNAVAILABLE'));
        }
        if (mode == 'validation') {
          return Err(AppError.fromCode('VALIDATION_ERROR'));
        }
        return const Ok(
          ShopOrderDetail(
            id: 'ord-1',
            idempotencyKey: 'server-echo',
            status: .completed,
            totalPoints: 100,
            remainingPointsBalance: 900,
            itemCount: 1,
            lineItems: <ShopOrderLineItem>[],
            createdAt: '2026-12-06T12:00:00Z',
          ),
        );
      };

      final bloc = ShopBloc(shopRepo, profileRepo);
      addTearDown(bloc.close);

      bloc.add(const ShopCatalogRequested());
      await bloc.stream.firstWhere((s) => s is ShopLoaded);

      bloc.add(const ShopItemAddedToCart(coffee));
      await bloc.stream.firstWhere(
        (s) => s is ShopLoaded && s.cart.length == 1,
      );

      // Attempt 1: ambiguous timeout/503 -> key retained
      bloc.add(const ShopCheckoutSubmitted());
      await bloc.stream.firstWhere(
        (s) =>
            s is ShopLoaded &&
            !s.isCheckingOut &&
            s.bannerError?.code == 'DATABASE_UNAVAILABLE',
      );
      // Attempt 2: retry same cart -> must reuse exact same Idempotency-Key
      bloc.add(const ShopCheckoutSubmitted());
      await bloc.stream.firstWhere((s) => s is ShopLoaded && !s.isCheckingOut);
      expect(shopRepo.capturedIdempotencyKeys.length, equals(2));
      expect(shopRepo.capturedIdempotencyKeys[0], isNotEmpty);
      expect(
        shopRepo.capturedIdempotencyKeys[1],
        equals(shopRepo.capturedIdempotencyKeys[0]),
      );

      // Attempt 3: cart changed -> must allocate a new Idempotency-Key
      bloc.add(const ShopCartQuantityChanged('item-coffee', 2));
      await bloc.stream.firstWhere(
        (s) => s is ShopLoaded && s.cart.single.quantity == 2,
      );
      mode = 'validation';
      bloc.add(const ShopCheckoutSubmitted());
      await bloc.stream.firstWhere(
        (s) =>
            s is ShopLoaded &&
            !s.isCheckingOut &&
            s.bannerError?.code == 'VALIDATION_ERROR',
      );
      expect(shopRepo.capturedIdempotencyKeys.length, equals(3));
      expect(
        shopRepo.capturedIdempotencyKeys[2],
        isNot(equals(shopRepo.capturedIdempotencyKeys[1])),
      );

      // Attempt 4: after definite 422 rejection, next checkout uses fresh key
      mode = 'ok';
      bloc.add(const ShopCheckoutSubmitted());
      await bloc.stream.firstWhere(
        (s) => s is ShopLoaded && !s.isCheckingOut && s.cart.isEmpty,
      );
      expect(shopRepo.capturedIdempotencyKeys.length, equals(4));
      expect(
        shopRepo.capturedIdempotencyKeys[3],
        isNot(equals(shopRepo.capturedIdempotencyKeys[2])),
      );
    });

    test(
      'ShopRepositoryImpl.createOrder forwards provided Idempotency-Key header',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        String? headerKey;
        final tokenStore = InMemoryTokenStore();
        final dioClient = DioClient(
          tokenStore: tokenStore,
          baseUrl: 'http://127.0.0.1:8000',
          dio: Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
            ..httpClientAdapter = _FakeAdapter((options) async {
              headerKey = options.headers['Idempotency-Key'] as String?;
              return _jsonResponseBody(201, <String, Object?>{
                'id': 'ord-9',
                'idempotency_key': headerKey,
                'status': 'completed',
                'total_points': 100,
                'remaining_points_balance': 400,
                'item_count': 1,
                'line_items': const <Object?>[],
                'created_at': '2026-12-06T12:00:00Z',
              });
            }),
        );
        final repo = ShopRepositoryImpl(dioClient);
        final res = await repo.createOrder(const [
          (shopItemId: 'item-1', quantity: 1),
        ], idempotencyKey: 'fixed-checkout-key-123');
        expect(res.isOk, isTrue);
        expect(headerKey, equals('fixed-checkout-key-123'));
      },
    );

    testWidgets(
      'resolveShopArtworkUrl and ShopScreen render partner /media logos and fallback icons cleanly',
      (tester) async {
        expect(
          resolveShopArtworkUrl(
            imageAssetKey: '/media/vkusvill.webp',
            baseUrl: 'https://ecotrack-api-0nri.onrender.com',
          ),
          equals('https://ecotrack-api-0nri.onrender.com/media/vkusvill.webp'),
        );
        expect(
          resolveShopArtworkUrl(
            imageAssetKey: 'shop_partner_generic',
            partnerLogoAssetKey: '/media/ozon.webp',
            baseUrl: 'https://ecotrack-api-0nri.onrender.com/api/v1',
          ),
          equals('https://ecotrack-api-0nri.onrender.com/media/ozon.webp'),
        );
        expect(
          resolveShopArtworkUrl(
            imageAssetKey: 'https://cdn.example.com/logo.webp',
          ),
          equals('https://cdn.example.com/logo.webp'),
        );
        expect(
          resolveShopArtworkUrl(imageAssetKey: 'shop_streak_freeze'),
          isNull,
        );

        final shopRepo = _FakeShopRepo();
        final profileRepo = _FakeProfileRepo();
        addTearDown(profileRepo.close);

        shopRepo.catalog = const ShopCatalogResponse(
          fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
          categories: <String>['Все', 'Продукты'],
          items: <ShopCatalogItem>[
            ShopCatalogItem(
              id: 'item-vkusvill',
              sku: 'VV-1',
              itemType: .partnerCoupon,
              title: 'Скидка во ВкусВилл',
              subtitle: 'Партнёрский купон',
              description: 'Скидка 10%',
              pricePoints: 150,
              stockQuantity: 5,
              maxPerUserPerDay: 2,
              imageAssetKey: '/media/vkusvill.webp',
              partner: ShopPartnerSummary(
                id: 'p-1',
                slug: 'vkusvill',
                name: 'ВкусВилл',
                categoryName: 'Продукты',
                logoAssetKey: '/media/vkusvill.webp',
                isFictionalDisclaimer: 'Демо-партнёр',
              ),
            ),
            ShopCatalogItem(
              id: 'item-freeze',
              sku: 'FREEZE-1',
              itemType: .virtualStreakFreeze,
              title: 'Заморозка серии',
              subtitle: 'Виртуальный бонус',
              description: 'Сохраняет серию',
              pricePoints: 50,
              maxPerUserPerDay: 1,
              imageAssetKey: 'shop_streak_freeze',
            ),
          ],
        );

        final bloc = ShopBloc(shopRepo, profileRepo);
        addTearDown(bloc.close);

        await tester.pumpWidget(
          MaterialApp(
            home: BlocProvider<ShopBloc>.value(
              value: bloc,
              child: const ShopScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(Image), findsOneWidget);
        expect(find.text('Скидка во ВкусВилл'), findsOneWidget);
        expect(find.text('Заморозка серии'), findsOneWidget);
      },
    );
  });

  group('EC-31 AppMetrica & A/B Experiment', () {
    test(
      'buckets, category normalization, and deterministic split match spec',
      () {
        expect(analyticsStepsBucket(0), '0_2k');
        expect(analyticsStepsBucket(1999), '0_2k');
        expect(analyticsStepsBucket(2000), '2k_5k');
        expect(analyticsStepsBucket(4999), '2k_5k');
        expect(analyticsStepsBucket(5000), '5k_10k');
        expect(analyticsStepsBucket(9999), '5k_10k');
        expect(analyticsStepsBucket(10000), '10k_plus');

        expect(analyticsCo2GramsBucket(0), '0_100');
        expect(analyticsCo2GramsBucket(99), '0_100');
        expect(analyticsCo2GramsBucket(100), '100_300');
        expect(analyticsCo2GramsBucket(299), '100_300');
        expect(analyticsCo2GramsBucket(300), '300_plus');

        expect(normalizeShopCategorySlug('Все'), 'all');
        expect(
          normalizeShopCategorySlug('Виртуальные бонусы'),
          'virtual_bonuses',
        );
        expect(
          normalizeShopCategorySlug('Гардероб зверька'),
          'mascot_wardrobe',
        );
        expect(normalizeShopCategorySlug('Еда и напитки'), 'food_drinks');
        expect(normalizeShopCategorySlug('Товары для дома'), 'home_goods');
        expect(normalizeShopCategorySlug('Микромобильность'), 'micromobility');

        final firstSplit = deterministicAbGroupFromSeed('device-seed-123');
        final repeatSplit = deterministicAbGroupFromSeed('device-seed-123');
        expect(firstSplit, repeatSplit);

        final parsed = ExperimentAssignment.fromJson(<String, Object?>{
          'anon_user_id': '8f6fd4da-89e4-4399-8267-7db0d2f0c3a8',
          'ab_group': 'B',
        });
        expect(parsed.valueOrNull?.abGroup, AbExperimentGroup.b);
        expect(
          parsed.valueOrNull?.anonUserId,
          '8f6fd4da-89e4-4399-8267-7db0d2f0c3a8',
        );
      },
    );

    test('ProfileRepositoryImpl.getExperimentAssignment parses server B, caches offline, and clears on 403 FZ152_CONSENT_REVOKED', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await openMemoryDb();
      final db = SqliteDatabase.instance;
      final tokenStore = InMemoryTokenStore();
      final outbox = OutboxDispatcher(db: db);
      final analytics = _RecordingAnalyticsService();

      var failOffline = false;
      var failConsent = false;
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = _FakeAdapter((options) async {
          if (options.path == '/api/v1/users/me/experiment') {
            if (failConsent) {
              return ResponseBody.fromString(
                jsonEncode(<String, Object?>{
                  'error_code': 'FZ152_CONSENT_REVOKED',
                  'message': 'Consent revoked',
                }),
                403,
                headers: <String, List<String>>{
                  Headers.contentTypeHeader: <String>['application/json'],
                },
              );
            }
            if (failOffline) {
              throw DioException.connectionError(
                requestOptions: options,
                reason: 'offline',
              );
            }
            return ResponseBody.fromString(
              jsonEncode(<String, Object?>{
                'anon_user_id': '99999999-9999-4999-8999-999999999999',
                'ab_group': 'B',
              }),
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>['application/json'],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });
      final dioClient = DioClient(tokenStore: tokenStore, dio: dio);
      final repo = ProfileRepositoryImpl(
        dioClient,
        db,
        tokenStore,
        outbox,
        analyticsService: analytics,
      );
      await repo.cacheProfile(_testUserProfile());

      final liveRes = await repo.getExperimentAssignment();
      expect(liveRes.valueOrNull?.abGroup, AbExperimentGroup.b);
      expect(analytics.currentAssignment?.abGroup, AbExperimentGroup.b);
      expect(
        analytics.currentAssignment?.anonUserId,
        '99999999-9999-4999-8999-999999999999',
      );

      failOffline = true;
      final cachedRes = await repo.getExperimentAssignment();
      expect(cachedRes.valueOrNull?.abGroup, AbExperimentGroup.b);

      failOffline = false;
      failConsent = true;
      final revokedRes = await repo.getExperimentAssignment();
      expect(revokedRes.isErr, isTrue);
      expect(revokedRes.errorOrNull?.code, 'FZ152_CONSENT_REVOKED');
      expect(analytics.isConsentAllowed, isFalse);

      await repo.dispose();
    });

    testWidgets(
      'HomeScreen hides Group B block for A, shows CO2 + mascot reaction + bonus progress for B on live switch',
      (tester) async {
        final profileRepo = _FakeProfileRepo()
          ..profile = _testUserProfile().copyWith(pointsBalance: 180)
          ..experimentResult = const Ok(
            ExperimentAssignment(
              anonUserId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
              abGroup: .a,
            ),
          );
        final mapRepo = _FakeMapRepo();
        final analytics = _RecordingAnalyticsService();

        final homeCubit = HomeCubit(profileRepo, mapRepo, analytics);
        addTearDown(() async {
          await homeCubit.close();
          await profileRepo.close();
          await mapRepo.close();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: BlocProvider<HomeCubit>.value(
              value: homeCubit,
              child: const HomeScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          find.byKey(const ValueKey('group_b_instant_impact_card')),
          findsNothing,
        );
        expect(analytics.events.any((e) => e.name == 'home_viewed'), isTrue);

        // Simulate /admin switching user from group A to group B without re-login.
        profileRepo.experimentResult = const Ok(
          ExperimentAssignment(
            anonUserId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
            abGroup: .b,
          ),
        );
        await analytics.syncExperimentAssignment(
          const ExperimentAssignment(
            anonUserId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
            abGroup: .b,
          ),
        );
        analytics.markStepsSyncedTrigger();

        await homeCubit.refreshSensors();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          find.byKey(const ValueKey('group_b_instant_impact_card')),
          findsOneWidget,
        );
        expect(find.textContaining('Мгновенный эко-вклад'), findsOneWidget);
        expect(find.textContaining('До ближайшего бонуса'), findsOneWidget);
      },
    );

    testWidgets(
      'AppMetrica tracks all 16 canonical events without PII and stops immediately on 152-FZ consent revocation',
      (tester) async {
        final analytics = _RecordingAnalyticsService();
        final sdkInstance = AppMetricaAnalyticsService(overrideApiKey: '');
        await sdkInstance.initialize();
        expect(sdkInstance.isConsentAllowed, isTrue);

        analytics.setPreAuthSeed('device-seed-xyz');
        await analytics.syncExperimentAssignment(
          const ExperimentAssignment(
            anonUserId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            abGroup: .b,
          ),
        );

        analytics
          ..trackOnboardingStarted(source: 'qr_coffee')
          ..trackOnboardingStepViewed(1)
          ..trackSensorPermissionGranted(
            sensorType: 'health_connect',
            gpsOptIn: true,
          )
          ..trackConsent152FzAccepted(gpsEnabled: true)
          ..trackAuthOAuthCompleted('yandex')
          ..trackHomeViewed(mascotStage: 2, hasActiveStreak: true)
          ..trackStepsSynced(
            validatedSteps: 6200,
            co2SavedGrams: 350,
            offlineReplay: true,
          )
          ..trackRouteTransportAnnotated(
            transportModeWire: 'metro',
            dayScope: 'today',
          )
          ..trackStatsViewed('weeks')
          ..trackRsoMapOpened(fractionFilter: 'plastic')
          ..trackRsoPointVerified(
            reportTypeWire: 'confirm_working',
            fraction: 'plastic',
          )
          ..trackShopCatalogViewed(category: 'food_drinks')
          ..trackShopCartAdded(itemTypeWire: 'partner_qr', pointsCost: 150)
          ..trackShopOrderCompleted(
            itemTypeWire: 'partner_qr',
            pointsSpent: 150,
            itemsCount: 1,
          )
          ..trackCouponQrOpened(deliveryType: 'qr', offlineCached: true)
          ..trackFriendNudgeSent();

        expect(analytics.events.map((e) => e.name).toSet().length, 16);
        final serializedAll = jsonEncode(
          analytics.events
              .map((e) => <String, Object?>{'n': e.name, 'p': e.params})
              .toList(),
        );
        expect(serializedAll.contains('friend_code'), isFalse);
        expect(serializedAll.contains('email'), isFalse);
        expect(serializedAll.contains('lat'), isFalse);
        expect(serializedAll.contains('lon'), isFalse);

        final countBeforeRevoke = analytics.events.length;
        await analytics.setConsentActive(false);
        analytics
          ..trackHomeViewed(mascotStage: 3, hasActiveStreak: true)
          ..trackFriendNudgeSent();
        expect(analytics.events.length, countBeforeRevoke);
      },
    );

    test('StatsCubit, ShopBloc, FriendsCubit, and MapActivityBloc emit expected canonical analytics events', () async {
      final analytics = _RecordingAnalyticsService();
      await analytics.syncExperimentAssignment(
        const ExperimentAssignment(
          anonUserId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
          abGroup: .b,
        ),
      );
      final profileRepo = _FakeProfileRepo();
      final mapRepo = _FakeMapRepo();
      final statsRepo = _FakeStatsRepo();
      final friendsRepo = _FakeFriendsRepo()
        ..nudgeOverride = (id) async => const Ok(
          WakeupNudgeResponse(
            nudgeId: 'n-1',
            receiverId: 'f-1',
            nudgeDate: '2026-12-12',
            pushDelivered: true,
            sentAt: '2026-12-12T10:00:00Z',
          ),
        );
      final shopRepo = _FakeShopRepo()
        ..catalog = const ShopCatalogResponse(
          fictionalShopBannerRu: ShopCatalogResponse.defaultBannerRu,
          categories: <String>['Все', 'Еда и напитки'],
          items: <ShopCatalogItem>[
            ShopCatalogItem(
              id: 'item-coffee',
              sku: 'COFFEE-1',
              itemType: .partnerQr,
              title: 'Кофе',
              subtitle: 'Скидка',
              description: 'Вкусный кофе',
              pricePoints: 120,
              maxPerUserPerDay: 2,
              imageAssetKey: '/media/coffee.webp',
            ),
          ],
        );

      final statsCubit = StatsCubit(
        statsRepo,
        friendsRepo,
        mapRepo,
        null,
        analytics,
      );
      final shopBloc = ShopBloc(shopRepo, profileRepo, analytics);
      final friendsCubit = FriendsCubit(friendsRepo, analytics);
      final mapBloc = MapActivityBloc(mapRepo, profileRepo, analytics);

      await statsCubit.loadStats();
      await statsCubit.changePeriod('months');

      shopBloc.add(const ShopCatalogRequested());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      shopBloc
        ..add(const ShopCategoryChanged('Еда и напитки'))
        ..add(ShopItemAddedToCart(shopRepo.catalog.items.first));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      await friendsCubit.load();
      await friendsCubit.sendNudge('f-1');

      final detail = DailyActivityDetail(
        summary: DailyActivitySummary(
          id: 'sum-today',
          activityDate: _todayLocalIso(),
          rawSensorSteps: 3000,
          validatedSteps: 3000,
          strideLengthCm: 74,
          totalStepDistanceM: 2100,
          allocatedGpsDistanceM: 800,
          unallocatedStepDistanceM: 1300,
          allocatedCo2SavedGrams: 420,
          autoDefaultCo2SavedGrams: 180,
          totalCo2SavedGrams: 600,
          pointsAwardedForDay: 60,
          pointsDeltaApplied: 60,
          pointsBalance: 300,
          isAutoCalculated: false,
          antifraudFlagged: false,
        ),
        isEditable: true,
        totalGpsWalkingDistanceM: 500,
        trackPoints: const <GpsTrackPointClassified>[],
        allocations: const <RouteSegmentAllocationItem>[],
        co2DeltaAppliedGrams: 420,
      );
      mapRepo.detailsByDate[_todayLocalIso()] = Ok(detail);
      mapRepo.saveAllocOverride = (_, _) async => Ok(detail);

      mapBloc.add(const MapStarted(initialMode: .recyclingMap));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      mapBloc.add(const MapModeToggled(.myRoutes));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      mapBloc.add(
        const MapAllocationsSaved(<RouteSegmentAllocationInput>[
          RouteSegmentAllocationInput(
            idempotencyKey: 'k-1',
            startSeqNo: 1,
            endSeqNo: 5,
            replacedTransportMode: .metro,
          ),
        ]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final recordedNames = analytics.events.map((e) => e.name).toList();
      expect(recordedNames, contains('stats_viewed'));
      expect(recordedNames, contains('shop_catalog_viewed'));
      expect(recordedNames, contains('shop_cart_added'));
      expect(recordedNames, contains('friend_nudge_sent'));
      expect(recordedNames, contains('rso_map_opened'));
      expect(recordedNames, contains('route_transport_annotated'));

      final mapState = mapBloc.state;
      expect(mapState, isA<MapActivityReady>());
      if (mapState is MapActivityReady) {
        expect(mapState.showGroupBRouteFeedback, isTrue);
        expect(mapState.lastAnnotatedCo2Grams, 420);
      }

      await statsCubit.close();
      await shopBloc.close();
      await friendsCubit.close();
      await mapBloc.close();
      await profileRepo.close();
      await mapRepo.close();
    });
  });
}

String _todayLocalIso() {
  final now = DateTime.now();
  final y = now.year.toString().padLeft(4, '0');
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

final class _RecordingAnalyticsService() extends NoopAnalyticsService {
  bool _consentAllowed = true;
  ExperimentAssignment? _assignment;
  AbExperimentGroup _preAuthGroup = AbExperimentGroup.a;
  bool _recentImpactTrigger = false;
  final List<({String name, Map<String, Object> params})> events =
      <({String name, Map<String, Object> params})>[];

  @override
  bool get isConsentAllowed => _consentAllowed;

  @override
  ExperimentAssignment? get currentAssignment => _assignment;

  @override
  AbExperimentGroup get effectiveGroupForEvents =>
      _assignment?.abGroup ?? _preAuthGroup;

  @override
  bool get hasRecentImpactTrigger => _recentImpactTrigger;

  @override
  void setPreAuthSeed(String seed) {
    _preAuthGroup = deterministicAbGroupFromSeed(seed);
  }

  @override
  Future<void> setConsentActive(bool enabled) async {
    _consentAllowed = enabled;
    if (!enabled) {
      _assignment = null;
      _recentImpactTrigger = false;
    }
  }

  @override
  Future<void> syncExperimentAssignment(
    ExperimentAssignment? assignment,
  ) async {
    _assignment = assignment;
  }

  @override
  void markStepsSyncedTrigger() {
    _recentImpactTrigger = true;
  }

  @override
  void markRouteAnnotatedTrigger() {
    _recentImpactTrigger = true;
  }

  void _record(String name, Map<String, Object> params) {
    if (!_consentAllowed) {
      return;
    }
    events.add((name: name, params: params));
  }

  @override
  void trackOnboardingStarted({String source = 'organic'}) =>
      _record('onboarding_started', <String, Object>{
        'source': source,
        'ab_group': effectiveGroupForEvents.wireName,
      });

  @override
  void trackOnboardingStepViewed(int step) => _record(
    'onboarding_step_viewed',
    <String, Object>{'step': step.clamp(1, 3)},
  );

  @override
  void trackConsent152FzAccepted({
    String policyVersion = '2026-11',
    required bool gpsEnabled,
  }) => _record('consent_152fz_accepted', <String, Object>{
    'policy_version': policyVersion,
    'gps_enabled': gpsEnabled,
  });

  @override
  void trackAuthOAuthCompleted(String providerWire) => _record(
    'auth_oauth_completed',
    <String, Object>{'provider': providerWire},
  );

  @override
  void trackSensorPermissionGranted({
    required String sensorType,
    required bool gpsOptIn,
  }) => _record('sensor_permission_granted', <String, Object>{
    'sensor_type': sensorType,
    'gps_opt_in': gpsOptIn,
  });

  @override
  void trackHomeViewed({
    required int mascotStage,
    required bool hasActiveStreak,
  }) => _record('home_viewed', <String, Object>{
    'mascot_stage': mascotStage.clamp(0, 4),
    'has_active_streak': hasActiveStreak,
    'ab_group': effectiveGroupForEvents.wireName,
  });

  @override
  void trackStepsSynced({
    required int validatedSteps,
    required int co2SavedGrams,
    required bool offlineReplay,
  }) => _record('steps_synced', <String, Object>{
    'steps_bucket': analyticsStepsBucket(validatedSteps),
    'co2_grams_bucket': analyticsCo2GramsBucket(co2SavedGrams),
    'offline_replay': offlineReplay,
  });

  @override
  void trackRouteTransportAnnotated({
    required String transportModeWire,
    required String dayScope,
  }) => _record('route_transport_annotated', <String, Object>{
    'transport_mode': transportModeWire,
    'day_scope': dayScope,
  });

  @override
  void trackStatsViewed(String period) =>
      _record('stats_viewed', <String, Object>{'period': period});

  @override
  void trackRsoMapOpened({String fractionFilter = 'all'}) => _record(
    'rso_map_opened',
    <String, Object>{'fraction_filter': fractionFilter},
  );

  @override
  void trackRsoPointVerified({
    required String reportTypeWire,
    String fraction = 'all',
  }) => _record('rso_point_verified', <String, Object>{
    'report_type': reportTypeWire,
    'fraction': fraction,
  });

  @override
  void trackShopCatalogViewed({String category = 'all'}) =>
      _record('shop_catalog_viewed', <String, Object>{'category': category});

  @override
  void trackShopCartAdded({
    required String itemTypeWire,
    required int pointsCost,
  }) => _record('shop_cart_added', <String, Object>{
    'item_type': itemTypeWire,
    'points_cost': pointsCost,
  });

  @override
  void trackShopOrderCompleted({
    required String itemTypeWire,
    required int pointsSpent,
    required int itemsCount,
  }) => _record('shop_order_completed', <String, Object>{
    'item_type': itemTypeWire,
    'points_spent': pointsSpent,
    'items_count': itemsCount,
  });

  @override
  void trackCouponQrOpened({
    required String deliveryType,
    required bool offlineCached,
  }) => _record('coupon_qr_opened', <String, Object>{
    'delivery_type': deliveryType,
    'offline_cached': offlineCached,
  });

  @override
  void trackFriendNudgeSent() =>
      _record('friend_nudge_sent', const <String, Object>{'channel': 'push'});
}
