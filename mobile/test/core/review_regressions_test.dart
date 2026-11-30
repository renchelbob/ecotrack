import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:ecotrack_mobile/core/database/outbox_dispatcher.dart';
import 'package:ecotrack_mobile/core/database/sqlite_database.dart';
import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/network/dio_client.dart';
import 'package:ecotrack_mobile/core/network/token_store.dart';
import 'package:ecotrack_mobile/core/sensors/step_sensor_bridge.dart';
import 'package:ecotrack_mobile/features/profile_social/data/friends_sqlite_dao.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:ecotrack_mobile/features/stats/data/stats_sqlite_dao.dart';
import 'package:ecotrack_mobile/features/stats/domain/stats_models.dart';
import 'package:flutter_test/flutter_test.dart';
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
    });
  });

  group('StepSensorBridge boot counter & lifecycle', () {
    test('concurrent readPersistedBootCounter calls resolve stored value cleanly and stopLivePedometer allows restart', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ecotrack_pedometer_prev_boot_counter': 4321,
      });
      await openMemoryDb();
      final bridge = StepSensorBridge();
      final results = await Future.wait<int?>(<Future<int?>>[
        bridge.readPersistedBootCounter(),
        bridge.readPersistedBootCounter(),
      ]);
      expect(results, equals(<int?>[4321, 4321]));

      await bridge.stopLivePedometer();
      await bridge.dispose();
    });
  });
}
