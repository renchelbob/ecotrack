import 'dart:async';
import 'dart:math' as math;

import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:ecotrack_mobile/core/error/eco_error_banner_presenter.dart';
import 'package:ecotrack_mobile/core/theme/eco_colors.dart';
import 'package:ecotrack_mobile/core/theme/eco_typography.dart';
import 'package:ecotrack_mobile/core/utils/co2_math.dart';
import 'package:ecotrack_mobile/core/utils/eco_formatters.dart';
import 'package:ecotrack_mobile/core/utils/polyline_simplifier.dart';
import 'package:ecotrack_mobile/core/utils/uuid_v7.dart';
import 'package:ecotrack_mobile/core/widgets/eco_filter_chip.dart';
import 'package:ecotrack_mobile/core/widgets/eco_points_text.dart';
import 'package:ecotrack_mobile/core/widgets/eco_segmented_control.dart';
import 'package:ecotrack_mobile/core/widgets/eco_shimmer.dart';
import 'package:ecotrack_mobile/features/map_activity/domain/map_models.dart';
import 'package:ecotrack_mobile/features/map_activity/presentation/map_activity_bloc.dart';
import 'package:ecotrack_mobile/features/profile_social/domain/profile_models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_cache/flutter_map_cache.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const String _defaultCartoApiKey = String.fromEnvironment('CARTO_API_KEY');
const String _envMapTileUrlTemplate = String.fromEnvironment(
  'MAP_TILE_URL_TEMPLATE',
);
const String _baseOpenFreeMapUrl =
    'https://tiles.openfreemap.org/planet/{z}/{x}/{y}.png';
const String _baseCartoLightUrl =
    'https://basemaps.cartocdn.com/light_all/{z}/{x}/{y}@2x.png';

String _resolveCartoTileUrl(String template, String apiKey) {
  if (apiKey.isEmpty || template.contains('key=')) {
    return template;
  }
  final uri = Uri.tryParse(template);
  if (uri != null &&
      (uri.host == 'cartocdn.com' || uri.host.endsWith('.cartocdn.com'))) {
    final separator = template.contains('?') ? '&' : '?';
    return '$template${separator}key=$apiKey';
  }
  return template;
}

final String _defaultMapTileUrlTemplate = _resolveCartoTileUrl(
  _envMapTileUrlTemplate.isNotEmpty
      ? _envMapTileUrlTemplate
      : _baseOpenFreeMapUrl,
  _defaultCartoApiKey,
);
final String _fallbackMapTileUrlTemplate = _resolveCartoTileUrl(
  _baseCartoLightUrl,
  _defaultCartoApiKey,
);
const String _mapTileUserAgent = 'EcoTrackMobile/1.0 (https://ecotrack.ru)';

Color _transportColorForMode(TransportModeCode mode) => switch (mode) {
  .bus => EcoColors.transportBus,
  .metro || .tram => EcoColors.transportRail,
  .carEv => EcoColors.transportEvBike,
  .personalCar => EcoColors.transportPersonalCar,
  .carCompact || .carSedan || .carSuv => EcoColors.transportAverageCar,
};

IconData _transportIconForMode(TransportModeCode mode) => switch (mode) {
  .bus => PhosphorIconsRegular.bus,
  .metro => PhosphorIconsRegular.train,
  .tram => PhosphorIconsRegular.tram,
  .carEv => PhosphorIconsRegular.lightning,
  .personalCar ||
  .carCompact ||
  .carSedan ||
  .carSuv => PhosphorIconsRegular.car,
};

final class const MapActivityScreen({
  final MapScreenMode initialMode = .myRoutes,
  final String? initialDateIso,
  final String? navigationNonce,
  final String? tileUrlTemplate,
  final CacheStore? tileCacheStore,
  super.key,
}) extends StatefulWidget {
  @override
  State<MapActivityScreen> createState() => _MapActivityScreenState();
}

final class _MapActivityScreenState() extends State<MapActivityScreen> {
  final MapController _mapController = MapController();
  final LayerHitNotifier<int> _segmentHitNotifier = ValueNotifier(null);
  late final CacheStore _tileCacheStore;
  MemCacheStore? _ownedPrimaryCacheStore;
  MemCacheStore? _ownedFallbackStore;

  StreamSubscription<MapEvent>? _mapEventSub;
  Timer? _bboxDebounceTimer;
  double _currentZoom = 13.0;
  int? _selectedStartSeq;
  int? _selectedEndSeq;
  String? _armedHandle;
  Offset? _dragScreenOffset;

  String get _effectiveTileUrl =>
      widget.tileUrlTemplate ?? _defaultMapTileUrlTemplate;

  void _clearSegmentSelectionFields() {
    _selectedStartSeq = null;
    _selectedEndSeq = null;
    _armedHandle = null;
    _dragScreenOffset = null;
  }

  @override
  void initState() {
    super.initState();
    final bloc = context.read<MapActivityBloc>();
    final widgetStore = widget.tileCacheStore;
    if (widgetStore != null) {
      _tileCacheStore = widgetStore;
    } else {
      final primary = MemCacheStore(
        maxSize: 16 * 1024 * 1024,
        maxEntrySize: 1024 * 1024,
      );
      _ownedPrimaryCacheStore = primary;
      final sharedStore = bloc.tileCacheStore;
      final CacheStore secondary;
      if (sharedStore != null) {
        secondary = sharedStore;
      } else {
        final fallback = MemCacheStore(
          maxSize: 8 * 1024 * 1024,
          maxEntrySize: 1024 * 1024,
        );
        _ownedFallbackStore = fallback;
        secondary = fallback;
      }
      _tileCacheStore = BackupCacheStore(
        primary: primary,
        secondary: secondary,
      );
    }

    final initialDate = widget.initialDateIso;
    if (bloc.state is MapActivityLoading) {
      bloc.add(
        MapStarted(
          initialMode: widget.initialMode,
          initialDateIso: initialDate,
        ),
      );
    } else if (initialDate != null) {
      bloc.add(MapDateSelected(initialDate));
    }

    _segmentHitNotifier.addListener(_onPolylineHitChanged);
    _mapEventSub = _mapController.mapEventStream.listen(_onMapEvent);
  }

  @override
  void didUpdateWidget(covariant MapActivityScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bloc = context.read<MapActivityBloc>();
    if (oldWidget.initialMode != widget.initialMode ||
        (widget.navigationNonce != null &&
            oldWidget.navigationNonce != widget.navigationNonce)) {
      bloc.add(MapModeToggled(widget.initialMode));
    }
    final nextDate = widget.initialDateIso;
    if (nextDate != null &&
        (oldWidget.initialDateIso != nextDate ||
            oldWidget.navigationNonce != widget.navigationNonce)) {
      _clearSegmentSelectionFields();
      bloc.add(MapDateSelected(nextDate));
    }
  }

  @override
  void dispose() {
    _bboxDebounceTimer?.cancel();
    unawaited(_mapEventSub?.cancel());
    _segmentHitNotifier
      ..removeListener(_onPolylineHitChanged)
      ..dispose();
    _mapController.dispose();
    if (_ownedPrimaryCacheStore case final primary?) {
      unawaited(primary.close());
    }
    if (_ownedFallbackStore case final fallback?) {
      unawaited(fallback.close());
    }
    super.dispose();
  }

