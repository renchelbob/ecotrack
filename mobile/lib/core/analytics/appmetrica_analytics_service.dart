import 'dart:async';

import 'package:appmetrica_plugin/appmetrica_plugin.dart';
import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:flutter/foundation.dart';

/// Yandex AppMetrica SDK implementation of [AnalyticsService].
///
/// The API key is supplied strictly via `--dart-define=APPMETRICA_API_KEY=...`
/// (or `--dart-define-from-file=.env`) and never hardcoded in source control.
final class AppMetricaAnalyticsService({final String? overrideApiKey})
    extends NoopAnalyticsService {
  static const String envApiKey = String.fromEnvironment('APPMETRICA_API_KEY');

  bool _activated = false;
  Future<void>? _initFuture;

  String get _resolvedApiKey {
    final candidate = (overrideApiKey ?? envApiKey).trim();
    return candidate;
  }

  @override
  Future<void> initialize() => _initFuture ??= _activateSdk();

  Future<void> _activateSdk() async {
    final key = _resolvedApiKey;
    if (key.isEmpty || kIsWeb) {
      return;
    }
    try {
      await AppMetrica.activate(
        AppMetricaConfig(
          key,
          locationTracking: false,
          advIdentifiersTracking: false,
          dataSendingEnabled: isConsentAllowed,
          crashReporting: true,
          flutterCrashReporting: true,
          logs: false,
        ),
      );
      _activated = true;
    } on Exception catch (err) {
      debugPrint('AppMetrica activate skipped: $err');
    }
  }

  @override
  Future<void> setConsentActive(bool enabled) async {
    await super.setConsentActive(enabled);
    await initialize();
    if (!_activated) {
      return;
    }
    try {
      await AppMetrica.setDataSendingEnabled(enabled);
      if (!enabled) {
        await AppMetrica.setUserProfileID(null);
        await AppMetrica.reportUserProfile(
          AppMetricaUserProfile([
            AppMetricaStringAttribute.withValueReset('ab_group'),
          ]),
        );
      }
    } on Exception catch (err) {
      debugPrint('AppMetrica setConsentActive error: $err');
    }
  }

  @override
  Future<void> syncExperimentAssignment(
    ExperimentAssignment? assignment,
  ) async {
    await super.syncExperimentAssignment(assignment);
    await initialize();
    if (!_activated) {
      return;
    }
    try {
      if (assignment == null || !isConsentAllowed) {
        await AppMetrica.setUserProfileID(null);
        await AppMetrica.reportUserProfile(
          AppMetricaUserProfile([
            AppMetricaStringAttribute.withValueReset('ab_group'),
          ]),
        );
        return;
      }
      await AppMetrica.setUserProfileID(assignment.anonUserId);
      await AppMetrica.reportUserProfile(
        AppMetricaUserProfile([
          AppMetricaStringAttribute.withValue(
            'ab_group',
            assignment.abGroup.wireName,
          ),
        ]),
      );
    } on Exception catch (err) {
      debugPrint('AppMetrica syncExperimentAssignment error: $err');
    }
  }

  void _report(String eventName, Map<String, Object> attributes) {
    if (!isConsentAllowed) {
      return;
    }
    unawaited(_reportAsync(eventName, attributes));
  }

  Future<void> _reportAsync(
    String eventName,
    Map<String, Object> attributes,
  ) async {
    await initialize();
    if (!_activated || !isConsentAllowed) {
      return;
    }
    try {
      await AppMetrica.reportEventWithMap(eventName, attributes);
    } on Exception catch (err) {
      debugPrint('AppMetrica report "$eventName" failed: $err');
    }
  }

  @override
  void trackOnboardingStarted({String source = 'organic'}) {
    final normalizedSource = switch (source) {
      'qr_coffee' || 'telegram' || 'organic' => source,
      _ => 'organic',
    };
    _report('onboarding_started', <String, Object>{
      'source': normalizedSource,
      'ab_group': effectiveGroupForEvents.wireName,
    });
  }

  @override
  void trackOnboardingStepViewed(int step) {
    final clamped = step.clamp(1, 3);
    _report('onboarding_step_viewed', <String, Object>{'step': clamped});
  }

  @override
  void trackConsent152FzAccepted({
    String policyVersion = '2026-11',
    required bool gpsEnabled,
  }) {
    _report('consent_152fz_accepted', <String, Object>{
      'policy_version': policyVersion,
      'gps_enabled': gpsEnabled,
    });
  }

  @override
  void trackAuthOAuthCompleted(String providerWire) {
    _report('auth_oauth_completed', <String, Object>{'provider': providerWire});
  }

  @override
  void trackSensorPermissionGranted({
    required String sensorType,
    required bool gpsOptIn,
  }) {
    final normalizedType = sensorType == 'health_connect'
        ? 'health_connect'
        : 'pedometer';
    _report('sensor_permission_granted', <String, Object>{
      'sensor_type': normalizedType,
      'gps_opt_in': gpsOptIn,
    });
  }

  @override
  void trackHomeViewed({
    required int mascotStage,
    required bool hasActiveStreak,
  }) {
    _report('home_viewed', <String, Object>{
      'mascot_stage': mascotStage.clamp(0, 4),
      'has_active_streak': hasActiveStreak,
      'ab_group': effectiveGroupForEvents.wireName,
    });
  }

  @override
  void trackStepsSynced({
    required int validatedSteps,
    required int co2SavedGrams,
    required bool offlineReplay,
  }) {
    super.trackStepsSynced(
      validatedSteps: validatedSteps,
      co2SavedGrams: co2SavedGrams,
      offlineReplay: offlineReplay,
    );
    _report('steps_synced', <String, Object>{
      'steps_bucket': analyticsStepsBucket(validatedSteps),
      'co2_grams_bucket': analyticsCo2GramsBucket(co2SavedGrams),
      'offline_replay': offlineReplay,
    });
  }

  @override
  void trackRouteTransportAnnotated({
    required String transportModeWire,
    required String dayScope,
  }) {
    super.trackRouteTransportAnnotated(
      transportModeWire: transportModeWire,
      dayScope: dayScope,
    );
    _report('route_transport_annotated', <String, Object>{
      'transport_mode': transportModeWire,
      'day_scope': dayScope == 'yesterday' ? 'yesterday' : 'today',
    });
  }

  @override
  void trackStatsViewed(String period) {
    final normalized = switch (period) {
      'days' || 'weeks' || 'months' => period,
      _ => 'days',
    };
    _report('stats_viewed', <String, Object>{'period': normalized});
  }

  @override
  void trackRsoMapOpened({String fractionFilter = 'all'}) {
    _report('rso_map_opened', <String, Object>{
      'fraction_filter': fractionFilter.isEmpty ? 'all' : fractionFilter,
    });
  }

  @override
  void trackRsoPointVerified({
    required String reportTypeWire,
    String fraction = 'all',
  }) {
    _report('rso_point_verified', <String, Object>{
      'report_type': reportTypeWire,
      'fraction': fraction.isEmpty ? 'all' : fraction,
    });
  }

  @override
  void trackShopCatalogViewed({String category = 'all'}) {
    _report('shop_catalog_viewed', <String, Object>{
      'category': normalizeShopCategorySlug(category),
    });
  }

  @override
  void trackShopCartAdded({
    required String itemTypeWire,
    required int pointsCost,
  }) {
    _report('shop_cart_added', <String, Object>{
      'item_type': itemTypeWire,
      'points_cost': pointsCost,
    });
  }

  @override
  void trackShopOrderCompleted({
    required String itemTypeWire,
    required int pointsSpent,
    required int itemsCount,
  }) {
    _report('shop_order_completed', <String, Object>{
      'item_type': itemTypeWire,
      'points_spent': pointsSpent,
      'items_count': itemsCount,
    });
  }

  @override
  void trackCouponQrOpened({
    required String deliveryType,
    required bool offlineCached,
  }) {
    _report('coupon_qr_opened', <String, Object>{
      'delivery_type': deliveryType == 'promo' ? 'promo' : 'qr',
      'offline_cached': offlineCached,
    });
  }

  @override
  void trackFriendNudgeSent() {
    _report('friend_nudge_sent', const <String, Object>{'channel': 'push'});
  }
}
