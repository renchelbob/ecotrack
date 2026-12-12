import 'dart:async';

import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:ecotrack_mobile/core/analytics/analytics_service.dart';
import 'package:ecotrack_mobile/core/cache/tile_cache_store_provider.dart';
import 'package:ecotrack_mobile/core/error/app_error.dart';
import 'package:ecotrack_mobile/core/error/result.dart';
import 'package:ecotrack_mobile/features/map_activity/domain/map_models.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum MapScreenMode() {
  myRoutes,
  recyclingMap,
}

sealed class const MapActivityEvent();

final class const MapStarted({
  final MapScreenMode initialMode = .myRoutes,
  final String? initialDateIso,
}) extends MapActivityEvent;

final class const MapModeToggled(final MapScreenMode mode)
    extends MapActivityEvent;

final class const MapDateSelected(final String activityDate)
    extends MapActivityEvent;

final class const MapGpsToggled() extends MapActivityEvent;

final class const MapGpsIntervalChanged(final int intervalSeconds)
    extends MapActivityEvent;

final class const MapAllocationsSaved(
  final List<RouteSegmentAllocationInput> allocations,
) extends MapActivityEvent;

final class const MapAllocationDeleted(final String allocationId)
    extends MapActivityEvent;

final class const MapWastePointsBboxChanged({
  required final double minLat,
  required final double minLon,
  required final double maxLat,
  required final double maxLon,
  required final int zoom,
}) extends MapActivityEvent;

final class const MapFractionToggled(final WasteFractionCode? fraction)
    extends MapActivityEvent;

final class const MapWastePointTapped(final String pointId)
    extends MapActivityEvent;

final class const MapWastePointClosed() extends MapActivityEvent;

final class const MapWasteReportSubmitted({
  required final String pointId,
  required final ReportType reportType,
  final String? comment,
}) extends MapActivityEvent;

final class const MapWastePointSuggested(final SuggestWastePointRequest request)
    extends MapActivityEvent;

final class const MapGroupBFeedbackDismissed() extends MapActivityEvent;

final class const MapLocateMeRequested() extends MapActivityEvent;

final class const MapFeedbackCleared() extends MapActivityEvent;

final class const _MapPositionObserved(
  final ({double lat, double lon, double accuracy}) pos,
) extends MapActivityEvent;

final class const _MapSummaryObserved(final DailyActivitySummary summary)
    extends MapActivityEvent;

final class const _MapProfileObserved(final UserProfile profile)
    extends MapActivityEvent;

final class const _MapGpsTrackingChanged(final bool isEnabled)
    extends MapActivityEvent;

sealed class const MapActivityState();

final class const MapActivityLoading() extends MapActivityState;

final class const MapRouteViewState({
  required final String selectedDateIso,
  final DailyActivityDetail? detail,
  final List<TransportPresetItem> presets = const [],
  final double userCarGPerKm = 192.0,
  final bool isGpsEnabled = false,
  final int gpsIntervalSeconds = 300,
  final bool isLoading = false,
}) {
  MapRouteViewState copyWith({
    String? selectedDateIso,
    DailyActivityDetail? detail,
    bool clearDetail = false,
    List<TransportPresetItem>? presets,
    double? userCarGPerKm,
    bool? isGpsEnabled,
    int? gpsIntervalSeconds,
    bool? isLoading,
  }) => MapRouteViewState(
    selectedDateIso: selectedDateIso ?? this.selectedDateIso,
    detail: clearDetail ? null : (detail ?? this.detail),
    presets: presets ?? this.presets,
    userCarGPerKm: userCarGPerKm ?? this.userCarGPerKm,
    isGpsEnabled: isGpsEnabled ?? this.isGpsEnabled,
    gpsIntervalSeconds: gpsIntervalSeconds ?? this.gpsIntervalSeconds,
    isLoading: isLoading ?? this.isLoading,
  );
}

