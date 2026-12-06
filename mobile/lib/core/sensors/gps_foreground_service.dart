import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:ecotrack_mobile/core/database/outbox_dispatcher.dart';
import 'package:ecotrack_mobile/core/database/sqlite_database.dart';
import 'package:ecotrack_mobile/core/sensors/step_sensor_bridge.dart';
import 'package:ecotrack_mobile/core/utils/co2_math.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

final class _EcoTrackGpsTaskHandler() extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) =>
      Future<void>.value();

  @override
  void onRepeatEvent(DateTime timestamp) =>
      FlutterForegroundTask.sendDataToMain(
        GpsForegroundService.heartbeatActionId,
      );

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) =>
      Future<void>.value();

  @override
  void onNotificationButtonPressed(String id) {
    if (id == GpsForegroundService.stopGpsActionId) {
      FlutterForegroundTask.sendDataToMain(id);
    }
  }
}

final class GpsForegroundService({
  final SqliteDatabase? db,
  final OutboxDispatcher? outboxDispatcher,
  final StepSensorBridge? stepBridge,
}) with WidgetsBindingObserver {
  @pragma('vm:entry-point')
  static void _foregroundTaskCallback() {
    FlutterForegroundTask.setTaskHandler(_EcoTrackGpsTaskHandler());
  }

  static const String stopGpsActionId = 'stop_gps';
  static const String heartbeatActionId = 'gps_heartbeat';
  static const String _seededOffsetsPrefsKey =
      'ecotrack_gps_seeded_boot_offsets_v1';
  static const int _batchSizeThreshold = 20;
  static const int _batchMaxAgeMs = 180000;
  static const int _maxBatchPoints = 500;
  static const int _staleFixToleranceMs = 2000;
  static const Distance _geoDistance = Distance(roundResult: false);

  Future<void> Function()? onNotificationStopped;

  final StreamController<({double lat, double lon, double accuracy})>
  _positionController =
      StreamController<({double lat, double lon, double accuracy})>.broadcast();
  final StreamController<bool> _trackingStateController =
      StreamController<bool>.broadcast();

  final Map<String, int> _maxRecordedAtMsByDate = <String, int>{};
  final Map<String, Set<int>> _unseededSeqNosByDate = <String, Set<int>>{};
  final Map<String, int> _seededBootOffsetByDate = <String, int>{};

  StreamSubscription<Position>? _positionSub;
  Timer? _batchAgeTimer;
  bool _isTracking = false;
  bool _foregroundInitialized = false;
  bool _taskCallbackRegistered = false;
  bool _hasLifecycleObserver = false;
  bool _seededOffsetsLoaded = false;
  bool _disposed = false;
  int _lastBatchFlushMs = 0;
  int _trackingGeneration = 0;

  SqliteDatabase get _database => db ?? SqliteDatabase.instance;

  bool get isTracking => _isTracking;

  Stream<({double lat, double lon, double accuracy})> get positionStream =>
      _positionController.stream;

  Stream<bool> get trackingStateStream => _trackingStateController.stream;

  void _emitTrackingState(bool isTracking) {
    if (!_trackingStateController.isClosed) {
      _trackingStateController.add(isTracking);
    }
  }

  static double _sanitizeNonNegFinite(double value) =>
      value.isFinite && value >= 0.0 ? value : 0.0;

  static bool _isValidCoordinate(double lat, double lon) =>
      lat.isFinite &&
      lon.isFinite &&
      lat >= -90.0 &&
      lat <= 90.0 &&
      lon >= -180.0 &&
      lon <= 180.0;

  void _ensureForegroundTaskInitialized() {
    if (_foregroundInitialized) {
      return;
    }
    _foregroundInitialized = true;
    try {
      FlutterForegroundTask.initCommunicationPort();
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'ecotrack_gps_tracking',
          channelName: 'Запись эко-маршрута EcoTrack',
          channelDescription: 'Фоновая запись геолокации для точного расчёта сэкономленного CO₂',
        ),
        iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false,
        ),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.repeat(15000),
        ),
      );
    } on PlatformException {
      _foregroundInitialized = false;
    } on MissingPluginException {
      _foregroundInitialized = false;
    }
  }

  void _handleTaskData(Object data) {
    final action = switch (data) {
      final String id => id,
      {'action': final String id} => id,
      _ => null,
    };
    if (action == stopGpsActionId && _isTracking) {
      unawaited(_stopTrackingFromNotification());
    }
  }

  Future<void> _stopTrackingFromNotification() async {
    await _stopTrackingInternal(emitState: false);
    if (_database.isInitialized) {
      await _database.database.update(
        'local_user_profile',
        const <String, Object?>{'is_gps_tracking_enabled': 0},
      );
    }
    _emitTrackingState(false);
    await onNotificationStopped?.call();
  }

  void _registerTaskCallback() {
    if (_taskCallbackRegistered) {
      return;
    }
    try {
      FlutterForegroundTask.addTaskDataCallback(_handleTaskData);
      _taskCallbackRegistered = true;
    } on PlatformException {
      _taskCallbackRegistered = false;
    } on MissingPluginException {
      _taskCallbackRegistered = false;
    }
  }

  void _unregisterTaskCallback() {
    if (!_taskCallbackRegistered) {
      return;
    }
    _taskCallbackRegistered = false;
    try {
      FlutterForegroundTask.removeTaskDataCallback(_handleTaskData);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.inactive) &&
        _isTracking &&
        !_disposed) {
      unawaited(flushPendingAllDates());
    }
  }

  void _registerLifecycleObserver() {
    if (_hasLifecycleObserver) {
      return;
    }
    WidgetsFlutterBinding.ensureInitialized().addObserver(this);
    _hasLifecycleObserver = true;
  }

  void _unregisterLifecycleObserver() {
    if (!_hasLifecycleObserver) {
      return;
    }
    _hasLifecycleObserver = false;
    WidgetsBinding.instance.removeObserver(this);
  }

  Future<bool> checkAndRequestPermission() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      return permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<({double lat, double lon, double accuracy})?>
  getCurrentPosition() async {
    final hasPermission = await checkAndRequestPermission();
    if (!hasPermission) {
      return null;
    }
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 5),
        ),
      );
      if (!_isValidCoordinate(pos.latitude, pos.longitude)) {
        return null;
      }
      return (
        lat: pos.latitude,
        lon: pos.longitude,
        accuracy: _sanitizeNonNegFinite(pos.accuracy),
      );
    } on TimeoutException {
      return await _readLastKnownPosition();
    } on PlatformException {
      return await _readLastKnownPosition();
    } on MissingPluginException {
      return null;
    }
  }

  Future<({double lat, double lon, double accuracy})?>
  _readLastKnownPosition() async {
    try {
      final pos = await Geolocator.getLastKnownPosition();
      if (pos == null || !_isValidCoordinate(pos.latitude, pos.longitude)) {
        return null;
      }
      return (
        lat: pos.latitude,
        lon: pos.longitude,
        accuracy: _sanitizeNonNegFinite(pos.accuracy),
      );
    } on PlatformException {
      return null;
    }
  }

  Future<void> startTracking({required int intervalSeconds}) async {
    if (_disposed) {
      return;
    }
    final gen = ++_trackingGeneration;
    final hasPermission = await checkAndRequestPermission();
    if (!hasPermission || _disposed || gen != _trackingGeneration) {
      return;
    }

    var steps = stepBridge?.latestLiveSteps ?? 0;
    var co2 = 0;
    if (_database.isInitialized) {
      final todayIso = _formatLocalDate(DateTime.now());
      final summaryRows = await _database.database.query(
        'local_daily_step_summaries',
        columns: const ['validated_steps', 'total_co2_saved_grams'],
        where: 'activity_date = ?',
        whereArgs: [todayIso],
        limit: 1,
      );
      if (_disposed || gen != _trackingGeneration) {
        return;
      }
      if (summaryRows.isNotEmpty) {
        steps =
            (summaryRows.first['validated_steps'] as num?)?.toInt() ?? steps;
        co2 =
            (summaryRows.first['total_co2_saved_grams'] as num?)?.toInt() ?? 0;
      }
    }
    if (_disposed || gen != _trackingGeneration) {
      return;
    }

    _ensureForegroundTaskInitialized();
    _registerTaskCallback();
    _registerLifecycleObserver();
    _isTracking = true;
    _lastBatchFlushMs = DateTime.now().millisecondsSinceEpoch;
    unawaited(stepBridge?.readPersistedBootCounter());

    const title = 'EcoTrack записывает пеший маршрут';
    final text = 'Шагов сегодня: $steps · Экономия: $co2 г CO₂';
    const buttons = <NotificationButton>[
      NotificationButton(id: stopGpsActionId, text: 'Остановить GPS'),
    ];
    try {
      final running = await FlutterForegroundTask.isRunningService;
      if (_disposed || gen != _trackingGeneration) {
        return;
      }
      if (running) {
        await FlutterForegroundTask.updateService(
          notificationTitle: title,
          notificationText: text,
          notificationButtons: buttons,
          callback: _foregroundTaskCallback,
        );
      } else {
        await FlutterForegroundTask.startService(
          notificationTitle: title,
          notificationText: text,
          notificationButtons: buttons,
          callback: _foregroundTaskCallback,
        );
      }
    } on PlatformException {
      // Continue stream capture when foreground service notification is unavailable.
    } on MissingPluginException {
      // Continue stream capture in unit test environments without platform channel.
    }

    if (_disposed || gen != _trackingGeneration) {
      return;
    }
    _batchAgeTimer?.cancel();
    _batchAgeTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_flushExpiredPendingDates()),
    );

    await _positionSub?.cancel();
    if (_disposed || gen != _trackingGeneration) {
      return;
    }
    final settings = _locationSettingsForInterval(intervalSeconds);
    _positionSub = Geolocator.getPositionStream(locationSettings: settings)
        .listen(
          (pos) => unawaited(_handlePositionFix(pos)),
          onError: (Object _) {
            _isTracking = false;
            _emitTrackingState(false);
          },
        );
    _emitTrackingState(true);
  }

  Future<void> _flushExpiredPendingDates() async {
    if (!_database.isInitialized || _disposed) {
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastBatchFlushMs < _batchMaxAgeMs) {
      return;
    }
    final dates = await _loadPendingDates();
    for (final date in dates) {
      await _maybeFlushPendingPoints(date);
    }
  }

  Future<void> _handlePositionFix(Position pos) async {
    if (!_isValidCoordinate(pos.latitude, pos.longitude)) {
      return;
    }
    final safeAccuracy = _sanitizeNonNegFinite(pos.accuracy);
    final safeSpeed = _sanitizeNonNegFinite(pos.speed);

    if (!_positionController.isClosed) {
      _positionController.add((
        lat: pos.latitude,
        lon: pos.longitude,
        accuracy: safeAccuracy,
      ));
    }
    if (!_database.isInitialized) {
      return;
    }
    await _ensureSeededBootOffsetsLoaded();

    final rawRecordedAtMs = pos.timestamp.millisecondsSinceEpoch;
    final activityDate = _formatLocalDate(pos.timestamp);
    var liveBootSteps = stepBridge?.authoritativeBootStepsOrNull;
    if (liveBootSteps == null && stepBridge != null) {
      liveBootSteps = await stepBridge?.readPersistedBootCounter();
    }

    var shouldPersistOffsets = false;
    final inserted = await _database.database.transaction((txn) async {
      final highWaterMs = await _resolveHighWaterMs(txn, activityDate);
      if (highWaterMs > 0 &&
          rawRecordedAtMs < highWaterMs - _staleFixToleranceMs) {
        return false;
      }
      final recordedAtMs = (highWaterMs > 0 && rawRecordedAtMs <= highWaterMs)
          ? highWaterMs + 1
          : rawRecordedAtMs;

      final prevRows = await txn.query(
        'local_gps_track_points',
        where: 'activity_date = ?',
        whereArgs: [activityDate],
        orderBy: 'seq_no DESC',
        limit: 1,
      );

      final int cumulativeSteps;
      if (liveBootSteps != null) {
        final safeBoot = math.max(0, liveBootSteps);
        if (await _backfillUnseededStepsTxn(txn, activityDate, safeBoot)) {
          shouldPersistOffsets = true;
        }
        final offset = _seededBootOffsetByDate[activityDate] ?? 0;
        cumulativeSteps = math.max(0, safeBoot - offset);
      } else if (prevRows.isNotEmpty) {
        cumulativeSteps =
            (prevRows.first['cumulative_steps'] as num?)?.toInt() ?? 0;
      } else {
        cumulativeSteps = 0;
      }

      final int seqNo;
      final int deltaSteps;
      final double deltaDistanceM;
      final String motionClass;

      if (prevRows.isEmpty) {
        seqNo = 0;
        deltaSteps = 0;
        deltaDistanceM = 0.0;
        motionClass = 'stationary';
      } else {
        final prev = prevRows.first;
        seqNo = ((prev['seq_no'] as num?)?.toInt() ?? 0) + 1;
        final prevMs =
            (prev['recorded_at_ms'] as num?)?.toInt() ?? recordedAtMs;
        final deltaTSec = math.max(1.0, (recordedAtMs - prevMs) / 1000.0);
        final prevLat = (prev['lat'] as num?)?.toDouble() ?? pos.latitude;
        final prevLon = (prev['lon'] as num?)?.toDouble() ?? pos.longitude;
        final rawDist = _geoDistance.as(
          LengthUnit.Meter,
          LatLng(prevLat, prevLon),
          LatLng(pos.latitude, pos.longitude),
        );
        deltaDistanceM = Co2Math.roundHalfUpDecimals(
          _sanitizeNonNegFinite(rawDist),
          2,
        );
        final prevSteps =
            liveBootSteps != null &&
                (_unseededSeqNosByDate[activityDate]?.contains(
                      (prev['seq_no'] as num?)?.toInt(),
                    ) ??
                    false)
            ? cumulativeSteps
            : (prev['cumulative_steps'] as num?)?.toInt() ?? 0;
        deltaSteps = Co2Math.computeRebootSafeStepDelta(
          prevSteps,
          cumulativeSteps,
        );
        final classification = Co2Math.classifyMotionIntervalSafe(
          deltaTSec: deltaTSec,
          deltaDistM: deltaDistanceM,
          deltaSteps: deltaSteps,
          accuracyM: safeAccuracy,
        );
        if (classification.antifraudCode case final code?) {
          debugPrint('GpsForegroundService antifraud rejected point: $code');
          return false;
        }
        motionClass = classification.motionClass;
      }

      await txn.insert('local_gps_track_points', <String, Object?>{
        'activity_date': activityDate,
        'seq_no': seqNo,
        'recorded_at_ms': recordedAtMs,
        'lat': pos.latitude,
        'lon': pos.longitude,
        'accuracy_m': safeAccuracy,
        'speed_mps': safeSpeed,
        'cumulative_steps': cumulativeSteps,
        'delta_steps': deltaSteps,
        'delta_distance_m': deltaDistanceM,
        'motion_class': motionClass,
        'sync_status': 'pending',
      }, conflictAlgorithm: ConflictAlgorithm.abort);

      _maxRecordedAtMsByDate[activityDate] = recordedAtMs;
      if (liveBootSteps == null && stepBridge != null) {
        _unseededSeqNosByDate
            .putIfAbsent(activityDate, () => <int>{})
            .add(seqNo);
      } else {
        _unseededSeqNosByDate.remove(activityDate);
      }
      return true;
    });

    if (shouldPersistOffsets) {
      await _persistSeededBootOffsets();
    }
    if (inserted) {
      await _maybeFlushPendingPoints(activityDate);
    }
  }

  Future<int> _resolveHighWaterMs(Transaction txn, String activityDate) async {
    final cached = _maxRecordedAtMsByDate[activityDate];
    if (cached != null) {
      return cached;
    }
    final rows = await txn.rawQuery(
      'SELECT MAX(recorded_at_ms) AS max_ms FROM local_gps_track_points '
      'WHERE activity_date = ?',
      [activityDate],
    );
    final dbMax = rows.isEmpty
        ? 0
        : (rows.first['max_ms'] as num?)?.toInt() ?? 0;
    _maxRecordedAtMsByDate[activityDate] = dbMax;
    return dbMax;
  }

  Future<bool> _backfillUnseededStepsTxn(
    Transaction txn,
    String activityDate,
    int liveBootSteps,
  ) async {
    final unseeded = _unseededSeqNosByDate[activityDate];
    if (unseeded == null || unseeded.isEmpty) {
      return false;
    }

    final pointInfo = await _inspectUnseededPointsTxn(
      txn,
      activityDate,
      unseeded.toList(),
    );
    final outboxInfo = await _inspectUnseededOutboxTxn(
      txn,
      activityDate,
      unseeded,
    );

    var insertedOffset = false;
    if ((pointInfo.hasNonPending || outboxInfo.hasInFlight) &&
        !_seededBootOffsetByDate.containsKey(activityDate)) {
      _seededBootOffsetByDate[activityDate] = liveBootSteps;
      insertedOffset = true;
    }
    final offset = _seededBootOffsetByDate[activityDate] ?? 0;
    final effectiveSeededSteps = math.max(0, liveBootSteps - offset);

    if (pointInfo.pendingSeqNos.isNotEmpty) {
      final pendingList = pointInfo.pendingSeqNos.toList();
      final placeholders = List<String>.filled(
        pendingList.length,
        '?',
      ).join(',');
      await txn.rawUpdate(
        'UPDATE local_gps_track_points SET cumulative_steps = ?, delta_steps = 0 '
        'WHERE activity_date = ? AND sync_status = ? AND seq_no IN ($placeholders)',
        <Object?>[
          effectiveSeededSteps,
          activityDate,
          'pending',
          ...pendingList,
        ],
      );
    }

    for (final candidate in outboxInfo.pendingRows) {
      final updatedJson = _rewriteOutboxBatchSteps(
        payloadJson: candidate.payloadJson,
        pendingUnseededSeqNos: pointInfo.pendingSeqNos,
        seededSteps: effectiveSeededSteps,
      );
      if (updatedJson != null) {
        await txn.update(
          OutboxDispatcher.tableName,
          <String, Object?>{'payload_json': updatedJson},
          where: 'outbox_id = ? AND status = ?',
          whereArgs: <Object?>[
            candidate.outboxId,
            OutboxDispatcher.statusPending,
          ],
        );
      }
    }
    return insertedOffset;
  }

  Future<void> _ensureSeededBootOffsetsLoaded() async {
    if (_seededOffsetsLoaded) {
      return;
    }
    _seededOffsetsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_seededOffsetsPrefsKey);
      if (raw == null || raw.isEmpty) {
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<Object?, Object?>) {
        for (final entry in decoded.entries) {
          if (entry.key case final String date) {
            final offset = (entry.value as num?)?.toInt();
            if (offset != null && offset >= 0) {
              _seededBootOffsetByDate.putIfAbsent(date, () => offset);
            }
          }
        }
      }
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    } on FormatException {
      return;
    }
  }

  Future<void> _persistSeededBootOffsets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _seededOffsetsPrefsKey,
        jsonEncode(_seededBootOffsetByDate),
      );
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> resetSessionState() async {
    _maxRecordedAtMsByDate.clear();
    _unseededSeqNosByDate.clear();
    _seededBootOffsetByDate.clear();
    _lastBatchFlushMs = 0;
    _seededOffsetsLoaded = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_seededOffsetsPrefsKey);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<({Set<int> pendingSeqNos, bool hasNonPending})>
  _inspectUnseededPointsTxn(
    Transaction txn,
    String activityDate,
    List<int> seqList,
  ) async {
    final placeholders = List<String>.filled(seqList.length, '?').join(',');
    final rows = await txn.query(
      'local_gps_track_points',
      columns: const ['seq_no', 'sync_status'],
      where: 'activity_date = ? AND seq_no IN ($placeholders)',
      whereArgs: <Object?>[activityDate, ...seqList],
    );
    final pendingSeqNos = <int>{};
    var hasNonPending = false;
    for (final row in rows) {
      final seqNo = (row['seq_no'] as num?)?.toInt();
      if (seqNo == null) {
        continue;
      }
      if (row['sync_status'] == 'pending') {
        pendingSeqNos.add(seqNo);
      } else {
        hasNonPending = true;
      }
    }
    return (pendingSeqNos: pendingSeqNos, hasNonPending: hasNonPending);
  }

  Future<
    ({List<({int outboxId, String payloadJson})> pendingRows, bool hasInFlight})
  >
  _inspectUnseededOutboxTxn(
    Transaction txn,
    String activityDate,
    Set<int> unseeded,
  ) async {
    final outboxRows = await txn.query(
      OutboxDispatcher.tableName,
      columns: const ['outbox_id', 'status', 'payload_json'],
      where: 'operation_type = ? AND status IN (?, ?)',
      whereArgs: const <Object?>[
        'upload_gps_track_batch',
        OutboxDispatcher.statusPending,
        OutboxDispatcher.statusInFlight,
      ],
    );
    final pendingRows = <({int outboxId, String payloadJson})>[];
    var hasInFlight = false;
    for (final row in outboxRows) {
      final outboxId = (row['outbox_id'] as num?)?.toInt();
      final status = row['status'] as String?;
      final payloadJson = row['payload_json'] as String?;
      if (outboxId == null ||
          payloadJson == null ||
          !_batchTouchesAnySeqNo(payloadJson, activityDate, unseeded)) {
        continue;
      }
      if (status == OutboxDispatcher.statusInFlight) {
        hasInFlight = true;
      } else if (status == OutboxDispatcher.statusPending) {
        pendingRows.add((outboxId: outboxId, payloadJson: payloadJson));
      }
    }
    return (pendingRows: pendingRows, hasInFlight: hasInFlight);
  }

  static bool _batchTouchesAnySeqNo(
    String payloadJson,
    String activityDate,
    Set<int> targetSeqNos,
  ) {
    final seqNos = <int>{};
    _collectQueuedSeqNosFromPayload(payloadJson, activityDate, seqNos);
    return seqNos.any(targetSeqNos.contains);
  }

  static String? _rewriteOutboxBatchSteps({
    required String payloadJson,
    required Set<int> pendingUnseededSeqNos,
    required int seededSteps,
  }) {
    if (pendingUnseededSeqNos.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(payloadJson);
      if (decoded is! Map<Object?, Object?>) {
        return null;
      }
      final rawPoints = decoded['points'];
      if (rawPoints is! List<Object?>) {
        return null;
      }
      var changed = false;
      final nextPoints = <Object?>[];
      for (final point in rawPoints) {
        if (point is Map<Object?, Object?>) {
          final copy = _copyStringMap(point);
          final seqNo = (copy['seq_no'] as num?)?.toInt();
          if (seqNo != null && pendingUnseededSeqNos.contains(seqNo)) {
            copy['cumulative_steps'] = seededSteps;
            changed = true;
          }
          nextPoints.add(copy);
        } else {
          nextPoints.add(point);
        }
      }
      if (!changed) {
        return null;
      }
      final rootCopy = _copyStringMap(decoded);
      rootCopy['points'] = nextPoints;
      return jsonEncode(rootCopy);
    } on FormatException {
      return null;
    }
  }

  static Map<String, Object?> _copyStringMap(Map<Object?, Object?> raw) {
    final result = <String, Object?>{};
    for (final entry in raw.entries) {
      if (entry.key case final String key) {
        result[key] = entry.value;
      }
    }
    return result;
  }

  Future<bool> _maybeFlushPendingPoints(
    String activityDate, {
    bool force = false,
  }) async {
    if (!_database.isInitialized) {
      return false;
    }
    if (stepBridge != null &&
        !force &&
        (_unseededSeqNosByDate[activityDate]?.isNotEmpty ?? false)) {
      return false;
    }
    final rows = await _database.database.query(
      'local_gps_track_points',
      where: 'activity_date = ? AND sync_status = ?',
      whereArgs: [activityDate, 'pending'],
      orderBy: 'seq_no ASC',
      limit: _maxBatchPoints,
    );
    if (rows.isEmpty) {
      return false;
    }
    final queuedSeqNos = await _loadQueuedSeqNos(activityDate);
    final unqueuedRows = rows
        .where(
          (row) => !queuedSeqNos.contains((row['seq_no'] as num?)?.toInt()),
        )
        .toList();
    if (unqueuedRows.isEmpty) {
      return false;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final ageMs = nowMs - _lastBatchFlushMs;
    if (!force &&
        unqueuedRows.length < _batchSizeThreshold &&
        ageMs < _batchMaxAgeMs) {
      return false;
    }

    final pointsPayload = <Map<String, Object?>>[];
    for (final row in unqueuedRows) {
      final lat = (row['lat'] as num?)?.toDouble();
      final lon = (row['lon'] as num?)?.toDouble();
      if (lat == null || lon == null || !_isValidCoordinate(lat, lon)) {
        continue;
      }
      final ms = (row['recorded_at_ms'] as num?)?.toInt() ?? nowMs;
      final acc = _sanitizeNonNegFinite(
        (row['accuracy_m'] as num?)?.toDouble() ?? 0.0,
      );
      final spd = _sanitizeNonNegFinite(
        (row['speed_mps'] as num?)?.toDouble() ?? 0.0,
      );
      pointsPayload.add(<String, Object?>{
        'seq_no': (row['seq_no'] as num?)?.toInt() ?? 0,
        'recorded_at': DateTime.fromMillisecondsSinceEpoch(
          ms,
          isUtc: true,
        ).toIso8601String(),
        'lat': lat,
        'lon': lon,
        'accuracy_m': acc,
        'speed_mps': spd,
        'cumulative_steps': math.max(
          0,
          (row['cumulative_steps'] as num?)?.toInt() ?? 0,
        ),
      });
    }
    if (pointsPayload.isEmpty) {
      return false;
    }

    final outbox = outboxDispatcher;
    if (outbox == null) {
      return false;
    }

    await outbox.enqueue(
      operationType: 'upload_gps_track_batch',
      httpMethod: 'POST',
      endpointPath: '/api/v1/activity/tracks/points:batch',
      payloadJson: jsonEncode(<String, Object?>{
        'activity_date': activityDate,
        'points': pointsPayload,
      }),
    );
    _lastBatchFlushMs = nowMs;
    unawaited(outbox.flush());
    return true;
  }

  Future<List<String>> _loadPendingDates() async {
    final rows = await _database.database.rawQuery(
      'SELECT DISTINCT activity_date FROM local_gps_track_points '
      'WHERE sync_status = ? ORDER BY activity_date ASC',
      const ['pending'],
    );
    return rows
        .map((row) => row['activity_date'])
        .whereType<String>()
        .where((date) => date.isNotEmpty)
        .toList();
  }

  Future<Set<int>> _loadQueuedSeqNos(String activityDate) async {
    final outboxRows = await _database.database.query(
      OutboxDispatcher.tableName,
      columns: const ['payload_json'],
      where: 'operation_type = ? AND status IN (?, ?)',
      whereArgs: const [
        'upload_gps_track_batch',
        OutboxDispatcher.statusPending,
        OutboxDispatcher.statusInFlight,
      ],
    );
    final result = <int>{};
    for (final row in outboxRows) {
      _collectQueuedSeqNosFromPayload(
        row['payload_json'] as String?,
        activityDate,
        result,
      );
    }
    return result;
  }

  static void _collectQueuedSeqNosFromPayload(
    String? payloadJson,
    String activityDate,
    Set<int> target,
  ) {
    if (payloadJson == null || payloadJson.isEmpty) {
      return;
    }
    try {
      final decoded = jsonDecode(payloadJson);
      if (decoded is! Map<Object?, Object?>) {
        return;
      }
      if (decoded['activity_date'] != activityDate) {
        return;
      }
      final points = decoded['points'];
      if (points is! List<Object?>) {
        return;
      }
      for (final point in points) {
        if (point is Map<Object?, Object?>) {
          final seqNo = (point['seq_no'] as num?)?.toInt();
          if (seqNo != null) {
            target.add(seqNo);
          }
        }
      }
    } on FormatException {
      return;
    }
  }

  Future<void> flushPendingAllDates() async {
    if (!_database.isInitialized) {
      return;
    }
    final dates = await _loadPendingDates();
    for (final date in dates) {
      var enqueued = true;
      while (enqueued) {
        enqueued = await _maybeFlushPendingPoints(date, force: true);
      }
    }
  }

  Future<void> flushPendingToday() => flushPendingAllDates();

  Future<void> stopTracking({
    bool flushPending = true,
    bool syncStepsOnStop = true,
  }) => _stopTrackingInternal(
    flushPending: flushPending,
    syncStepsOnStop: syncStepsOnStop,
    emitState: true,
  );

  Future<void> _stopTrackingInternal({
    bool flushPending = true,
    bool syncStepsOnStop = true,
    required bool emitState,
  }) async {
    _trackingGeneration += 1;
    final wasTracking = _isTracking;
    _isTracking = false;
    _batchAgeTimer?.cancel();
    _batchAgeTimer = null;
    _unregisterTaskCallback();
    _unregisterLifecycleObserver();
    await _positionSub?.cancel();
    _positionSub = null;
    if (flushPending && _database.isInitialized) {
      await flushPendingAllDates();
    }
    if (wasTracking && syncStepsOnStop && stepBridge != null) {
      unawaited(stepBridge?.syncFromLocalProfile());
    }

    if (!wasTracking && !_foregroundInitialized) {
      if (emitState) {
        _emitTrackingState(false);
      }
      return;
    }

    try {
      await FlutterForegroundTask.stopService();
    } on PlatformException {
      if (emitState) {
        _emitTrackingState(false);
      }
      return;
    } on MissingPluginException {
      if (emitState) {
        _emitTrackingState(false);
      }
      return;
    }
    if (emitState) {
      _emitTrackingState(false);
    }
  }

  LocationSettings _locationSettingsForInterval(int intervalSeconds) {
    final (
      int distanceFilter,
      LocationAccuracy accuracy,
    ) = switch (intervalSeconds) {
      <= 5 => (5, LocationAccuracy.best),
      <= 15 => (10, LocationAccuracy.high),
      _ => (20, LocationAccuracy.medium),
    };
    if (defaultTargetPlatform == .iOS || defaultTargetPlatform == .macOS) {
      return AppleSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        activityType: .fitness,
        showBackgroundLocationIndicator: true,
      );
    }
    return AndroidSettings(
      accuracy: accuracy,
      distanceFilter: distanceFilter,
      intervalDuration: Duration(seconds: math.max(5, intervalSeconds)),
    );
  }

  static String _formatLocalDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> dispose() async {
    _disposed = true;
    await _stopTrackingInternal(
      flushPending: false,
      syncStepsOnStop: false,
      emitState: true,
    );
    if (!_positionController.isClosed) {
      await _positionController.close();
    }
    if (!_trackingStateController.isClosed) {
      await _trackingStateController.close();
    }
  }
}