  void _onMapEvent(MapEvent event) {
    if (event is MapEventMoveEnd || event is MapEventRotateEnd) {
      _currentZoom = event.camera.zoom;
      final state = context.read<MapActivityBloc>().state;
      if (state is! MapActivityReady || state.mode != .recyclingMap) {
        return;
      }
      _bboxDebounceTimer?.cancel();
      _bboxDebounceTimer = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        final bounds = _mapController.camera.visibleBounds;
        context.read<MapActivityBloc>().add(
          MapWastePointsBboxChanged(
            minLat: bounds.south,
            minLon: bounds.west,
            maxLat: bounds.north,
            maxLon: bounds.east,
            zoom: _mapController.camera.zoom.round().clamp(3, 20),
          ),
        );
      });
    }
  }

  _SegmentSelectionView? _resolveSelection(DailyActivityDetail? detail) {
    if (detail == null || detail.trackPoints.length < 2) {
      return null;
    }
    final pts = detail.trackPoints;
    final selStart = _selectedStartSeq;
    final selEnd = _selectedEndSeq;
    if (selStart != null && selEnd != null) {
      final sIdx = pts.indexWhere((p) => p.seqNo == selStart);
      final eIdx = pts.indexWhere((p) => p.seqNo == selEnd);
      if (sIdx != -1 && eIdx != -1 && sIdx < eIdx) {
        return _SegmentSelectionView(
          startSeq: selStart,
          endSeq: selEnd,
          startIdx: sIdx,
          endIdx: eIdx,
          armedHandle: _armedHandle,
        );
      }
    }
    final firstWalk = _extractUnallocatedWalkingRuns(detail).firstOrNull;
    if (firstWalk != null) {
      final sIdx = pts.indexWhere((p) => p.seqNo == firstWalk.startSeq);
      final eIdx = pts.indexWhere((p) => p.seqNo == firstWalk.endSeq);
      if (sIdx != -1 && eIdx != -1 && sIdx < eIdx) {
        return _SegmentSelectionView(
          startSeq: firstWalk.startSeq,
          endSeq: firstWalk.endSeq,
          startIdx: sIdx,
          endIdx: eIdx,
          armedHandle: _armedHandle,
        );
      }
    }
    return _SegmentSelectionView(
      startSeq: pts.first.seqNo,
      endSeq: pts.last.seqNo,
      startIdx: 0,
      endIdx: pts.length - 1,
      armedHandle: _armedHandle,
    );
  }

  void _snapHandleToLatLng(
    String handle,
    LatLng target,
    DailyActivityDetail detail,
  ) {
    final resolved = _resolveSelection(detail);
    if (resolved == null) return;
    final pts = detail.trackPoints;
    final minIdx = handle == 'A' ? 0 : resolved.startIdx + 1;
    final maxIdx = handle == 'A' ? resolved.endIdx - 1 : pts.length - 1;
    if (minIdx > maxIdx) return;

    var bestIdx = minIdx;
    var bestScore = double.infinity;
    final cosLat = math.cos(target.latitude * math.pi / 180.0);
    for (var i = minIdx; i <= maxIdx; i++) {
      final dLat = pts[i].lat - target.latitude;
      final dLon = (pts[i].lon - target.longitude) * cosLat;
      final score = dLat * dLat + dLon * dLon;
      if (score < bestScore) {
        bestScore = score;
        bestIdx = i;
      }
    }

    final nextStart = handle == 'A' ? pts[bestIdx].seqNo : resolved.startSeq;
    final nextEnd = handle == 'B' ? pts[bestIdx].seqNo : resolved.endSeq;
    if (nextStart != _selectedStartSeq || nextEnd != _selectedEndSeq) {
      setState(() {
        _selectedStartSeq = nextStart;
        _selectedEndSeq = nextEnd;
      });
    }
  }

  void _onHandleTapped(String handle) {
    setState(() {
      _armedHandle = _armedHandle == handle ? null : handle;
    });
    if (_armedHandle != null) {
      EcoTopBannerOverlay.instance.showMessage(
        'Перетащите маркер $handle вдоль маршрута или коснитесь точки на карте',
      );
    }
  }

  void _onHandleDragStarted(String handle, LatLng initialLatLng) {
    _dragScreenOffset = _mapController.camera.latLngToScreenOffset(
      initialLatLng,
    );
    if (_armedHandle != handle) {
      setState(() => _armedHandle = handle);
    }
  }

  void _onHandleDragUpdated(
    String handle,
    Offset delta,
    DailyActivityDetail? detail,
  ) {
    final prev = _dragScreenOffset;
    if (prev == null || detail == null) return;
    final next = prev + delta;
    _dragScreenOffset = next;
    final latLng = _mapController.camera.screenOffsetToLatLng(next);
    _snapHandleToLatLng(handle, latLng, detail);
  }

  void _onHandleDragEnded() {
    _dragScreenOffset = null;
  }

  void _onRouteMapTapped(LatLng latLng, DailyActivityDetail? detail) {
    final handle = _armedHandle;
    if (handle == null || detail == null) return;
    _snapHandleToLatLng(handle, latLng, detail);
  }

  void _onPolylineHitChanged() {
    final hit = _segmentHitNotifier.value;
    final state = context.read<MapActivityBloc>().state;
    if (hit == null || state is! MapActivityReady || state.mode != .myRoutes) {
      return;
    }
    final hitIndex = hit.hitValues.firstOrNull;
    final detail = state.routeView.detail;
    if (hitIndex == null || detail == null) return;
    if (hitIndex == -1) {
      EcoTopBannerOverlay.instance.showMessage(
        'Участок на транспорте (высокая скорость без шагов) не может быть отмечен как пеший.',
      );
      return;
    }
    if (hitIndex == -2) {
      EcoTopBannerOverlay.instance.showMessage(
        'Движение в помещении · автоформула',
      );
      return;
    }
    if (hitIndex < 0) {
      final runs = _extractUnallocatedWalkingRuns(detail);
      final runIdx = -100 - hitIndex;
      final matched = (runIdx >= 0 && runIdx < runs.length)
          ? runs[runIdx]
          : null;
      if (matched != null) {
        setState(() {
          _selectedStartSeq = matched.startSeq;
          _selectedEndSeq = matched.endSeq;
          _armedHandle = null;
        });
      }
      unawaited(
        _openTransportSheet(
          state: state,
          initialRange: matched != null
              ? (startSeq: matched.startSeq, endSeq: matched.endSeq)
              : null,
        ),
      );
      return;
    }
    if (hitIndex < detail.allocations.length) {
      final alloc = detail.allocations[hitIndex];
      setState(() {
        _selectedStartSeq = alloc.startSeqNo;
        _selectedEndSeq = alloc.endSeqNo;
        _armedHandle = null;
      });
      unawaited(_openTransportSheet(state: state, existingAllocation: alloc));
    }
  }

  Future<void> _openTransportSheet({
    required MapActivityReady state,
    RouteSegmentAllocationItem? existingAllocation,
    ({int startSeq, int endSeq})? initialRange,
  }) async {
    final detail = state.routeView.detail;
    if (detail == null || detail.trackPoints.length < 2) {
      EcoTopBannerOverlay.instance.showMessage(
        'За выбранный день недостаточно GPS-точек для разметки участка.',
      );
      return;
    }
    final resolved = _resolveSelection(detail);
    final effectiveRange =
        initialRange ??
        (resolved != null
            ? (startSeq: resolved.startSeq, endSeq: resolved.endSeq)
            : null);
    final bloc = context.read<MapActivityBloc>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: EcoColors.surfacePrimary,
      clipBehavior: .antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: .vertical(top: .circular(28)),
      ),
      builder: (_) => BlocProvider<MapActivityBloc>.value(
        value: bloc,
        child: _TransportAllocationBottomSheet(
          detail: detail,
          presets: state.routeView.presets,
          userCarGPerKm: state.routeView.userCarGPerKm,
          existingAllocation: existingAllocation,
          initialRange: effectiveRange,
          onRangeChanged: (range) {
            if (!mounted) return;
            setState(() {
              _selectedStartSeq = range.startSeq;
              _selectedEndSeq = range.endSeq;
            });
          },
        ),
      ),
    );
  }

  Future<void> _openGpsIntervalPicker(MapActivityReady ready) async {
    final bloc = context.read<MapActivityBloc>();
    const options = [30, 60, 180, 300];
    final stage = EcoStageTheme.stageOf(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: EcoColors.surfacePrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: .vertical(top: .circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const .fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              const Text(
                'Интервал записи GPS',
                style: EcoTypography.titleMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: options
                    .map(
                      (sec) => EcoFilterChip(
                        label: MapActivityBloc.formatGpsInterval(sec),
                        selected: ready.routeView.gpsIntervalSeconds == sec,
                        selectedColor: stage.primary,
                        onTap: () {
                          Navigator.of(ctx).pop();
                          bloc.add(MapGpsIntervalChanged(sec));
                        },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  bloc.add(const MapGpsToggled());
                },
                child: const Text('Выключить запись GPS'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSuggestPointModal(MapActivityReady ready) async {
    final bloc = context.read<MapActivityBloc>();
    final center = _mapController.camera.center;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: EcoColors.surfacePrimary,
      clipBehavior: .antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: .vertical(top: .circular(28)),
      ),
      builder: (_) => BlocProvider<MapActivityBloc>.value(
        value: bloc,
        child: _SuggestWastePointSheet(
          initialCenter: center,
          tileCacheStore: _tileCacheStore,
          tileUrlTemplate: _effectiveTileUrl,
          fallbackTileUrl: widget.tileUrlTemplate == null
              ? _fallbackMapTileUrlTemplate
              : null,
        ),
      ),
    );
  }

  Future<void> _openExternalNavigator(WastePointDetail point) async {
    final title = Uri.encodeComponent(point.title);
    final candidates = [
      Uri.parse(
        'yandexmaps://maps.yandex.ru/?rtext=~${point.lat},${point.lon}&rtt=pd',
      ),
      Uri.parse(
        'dgis://2gis.ru/routeSearch/rsType/pedestrian/to/${point.lon},${point.lat}',
      ),
      Uri.parse(
        'geo:${point.lat},${point.lon}?q=${point.lat},${point.lon}($title)',
      ),
    ];
    for (final uri in candidates) {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: .externalApplication);
        return;
      }
    }
    EcoTopBannerOverlay.instance.showMessage(
      'Не найдено установленное приложение карт для построения маршрута.',
    );
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<MapActivityBloc, MapActivityState>(
        listenWhen: (prev, curr) =>
            prev is MapActivityReady &&
            curr is MapActivityReady &&
            prev.routeView.selectedDateIso != curr.routeView.selectedDateIso,
        listener: (_, _) => setState(_clearSegmentSelectionFields),
        child: BlocConsumer<MapActivityBloc, MapActivityState>(
          listenWhen: (prev, curr) {
            if (curr is! MapActivityReady) return false;
            if (prev is! MapActivityReady) return true;
            return prev.bannerError != curr.bannerError ||
                prev.feedbackMessage != curr.feedbackMessage ||
                prev.wasteView.selectedPoint != curr.wasteView.selectedPoint;
          },
          listener: (context, state) {
            if (state case final MapActivityReady ready) {
              if (ready.bannerError case final err?) {
                EcoErrorBannerPresenter.show(context, err);
                context.read<MapActivityBloc>().add(const MapFeedbackCleared());
              } else if (ready.feedbackMessage case final msg?) {
                EcoTopBannerOverlay.instance.showMessage(msg);
                context.read<MapActivityBloc>().add(const MapFeedbackCleared());
              }
            }
          },
          builder: (context, state) {
            final stage = EcoStageTheme.stageOf(context);
            return Scaffold(
              backgroundColor: EcoColors.canvas,
              body: switch (state) {
                MapActivityLoading() => Center(
                  child: CircularProgressIndicator(color: stage.primary),
                ),
                MapActivityReady() => _MapViewportStack(
                  ready: state,
                  mapController: _mapController,
                  tileCacheStore: _tileCacheStore,
                  tileUrlTemplate: _effectiveTileUrl,
                  fallbackTileUrl: widget.tileUrlTemplate == null
                      ? _fallbackMapTileUrlTemplate
                      : null,
                  segmentHitNotifier: _segmentHitNotifier,
                  currentZoom: _currentZoom,
                  selectedSegment: state.mode == .myRoutes
                      ? _resolveSelection(state.routeView.detail)
                      : null,
                  segmentCallbacks: _SegmentSelectionCallbacks(
                    onHandleTapped: _onHandleTapped,
                    onDragStarted: _onHandleDragStarted,
                    onDragUpdated: (handle, delta) => _onHandleDragUpdated(
                      handle,
                      delta,
                      state.routeView.detail,
                    ),
                    onDragEnded: _onHandleDragEnded,
                    onMapTapped: (latLng) =>
                        _onRouteMapTapped(latLng, state.routeView.detail),
                  ),
                  onOpenGpsInterval: () =>
                      unawaited(_openGpsIntervalPicker(state)),
                  onOpenTransportSheet: () =>
                      unawaited(_openTransportSheet(state: state)),
                  onOpenSuggestModal: () =>
                      unawaited(_openSuggestPointModal(state)),
                  onNavigatePoint: (pt) =>
                      unawaited(_openExternalNavigator(pt)),
                ),
              },
            );
          },
        ),
      );
}

final class const _SegmentSelectionView({
  required final int startSeq,
  required final int endSeq,
  required final int startIdx,
  required final int endIdx,
  final String? armedHandle,
});

final class const _SegmentSelectionCallbacks({
  required final ValueChanged<String> onHandleTapped,
  required final void Function(String handle, LatLng initialLatLng)
  onDragStarted,
  required final void Function(String handle, Offset delta) onDragUpdated,
  required final VoidCallback onDragEnded,
  required final ValueChanged<LatLng> onMapTapped,
});

final class const _MapViewportStack({
  required final MapActivityReady ready,
  required final MapController mapController,
  required final CacheStore tileCacheStore,
  required final String tileUrlTemplate,
  final String? fallbackTileUrl,
  required final LayerHitNotifier<int> segmentHitNotifier,
  required final double currentZoom,
  required final _SegmentSelectionView? selectedSegment,
  required final _SegmentSelectionCallbacks segmentCallbacks,
  required final VoidCallback onOpenGpsInterval,
  required final VoidCallback onOpenTransportSheet,
  required final VoidCallback onOpenSuggestModal,
  required final ValueChanged<WastePointDetail> onNavigatePoint,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final pos = ready.currentPosition;
    final initialCenter = pos != null
        ? LatLng(pos.lat, pos.lon)
        : const LatLng(58.6035, 49.6680);
    final selectedWaste = ready.wasteView.selectedPoint;

    return Stack(
      children: [
        RepaintBoundary(
          child: FlutterMap(
            mapController: mapController,
            options: MapOptions(
              initialCenter: initialCenter,
              minZoom: 3.0,
              maxZoom: 19.0,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onTap: (_, latLng) {
                if (ready.mode == .myRoutes) {
                  segmentCallbacks.onMapTapped(latLng);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: tileUrlTemplate,
                fallbackUrl: fallbackTileUrl,
                tileProvider: CachedTileProvider(
                  store: tileCacheStore,
                  headers: <String, String>{'User-Agent': _mapTileUserAgent},
                  maxStale: const Duration(days: 14),
                ),
              ),
              if (ready.mode == .myRoutes) ...[
                _RoutesPolylineLayer(
                  detail: ready.routeView.detail,
                  hitNotifier: segmentHitNotifier,
                  selectedSegment: selectedSegment,
                ),
                _RoutesBadgesMarkerLayer(
                  detail: ready.routeView.detail,
                  selectedSegment: selectedSegment,
                  segmentCallbacks: segmentCallbacks,
                ),
              ] else
                _WasteClusterMapLayer(
                  points: ready.wasteView.points,
                  currentZoom: currentZoom,
                ),
              if (pos != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: LatLng(pos.lat, pos.lon),
                      width: 22,
                      height: 22,
                      child: Semantics(
                        label: 'Моё местоположение',
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            color: EcoColors.info,
                            shape: .circle,
                            border: .fromBorderSide(
                              BorderSide(
                                color: EcoColors.surfacePrimary,
                                width: 3,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              Padding(
                padding: EdgeInsets.only(
                  left: 8,
                  right: 8,
                  bottom: 72 + MediaQuery.paddingOf(context).bottom,
                ),
                child: RichAttributionWidget(
                  alignment: AttributionAlignment.bottomLeft,
                  attributions: [
                    TextSourceAttribution(ready.wasteView.attributionBannerRu),
                  ],
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const .fromLTRB(16, 10, 16, 8),
                child: _TopModeToggleBar(
                  mode: ready.mode,
                  onModeSelected: (m) =>
                      context.read<MapActivityBloc>().add(MapModeToggled(m)),
                ),
              ),
              if (ready.mode == .myRoutes) ...[
                _RoutesSubHeaderControls(
                  routeView: ready.routeView,
                  onOpenGpsInterval: onOpenGpsInterval,
                ),
                if (ready.routeView.isLoading)
                  LinearProgressIndicator(
                    minHeight: 2,
                    color: EcoStageTheme.stageOf(context).primary,
                    backgroundColor: EcoColors.surfaceMuted,
                  ),
              ] else
                _FractionFilterBar(
                  activeFilters: ready.wasteView.activeFilters,
                  isLoading: ready.wasteView.isLoadingPoints,
                ),
            ],
          ),
        ),
        if (ready.mode == .myRoutes)
          Positioned(
            left: 16,
            right: 16,
            bottom: 108,
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                if (ready.showGroupBRouteFeedback) ...[
                  _GroupBRouteImpactCard(
                    savedCo2Grams: ready.lastAnnotatedCo2Grams ?? 0,
                    onGoHome: () => context.go('/home'),
                    onDismiss: () => context.read<MapActivityBloc>().add(
                      const MapGroupBFeedbackDismissed(),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                _RoutesBottomOverlayCard(
                  routeView: ready.routeView,
                  selectedSegment: selectedSegment,
                  onOpenTransportSheet: onOpenTransportSheet,
                ),
              ],
            ),
          )
        else ...[
          if (ready.wasteView.points.isEmpty &&
              !ready.wasteView.isLoadingPoints)
            Positioned(
              left: 16,
              right: 16,
              bottom: 176,
              child: _EmptyWastePointsPill(
                onResetFilters: () => context.read<MapActivityBloc>().add(
                  const MapFractionToggled(null),
                ),
              ),
            ),
          Positioned(
            right: 16,
            bottom: 112,
            child: Column(
              crossAxisAlignment: .end,
              children: [
                Semantics(
                  button: true,
                  label: 'Моё местоположение',
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: EcoColors.surfacePrimary,
                      shape: .circle,
                      border: .fromBorderSide(
                        BorderSide(color: EcoColors.borderHairline),
                      ),
                    ),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        tooltip: 'Моё местоположение',
                        onPressed: () {
                          context.read<MapActivityBloc>().add(
                            const MapLocateMeRequested(),
                          );
                          if (pos != null) {
                            mapController.move(LatLng(pos.lat, pos.lon), 15.0);
                          }
                        },
                        icon: const Icon(
                          PhosphorIconsRegular.crosshair,
                          size: 22,
                          color: EcoColors.inkPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: onOpenSuggestModal,
                  icon: const Icon(PhosphorIconsRegular.plus, size: 18),
                  label: const Text('Предложить точку'),
                ),
              ],
            ),
          ),
        ],
        if (selectedWaste != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _WastePointDetailSheet(
              point: selectedWaste,
              isSubmitting: ready.isSubmitting,
              onClose: () => context.read<MapActivityBloc>().add(
                const MapWastePointClosed(),
              ),
              onNavigate: () => onNavigatePoint(selectedWaste),
            ),
          ),
      ],
    );
  }
}

List<({int startSeq, int endSeq, List<LatLng> points})>
_extractUnallocatedWalkingRuns(DailyActivityDetail detail) {
  final pts = detail.trackPoints;
  final runs = <({int startSeq, int endSeq, List<LatLng> points})>[];
  var i = 0;
  while (i < pts.length) {
    final p = pts[i];
    final isAllocated = detail.allocations.any(
      (a) => p.seqNo > a.startSeqNo && p.seqNo <= a.endSeqNo,
    );
    if (p.motionClass == .walking && !isAllocated) {
      final hasContiguousPrev = i > 0 && p.seqNo == pts[i - 1].seqNo + 1;
      final startIdx = hasContiguousPrev ? i - 1 : i;
      var endIdx = i;
      while (endIdx + 1 < pts.length) {
        final next = pts[endIdx + 1];
        final isContiguous = next.seqNo == pts[endIdx].seqNo + 1;
        final nextAllocated = detail.allocations.any(
          (a) => next.seqNo > a.startSeqNo && next.seqNo <= a.endSeqNo,
        );
        if (isContiguous && next.motionClass == .walking && !nextAllocated) {
          endIdx++;
        } else {
          break;
        }
      }
      final rawCoords = <LatLng>[
        for (var k = startIdx; k <= endIdx; k++) LatLng(pts[k].lat, pts[k].lon),
      ];
      if (rawCoords.length >= 2) {
        final simplified = rawCoords.length > 2000
            ? PolylineSimplifier.simplifyRdp(rawCoords)
            : rawCoords;
        runs.add((
          startSeq: pts[startIdx].seqNo,
          endSeq: pts[endIdx].seqNo,
          points: simplified,
        ));
      }
      i = endIdx + 1;
    } else {
      i++;
    }
  }
  return runs;
}

List<List<LatLng>> _extractContiguousMotionRuns(
  DailyActivityDetail detail,
  TrackPointMotionClass motionClass, {
  bool includeAnchorPrev = false,
}) {
  final pts = detail.trackPoints;
  final runs = <List<LatLng>>[];
  var i = 0;
  while (i < pts.length) {
    if (pts[i].motionClass == motionClass) {
      final hasContiguousPrev =
          includeAnchorPrev && i > 0 && pts[i].seqNo == pts[i - 1].seqNo + 1;
      final startIdx = hasContiguousPrev ? i - 1 : i;
      var endIdx = i;
      while (endIdx + 1 < pts.length &&
          pts[endIdx + 1].seqNo == pts[endIdx].seqNo + 1 &&
          pts[endIdx + 1].motionClass == motionClass) {
        endIdx++;
      }
      final rawCoords = <LatLng>[
        for (var k = startIdx; k <= endIdx; k++) LatLng(pts[k].lat, pts[k].lon),
      ];
      final simplified = rawCoords.length > 2000
          ? PolylineSimplifier.simplifyRdp(rawCoords)
          : rawCoords;
      runs.add(simplified);
      i = endIdx + 1;
    } else {
      i++;
    }
  }
  return runs;
}

final class const _RoutesPolylineLayer({
  required final DailyActivityDetail? detail,
  required final LayerHitNotifier<int> hitNotifier,
  final _SegmentSelectionView? selectedSegment,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final currentDetail = detail;
    if (currentDetail == null || currentDetail.trackPoints.isEmpty) {
      return const SizedBox.shrink();
    }
    final polylines = <Polyline<int>>[];
    final walkingRuns = _extractUnallocatedWalkingRuns(currentDetail);
    for (var i = 0; i < walkingRuns.length; i++) {
      polylines.add(
        Polyline<int>(
          points: walkingRuns[i].points,
          color: EcoColors.inkPrimary,
          strokeWidth: 4.5,
          pattern: StrokePattern.dashed(segments: const [10, 6]),
          hitValue: -100 - i,
        ),
      );
    }
    final indoorRuns = _extractContiguousMotionRuns(
      currentDetail,
      .indoorPacing,
    );
    for (final run in indoorRuns) {
      if (run.length >= 2) {
        polylines.add(
          Polyline<int>(
            points: run,
            color: EcoColors.inkSecondary,
            strokeWidth: 3.0,
            pattern: const StrokePattern.dotted(),
            hitValue: -2,
          ),
        );
      }
    }
    final vehicleRuns = _extractContiguousMotionRuns(
      currentDetail,
      .vehicleSuspected,
      includeAnchorPrev: true,
    );
    for (final run in vehicleRuns) {
      if (run.length >= 2) {
        polylines.add(
          Polyline<int>(
            points: run,
            color: EcoColors.fillDisabled,
            strokeWidth: 2.5,
            hitValue: -1,
          ),
        );
      }
    }
    final stage = EcoStageTheme.stageOf(context);
    for (var i = 0; i < currentDetail.allocations.length; i++) {
      final alloc = currentDetail.allocations[i];
      final rawCoords = alloc.coordinates
          .map((c) => LatLng(c.lat, c.lon))
          .toList();
      final coords = _simplifyLargeCoords(rawCoords);
      if (coords.length >= 2) {
        polylines.add(
          Polyline<int>(
            points: coords,
            color: _transportColorForMode(alloc.replacedTransportMode),
            strokeWidth: 6.5,
            borderColor: EcoColors.surfacePrimary,
            borderStrokeWidth: 2.0,
            hitValue: i,
          ),
        );
      }
    }
    final selection = selectedSegment;
    if (selection != null) {
      final pts = currentDetail.trackPoints;
      final rawSelected = <LatLng>[
        for (var k = selection.startIdx; k <= selection.endIdx; k++)
          LatLng(pts[k].lat, pts[k].lon),
      ];
      final selectedCoords = _simplifyLargeCoords(rawSelected);
      if (selectedCoords.length >= 2) {
        polylines.add(
          Polyline<int>(
            points: selectedCoords,
            color: stage.primary.withValues(alpha: 0.28),
            strokeWidth: 11.0,
          ),
        );
      }
    }
    return PolylineLayer<int>(polylines: polylines, hitNotifier: hitNotifier);
  }

  static List<LatLng> _simplifyLargeCoords(List<LatLng> coords) =>
      coords.length > 2000 ? PolylineSimplifier.simplifyRdp(coords) : coords;
}

final class const _RoutesBadgesMarkerLayer({
  required final DailyActivityDetail? detail,
  required final _SegmentSelectionView? selectedSegment,
  required final _SegmentSelectionCallbacks segmentCallbacks,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final currentDetail = detail;
    if (currentDetail == null) {
      return const SizedBox.shrink();
    }
    final markers = <Marker>[];
    final indoorRuns = _extractContiguousMotionRuns(
      currentDetail,
      .indoorPacing,
    );
    for (final run in indoorRuns) {
      final anchor = run[run.length ~/ 2];
      markers.add(
        Marker(
          point: anchor,
          width: 48,
          height: 48,
          child: Semantics(
            button: true,
            label: 'Движение в помещении · автоформула',
            child: Tooltip(
              message: 'Движение в помещении · автоформула',
              child: GestureDetector(
                behavior: .opaque,
                onTap: () => EcoTopBannerOverlay.instance.showMessage(
                  'Движение в помещении · автоформула',
                ),
                child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: EcoColors.inkSecondary,
                          shape: .circle,
                          border: .fromBorderSide(
                            BorderSide(
                              color: EcoColors.surfacePrimary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    for (final alloc in currentDetail.allocations) {
      final coords = alloc.coordinates
          .map((c) => LatLng(c.lat, c.lon))
          .toList();
      if (coords.length >= 2) {
        final modeColor = _transportColorForMode(alloc.replacedTransportMode);
        final modeIcon = _transportIconForMode(alloc.replacedTransportMode);
        final co2Label = EcoFormatters.formatCo2GramsShort(alloc.co2SavedGrams);
        markers.add(
          Marker(
            point: coords[coords.length ~/ 2],
            width: 176,
            height: 30,
            child: Semantics(
              label:
                  'Вместо ${alloc.replacedTransportMode.shortLabelRu.toLowerCase()}, экономия $co2Label CO₂',
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: modeColor,
                    borderRadius: const .all(.circular(999)),
                    border: const .fromBorderSide(
                      BorderSide(color: EcoColors.surfacePrimary, width: 1.5),
                    ),
                  ),
                  child: Padding(
                    padding: const .symmetric(horizontal: 9, vertical: 4),
                    child: Row(
                      mainAxisSize: .min,
                      children: [
                        Icon(
                          modeIcon,
                          size: 13,
                          color: EcoColors.surfacePrimary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Вместо ${alloc.replacedTransportMode.shortLabelRu.toLowerCase()} · −$co2Label',
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: EcoTypography.labelSmall.copyWith(
                              color: EcoColors.surfacePrimary,
                              fontSize: 10.5,
                              fontWeight: .w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    final selection = selectedSegment;
    if (selection != null && currentDetail.trackPoints.length >= 2) {
      final startPt = currentDetail.trackPoints[selection.startIdx];
      final endPt = currentDetail.trackPoints[selection.endIdx];
      final startLatLng = LatLng(startPt.lat, startPt.lon);
      final endLatLng = LatLng(endPt.lat, endPt.lon);
      markers
        ..add(
          Marker(
            point: startLatLng,
            width: 48,
            height: 48,
            child: _SegmentBoundaryHandle(
              label: 'A',
              isPrimaryFill: true,
              isArmed: selection.armedHandle == 'A',
              onTap: () => segmentCallbacks.onHandleTapped('A'),
              onPanStart: (_) =>
                  segmentCallbacks.onDragStarted('A', startLatLng),
              onPanUpdate: (d) => segmentCallbacks.onDragUpdated('A', d.delta),
              onPanEnd: (_) => segmentCallbacks.onDragEnded(),
            ),
          ),
        )
        ..add(
          Marker(
            point: endLatLng,
            width: 48,
            height: 48,
            child: _SegmentBoundaryHandle(
              label: 'B',
              isPrimaryFill: false,
              isArmed: selection.armedHandle == 'B',
              onTap: () => segmentCallbacks.onHandleTapped('B'),
              onPanStart: (_) => segmentCallbacks.onDragStarted('B', endLatLng),
              onPanUpdate: (d) => segmentCallbacks.onDragUpdated('B', d.delta),
              onPanEnd: (_) => segmentCallbacks.onDragEnded(),
            ),
          ),
        );
    }
    if (markers.isEmpty) {
      return const SizedBox.shrink();
    }
    return MarkerLayer(markers: markers);
  }
}

final class const _SegmentBoundaryHandle({
  required final String label,
  required final bool isPrimaryFill,
  required final bool isArmed,
  required final VoidCallback onTap,
  required final GestureDragStartCallback onPanStart,
  required final GestureDragUpdateCallback onPanUpdate,
  required final GestureDragEndCallback onPanEnd,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final bgColor = isPrimaryFill ? stage.primary : EcoColors.surfacePrimary;
    final fgColor = isPrimaryFill ? EcoColors.surfacePrimary : stage.primary;
    final borderColor = isPrimaryFill
        ? EcoColors.surfacePrimary
        : stage.primary;
    return Semantics(
      button: true,
      label: 'Граница участка $label',
      child: GestureDetector(
        behavior: .opaque,
        onTap: onTap,
        onPanStart: onPanStart,
        onPanUpdate: onPanUpdate,
        onPanEnd: onPanEnd,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bgColor,
              shape: .circle,
              border: .fromBorderSide(
                BorderSide(color: borderColor, width: isArmed ? 3.0 : 2.0),
              ),
            ),
            child: SizedBox(
              width: isArmed ? 32 : 28,
              height: isArmed ? 32 : 28,
              child: Center(
                child: Text(
                  label,
                  style: EcoTypography.labelSmall.copyWith(
                    color: fgColor,
                    fontWeight: .w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _WasteClusterMapLayer({
  required final List<WastePointMapItem> points,
  required final double currentZoom,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final markers = points
        .map(
          (pt) => Marker(
            point: LatLng(pt.lat, pt.lon),
            width: 48,
            height: 48,
            child: _WastePinMarker(
              isUnverified: pt.status == .unverified || pt.trustScore < 50.0,
              isInactive:
                  pt.status == .temporarilyClosed || pt.status == .removed,
              onTap: () => context.read<MapActivityBloc>().add(
                MapWastePointTapped(pt.id),
              ),
            ),
          ),
        )
        .toList();

    final radius = currentZoom <= 12 ? 80 : 45;
    return MarkerClusterLayerWidget(
      options: MarkerClusterLayerOptions(
        maxClusterRadius: radius,
        maxZoom: 19.0,
        size: const Size(48, 48),
        spiderfyCircleRadius: 56,
        spiderfySpiralDistanceMultiplier: 2,
        showPolygon: false,
        markerChildBehavior: true,
        markers: markers,
        builder: (context, clusterMarkers) => DecoratedBox(
          decoration: const BoxDecoration(
            color: EcoColors.inkPrimary,
            shape: .circle,
            border: .fromBorderSide(
              BorderSide(color: EcoColors.surfacePrimary, width: 2),
            ),
          ),
          child: Center(
            child: Text(
              EcoFormatters.formatInt(clusterMarkers.length),
              style: EcoTypography.labelSmall.copyWith(
                color: EcoColors.surfacePrimary,
                fontWeight: .w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _WastePinMarker({
  required final bool isUnverified,
  final bool isInactive = false,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    final accentColor = isInactive
        ? EcoColors.inkTertiary
        : (isUnverified ? EcoColors.warning : stage.primary);
    final fillColor = isInactive
        ? EcoColors.surfaceMuted
        : (isUnverified ? EcoColors.warningTint : EcoColors.surfacePrimary);
    return Semantics(
      button: true,
      label: isInactive
          ? 'Пункт приёма вторсырья (неактивен)'
          : (isUnverified
                ? 'Пункт приёма вторсырья (требует проверки)'
                : 'Пункт приёма вторсырья'),
      child: GestureDetector(
        behavior: .opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: isUnverified
                ? CustomPaint(
                    painter: _DashedCircleBorderPainter(color: accentColor),
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: fillColor,
                          shape: .circle,
                        ),
                        child: Icon(
                          PhosphorIconsRegular.recycle,
                          size: 19,
                          color: accentColor,
                        ),
                      ),
                    ),
                  )
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: fillColor,
                      shape: .circle,
                      border: .fromBorderSide(
                        BorderSide(color: accentColor, width: 2),
                      ),
                    ),
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: Icon(
                        PhosphorIconsRegular.recycle,
                        size: 19,
                        color: accentColor,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

final class const _DashedCircleBorderPainter({required final Color color})
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(size.width, size.height) / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 2.0;
    const dashCount = 12;
    const step = (math.pi * 2) / dashCount;
    const sweep = step * 0.58;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * step, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCircleBorderPainter oldDelegate) =>
      oldDelegate.color != color;
}

final class const _TopModeToggleBar({
  required final MapScreenMode mode,
  required final ValueChanged<MapScreenMode> onModeSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => EcoSegmentedControl<MapScreenMode>(
    options: const [
      EcoSegmentOption(value: .myRoutes, label: 'Мои маршруты'),
      EcoSegmentOption(value: .recyclingMap, label: 'Пункты РСО'),
    ],
    selected: mode,
    onChanged: onModeSelected,
  );
}

final class const _RoutesSubHeaderControls({
  required final MapRouteViewState routeView,
  required final VoidCallback onOpenGpsInterval,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayIso = _fmtDate(now);
    final yesterdayIso = _fmtDate(now.subtract(const Duration(days: 1)));
    final bloc = context.read<MapActivityBloc>();
    final stage = EcoStageTheme.stageOf(context);

    return Padding(
      padding: const .symmetric(horizontal: 16),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                EcoFilterChip(
                  label: 'Сегодня',
                  selected: routeView.selectedDateIso == todayIso,
                  onTap: () => bloc.add(MapDateSelected(todayIso)),
                ),
                EcoFilterChip(
                  label: 'Вчера',
                  selected: routeView.selectedDateIso == yesterdayIso,
                  onTap: () => bloc.add(MapDateSelected(yesterdayIso)),
                ),
              ],
            ),
            Semantics(
              button: true,
              label: routeView.isGpsEnabled
                  ? 'Запись GPS включена, интервал ${MapActivityBloc.formatGpsInterval(routeView.gpsIntervalSeconds)}'
                  : 'Запись GPS выключена, нажать для включения',
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: routeView.isGpsEnabled
                          ? onOpenGpsInterval
                          : () => bloc.add(const MapGpsToggled()),
                      borderRadius: const .all(.circular(999)),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: EcoColors.surfacePrimary,
                          borderRadius: .all(.circular(999)),
                          border: .fromBorderSide(
                            BorderSide(color: EcoColors.borderHairline),
                          ),
                        ),
                        child: Padding(
                          padding: const .symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: .min,
                            children: [
                              SizedBox(
                                width: 8,
                                height: 8,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: routeView.isGpsEnabled
                                        ? stage.primary
                                        : EcoColors.inkTertiary,
                                    shape: .circle,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                routeView.isGpsEnabled
                                    ? 'GPS (${MapActivityBloc.formatGpsInterval(routeView.gpsIntervalSeconds)})'
                                    : 'GPS выкл.',
                                style: EcoTypography.caption.copyWith(
                                  color: EcoColors.inkPrimary,
                                  fontWeight: .w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _fmtDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}

final class const _FractionFilterBar({
  required final Set<WasteFractionCode> activeFilters,
  required final bool isLoading,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final bloc = context.read<MapActivityBloc>();
    return Column(
      mainAxisSize: .min,
      children: [
        SizedBox(
          height: 50,
          child: ListView(
            scrollDirection: .horizontal,
            padding: const .symmetric(horizontal: 16),
            children: [
              Padding(
                padding: const .only(right: 6),
                child: EcoFilterChip(
                  label: 'Все',
                  selected: activeFilters.isEmpty,
                  onTap: () => bloc.add(const MapFractionToggled(null)),
                ),
              ),
              for (final fraction in WasteFractionCode.values)
                Padding(
                  padding: const .only(right: 6),
                  child: EcoFilterChip(
                    label: fraction.labelRu,
                    selected: activeFilters.contains(fraction),
                    onTap: () => bloc.add(MapFractionToggled(fraction)),
                  ),
                ),
            ],
          ),
        ),
        if (isLoading)
          Padding(
            padding: const .only(top: 4),
            child: Semantics(
              liveRegion: true,
              label: 'Загрузка пунктов РСО',
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  color: EcoColors.surfacePrimary,
                  borderRadius: .all(.circular(999)),
                  border: .fromBorderSide(
                    BorderSide(color: EcoColors.borderHairline),
                  ),
                ),
                child: Padding(
                  padding: .symmetric(horizontal: 12, vertical: 4),
                  child: Text(
                    'Загрузка пунктов РСО...',
                    style: EcoTypography.labelSmall,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

final class const _RoutesBottomOverlayCard({
  required final MapRouteViewState routeView,
  required final _SegmentSelectionView? selectedSegment,
  required final VoidCallback onOpenTransportSheet,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final bloc = context.read<MapActivityBloc>();
    final detail = routeView.detail;

    if (routeView.isLoading && detail == null) {
      return const DecoratedBox(
        decoration: BoxDecoration(
          color: EcoColors.surfacePrimary,
          borderRadius: .all(.circular(16)),
          border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
        ),
        child: Padding(
          padding: .all(16),
          child: Row(
            children: [
              EcoShimmerBox(
                width: 24,
                height: 24,
                borderRadius: .all(.circular(999)),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Загружаем маршрут за день...',
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: EcoTypography.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!routeView.isGpsEnabled &&
        (detail == null || detail.trackPoints.isEmpty)) {
      return DecoratedBox(
        decoration: const BoxDecoration(
          color: EcoColors.surfacePrimary,
          borderRadius: .all(.circular(16)),
          border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
        ),
        child: Padding(
          padding: const .all(16),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              const Text(
                'Геолокация маршрутов выключена',
                style: EcoTypography.titleMedium,
              ),
              const SizedBox(height: 6),
              const Text(
                'Сейчас эковклад рассчитывается автоматически по шагам. Включите запись маршрута, чтобы отмечать реальные пешие участки на карте и получать точный расчёт.',
                style: EcoTypography.labelSmall,
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => bloc.add(const MapGpsToggled()),
                child: const Text('Включить запись GPS-маршрута'),
              ),
            ],
          ),
        ),
      );
    }

    final ptsCount = detail?.trackPoints.length ?? 0;
    final totalCo2 = detail?.summary.totalCo2SavedGrams ?? 0;
    final totalDistanceM = detail?.summary.totalStepDistanceM ?? 0.0;
    final sel = selectedSegment;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: .all(.circular(16)),
        border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
      ),
      child: Padding(
        padding: const .all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(
                    ptsCount == 0
                        ? 'Маршрут за день ещё не записан'
                        : '${EcoFormatters.formatInt(ptsCount)}\u00A0точек · ${EcoFormatters.formatDistanceMeters(totalDistanceM)}',
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: EcoTypography.bodyStrong,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sel != null
                        ? 'Экономия ${EcoFormatters.formatCo2Grams(totalCo2)} · выбран участок'
                        : 'Экономия ${EcoFormatters.formatCo2Grams(totalCo2)}',
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: EcoTypography.labelSmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton(
              onPressed: ptsCount >= 2 ? onOpenTransportSheet : null,
              child: const Text('Указать транспорт'),
            ),
          ],
        ),
      ),
    );
  }
}

final class const _EmptyWastePointsPill({
  required final VoidCallback onResetFilters,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: EcoColors.surfacePrimary,
      borderRadius: .all(.circular(16)),
      border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
    ),
    child: Padding(
      padding: const .symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'В этой области карты пункты РСО не найдены',
              style: EcoTypography.labelSmall,
            ),
          ),
          TextButton(
            onPressed: onResetFilters,
            child: const Text('Сбросить фильтры'),
          ),
        ],
      ),
    ),
  );
}

final class const _GroupBRouteImpactCard({
  required final int savedCo2Grams,
  required final VoidCallback onGoHome,
  required final VoidCallback onDismiss,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final stage = EcoStageTheme.stageOf(context);
    return Container(
      key: const ValueKey('map_group_b_impact_card'),
      padding: const .fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: EcoColors.surfacePrimary,
        borderRadius: const .all(.circular(18)),
        border: Border.all(color: stage.primary.withValues(alpha: 0.45)),
        boxShadow: [
          BoxShadow(
            color: stage.primary.withValues(alpha: 0.1),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: stage.softTint, shape: .circle),
            child: Icon(PhosphorIconsFill.leaf, size: 20, color: stage.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                Text(
                  'Сэкономлено ${EcoFormatters.formatCo2Grams(savedCo2Grams)}',
                  style: EcoTypography.bodyStrong.copyWith(
                    color: EcoColors.inkPrimary,
                  ),
                ),
                Text(
                  'Лисёнок засчитал ваш маршрут',
                  style: EcoTypography.caption.copyWith(
                    color: EcoColors.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onGoHome,
            child: Text(
              'К зверьку',
              style: EcoTypography.caption.copyWith(
                color: stage.primary,
                fontWeight: .w600,
              ),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            tooltip: 'Скрыть',
            icon: const Icon(
              PhosphorIconsRegular.x,
              size: 16,
              color: EcoColors.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

final class const _TransportAllocationBottomSheet({
  required final DailyActivityDetail detail,
  required final List<TransportPresetItem> presets,
  required final double userCarGPerKm,
  final RouteSegmentAllocationItem? existingAllocation,
  final ({int startSeq, int endSeq})? initialRange,
  final ValueChanged<({int startSeq, int endSeq})>? onRangeChanged,
}) extends StatefulWidget {
  @override
  State<_TransportAllocationBottomSheet> createState() =>
      _TransportAllocationBottomSheetState();
}

final class _TransportAllocationBottomSheetState()
    extends State<_TransportAllocationBottomSheet> {
  late int _startIndex;
  late int _endIndex;
  late TransportModeCode _selectedMode;
  bool _showCarPresets = false;

  int get _startSeq => widget.detail.trackPoints[_startIndex].seqNo;
  int get _endSeq => widget.detail.trackPoints[_endIndex].seqNo;

  @override
  void initState() {
    super.initState();
    final pts = widget.detail.trackPoints;
    final targetStart =
        widget.existingAllocation?.startSeqNo ??
        widget.initialRange?.startSeq ??
        pts.first.seqNo;
    final targetEnd =
        widget.existingAllocation?.endSeqNo ??
        widget.initialRange?.endSeq ??
        pts.last.seqNo;
    final startIdx = pts.indexWhere((p) => p.seqNo >= targetStart);
    final endIdx = pts.lastIndexWhere((p) => p.seqNo <= targetEnd);
    _startIndex = (startIdx == -1 ? 0 : startIdx).clamp(0, pts.length - 2);
    _endIndex = (endIdx == -1 ? pts.length - 1 : endIdx).clamp(
      _startIndex + 1,
      pts.length - 1,
    );
    _selectedMode = widget.existingAllocation?.replacedTransportMode ?? .bus;
    _showCarPresets =
        _selectedMode == .carCompact ||
        _selectedMode == .carSedan ||
        _selectedMode == .carSuv ||
        _selectedMode == .carEv;
  }

  double _rateForMode(TransportModeCode mode) {
    if (mode == .personalCar) {
      return widget.userCarGPerKm / 1000.0;
    }
    for (final p in widget.presets) {
      if (p.modeCode == mode) {
        return p.co2GramsPerMeter;
      }
    }
    return mode.defaultCo2GramsPerMeter;
  }

  void _onRangeChanged(RangeValues values) {
    final maxIdx = widget.detail.trackPoints.length - 1;
    var nextStart = values.start.round().clamp(0, maxIdx - 1);
    var nextEnd = values.end.round().clamp(1, maxIdx);
    if (nextStart >= nextEnd) {
      if (nextStart != _startIndex) {
        nextStart = nextEnd - 1;
      } else {
        nextEnd = nextStart + 1;
      }
    }
    setState(() {
      _startIndex = nextStart;
      _endIndex = nextEnd;
    });
    widget.onRangeChanged?.call((startSeq: _startSeq, endSeq: _endSeq));
  }

  List<RouteSegmentAllocationInput> _buildAllocationPayload() {
    final existing = widget.existingAllocation;
    final start = _startSeq;
    final end = _endSeq;
    final preserved = <RouteSegmentAllocationInput>[
      for (final item in widget.detail.allocations)
        if (item.id != existing?.id &&
            (item.endSeqNo <= start || item.startSeqNo >= end))
          RouteSegmentAllocationInput(
            idempotencyKey: item.idempotencyKey,
            startSeqNo: item.startSeqNo,
            endSeqNo: item.endSeqNo,
            replacedTransportMode: item.replacedTransportMode,
          ),
      RouteSegmentAllocationInput(
        idempotencyKey: UuidV7.generate(),
        startSeqNo: start,
        endSeqNo: end,
        replacedTransportMode: _selectedMode,
      ),
    ]..sort((a, b) => a.startSeqNo.compareTo(b.startSeqNo));
    return preserved;
  }

  @override
  Widget build(BuildContext context) {
    final pts = widget.detail.trackPoints;
    final start = _startSeq;
    final end = _endSeq;
    final intervalPts = pts
        .where((p) => p.seqNo > start && p.seqNo <= end)
        .toList();
    final rawDistM = intervalPts.fold<double>(
      0.0,
      (acc, p) => acc + p.deltaDistanceM,
    );
    final distM = Co2Math.roundHalfUpDecimals(rawDistM, 2);
    final steps = intervalPts.fold<int>(0, (acc, p) => acc + p.deltaSteps);
    final hasVehicleMotion = intervalPts.any(
      (p) => p.motionClass == .vehicleSuspected,
    );
    final exactCo2 = Co2Math.computeSegmentCo2Grams(
      distM,
      _rateForMode(_selectedMode),
    );
    final autoFallbackCo2 = Co2Math.computeAutoDefaultCo2Grams(distM);
    final deltaCo2 = exactCo2 - autoFallbackCo2;
    final rateGPerKm = (_rateForMode(_selectedMode) * 1000.0).round();
    final deltaLabel = deltaCo2 >= 0
        ? '+${EcoFormatters.formatCo2GramsShort(deltaCo2)}'
        : EcoFormatters.formatCo2GramsShort(deltaCo2);
    final bloc = context.read<MapActivityBloc>();
    final existing = widget.existingAllocation;

    final stage = EcoStageTheme.stageOf(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.44,
      minChildSize: 0.32,
      maxChildSize: 0.78,
      snap: true,
      snapSizes: const [0.44],
      builder: (sheetContext, scrollController) => SingleChildScrollView(
        controller: scrollController,
        padding: EdgeInsets.fromLTRB(
          20,
          10,
          20,
          MediaQuery.paddingOf(sheetContext).bottom + 96,
        ),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            const Center(
              child: SizedBox(
                width: 36,
                height: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: EcoColors.borderMuted,
                    borderRadius: .all(.circular(999)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Участок маршрута: ${EcoFormatters.formatDistanceMeters(distM)} (${EcoFormatters.formatStepsLabel(steps)})',
              style: EcoTypography.titleMedium,
            ),
            if (pts.length > 2) ...[
              const SizedBox(height: 8),
              Text(
                'Границы участка: точки ${EcoFormatters.formatInt(start)} – ${EcoFormatters.formatInt(end)}',
                style: EcoTypography.labelSmall,
              ),
              RangeSlider(
                values: RangeValues(
                  _startIndex.toDouble(),
                  _endIndex.toDouble(),
                ),
                max: (pts.length - 1).toDouble(),
                divisions: pts.length - 1,
                activeColor: stage.primary,
                inactiveColor: EcoColors.inkTertiary,
                labels: RangeLabels('$start', '$end'),
                semanticFormatterCallback: (v) => 'Точка ${v.round()}',
                onChanged: _onRangeChanged,
              ),
            ],
            if (hasVehicleMotion) ...[
              const SizedBox(height: 4),
              Text(
                'Выбранный интервал включает участок транспорта без шагов — сдвиньте границы на пеший отрезок.',
                style: EcoTypography.labelSmall.copyWith(
                  color: EcoColors.warning,
                  fontWeight: .w700,
                ),
              ),
            ],
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: .horizontal,
              child: Row(
                children: [
                  _TransportChipItem(
                    label: 'Автобус',
                    selected: _selectedMode == .bus,
                    selectedColor: EcoColors.transportBus,
                    onSelected: () => setState(() {
                      _showCarPresets = false;
                      _selectedMode = .bus;
                    }),
                  ),
                  const SizedBox(width: 8),
                  _TransportChipItem(
                    label: 'Метро',
                    selected: _selectedMode == .metro,
                    selectedColor: EcoColors.transportRail,
                    onSelected: () => setState(() {
                      _showCarPresets = false;
                      _selectedMode = .metro;
                    }),
                  ),
                  const SizedBox(width: 8),
                  _TransportChipItem(
                    label: 'Трамвай',
                    selected: _selectedMode == .tram,
                    selectedColor: EcoColors.transportRail,
                    onSelected: () => setState(() {
                      _showCarPresets = false;
                      _selectedMode = .tram;
                    }),
                  ),
                  const SizedBox(width: 8),
                  _TransportChipItem(
                    label: 'Мой авто',
                    selected: _selectedMode == .personalCar,
                    selectedColor: EcoColors.transportPersonalCar,
                    onSelected: () => setState(() {
                      _showCarPresets = false;
                      _selectedMode = .personalCar;
                    }),
                  ),
                  const SizedBox(width: 8),
                  EcoFilterChip(
                    label: 'Авто',
                    selected: _showCarPresets,
                    selectedColor: EcoColors.transportAverageCar,
                    onTap: () => setState(() {
                      _showCarPresets = !_showCarPresets;
                      if (_showCarPresets) _selectedMode = .carSedan;
                    }),
                  ),
                ],
              ),
            ),
            if (_showCarPresets) ...[
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: .horizontal,
                child: Row(
                  children: [
                    _TransportChipItem(
                      label: 'Компакт',
                      selected: _selectedMode == .carCompact,
                      selectedColor: EcoColors.transportAverageCar,
                      onSelected: () =>
                          setState(() => _selectedMode = .carCompact),
                    ),
                    const SizedBox(width: 8),
                    _TransportChipItem(
                      label: 'Седан',
                      selected: _selectedMode == .carSedan,
                      selectedColor: EcoColors.transportAverageCar,
                      onSelected: () =>
                          setState(() => _selectedMode = .carSedan),
                    ),
                    const SizedBox(width: 8),
                    _TransportChipItem(
                      label: 'Кроссовер',
                      selected: _selectedMode == .carSuv,
                      selectedColor: EcoColors.transportAverageCar,
                      onSelected: () => setState(() => _selectedMode = .carSuv),
                    ),
                    const SizedBox(width: 8),
                    _TransportChipItem(
                      label: 'Электро',
                      selected: _selectedMode == .carEv,
                      selectedColor: EcoColors.transportEvBike,
                      onSelected: () => setState(() => _selectedMode = .carEv),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            DecoratedBox(
              decoration: BoxDecoration(
                color: stage.softTint,
                borderRadius: const .all(.circular(12)),
                border: const .fromBorderSide(
                  BorderSide(color: EcoColors.borderHairline),
                ),
              ),
              child: Padding(
                padding: const .symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  'Экономия: ${EcoFormatters.formatCo2Grams(exactCo2)}',
                              style: EcoTypography.bodyMedium.copyWith(
                                color: EcoColors.inkPrimary,
                                fontWeight: .w600,
                              ),
                            ),
                            TextSpan(
                              text: ' · прирост $deltaLabel',
                              style: EcoTypography.labelSmall.copyWith(
                                color: EcoColors.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$rateGPerKm\u00A0г/км',
                      style: EcoTypography.caption.copyWith(
                        color: stage.primary,
                        fontWeight: .w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed:
                  widget.detail.isEditable && !hasVehicleMotion && distM > 0.0
                  ? () {
                      bloc.add(MapAllocationsSaved(_buildAllocationPayload()));
                      Navigator.of(context).pop();
                    }
                  : null,
              child: const Text('Сохранить участок'),
            ),
            if (existing != null && widget.detail.isEditable) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () {
                  bloc.add(MapAllocationDeleted(existing.id));
                  Navigator.of(context).pop();
                },
                child: const Text('Удалить разметку участка'),
              ),
            ],
            if (_selectedMode == .personalCar)
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  context.push('/profile/vehicle');
                },
                child: const Text('Настроить параметры моего авто'),
              ),
          ],
        ),
      ),
    );
  }
}

final class const _TransportChipItem({
  required final String label,
  required final bool selected,
  required final Color selectedColor,
  required final VoidCallback onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => EcoFilterChip(
    label: label,
    selected: selected,
    selectedColor: selectedColor,
    onTap: onSelected,
  );
}

final class const _WastePointDetailSheet({
  required final WastePointDetail point,
  required final bool isSubmitting,
  required final VoidCallback onClose,
  required final VoidCallback onNavigate,
}) extends StatefulWidget {
  @override
  State<_WastePointDetailSheet> createState() => _WastePointDetailSheetState();
}

final class _WastePointDetailSheetState()
    extends State<_WastePointDetailSheet> {
  bool _isFeedbackExpanded = false;

  @override
  void didUpdateWidget(covariant _WastePointDetailSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.point.id != widget.point.id) {
      _isFeedbackExpanded = false;
    }
  }

  static String _formatVerifiedLabel(String? iso) {
    if (iso == null || iso.isEmpty) {
      return 'Не проверялось';
    }
    final dt = DateTime.tryParse(iso);
    if (dt == null) {
      return 'Проверено недавно';
    }
    final daysAgo = DateTime.now().difference(dt.toLocal()).inDays;
    if (daysAgo <= 0) {
      return 'Проверено сегодня';
    }
    return 'Проверено $daysAgo дн. назад';
  }

  @override
  Widget build(BuildContext context) {
    final point = widget.point;
    final bloc = context.read<MapActivityBloc>();
    final verifiedLabel = _formatVerifiedLabel(point.lastVerifiedAt);
    final operatorText = point.operatorName?.trim();
    final hoursText = point.openingHours?.trim();
    final isUnverified = point.status == .unverified || point.trustScore < 50.0;
    final isVerifiedActive =
        point.status == .active && point.trustScore >= 50.0;

    final stage = EcoStageTheme.stageOf(context);
    final badgeBg = isVerifiedActive
        ? stage.softTint
        : (isUnverified ? EcoColors.warningTint : EcoColors.surfaceMuted);
    final badgeFg = isVerifiedActive
        ? stage.primary
        : (isUnverified ? EcoColors.warning : EcoColors.inkSecondary);
    final sourceLine = operatorText != null && operatorText.isNotEmpty
        ? '$operatorText · ${point.attributionText}'
        : 'Источник: ${point.attributionText}';

    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: EcoColors.surfacePrimary,
          borderRadius: .vertical(top: .circular(24)),
          border: .fromBorderSide(BorderSide(color: EcoColors.borderHairline)),
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.65,
            ),
            child: SingleChildScrollView(
              padding: const .fromLTRB(18, 14, 18, 18),
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          point.title,
                          style: EcoTypography.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: const .all(.circular(999)),
                        ),
                        child: Padding(
                          padding: const .symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Text(
                            isUnverified
                                ? 'Требует проверки · ${point.trustScore.round()}%'
                                : 'Доверие ${point.trustScore.round()}%',
                            style: EcoTypography.labelSmall.copyWith(
                              color: badgeFg,
                              fontWeight: .w600,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Закрыть карточку пункта',
                        onPressed: widget.onClose,
                        icon: const Icon(PhosphorIconsRegular.x),
                      ),
                    ],
                  ),
                  Text(
                    '${point.status.labelRu} · $verifiedLabel',
                    style: EcoTypography.labelSmall.copyWith(
                      color: EcoColors.inkSecondary,
                    ),
                  ),
                  if (point.addressText case final address?) ...[
                    const SizedBox(height: 6),
                    Text(address, style: EcoTypography.bodyMedium),
                  ],
                  if (hoursText != null && hoursText.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Режим работы: $hoursText',
                      style: EcoTypography.labelSmall,
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    sourceLine,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: EcoTypography.caption.copyWith(
                      color: EcoColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: point.acceptedFractions
                        .map(
                          (f) => DecoratedBox(
                            decoration: const BoxDecoration(
                              color: EcoColors.surfaceMuted,
                              borderRadius: .all(.circular(999)),
                            ),
                            child: Padding(
                              padding: const .symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Text(
                                f.labelRu,
                                style: EcoTypography.caption.copyWith(
                                  color: EcoColors.inkPrimary,
                                  fontWeight: .w500,
                                ),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: widget.onNavigate,
                    icon: const Icon(
                      PhosphorIconsRegular.navigationArrow,
                      size: 18,
                    ),
                    label: const Text(
                      'Построить маршрут',
                      maxLines: 1,
                      overflow: .ellipsis,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Divider(
                    height: 1,
                    thickness: 1,
                    color: EcoColors.borderHairline,
                  ),
                  const SizedBox(height: 4),
                  Semantics(
                    button: true,
                    expanded: _isFeedbackExpanded,
                    label: 'Актуальна ли точка?',
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => setState(
                          () => _isFeedbackExpanded = !_isFeedbackExpanded,
                        ),
                        borderRadius: const .all(.circular(10)),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const .symmetric(
                              horizontal: 2,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Актуальна ли точка?',
                                    style: EcoTypography.bodyMedium.copyWith(
                                      color: EcoColors.inkPrimary,
                                      fontWeight: .w600,
                                    ),
                                  ),
                                ),
                                Icon(
                                  _isFeedbackExpanded
                                      ? PhosphorIconsRegular.caretUp
                                      : PhosphorIconsRegular.caretDown,
                                  size: 18,
                                  color: EcoColors.inkSecondary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_isFeedbackExpanded) ...[
                    const SizedBox(height: 8),
                    Opacity(
                      opacity: widget.isSubmitting ? 0.55 : 1.0,
                      child: Semantics(
                        button: true,
                        label: 'Работает, +15 экоинов',
                        child: Material(
                          color: stage.softTint,
                          borderRadius: const .all(.circular(12)),
                          clipBehavior: .antiAlias,
                          child: InkWell(
                            onTap: widget.isSubmitting
                                ? null
                                : () => bloc.add(
                                    MapWasteReportSubmitted(
                                      pointId: point.id,
                                      reportType: .confirmWorking,
                                    ),
                                  ),
                            borderRadius: const .all(.circular(12)),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: const .all(.circular(12)),
                                border: .fromBorderSide(
                                  BorderSide(
                                    color: stage.primary.withValues(
                                      alpha: 0.22,
                                    ),
                                  ),
                                ),
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 46,
                                ),
                                child: Padding(
                                  padding: const .symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        PhosphorIconsRegular.checkCircle,
                                        size: 18,
                                        color: stage.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Работает',
                                        style: EcoTypography.bodyMedium
                                            .copyWith(
                                              color: stage.primary,
                                              fontWeight: .w600,
                                            ),
                                      ),
                                      const Spacer(),
                                      EcoPointsText(
                                        amount: 15,
                                        showPlus: true,
                                        glyphSize: 14,
                                        style: EcoTypography.bodyMedium
                                            .copyWith(
                                              color: stage.primary,
                                              fontWeight: .w700,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _WasteIssueReportButton(
                            label: 'Переполнен',
                            disabled: widget.isSubmitting,
                            onTap: () => bloc.add(
                              MapWasteReportSubmitted(
                                pointId: point.id,
                                reportType: .overflowing,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _WasteIssueReportButton(
                            label: 'Нет бака',
                            disabled: widget.isSubmitting,
                            onTap: () => bloc.add(
                              MapWasteReportSubmitted(
                                pointId: point.id,
                                reportType: .missingBin,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _WasteIssueReportButton(
                            label: 'Не те фракции',
                            disabled: widget.isSubmitting,
                            onTap: () => bloc.add(
                              MapWasteReportSubmitted(
                                pointId: point.id,
                                reportType: .wrongFractions,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class const _WasteIssueReportButton({
  required final String label,
  required final bool disabled,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Opacity(
    opacity: disabled ? 0.55 : 1.0,
    child: Semantics(
      button: true,
      label: label,
      child: Material(
        color: EcoColors.surfacePrimary,
        borderRadius: const .all(.circular(12)),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: disabled ? null : onTap,
          borderRadius: const .all(.circular(12)),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              borderRadius: .all(.circular(12)),
              border: .fromBorderSide(
                BorderSide(color: EcoColors.borderHairline),
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const .symmetric(horizontal: 6, vertical: 10),
                child: Center(
                  child: FittedBox(
                    fit: .scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      textAlign: .center,
                      style: EcoTypography.caption.copyWith(
                        color: EcoColors.inkPrimary,
                        fontWeight: .w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

final class const _SuggestWastePointSheet({
  required final LatLng initialCenter,
  required final CacheStore tileCacheStore,
  required final String tileUrlTemplate,
  final String? fallbackTileUrl,
}) extends StatefulWidget {
  @override
  State<_SuggestWastePointSheet> createState() =>
      _SuggestWastePointSheetState();
}

final class _SuggestWastePointSheetState()
    extends State<_SuggestWastePointSheet> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _hoursController = TextEditingController();
  final MapController _miniMapController = MapController();
  late final ValueNotifier<LatLng> _coordsNotifier;
  final Set<WasteFractionCode> _selectedFractions = {.plastic};
  String? _titleError;
  String? _hoursError;

  @override
  void initState() {
    super.initState();
    _coordsNotifier = ValueNotifier(widget.initialCenter);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _hoursController.dispose();
    _miniMapController.dispose();
    _coordsNotifier.dispose();
    super.dispose();
  }

  void _submitSuggestion(MapActivityBloc bloc) {
    final title = _titleController.text.trim();
    final hours = _hoursController.text.trim();
    String? nextTitleError;
    String? nextHoursError;
    if (title.length < 3) {
      nextTitleError = 'Название должно содержать минимум 3 символа';
    } else if (title.length > 160) {
      nextTitleError = 'Название не должно превышать 160 символов';
    }
    if (hours.length > 160) {
      nextHoursError = 'Режим работы не должен превышать 160 символов';
    }
    if (nextTitleError != null || nextHoursError != null) {
      setState(() {
        _titleError = nextTitleError;
        _hoursError = nextHoursError;
      });
      return;
    }

    final coords = _coordsNotifier.value;
    bloc.add(
      MapWastePointSuggested(
        SuggestWastePointRequest(
          title: title,
          openingHours: hours.isEmpty ? null : hours,
          acceptedFractions: _selectedFractions.toList(),
          lat: coords.latitude,
          lon: coords.longitude,
        ),
      ),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<MapActivityBloc>();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              const Text(
                'Предложить новую точку РСО',
                style: EcoTypography.titleMedium,
              ),
              const SizedBox(height: 6),
              ValueListenableBuilder<LatLng>(
                valueListenable: _coordsNotifier,
                builder: (_, coords, _) => Text(
                  'Переместите карту или нажмите на точку: '
                  '${coords.latitude.toStringAsFixed(5)}, '
                  '${coords.longitude.toStringAsFixed(5)}',
                  style: EcoTypography.labelSmall,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 168,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    borderRadius: .all(.circular(16)),
                    border: .fromBorderSide(
                      BorderSide(color: EcoColors.borderMuted, width: 1.5),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: const .all(.circular(15)),
                    child: Stack(
                      children: [
                        FlutterMap(
                          mapController: _miniMapController,
                          options: MapOptions(
                            initialCenter: widget.initialCenter,
                            initialZoom: 16.0,
                            minZoom: 5.0,
                            maxZoom: 19.0,
                            interactionOptions: const InteractionOptions(
                              flags:
                                  InteractiveFlag.all & ~InteractiveFlag.rotate,
                            ),
                            onPositionChanged: (camera, _) {
                              _coordsNotifier.value = camera.center;
                            },
                            onTap: (_, latLng) {
                              _miniMapController.move(
                                latLng,
                                _miniMapController.camera.zoom,
                              );
                              _coordsNotifier.value = latLng;
                            },
                          ),
                          children: [
                            TileLayer(
                              urlTemplate: widget.tileUrlTemplate,
                              fallbackUrl: widget.fallbackTileUrl,
                              tileProvider: CachedTileProvider(
                                store: widget.tileCacheStore,
                                headers: <String, String>{
                                  'User-Agent': _mapTileUserAgent,
                                },
                                maxStale: const Duration(days: 30),
                              ),
                            ),
                          ],
                        ),
                        const IgnorePointer(
                          child: Center(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: EcoColors.surfacePrimary,
                                shape: .circle,
                                border: .fromBorderSide(
                                  BorderSide(
                                    color: EcoColors.inkPrimary,
                                    width: 2,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: .all(6),
                                child: Icon(
                                  PhosphorIconsRegular.crosshair,
                                  size: 18,
                                  color: EcoColors.inkPrimary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleController,
                maxLength: 160,
                onChanged: (_) {
                  if (_titleError != null) {
                    setState(() => _titleError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Название пункта (например, Сетка у подъезда)',
                  errorText: _titleError,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _hoursController,
                maxLength: 160,
                onChanged: (_) {
                  if (_hoursError != null) {
                    setState(() => _hoursError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Режим работы (опционально)',
                  errorText: _hoursError,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: WasteFractionCode.values
                    .map(
                      (f) => EcoFilterChip(
                        label: f.labelRu,
                        selected: _selectedFractions.contains(f),
                        onTap: () => setState(() {
                          if (_selectedFractions.contains(f)) {
                            if (_selectedFractions.length > 1) {
                              _selectedFractions.remove(f);
                            }
                          } else {
                            _selectedFractions.add(f);
                          }
                        }),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => _submitSuggestion(bloc),
                child: const Text('Отправить на карту'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