final class const MapWasteViewState({
  final List<WastePointMapItem> points = const [],
  final String attributionBannerRu =
      WastePointsBboxResponse.defaultAttributionBannerRu,
  final Set<WasteFractionCode> activeFilters = const {},
  final WastePointDetail? selectedPoint,
  final bool isLoadingPoints = false,
  final bool isLoadingDetail = false,
}) {
  MapWasteViewState copyWith({
    List<WastePointMapItem>? points,
    String? attributionBannerRu,
    Set<WasteFractionCode>? activeFilters,
    WastePointDetail? selectedPoint,
    bool clearSelectedPoint = false,
    bool? isLoadingPoints,
    bool? isLoadingDetail,
  }) => MapWasteViewState(
    points: points ?? this.points,
    attributionBannerRu: attributionBannerRu ?? this.attributionBannerRu,
    activeFilters: activeFilters ?? this.activeFilters,
    selectedPoint: clearSelectedPoint
        ? null
        : (selectedPoint ?? this.selectedPoint),
    isLoadingPoints: isLoadingPoints ?? this.isLoadingPoints,
    isLoadingDetail: isLoadingDetail ?? this.isLoadingDetail,
  );
}

final class const MapActivityReady({
  required final MapScreenMode mode,
  required final MapRouteViewState routeView,
  required final MapWasteViewState wasteView,
  final ({double lat, double lon, double accuracy})? currentPosition,
  final AbExperimentGroup? abGroup,
  final int? lastAnnotatedCo2Grams,
  final bool isSubmitting = false,
  final AppError? bannerError,
  final String? feedbackMessage,
}) extends MapActivityState {
  bool get showGroupBRouteFeedback =>
      abGroup == .b && lastAnnotatedCo2Grams != null;

  MapActivityReady copyWith({
    MapScreenMode? mode,
    MapRouteViewState? routeView,
    MapWasteViewState? wasteView,
    ({double lat, double lon, double accuracy})? currentPosition,
    AbExperimentGroup? abGroup,
    int? lastAnnotatedCo2Grams,
    bool clearGroupBRouteFeedback = false,
    bool? isSubmitting,
    AppError? bannerError,
    String? feedbackMessage,
    bool clearFeedback = false,
  }) => MapActivityReady(
    mode: mode ?? this.mode,
    routeView: routeView ?? this.routeView,
    wasteView: wasteView ?? this.wasteView,
    currentPosition: currentPosition ?? this.currentPosition,
    abGroup: abGroup ?? this.abGroup,
    lastAnnotatedCo2Grams: clearGroupBRouteFeedback
        ? null
        : (lastAnnotatedCo2Grams ?? this.lastAnnotatedCo2Grams),
    isSubmitting: isSubmitting ?? this.isSubmitting,
    bannerError: clearFeedback ? null : (bannerError ?? this.bannerError),
    feedbackMessage: clearFeedback
        ? null
        : (feedbackMessage ?? this.feedbackMessage),
  );
}

