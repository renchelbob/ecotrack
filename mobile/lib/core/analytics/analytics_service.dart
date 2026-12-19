import 'dart:convert';

import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/result.dart';

enum AbExperimentGroup(final String wireName) {
  a('A'),
  b('B');

  static AbExperimentGroup fromWire(String? raw) =>
      switch (raw?.toUpperCase()) {
        'B' => .b,
        _ => .a,
      };
}

final class const ExperimentAssignment({
  required final String anonUserId,
  required final AbExperimentGroup abGroup,
}) {
  static Result<ExperimentAssignment, AppError> fromJson(
    Map<String, Object?> json,
  ) {
    final rawAnon = json['anon_user_id'];
    final rawGroup = json['ab_group'];
    if (rawAnon is String &&
        rawAnon.isNotEmpty &&
        rawGroup is String &&
        (rawGroup == 'A' || rawGroup == 'B')) {
      return Ok(
        ExperimentAssignment(
          anonUserId: rawAnon,
          abGroup: AbExperimentGroup.fromWire(rawGroup),
        ),
      );
    }
    return Err(AppError.fromCode('VALIDATION_ERROR'));
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'anon_user_id': anonUserId,
    'ab_group': abGroup.wireName,
  };
}

/// Deterministic fallback 50/50 split used only before `/users/me/experiment`
/// is available (for pre-auth `onboarding_started`).
AbExperimentGroup deterministicAbGroupFromSeed(String seed) {
  const fnvOffset = 0x811c9dc5;
  const fnvPrime = 0x01000193;
  var hash = fnvOffset;
  for (final byte in utf8.encode('$seed:ec31_ab_v1')) {
    hash ^= byte;
    hash = (hash * fnvPrime) & 0xffffffff;
  }
  return (hash & 1) == 1 ? .b : .a;
}

/// Privacy-preserving coarse buckets per `docs/lab8/README.md` §2.1 & 152-FZ.
String analyticsStepsBucket(int steps) {
  if (steps < 2000) return '0_2k';
  if (steps < 5000) return '2k_5k';
  if (steps < 10000) return '5k_10k';
  return '10k_plus';
}

/// Privacy-preserving CO2 savings bucket in grams per `docs/lab8/README.md` §2.1.
String analyticsCo2GramsBucket(int grams) {
  if (grams < 100) return '0_100';
  if (grams < 300) return '100_300';
  return '300_plus';
}

/// Normalizes UI category labels to the canonical English slugs in `docs/lab8`.
String normalizeShopCategorySlug(String? rawCategory, {String? fallbackSlug}) {
  final value = (rawCategory ?? '').trim().toLowerCase();
  if (value.isEmpty || value == 'все' || value == 'all') {
    return 'all';
  }
  if (value.contains('виртуал') || value == 'virtual_bonuses') {
    return 'virtual_bonuses';
  }
  if (value.contains('гардероб') ||
      value.contains('звер') ||
      value == 'mascot_wardrobe') {
    return 'mascot_wardrobe';
  }
  if (value.contains('кофе') ||
      value.contains('еда') ||
      value.contains('продукт') ||
      value.contains('напит') ||
      value == 'food_drinks') {
    return 'food_drinks';
  }
  if (value.contains('самокат') ||
      value.contains('вел') ||
      value.contains('транспорт') ||
      value.contains('мобил') ||
      value == 'micromobility') {
    return 'micromobility';
  }
  if (value.contains('дом') || value.contains('быт') || value == 'home_goods') {
    return 'home_goods';
  }
  if (fallbackSlug != null && fallbackSlug.isNotEmpty) {
    return fallbackSlug;
  }
  return 'all';
}

/// Contract-first product analytics service (16 canonical events, 152-FZ gated).
abstract interface class AnalyticsService() {
  bool get isConsentAllowed;
  ExperimentAssignment? get currentAssignment;
  AbExperimentGroup get effectiveGroupForEvents;
  bool get hasRecentImpactTrigger;

  Future<void> initialize();

