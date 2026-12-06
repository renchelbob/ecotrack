import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

const String _stopGpsActionId = 'stop_gps';
const String _heartbeatActionId = 'gps_heartbeat';

final class _EcoTrackGpsTaskHandler() extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) =>
      Future<void>.value();

  @override
  void onRepeatEvent(DateTime timestamp) =>
      FlutterForegroundTask.sendDataToMain(_heartbeatActionId);

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) =>
      Future<void>.value();

  @override
  void onNotificationButtonPressed(String id) {
    if (id == _stopGpsActionId) {
      FlutterForegroundTask.sendDataToMain(id);
      unawaited(FlutterForegroundTask.stopService());
    }
  }
}

@pragma('vm:entry-point')
void ecoTrackGpsForegroundTaskCallback() {
  FlutterForegroundTask.setTaskHandler(_EcoTrackGpsTaskHandler());
}