final class MapActivityBloc(
  final MapActivityRepository _mapRepo,
  final ProfileRepository _profileRepo, [
  AnalyticsService? analytics,
]) extends Bloc<MapActivityEvent, MapActivityState> {
  this : super(const MapActivityLoading()) {
    on<MapStarted>(_onStarted);
    on<MapModeToggled>(_onModeToggled);
    on<MapDateSelected>(_onDateSelected);
    on<MapGpsToggled>(_onGpsToggled);
    on<MapGpsIntervalChanged>(_onGpsIntervalChanged);
    on<MapAllocationsSaved>(_onAllocationsSaved);
    on<MapAllocationDeleted>(_onAllocationDeleted);
    on<MapWastePointsBboxChanged>(_onBboxChanged);
    on<MapFractionToggled>(_onFractionToggled);
    on<MapWastePointTapped>(_onWastePointTapped);
    on<MapWastePointClosed>(_onWastePointClosed);
    on<MapWasteReportSubmitted>(_onWasteReportSubmitted);
    on<MapWastePointSuggested>(_onWastePointSuggested);
    on<MapGroupBFeedbackDismissed>(_onGroupBFeedbackDismissed);
    on<MapLocateMeRequested>(_onLocateMe);
    on<MapFeedbackCleared>(_onFeedbackCleared);
    on<_MapPositionObserved>(_onPositionObserved);
    on<_MapSummaryObserved>(_onSummaryObserved);
    on<_MapProfileObserved>(_onProfileObserved);
    on<_MapGpsTrackingChanged>(_onGpsTrackingChanged);
  }

  final AnalyticsService _analytics = analytics ?? NoopAnalyticsService();

  StreamSubscription<({double lat, double lon, double accuracy})>? _posSub;
  StreamSubscription<DailyActivitySummary>? _summarySub;
  StreamSubscription<UserProfile>? _profileSub;
  StreamSubscription<bool>? _gpsStateSub;
  ({double minLat, double minLon, double maxLat, double maxLon, int zoom})?
  _lastBbox;
  ({double minLat, double minLon, double maxLat, double maxLon, int zoom})?
  _lastWasteBbox;
  DateTime? _lastWasteFetchAt;
  int _dateSelectionSeq = 0;

  static const Duration _wastePointsStaleTtl = Duration(seconds: 60);

  static final RegExp _isoDateRegex = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static String formatGpsInterval(int seconds) {
    if (seconds >= 60 && seconds % 60 == 0) {
      return '${seconds ~/ 60}\u00A0мин';
    }
    return '$seconds\u00A0с';
  }

  static String normalizeActivityDate(String? raw) {
    if (raw == null || raw.isEmpty || raw == 'today') {
      return _todayIso();
    }
    if (raw == 'yesterday') {
      return _formatLocalDate(DateTime.now().subtract(const Duration(days: 1)));
    }
    if (_isoDateRegex.hasMatch(raw)) {
      return raw;
    }
    return _todayIso();
  }

  CacheStore? get tileCacheStore => switch (_mapRepo) {
    final TileCacheStoreProvider provider => provider.tileCacheStore,
    _ => null,
  };

  Future<void> _onStarted(
    MapStarted event,
    Emitter<MapActivityState> emit,
  ) async {
    final seq = ++_dateSelectionSeq;
    final targetDate = normalizeActivityDate(event.initialDateIso);
    await _subscribeAuxiliaryStreams(targetDate);
    if (isClosed || seq != _dateSelectionSeq) {
      return;
    }

    final profileFuture = _profileRepo.getProfile();
    final presetsFuture = _profileRepo.listTransportPresets();
    final detailFuture = _mapRepo.getDailyActivityDetail(targetDate);
    final pos = await _mapRepo.getLastKnownOrCurrentPosition();
    if (isClosed || seq != _dateSelectionSeq) {
      return;
    }

    final initialBbox = _defaultBboxForPosition(pos);
    _lastBbox = initialBbox;
    final wasteFuture = _mapRepo.queryWastePoints(
      minLat: initialBbox.minLat,
      minLon: initialBbox.minLon,
      maxLat: initialBbox.maxLat,
      maxLon: initialBbox.maxLon,
      zoom: initialBbox.zoom,
    );

    final profileRes = await profileFuture;
    final presetsRes = await presetsFuture;
    final detailRes = await detailFuture;
    final wasteRes = await wasteFuture;
    if (isClosed || seq != _dateSelectionSeq) {
      return;
    }

    final profile = profileRes.valueOrNull;
    final presets = presetsRes.valueOrNull ?? const <TransportPresetItem>[];
    final detail = detailRes.valueOrNull;
    final userCarGPerKm = profile?.personalVehicle?.computedCo2GPerKm ?? 192.0;
    final isGpsEnabled = profile?.isGpsTrackingEnabled ?? false;
    final gpsInterval = profile?.gpsIntervalSeconds ?? 300;

    if (isGpsEnabled) {
      unawaited(
        _mapRepo.setGpsTrackingEnabled(true, intervalSeconds: gpsInterval),
      );
    }

    emit(
      MapActivityReady(
        mode: event.initialMode,
        routeView: MapRouteViewState(
          selectedDateIso: targetDate,
          detail: detail,
          presets: presets,
          userCarGPerKm: userCarGPerKm,
          isGpsEnabled: isGpsEnabled,
          gpsIntervalSeconds: gpsInterval,
        ),
        wasteView: MapWasteViewState(
          points: wasteRes.valueOrNull?.points ?? const [],
          attributionBannerRu:
              wasteRes.valueOrNull?.attributionBannerRu ??
              WastePointsBboxResponse.defaultAttributionBannerRu,
        ),
        currentPosition: pos,
        abGroup: _analytics.currentAssignment?.abGroup,
        bannerError: detailRes.errorOrNull ?? wasteRes.errorOrNull,
      ),
    );
    if (event.initialMode == .recyclingMap) {
      _analytics.trackRsoMapOpened();
    }
  }

  Future<void> _subscribeAuxiliaryStreams(String targetDate) async {
    await _posSub?.cancel();
    await _summarySub?.cancel();
    await _profileSub?.cancel();
    await _gpsStateSub?.cancel();
    _posSub = _mapRepo.currentPositionStream.listen(
      (pos) => add(_MapPositionObserved(pos)),
    );
    _summarySub = _mapRepo
        .watchDailySummary(targetDate)
        .listen((s) => add(_MapSummaryObserved(s)));
    _profileSub = _profileRepo.watchUserProfile().listen(
      (p) => add(_MapProfileObserved(p)),
    );
    _gpsStateSub = _mapRepo.gpsTrackingStateStream.listen(
      (isEnabled) => add(_MapGpsTrackingChanged(isEnabled)),
    );
  }

  Future<void> _onModeToggled(
    MapModeToggled event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      final switchingToRecycling =
          event.mode == .recyclingMap && ready.mode != .recyclingMap;
      emit(ready.copyWith(mode: event.mode, clearFeedback: true));
      if (switchingToRecycling) {
        final filter = ready.wasteView.activeFilters.length == 1
            ? ready.wasteView.activeFilters.first.wireName
            : 'all';
        _analytics.trackRsoMapOpened(fractionFilter: filter);
      }
      final box = _lastBbox ?? _defaultBboxForPosition(ready.currentPosition);
      final fetchedAt = _lastWasteFetchAt;
      final isStale =
          ready.wasteView.points.isEmpty ||
          _lastWasteBbox != box ||
          fetchedAt == null ||
          DateTime.now().difference(fetchedAt) >= _wastePointsStaleTtl;
      if (event.mode == .recyclingMap && isStale) {
        add(
          MapWastePointsBboxChanged(
            minLat: box.minLat,
            minLon: box.minLon,
            maxLat: box.maxLat,
            maxLon: box.maxLon,
            zoom: box.zoom,
          ),
        );
      }
    }
  }

  Future<void> _onDateSelected(
    MapDateSelected event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      final seq = ++_dateSelectionSeq;
      final targetDate = normalizeActivityDate(event.activityDate);
      await _summarySub?.cancel();
      if (isClosed || seq != _dateSelectionSeq) {
        return;
      }
      _summarySub = _mapRepo
          .watchDailySummary(targetDate)
          .listen((s) => add(_MapSummaryObserved(s)));
      emit(
        ready.copyWith(
          routeView: ready.routeView.copyWith(
            selectedDateIso: targetDate,
            clearDetail: true,
            isLoading: true,
          ),
          clearFeedback: true,
        ),
      );
      final res = await _mapRepo.getDailyActivityDetail(targetDate);
      if (isClosed || seq != _dateSelectionSeq) {
        return;
      }
      if (state case final MapActivityReady current) {
        emit(
          current.copyWith(
            routeView: current.routeView.copyWith(
              detail: res.valueOrNull,
              clearDetail: res.valueOrNull == null,
              isLoading: false,
            ),
            bannerError: res.errorOrNull,
          ),
        );
      }
    }
  }

  Future<void> _onGpsToggled(
    MapGpsToggled event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      final nextEnabled = !ready.routeView.isGpsEnabled;
      final interval = ready.routeView.gpsIntervalSeconds;
      await _mapRepo.setGpsTrackingEnabled(
        nextEnabled,
        intervalSeconds: interval,
      );
      if (isClosed) return;
      unawaited(
        _profileRepo.updateProfile(
          UpdateUserProfileRequest(isGpsTrackingEnabled: nextEnabled),
        ),
      );
      if (state case final MapActivityReady current) {
        emit(
          current.copyWith(
            routeView: current.routeView.copyWith(isGpsEnabled: nextEnabled),
            feedbackMessage: nextEnabled
                ? 'Запись GPS-маршрута включена (${formatGpsInterval(interval)})'
                : 'Запись GPS-маршрута остановлена',
          ),
        );
      }
    }
  }

  Future<void> _onGpsIntervalChanged(
    MapGpsIntervalChanged event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      if (ready.routeView.isGpsEnabled) {
        await _mapRepo.setGpsTrackingEnabled(
          true,
          intervalSeconds: event.intervalSeconds,
        );
        if (isClosed) return;
      }
      unawaited(
        _profileRepo.updateProfile(
          UpdateUserProfileRequest(gpsIntervalSeconds: event.intervalSeconds),
        ),
      );
      if (state case final MapActivityReady current) {
        emit(
          current.copyWith(
            routeView: current.routeView.copyWith(
              gpsIntervalSeconds: event.intervalSeconds,
            ),
            feedbackMessage:
                'Интервал GPS: ${formatGpsInterval(event.intervalSeconds)}',
          ),
        );
      }
    }
  }

  Future<void> _onAllocationsSaved(
    MapAllocationsSaved event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      final mutationDate = ready.routeView.selectedDateIso;
      emit(ready.copyWith(isSubmitting: true, clearFeedback: true));
      final res = await _mapRepo.saveRouteAllocations(
        activityDate: mutationDate,
        allocations: event.allocations,
      );
      if (isClosed) return;
      if (state case final MapActivityReady current) {
        final isSameDate = current.routeView.selectedDateIso == mutationDate;
        switch (res) {
          case Ok(:final value):
            final dayScope = mutationDate == _todayIso()
                ? 'today'
                : 'yesterday';
            final trackedModes = <String>{};
            for (final allocation in event.allocations) {
              if (trackedModes.add(allocation.replacedTransportMode.wireName)) {
                _analytics.trackRouteTransportAnnotated(
                  transportModeWire: allocation.replacedTransportMode.wireName,
                  dayScope: dayScope,
                );
              }
            }
            if (trackedModes.isEmpty) {
              _analytics.markRouteAnnotatedTrigger();
            }
            final activeGroup =
                _analytics.currentAssignment?.abGroup ?? current.abGroup;
            emit(
              current.copyWith(
                isSubmitting: false,
                abGroup: activeGroup,
                lastAnnotatedCo2Grams: value.summary.allocatedCo2SavedGrams,
                routeView: isSameDate
                    ? current.routeView.copyWith(detail: value)
                    : current.routeView,
                feedbackMessage: 'Участок маршрута сохранён',
              ),
            );
          case Err(:final error):
            emit(
              current.copyWith(
                isSubmitting: false,
                bannerError: isSameDate ? error : null,
              ),
            );
        }
      }
    }
  }

  Future<void> _onAllocationDeleted(
    MapAllocationDeleted event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      final mutationDate = ready.routeView.selectedDateIso;
      emit(ready.copyWith(isSubmitting: true, clearFeedback: true));
      final res = await _mapRepo.deleteRouteAllocation(
        activityDate: mutationDate,
        allocationId: event.allocationId,
      );
      if (isClosed) return;
      if (state case final MapActivityReady current) {
        final isSameDate = current.routeView.selectedDateIso == mutationDate;
        switch (res) {
          case Ok(:final value):
            emit(
              current.copyWith(
                isSubmitting: false,
                routeView: isSameDate
                    ? current.routeView.copyWith(detail: value)
                    : current.routeView,
                feedbackMessage: 'Разметка участка удалена',
              ),
            );
          case Err(:final error):
            emit(
              current.copyWith(
                isSubmitting: false,
                bannerError: isSameDate ? error : null,
              ),
            );
        }
      }
    }
  }

  Future<void> _onBboxChanged(
    MapWastePointsBboxChanged event,
    Emitter<MapActivityState> emit,
  ) async {
    _lastBbox = (
      minLat: event.minLat,
      minLon: event.minLon,
      maxLat: event.maxLat,
      maxLon: event.maxLon,
      zoom: event.zoom,
    );
    if (state case final MapActivityReady ready) {
      emit(
        ready.copyWith(
          wasteView: ready.wasteView.copyWith(isLoadingPoints: true),
          clearFeedback: true,
        ),
      );
      final res = await _mapRepo.queryWastePoints(
        minLat: event.minLat,
        minLon: event.minLon,
        maxLat: event.maxLat,
        maxLon: event.maxLon,
        zoom: event.zoom,
        fractions: ready.wasteView.activeFilters.toList(),
        includeUnverified: true,
      );
      if (isClosed) return;
      if (state case final MapActivityReady current) {
        switch (res) {
          case Ok(:final value):
            _lastWasteBbox = (
              minLat: event.minLat,
              minLon: event.minLon,
              maxLat: event.maxLat,
              maxLon: event.maxLon,
              zoom: event.zoom,
            );
            _lastWasteFetchAt = DateTime.now();
            emit(
              current.copyWith(
                wasteView: current.wasteView.copyWith(
                  points: value.points,
                  attributionBannerRu: value.attributionBannerRu,
                  isLoadingPoints: false,
                ),
              ),
            );
          case Err(:final error):
            emit(
              current.copyWith(
                wasteView: current.wasteView.copyWith(isLoadingPoints: false),
                bannerError: error,
              ),
            );
        }
      }
    }
  }

  Future<void> _onFractionToggled(
    MapFractionToggled event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      final nextFilters = <WasteFractionCode>{...ready.wasteView.activeFilters};
      final fraction = event.fraction;
      if (fraction == null) {
        nextFilters.clear();
      } else if (!nextFilters.add(fraction)) {
        nextFilters.remove(fraction);
      }
      emit(
        ready.copyWith(
          wasteView: ready.wasteView.copyWith(activeFilters: nextFilters),
          clearFeedback: true,
        ),
      );
      final trackedFilter = nextFilters.isEmpty
          ? 'all'
          : (fraction?.wireName ?? nextFilters.first.wireName);
      _analytics.trackRsoMapOpened(fractionFilter: trackedFilter);
      final box = _lastBbox ?? _defaultBboxForPosition(ready.currentPosition);
      add(
        MapWastePointsBboxChanged(
          minLat: box.minLat,
          minLon: box.minLon,
          maxLat: box.maxLat,
          maxLon: box.maxLon,
          zoom: box.zoom,
        ),
      );
    }
  }

  Future<void> _onWastePointTapped(
    MapWastePointTapped event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      emit(
        ready.copyWith(
          wasteView: ready.wasteView.copyWith(isLoadingDetail: true),
          clearFeedback: true,
        ),
      );
      final res = await _mapRepo.getWastePointDetail(event.pointId);
      if (isClosed) return;
      if (state case final MapActivityReady current) {
        switch (res) {
          case Ok(:final value):
            emit(
              current.copyWith(
                wasteView: current.wasteView.copyWith(
                  selectedPoint: value,
                  isLoadingDetail: false,
                ),
              ),
            );
          case Err(:final error):
            emit(
              current.copyWith(
                wasteView: current.wasteView.copyWith(isLoadingDetail: false),
                bannerError: error,
              ),
            );
        }
      }
    }
  }

  void _onWastePointClosed(
    MapWastePointClosed event,
    Emitter<MapActivityState> emit,
  ) {
    if (state case final MapActivityReady ready) {
      emit(
        ready.copyWith(
          wasteView: ready.wasteView.copyWith(clearSelectedPoint: true),
        ),
      );
    }
  }

  Future<void> _onWasteReportSubmitted(
    MapWasteReportSubmitted event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      emit(ready.copyWith(isSubmitting: true, clearFeedback: true));
      final pos =
          ready.currentPosition ??
          await _mapRepo.getLastKnownOrCurrentPosition();
      if (isClosed) return;
      if (pos == null) {
        if (state case final MapActivityReady current) {
          emit(
            current.copyWith(
              isSubmitting: false,
              bannerError: AppError.fromCode('REPORT_USER_TOO_FAR_FROM_POINT'),
            ),
          );
        }
        return;
      }
      final res = await _mapRepo.submitWastePointReport(
        pointId: event.pointId,
        reportType: event.reportType,
        comment: event.comment,
        userLat: pos.lat,
        userLon: pos.lon,
      );
      if (isClosed) return;
      if (state case final MapActivityReady current) {
        switch (res) {
          case Ok(:final value):
            final detailRes = await _mapRepo.getWastePointDetail(event.pointId);
            if (isClosed) return;
            if (state is! MapActivityReady) return;
            final refreshedCurrent = state as MapActivityReady;
            final latestDetail =
                detailRes.valueOrNull ??
                refreshedCurrent.wasteView.selectedPoint;
            final isConfirmation = event.reportType == .confirmWorking;
            final updatedPts = refreshedCurrent.wasteView.points
                .map(
                  (p) => p.id == event.pointId
                      ? WastePointMapItem(
                          id: p.id,
                          title: p.title,
                          addressText: p.addressText,
                          acceptedFractions: p.acceptedFractions,
                          lat: p.lat,
                          lon: p.lon,
                          status: value.updatedStatus,
                          trustScore: value.updatedTrustScore,
                          confirmationsCount:
                              detailRes.isOk && latestDetail != null
                              ? latestDetail.confirmationsCount
                              : p.confirmationsCount + (isConfirmation ? 1 : 0),
                          issuesCount: detailRes.isOk && latestDetail != null
                              ? latestDetail.issuesCount
                              : p.issuesCount + (isConfirmation ? 0 : 1),
                        )
                      : p,
                )
                .toList();
            final fractionCode =
                latestDetail?.acceptedFractions.firstOrNull?.wireName ??
                (refreshedCurrent
                        .wasteView
                        .activeFilters
                        .firstOrNull
                        ?.wireName ??
                    'all');
            _analytics.trackRsoPointVerified(
              reportTypeWire: event.reportType.wireName,
              fraction: fractionCode,
            );
            emit(
              refreshedCurrent.copyWith(
                isSubmitting: false,
                wasteView: refreshedCurrent.wasteView.copyWith(
                  points: updatedPts,
                  selectedPoint: latestDetail,
                ),
                feedbackMessage: value.pointsRewarded > 0
                    ? 'Отчёт учтён! Начислено +${value.pointsRewarded} эко-баллов'
                    : 'Статус пункта РСО обновлён',
              ),
            );
          case Err(:final error):
            final isOfflineQueued =
                error.clientAction == .queueRetry ||
                error.httpStatus == 0 ||
                error.httpStatus == 503;
            if (!isOfflineQueued) {
              emit(current.copyWith(isSubmitting: false, bannerError: error));
              return;
            }
            final isConfirmation = event.reportType == .confirmWorking;
            final updatedPts = current.wasteView.points
                .map(
                  (p) => p.id == event.pointId
                      ? WastePointMapItem(
                          id: p.id,
                          title: p.title,
                          addressText: p.addressText,
                          acceptedFractions: p.acceptedFractions,
                          lat: p.lat,
                          lon: p.lon,
                          status: p.status,
                          trustScore: p.trustScore,
                          confirmationsCount:
                              p.confirmationsCount + (isConfirmation ? 1 : 0),
                          issuesCount: p.issuesCount + (isConfirmation ? 0 : 1),
                        )
                      : p,
                )
                .toList();
            final sel = current.wasteView.selectedPoint;
            final updatedSelected = sel != null && sel.id == event.pointId
                ? WastePointDetail(
                    id: sel.id,
                    title: sel.title,
                    addressText: sel.addressText,
                    operatorName: sel.operatorName,
                    openingHours: sel.openingHours,
                    acceptedFractions: sel.acceptedFractions,
                    lat: sel.lat,
                    lon: sel.lon,
                    status: sel.status,
                    trustScore: sel.trustScore,
                    confirmationsCount:
                        sel.confirmationsCount + (isConfirmation ? 1 : 0),
                    issuesCount: sel.issuesCount + (isConfirmation ? 0 : 1),
                    attributionText: sel.attributionText,
                    lastVerifiedAt: sel.lastVerifiedAt,
                    sources: sel.sources,
                    recentReports: sel.recentReports,
                    updatedAt: sel.updatedAt,
                  )
                : sel;
            emit(
              current.copyWith(
                isSubmitting: false,
                wasteView: current.wasteView.copyWith(
                  points: updatedPts,
                  selectedPoint: updatedSelected,
                ),
                bannerError: error,
              ),
            );
        }
      }
    }
  }

  Future<void> _onWastePointSuggested(
    MapWastePointSuggested event,
    Emitter<MapActivityState> emit,
  ) async {
    if (state case final MapActivityReady ready) {
      emit(ready.copyWith(isSubmitting: true, clearFeedback: true));
      final res = await _mapRepo.suggestWastePoint(event.request);
      if (isClosed) return;
      if (state case final MapActivityReady current) {
        switch (res) {
          case Ok(:final value):
            final addedItem = WastePointMapItem(
              id: value.id,
              title: value.title,
              addressText: value.addressText,
              acceptedFractions: value.acceptedFractions,
              lat: value.lat,
              lon: value.lon,
              status: value.status,
              trustScore: value.trustScore,
              confirmationsCount: value.confirmationsCount,
              issuesCount: value.issuesCount,
            );
            emit(
              current.copyWith(
                isSubmitting: false,
                wasteView: current.wasteView.copyWith(
                  points: [...current.wasteView.points, addedItem],
                  selectedPoint: value,
                ),
                feedbackMessage: 'Новая точка РСО отправлена на карту',
              ),
            );
          case Err(:final error):
            emit(current.copyWith(isSubmitting: false, bannerError: error));
        }
      }
    }
  }

  Future<void> _onLocateMe(
    MapLocateMeRequested event,
    Emitter<MapActivityState> emit,
  ) async {
    final pos = await _mapRepo.getLastKnownOrCurrentPosition();
    if (isClosed) return;
    if (pos != null && state is MapActivityReady) {
      final ready = state as MapActivityReady;
      emit(ready.copyWith(currentPosition: pos));
    }
  }

  void _onFeedbackCleared(
    MapFeedbackCleared event,
    Emitter<MapActivityState> emit,
  ) {
    if (state case final MapActivityReady ready) {
      emit(ready.copyWith(clearFeedback: true));
    }
  }

  void _onGroupBFeedbackDismissed(
    MapGroupBFeedbackDismissed event,
    Emitter<MapActivityState> emit,
  ) {
    if (state case final MapActivityReady ready) {
      emit(ready.copyWith(clearGroupBRouteFeedback: true));
    }
  }

  void _onPositionObserved(
    _MapPositionObserved event,
    Emitter<MapActivityState> emit,
  ) {
    if (state case final MapActivityReady ready) {
      emit(ready.copyWith(currentPosition: event.pos));
    }
  }

  void _onSummaryObserved(
    _MapSummaryObserved event,
    Emitter<MapActivityState> emit,
  ) {
    if (state case final MapActivityReady ready) {
      final prevDetail = ready.routeView.detail;
      if (prevDetail != null &&
          prevDetail.summary.activityDate == event.summary.activityDate) {
        emit(
          ready.copyWith(
            routeView: ready.routeView.copyWith(
              detail: DailyActivityDetail(
                summary: event.summary,
                isEditable: prevDetail.isEditable,
                totalGpsWalkingDistanceM: prevDetail.totalGpsWalkingDistanceM,
                trackPoints: prevDetail.trackPoints,
                allocations: prevDetail.allocations,
                co2DeltaAppliedGrams: prevDetail.co2DeltaAppliedGrams,
              ),
            ),
          ),
        );
      }
    }
  }

  void _onProfileObserved(
    _MapProfileObserved event,
    Emitter<MapActivityState> emit,
  ) {
    if (state case final MapActivityReady ready) {
      emit(
        ready.copyWith(
          routeView: ready.routeView.copyWith(
            userCarGPerKm:
                event.profile.personalVehicle?.computedCo2GPerKm ?? 192.0,
            isGpsEnabled: event.profile.isGpsTrackingEnabled,
            gpsIntervalSeconds: event.profile.gpsIntervalSeconds,
          ),
        ),
      );
    }
  }

  void _onGpsTrackingChanged(
    _MapGpsTrackingChanged event,
    Emitter<MapActivityState> emit,
  ) {
    if (state case final MapActivityReady ready) {
      if (ready.routeView.isGpsEnabled != event.isEnabled) {
        emit(
          ready.copyWith(
            routeView: ready.routeView.copyWith(isGpsEnabled: event.isEnabled),
          ),
        );
      }
    }
  }

  ({double minLat, double minLon, double maxLat, double maxLon, int zoom})
  _defaultBboxForPosition(({double lat, double lon, double accuracy})? pos) {
    final centerLat = pos?.lat ?? 58.6035;
    final centerLon = pos?.lon ?? 49.6680;
    return (
      minLat: centerLat - 0.08,
      minLon: centerLon - 0.12,
      maxLat: centerLat + 0.08,
      maxLon: centerLon + 0.12,
      zoom: 13,
    );
  }

  static String _formatLocalDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _todayIso() => _formatLocalDate(DateTime.now());

  @override
  Future<void> close() async {
    await _posSub?.cancel();
    await _summarySub?.cancel();
    await _profileSub?.cancel();
    await _gpsStateSub?.cancel();
    await super.close();
  }
}