  Future<void> setConsentActive(bool enabled);

  Future<void> syncExperimentAssignment(ExperimentAssignment? assignment);

  void setPreAuthSeed(String seed);

  void markStepsSyncedTrigger();

  void markRouteAnnotatedTrigger();

  void trackOnboardingStarted({String source = 'organic'});

  void trackOnboardingStepViewed(int step);

  void trackConsent152FzAccepted({
    String policyVersion = '2026-11',
    required bool gpsEnabled,
  });

  void trackAuthOAuthCompleted(String providerWire);

  void trackSensorPermissionGranted({
    required String sensorType,
    required bool gpsOptIn,
  });

  void trackHomeViewed({
    required int mascotStage,
    required bool hasActiveStreak,
  });

  void trackStepsSynced({
    required int validatedSteps,
    required int co2SavedGrams,
    required bool offlineReplay,
  });

  void trackRouteTransportAnnotated({
    required String transportModeWire,
    required String dayScope,
  });

  void trackStatsViewed(String period);

  void trackRsoMapOpened({String fractionFilter = 'all'});

  void trackRsoPointVerified({
    required String reportTypeWire,
    String fraction = 'all',
  });

  void trackShopCatalogViewed({String category = 'all'});

  void trackShopCartAdded({
    required String itemTypeWire,
    required int pointsCost,
  });

  void trackShopOrderCompleted({
    required String itemTypeWire,
    required int pointsSpent,
    required int itemsCount,
  });

  void trackCouponQrOpened({
    required String deliveryType,
    required bool offlineCached,
  });

  void trackFriendNudgeSent();
}

/// Safe default implementation used in tests and headless contexts.
base class NoopAnalyticsService() implements AnalyticsService {
  bool _consentAllowed = true;
  ExperimentAssignment? _assignment;
  AbExperimentGroup _preAuthGroup = .a;
  bool _recentImpactTrigger = false;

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
  Future<void> initialize() async {}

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
  void setPreAuthSeed(String seed) {
    if (seed.isNotEmpty) {
      _preAuthGroup = deterministicAbGroupFromSeed(seed);
    }
  }

  @override
  void markStepsSyncedTrigger() {
    _recentImpactTrigger = true;
  }

  @override
  void markRouteAnnotatedTrigger() {
    _recentImpactTrigger = true;
  }

  @override
  void trackOnboardingStarted({String source = 'organic'}) {}

  @override
  void trackOnboardingStepViewed(int step) {}

  @override
  void trackConsent152FzAccepted({
    String policyVersion = '2026-11',
    required bool gpsEnabled,
  }) {}

  @override
  void trackAuthOAuthCompleted(String providerWire) {}

  @override
  void trackSensorPermissionGranted({
    required String sensorType,
    required bool gpsOptIn,
  }) {}

  @override
  void trackHomeViewed({
    required int mascotStage,
    required bool hasActiveStreak,
  }) {}

  @override
  void trackStepsSynced({
    required int validatedSteps,
    required int co2SavedGrams,
    required bool offlineReplay,
  }) {
    markStepsSyncedTrigger();
  }

  @override
  void trackRouteTransportAnnotated({
    required String transportModeWire,
    required String dayScope,
  }) {
    markRouteAnnotatedTrigger();
  }

  @override
  void trackStatsViewed(String period) {}

  @override
  void trackRsoMapOpened({String fractionFilter = 'all'}) {}

  @override
  void trackRsoPointVerified({
    required String reportTypeWire,
    String fraction = 'all',
  }) {}

  @override
  void trackShopCatalogViewed({String category = 'all'}) {}

  @override
  void trackShopCartAdded({
    required String itemTypeWire,
    required int pointsCost,
  }) {}

  @override
  void trackShopOrderCompleted({
    required String itemTypeWire,
    required int pointsSpent,
    required int itemsCount,
  }) {}

  @override
  void trackCouponQrOpened({
    required String deliveryType,
    required bool offlineCached,
  }) {}

  @override
  void trackFriendNudgeSent() {}
}
