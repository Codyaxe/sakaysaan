import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/constants/app_strings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/figma_icons.dart';
import '../../core/widgets/sample_data_banner.dart';
import '../../core/widgets/vehicle_logo.dart';
import '../../domain/models/data_models.dart';
import '../assistant/assistant_providers.dart';
import '../assistant/assistant_route_preview_cards.dart';
import '../assistant/assistant_thoughts_panel.dart';
import '../assistant/formatted_chat_text.dart';
import '../bookmarks/bookmarks_providers.dart';
import '../routes/route_detail_screen.dart';
import '../routes/routes_providers.dart';
import '../tricycle_areas/tricycle_areas_providers.dart';
import 'explore_providers.dart';

/// Phase 2 interactive OpenStreetMap screen implementing Figma nodes:
/// - 17:35 (SakaySaan Explore Default)
/// - 58:80 (SakaySaan Explore - Search)
/// - 21:949 (SakaySaan Explore - Destination Selected)
/// - 45:17 (SakaySaan Explore - Navigation Preview)
/// - 21:344 (SakaySaan AI Assistant Open)
/// Plus Create Stop leg builder, selected jeepney route polyline, and
/// tricycle zone place markers.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  static const double _minPlaceBubbleZoom = 13.5;

  final _mapKey = GlobalKey();
  final _mapController = MapController();
  final _searchController = TextEditingController();
  final _aiInputController = TextEditingController();
  late final AppLifecycleListener _lifecycleListener;
  bool _hasCenteredInitialBounds = false;
  bool _isTripSummaryExpanded = false;
  double _currentMapZoom = 12.0;
  String? _lastFittedMapRouteId;
  int _lastFittedMapRouteSeq = 0;
  bool _placesHasSample = false;
  List<Place>? _lastIndexedPlaces;
  Map<int, List<Place>> _placeSpatialGrid = const {};

  static const double _spatialCellDegrees = 0.05;

  static int _spatialKey(int latBucket, int lngBucket) =>
      ((latBucket + 4096) << 16) ^ (lngBucket + 8192);

  void _ensurePlaceIndex(List<Place> places) {
    if (identical(_lastIndexedPlaces, places)) return;
    _lastIndexedPlaces = places;
    final grid = <int, List<Place>>{};
    var hasSample = false;
    for (final p in places) {
      if (p.isSample) hasSample = true;
      if (!p.hasCoordinates) continue;
      final latB = (p.latitude! / _spatialCellDegrees).floor();
      final lngB = (p.longitude! / _spatialCellDegrees).floor();
      final key = _spatialKey(latB, lngB);
      (grid[key] ??= <Place>[]).add(p);
    }
    _placeSpatialGrid = grid;
    _placesHasSample = hasSample;
  }

  List<Place> _collectVisiblePlaces({
    required List<Place> places,
    required Place? selectedPlace,
    required List<Place> selectedZonePlaces,
    required BoundingBox? effectiveViewport,
    required bool showViewportPlaceBubbles,
  }) {
    _ensurePlaceIndex(places);
    final visible = <Place>[];
    final seenIds = <String>{};
    if (selectedPlace != null && selectedPlace.hasCoordinates) {
      if (seenIds.add(selectedPlace.id)) visible.add(selectedPlace);
    }
    for (final zp in selectedZonePlaces) {
      if (!zp.hasCoordinates) continue;
      if (seenIds.add(zp.id)) visible.add(zp);
    }
    if (!showViewportPlaceBubbles) return visible;

    var count = 0;
    if (effectiveViewport == null) {
      for (final p in places) {
        if (!p.hasCoordinates || !seenIds.add(p.id)) continue;
        visible.add(p);
        if (++count >= 25) break;
      }
      return visible;
    }

    final minLatB = (effectiveViewport.minLat / _spatialCellDegrees).floor();
    final maxLatB = (effectiveViewport.maxLat / _spatialCellDegrees).floor();
    final minLngB = (effectiveViewport.minLng / _spatialCellDegrees).floor();
    final maxLngB = (effectiveViewport.maxLng / _spatialCellDegrees).floor();

    for (var lb = minLatB; lb <= maxLatB; lb++) {
      for (var gb = minLngB; gb <= maxLngB; gb++) {
        final bucket = _placeSpatialGrid[_spatialKey(lb, gb)];
        if (bucket == null) continue;
        for (final p in bucket) {
          if (seenIds.contains(p.id)) continue;
          if (effectiveViewport.contains(p.latitude!, p.longitude!)) {
            seenIds.add(p.id);
            visible.add(p);
            if (++count >= 25) return visible;
          }
        }
      }
    }
    return visible;
  }

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        if (mounted && ref.read(exploreUiProvider).isNavigating) {
          _recenterToGps(showControlsIfUnavailable: false);
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recenterToGps(showControlsIfUnavailable: false);
    });
  }

  void _syncVisibleMapBounds() {
    if (!mounted) return;
    try {
      final zoom = _mapController.camera.zoom;
      final thresholdChanged =
          (zoom >= _minPlaceBubbleZoom) !=
          (_currentMapZoom >= _minPlaceBubbleZoom);
      _currentMapZoom = zoom;
      final bounds = _mapController.camera.visibleBounds;
      ref.read(exploreUiProvider.notifier).setVisibleMapBounds(
            BoundingBox(
              minLat: bounds.south,
              maxLat: bounds.north,
              minLng: bounds.west,
              maxLng: bounds.east,
            ),
          );
      if (thresholdChanged) {
        setState(() {});
      }
    } catch (_) {
      // Camera not laid out yet; onMapReady/MapEventMoveEnd will populate it.
    }
  }

  Future<void> _recenterToGps({bool showControlsIfUnavailable = true}) async {
    final coord = await ref
        .read(exploreUiProvider.notifier)
        .refreshUserLocation();
    if (!mounted) return;
    if (coord != null) {
      _hasCenteredInitialBounds = true;
      _mapController.move(coord, 14.5);
    } else if (showControlsIfUnavailable) {
      _showLocationControlsSheet(context);
    }
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _searchController.dispose();
    _aiInputController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Offset? _globalToMapLocal(Offset globalPosition) {
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.globalToLocal(globalPosition);
  }

  String? _hitTestStop(
    Offset localOffset,
    ExploreUiState uiState, {
    double hitRadius = 24.0,
  }) {
    if (uiState.createdStops.isEmpty) return null;
    try {
      final camera = _mapController.camera;
      String? bestStopId;
      var bestDist = hitRadius;
      for (var i = 0; i < uiState.createdStops.length; i++) {
        final coord = uiState.displayCoordinateForStop(i);
        final pt = camera.latLngToScreenPoint(coord);
        final dist = (Offset(pt.x, pt.y) - localOffset).distance;
        if (dist <= bestDist) {
          bestDist = dist;
          bestStopId = uiState.createdStops[i].id;
        }
      }
      return bestStopId;
    } catch (_) {
      return null;
    }
  }

  int? _hitTestLeg(Offset localOffset, ExploreUiState uiState) {
    if (uiState.createdStops.isEmpty) return null;
    try {
      final camera = _mapController.camera;
      int? bestLegIdx;
      var bestDist = 22.0;
      for (var i = 0; i < uiState.createdStops.length; i++) {
        final poly = uiState.displayPolylineForLeg(i);
        if (poly.length < 2) continue;
        for (var j = 0; j < poly.length - 1; j++) {
          final a = camera.latLngToScreenPoint(poly[j]);
          final b = camera.latLngToScreenPoint(poly[j + 1]);
          final dist = _distanceToScreenSegment(
            localOffset,
            Offset(a.x, a.y),
            Offset(b.x, b.y),
          );
          if (dist <= bestDist) {
            bestDist = dist;
            bestLegIdx = i;
          }
        }
      }
      return bestLegIdx;
    } catch (_) {
      return null;
    }
  }

  void _updateStopDragAtGlobal(Offset globalPosition) {
    final local = _globalToMapLocal(globalPosition);
    if (local == null) return;
    final coord = _mapController.camera.offsetToCrs(local);
    ref.read(exploreUiProvider.notifier).updateDragSelectedStop(coord);
  }

  void _finishStopDragAtGlobal(
    Offset globalPosition,
    String stopId,
    ExploreUiState uiState,
    List<Place> places,
  ) {
    final local = _globalToMapLocal(globalPosition);
    if (local == null) {
      ref.read(exploreUiProvider.notifier).cancelDraggingSelectedStop();
      return;
    }
    final finalCoord = _mapController.camera.offsetToCrs(local);
    final overlaps = _isOverlappingAnyOtherStop(local, stopId, uiState);
    ref
        .read(exploreUiProvider.notifier)
        .finishDraggingSelectedStop(
          finalCoordinate: finalCoord,
          knownPlaces: places,
          screenOverlapWithOtherStop: overlaps,
        );
  }

  bool _isOverlappingAnyOtherStop(
    Offset localOffset,
    String movingStopId,
    ExploreUiState uiState,
  ) {
    try {
      final camera = _mapController.camera;
      for (var i = 0; i < uiState.createdStops.length; i++) {
        final other = uiState.createdStops[i];
        if (other.id == movingStopId) continue;
        final pt = camera.latLngToScreenPoint(other.coordinate);
        if ((Offset(pt.x, pt.y) - localOffset).distance <= 28.0) {
          return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static double _distanceToScreenSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq <= 1e-6) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq).clamp(
      0.0,
      1.0,
    );
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }

  void _fitCameraToEntireTrip(ExploreUiState uiState) {
    final List<LatLng> points;
    if (uiState.isNavigating &&
        uiState.activeNavigation != null &&
        uiState.activeNavigation!.legs.isNotEmpty) {
      final nav = uiState.activeNavigation!;
      points = <LatLng>[
        nav.originCoordinate,
        for (final leg in nav.legs) ...[
          leg.coordinate,
          ...leg.routeCoordinates,
        ],
      ];
    } else if (uiState.sheetMode == ExploreSheetMode.navigationPreview &&
        uiState.routeCoordinates.length >= 2) {
      points = uiState.routeCoordinates;
    } else if (uiState.createdStops.isNotEmpty) {
      points = <LatLng>[
        uiState.legOriginCoordinate(0),
        for (final stop in uiState.createdStops) ...[
          stop.coordinate,
          ...stop.routeCoordinates,
        ],
        if (uiState.droppedPinCoordinate != null) uiState.droppedPinCoordinate!,
        ...uiState.routeCoordinates,
      ];
    } else if (uiState.droppedPinCoordinate != null) {
      points = <LatLng>[
        if (uiState.userCoordinate != null) uiState.userCoordinate!,
        uiState.droppedPinCoordinate!,
      ];
    } else {
      return;
    }
    if (points.isEmpty) return;
    final bounds = LatLngBounds.fromPoints(points);
    if ((bounds.north - bounds.south).abs() < 1e-5 &&
        (bounds.east - bounds.west).abs() < 1e-5) {
      _mapController.move(points.first, 15.0);
      return;
    }
    final topPad = uiState.sheetMode == ExploreSheetMode.none ? 235.0 : 195.0;
    final bottomPad = uiState.sheetMode == ExploreSheetMode.none ? 120.0 : 295.0;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: EdgeInsets.fromLTRB(48, topPad, 48, bottomPad),
        maxZoom: 16.5,
      ),
    );
  }

  void _fitCameraToSelectedMapRoute({
    required JeepneyRoute? route,
    required List<List<LatLng>> segments,
    required List<RouteStop> stops,
    required String routeId,
    required int focusSeq,
  }) {
    final points = <LatLng>[];
    for (final seg in segments) {
      points.addAll(seg);
    }
    if (points.isEmpty) {
      for (final stop in stops) {
        if (stop.hasCoordinates) {
          points.add(LatLng(stop.latitude!, stop.longitude!));
        }
      }
    }
    if (points.isEmpty &&
        route != null &&
        route.minLat != null &&
        route.maxLat != null &&
        route.minLng != null &&
        route.maxLng != null) {
      points.add(LatLng(route.minLat!, route.minLng!));
      points.add(LatLng(route.maxLat!, route.maxLng!));
    }
    if (points.isEmpty) return;
    _lastFittedMapRouteId = routeId;
    _lastFittedMapRouteSeq = focusSeq;
    try {
      final bounds = LatLngBounds.fromPoints(points);
      if ((bounds.north - bounds.south).abs() < 1e-5 &&
          (bounds.east - bounds.west).abs() < 1e-5) {
        _mapController.move(points.first, 15.0);
      } else {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.fromLTRB(48, 220, 48, 120),
            maxZoom: 16.5,
          ),
        );
      }
      _syncVisibleMapBounds();
    } catch (_) {
      // Map controller may not be attached yet in headless widget tests.
    }
  }

  Future<void> _confirmClearTrip() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear trip?'),
        content: const Text(
          'This removes all placed stops and route legs from your current trip.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      ref.read(exploreUiProvider.notifier).clearTrip();
    }
  }

  Future<void> _confirmStopNavigation() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stop navigation?'),
        content: const Text(
          'End active navigation and view the summary for what you traveled so far?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Continue'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      ref.read(exploreUiProvider.notifier).stopNavigationEarly();
    }
  }

  Future<void> _showSaveTripDialog() async {
    final enteredName = await showDialog<String>(
      context: context,
      builder: (_) => const _SaveTripNameDialog(),
    );
    if (!mounted || enteredName == null || enteredName.isEmpty) return;

    final savedTripsNotifier = ref.read(savedTripsProvider.notifier);
    final existing = await savedTripsNotifier.findByName(enteredName);
    if (!mounted) return;

    SavedTrip? replaceTarget;
    var finalName = enteredName;

    if (existing != null) {
      final decision = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Trip name already exists'),
          content: Text(
            'A saved trip named "${existing.name}" already exists. Replace it or keep both?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'keep_both'),
              child: const Text('Keep both'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'replace'),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (!mounted || decision == null || decision == 'cancel') return;
      if (decision == 'replace') {
        replaceTarget = existing;
      } else {
        finalName = savedTripsNotifier.makeUniqueName(enteredName);
      }
    }

    final trip = ref
        .read(exploreUiProvider.notifier)
        .buildSavedTrip(
          id: 'trip_${DateTime.now().microsecondsSinceEpoch}',
          name: finalName,
        );
    if (trip == null) return;

    final stored = await savedTripsNotifier.saveTrip(
      trip: trip,
      replaceExisting: replaceTarget,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved trip "${stored.name}" to Bookmarks.')),
    );
  }

  LatLng _centerFor(BoundingBox? bbox, List<Place> places) {
    final firstCoord = places.where((p) => p.hasCoordinates).firstOrNull;
    if (bbox != null) {
      return LatLng(
        (bbox.minLat + bbox.maxLat) / 2.0,
        (bbox.minLng + bbox.maxLng) / 2.0,
      );
    }
    if (firstCoord != null) {
      return LatLng(firstCoord.latitude!, firstCoord.longitude!);
    }
    return const LatLng(0.12, 0.12);
  }

  Widget? _buildActiveBottomSheet(
    ExploreUiState uiState,
    List<Place> places,
    List<JeepneyRoute> routes,
    BoundingBox? boundingBox,
  ) {
    if (uiState.isDraggingSelectedStop) return null;

    if (uiState.sheetMode == ExploreSheetMode.activeNavigation &&
        uiState.activeNavigation != null &&
        uiState.activeNavigation!.legs.isNotEmpty) {
      final nav = uiState.activeNavigation!;
      return _ActiveNavigationSheet(
        key: ValueKey(
          'active_nav_${nav.currentLegIndex}_${nav.isShowingSummary}_${nav.isSheetExpanded}',
        ),
        uiState: uiState,
        onToggleExpand: nav.isSingleDestination
            ? null
            : () => ref
                  .read(exploreUiProvider.notifier)
                  .setNavigationSheetExpanded(!nav.isSheetExpanded),
        onDismissSummary: () =>
            ref.read(exploreUiProvider.notifier).dismissNavigationSummary(),
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.stopDetails &&
        uiState.selectedStop != null) {
      final stopIdx = uiState.selectedStopIndex;
      final stop = uiState.selectedStop!;
      return _StopDetailsSheet(
        key: ValueKey(
          'stop_details_${stop.id}_${uiState.isEditingSelectedItem}',
        ),
        stopIndex: stopIdx,
        totalStops: uiState.createdStops.length,
        fromLabel: uiState.legOriginLabel(stopIdx),
        originCoordinate: uiState.legOriginCoordinate(stopIdx),
        stop: stop,
        availableRoutes: routes,
        isEditing: uiState.isEditingSelectedItem,
        isRecalculating: uiState.isRecalculatingRoute,
        onClose: () =>
            ref.read(exploreUiProvider.notifier).clearTripSelection(),
        onStartEdit: () =>
            ref.read(exploreUiProvider.notifier).startEditingSelectedItem(),
        onCancelEdit: () =>
            ref.read(exploreUiProvider.notifier).cancelEditingSelectedItem(),
        onSaveEdit: (mode, routeId) => ref
            .read(exploreUiProvider.notifier)
            .saveEditedLegMode(
              mode: mode,
              jeepneyRouteId: routeId,
              availableRoutes: routes,
            ),
        onDelete: () =>
            ref.read(exploreUiProvider.notifier).deleteSelectedStop(),
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.legDetails &&
        uiState.selectedLegIndex != null &&
        uiState.selectedLegIndex! >= 0 &&
        uiState.selectedLegIndex! < uiState.createdStops.length) {
      final legIdx = uiState.selectedLegIndex!;
      final destStop = uiState.createdStops[legIdx];
      final originStop = legIdx > 0 ? uiState.createdStops[legIdx - 1] : null;
      return _LegDetailsSheet(
        key: ValueKey('leg_details_${legIdx}_${uiState.isEditingSelectedItem}'),
        legIndex: legIdx,
        fromLabel: uiState.legOriginLabel(legIdx),
        originCoordinate: uiState.legOriginCoordinate(legIdx),
        originStopId: originStop?.id,
        destinationStop: destStop,
        availableRoutes: routes,
        isEditing: uiState.isEditingSelectedItem,
        isRecalculating: uiState.isRecalculatingRoute,
        onClose: () =>
            ref.read(exploreUiProvider.notifier).clearTripSelection(),
        onTapStop: (stopId) =>
            ref.read(exploreUiProvider.notifier).selectStop(stopId),
        onStartEdit: () =>
            ref.read(exploreUiProvider.notifier).startEditingSelectedItem(),
        onCancelEdit: () =>
            ref.read(exploreUiProvider.notifier).cancelEditingSelectedItem(),
        onSaveEdit: (mode, routeId) => ref
            .read(exploreUiProvider.notifier)
            .saveEditedLegMode(
              mode: mode,
              jeepneyRouteId: routeId,
              availableRoutes: routes,
            ),
        onSelectEntireRoute: () =>
            ref.read(exploreUiProvider.notifier).selectEntireRoute(),
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.entireRoute &&
        uiState.createdStops.isNotEmpty) {
      return _EntireRouteSummarySheet(
        key: ValueKey('entire_route_${uiState.createdStops.length}'),
        uiState: uiState,
        isExpanded: _isTripSummaryExpanded,
        onToggleExpand: () => setState(
          () => _isTripSummaryExpanded = !_isTripSummaryExpanded,
        ),
        onClose: () {
          setState(() => _isTripSummaryExpanded = false);
          ref.read(exploreUiProvider.notifier).clearTripSelection();
        },
        onTapLeg: (idx) => ref.read(exploreUiProvider.notifier).selectLeg(idx),
        onTapStop: (stopId) =>
            ref.read(exploreUiProvider.notifier).selectStop(stopId),
        onClearTrip: _confirmClearTrip,
        onSaveTrip: _showSaveTripDialog,
        onStartNavigation: () {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ref
              .read(exploreUiProvider.notifier)
              .openEntireTripNavigationPreview();
        },
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.createStop &&
        uiState.droppedPinPlace != null) {
      return _CreateStopSheet(
        key: ValueKey('create_stop_${uiState.droppedPinPlace!.id}'),
        legNumber: uiState.createdStops.length + 1,
        fromLabel: uiState.currentLegStartLabel,
        pinPlace: uiState.droppedPinPlace!,
        optionMode: uiState.optionMode,
        availableRoutes: routes,
        selectedJeepneyRouteId: uiState.selectedJeepneyRouteId,
        onSelectMode: (m) =>
            ref.read(exploreUiProvider.notifier).setOptionMode(m),
        onSelectJeepneyRoute: (routeId) => ref
            .read(exploreUiProvider.notifier)
            .setSelectedJeepneyRouteId(routeId),
        onClose: () => ref.read(exploreUiProvider.notifier).closeOverlay(),
        onConfirmStop: () {
          ref
              .read(exploreUiProvider.notifier)
              .confirmCurrentStop(availableRoutes: routes);
        },
        onNavigate: () => ref
            .read(exploreUiProvider.notifier)
            .openNavigationPreview(boundingBox: boundingBox),
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.destinationSelected &&
        uiState.selectedPlace != null) {
      return _DestinationSelectedSheet(
        key: ValueKey('dest_${uiState.selectedPlace!.id}'),
        place: uiState.selectedPlace!,
        optionMode: uiState.optionMode,
        onSelectMode: (m) =>
            ref.read(exploreUiProvider.notifier).setOptionMode(m),
        onClose: () => ref.read(exploreUiProvider.notifier).closeOverlay(),
        onCreateStop: () => ref
            .read(exploreUiProvider.notifier)
            .createStopForSelectedPlace(
              availableRoutes: routes,
              boundingBox: boundingBox,
            ),
        onNavigate: () => ref
            .read(exploreUiProvider.notifier)
            .openNavigationPreview(boundingBox: boundingBox),
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.navigationPreview &&
        uiState.selectedPlace != null) {
      return _NavigationPreviewSheet(
        key: ValueKey(
          'nav_${uiState.isWholeTripPreview ? 'whole_trip' : uiState.selectedPlace!.id}',
        ),
        places: places,
        isWholeTripPreview: uiState.isWholeTripPreview,
        onClose: () => ref.read(exploreUiProvider.notifier).closeOverlay(),
        onPickOrigin: (place) => ref
            .read(exploreUiProvider.notifier)
            .setOriginPlace(place, boundingBox: boundingBox),
        onStartNavigation: () {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          if (uiState.isWholeTripPreview) {
            ref.read(exploreUiProvider.notifier).startTripNavigation();
          } else {
            ref.read(exploreUiProvider.notifier).startNavigationToPendingPin(
                  availableRoutes: routes,
                  boundingBox: boundingBox,
                );
          }
        },
      );
    }

    if (uiState.sheetMode == ExploreSheetMode.aiAssistant) {
      return _AiAssistantSheet(
        key: const ValueKey('ai_assistant_sheet'),
        controller: _aiInputController,
        onClose: () => ref.read(exploreUiProvider.notifier).closeOverlay(),
      );
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(exploreUiProvider.select((s) => s.tripCameraFitTrigger), (
      prev,
      next,
    ) {
      if (next > 0 && next != prev) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fitCameraToEntireTrip(ref.read(exploreUiProvider));
        });
      }
    });

    ref.listen<int?>(exploreUiProvider.select((s) => s.undoSnapshot?.undoId), (
      prev,
      next,
    ) {
      if (next != null && next != prev) {
        final snapshot = ref.read(exploreUiProvider).undoSnapshot;
        if (snapshot != null && mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(snapshot.description),
                action: SnackBarAction(
                  label: 'Undo',
                  onPressed: () =>
                      ref.read(exploreUiProvider.notifier).undoLastTripAction(),
                ),
              ),
            );
        }
      }
    });

    ref.listen<int>(selectedTabProvider, (prev, next) {
      if (next == 0 && prev != 0 && ref.read(exploreUiProvider).isNavigating) {
        _recenterToGps(showControlsIfUnavailable: false);
      }
    });

    ref.listen<ExploreUiState>(exploreUiProvider, (prev, next) {
      if (next.sheetMode != ExploreSheetMode.entireRoute &&
          _isTripSummaryExpanded &&
          mounted) {
        setState(() => _isTripSummaryExpanded = false);
      }
      final nav = next.activeNavigation;
      final prevNav = prev?.activeNavigation;
      if (nav != null && !nav.isShowingSummary && nav.isCameraFollowing) {
        final target = next.userCoordinate ?? nav.originCoordinate;
        final startedFollowing = prevNav == null || !prevNav.isCameraFollowing;
        final moved = prev?.userCoordinate != next.userCoordinate;
        final rotated = prevNav?.headingDegrees != nav.headingDegrees;
        if (startedFollowing || moved || rotated) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            try {
              _mapController.moveAndRotate(target, 17.0, -nav.headingDegrees);
            } catch (_) {}
          });
        }
      } else if ((prevNav != null &&
              !prevNav.isShowingSummary &&
              nav != null &&
              nav.isShowingSummary) ||
          (prev?.isNavigating == true && !next.isNavigating)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          try {
            _mapController.rotate(0.0);
            _fitCameraToEntireTrip(next);
          } catch (_) {}
        });
      }
    });

    final uiState = ref.watch(exploreUiProvider);
    final placesAsync = ref.watch(placesProvider);
    final needsSheetRoutes =
        !uiState.isNavigating &&
        (uiState.sheetMode == ExploreSheetMode.createStop ||
            uiState.sheetMode == ExploreSheetMode.destinationSelected ||
            uiState.sheetMode == ExploreSheetMode.navigationPreview ||
            uiState.sheetMode == ExploreSheetMode.stopDetails ||
            uiState.sheetMode == ExploreSheetMode.legDetails ||
            uiState.sheetMode == ExploreSheetMode.entireRoute);
    final visibleRoutesAsync = needsSheetRoutes
        ? ref.watch(visibleMapRoutesProvider)
        : const AsyncData<List<JeepneyRoute>>(<JeepneyRoute>[]);
    final zonesAsync = ref.watch(tricycleZonesProvider);
    final metaAsync = ref.watch(metaProvider);
    final routeStopsAsync = ref.watch(selectedMapRouteStopsProvider);
    final selectedMapRouteAsync = ref.watch(selectedMapRouteProvider);
    final selectedMapRouteSegmentsAsync =
        ref.watch(selectedMapRouteSegmentsProvider);
    final zonePlacesAsync = ref.watch(selectedMapZonePlacesProvider);
    final customTileProvider = ref.watch(mapTileProviderProvider);
    final searchRoutes =
        !uiState.isNavigating && uiState.sheetMode == ExploreSheetMode.search
        ? (ref
                  .watch(exploreSearchRoutesProvider(uiState.searchQuery))
                  .value ??
              const <JeepneyRoute>[])
        : const <JeepneyRoute>[];

    final places = placesAsync.value ?? const <Place>[];
    final visibleRoutes =
        visibleRoutesAsync.value ?? const <JeepneyRoute>[];
    final zones = zonesAsync.value ?? const <TricycleZone>[];
    final selectedRouteStops = routeStopsAsync.value ?? const <RouteStop>[];
    final selectedMapRoute = selectedMapRouteAsync.value;
    final selectedMapRouteSegments =
        selectedMapRouteSegmentsAsync.value ?? const <List<LatLng>>[];
    final selectedZonePlaces = zonePlacesAsync.value ?? const <Place>[];
    final boundingBox = metaAsync.value?.boundingBox;
    _ensurePlaceIndex(places);
    final hasSample =
        (metaAsync.value?.isSample ?? false) ||
        _placesHasSample ||
        (selectedMapRoute?.isSample ?? false) ||
        visibleRoutes.any((r) => r.isSample) ||
        zones.any((z) => z.isSample);

    final initialCenter = _centerFor(boundingBox, places);
    if (!_hasCenteredInitialBounds && boundingBox != null) {
      _hasCenteredInitialBounds = true;
      if (uiState.selectedMapRouteId == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ref.read(exploreUiProvider).selectedMapRouteId == null) {
            _mapController.move(initialCenter, 12.0);
            _syncVisibleMapBounds();
          }
        });
      }
    }
    if (uiState.selectedMapRouteId != null &&
        (uiState.selectedMapRouteId != _lastFittedMapRouteId ||
            uiState.mapRouteFocusSeq != _lastFittedMapRouteSeq)) {
      final routeId = uiState.selectedMapRouteId!;
      final focusSeq = uiState.mapRouteFocusSeq;
      final canFitFromSelected =
          selectedMapRoute?.id == routeId &&
          (selectedMapRouteSegments.isNotEmpty ||
              selectedRouteStops.any((s) => s.hasCoordinates) ||
              (selectedMapRoute?.minLat != null &&
                  selectedMapRoute?.maxLat != null &&
                  selectedMapRoute?.minLng != null &&
                  selectedMapRoute?.maxLng != null));
      if (canFitFromSelected) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _fitCameraToSelectedMapRoute(
              route: selectedMapRoute,
              segments: selectedMapRouteSegments,
              stops: selectedRouteStops,
              routeId: routeId,
              focusSeq: focusSeq,
            );
          }
        });
      }
    }

    final isBottomSheetOpen =
        !uiState.isDraggingSelectedStop &&
        (uiState.sheetMode == ExploreSheetMode.createStop ||
            uiState.sheetMode == ExploreSheetMode.destinationSelected ||
            uiState.sheetMode == ExploreSheetMode.navigationPreview ||
            uiState.sheetMode == ExploreSheetMode.stopDetails ||
            uiState.sheetMode == ExploreSheetMode.legDetails ||
            uiState.sheetMode == ExploreSheetMode.entireRoute ||
            uiState.sheetMode == ExploreSheetMode.activeNavigation);
    final isAiOpen = uiState.sheetMode == ExploreSheetMode.aiAssistant;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final activeSheet = _buildActiveBottomSheet(
      uiState,
      places,
      visibleRoutes,
      boundingBox,
    );
    final showTripSummaryPeek =
        activeSheet == null &&
        !uiState.isNavigating &&
        !uiState.isDraggingSelectedStop &&
        uiState.createdStops.isNotEmpty;

    final routeStopLatLngs = selectedRouteStops
        .where((s) => s.hasCoordinates)
        .map((s) => LatLng(s.latitude!, s.longitude!))
        .toList();
    final routeDisplaySegments = selectedMapRouteSegments.isNotEmpty
        ? selectedMapRouteSegments
        : [if (routeStopLatLngs.length >= 2) routeStopLatLngs];
    final selectedRouteStyle = selectedMapRoute != null
        ? styleForTransportMode(selectedMapRoute.mode)
        : null;

    final zonePlaceIds = selectedZonePlaces.map((p) => p.id).toSet();
    final effectiveViewport =
        uiState.visibleMapBounds ??
        (places.length > 60 ? defaultExploreViewportBounds : null);
    final showViewportPlaceBubbles =
        places.length <= 20 || _currentMapZoom >= _minPlaceBubbleZoom;
    final visiblePlaces = _collectVisiblePlaces(
      places: places,
      selectedPlace: uiState.selectedPlace,
      selectedZonePlaces: selectedZonePlaces,
      effectiveViewport: effectiveViewport,
      showViewportPlaceBubbles: showViewportPlaceBubbles,
    );
    final seenPlaceIds = visiblePlaces.map((p) => p.id).toSet();
    final userCoord = uiState.userCoordinate ?? initialCenter;

    final dimmedLegPolylines = <Polyline>[];
    final normalLegPolylines = <Polyline>[];
    final highlightedLegPolylines = <Polyline>[];
    final navState = uiState.activeNavigation;
    final isOneOffPinNavigation =
        uiState.isNavigating &&
        navState != null &&
        navState.unconfirmedPinPlace != null;

    // 1. Existing planned trip legs: secondary grey during one-off pin nav,
    // highlighted/normal/dimmed during whole-trip nav or normal Explore view.
    if (!uiState.isNavigating || isOneOffPinNavigation) {
      for (var i = 0; i < uiState.createdStops.length; i++) {
        final pts = uiState.displayPolylineForLeg(i);
        if (pts.length < 2) continue;
        final isWalk = uiState.createdStops[i].mode == ExploreOptionMode.walk;
        final isHighlighted =
            !isOneOffPinNavigation &&
            (uiState.selectionKind == TripSelectionKind.entireRoute ||
                (uiState.selectionKind == TripSelectionKind.leg &&
                    uiState.selectedLegIndex == i) ||
                (uiState.selectionKind == TripSelectionKind.stop &&
                    uiState.selectedStopId == uiState.createdStops[i].id));
        final isDimmed =
            isOneOffPinNavigation ||
            (uiState.selectionKind == TripSelectionKind.leg &&
                uiState.selectedLegIndex != i);

        final legBrandColor = _brandColorForMode(
          uiState.createdStops[i].mode,
          route: uiState.createdStops[i].jeepneyRoute,
        );

        final Color lineColor;
        if (isOneOffPinNavigation) {
          lineColor = const Color(0xFF9AA3B2);
        } else if (isHighlighted) {
          lineColor = legBrandColor;
        } else if (isDimmed) {
          lineColor = legBrandColor.withAlpha(90);
        } else {
          lineColor = legBrandColor;
        }

        final polyline = Polyline(
          points: pts,
          strokeWidth: isHighlighted
              ? 6.5
              : (isOneOffPinNavigation
                    ? 4.0
                    : (isDimmed ? 3.5 : (isWalk ? 5.5 : 4.5))),
          pattern: isWalk
              ? const StrokePattern.dotted(spacingFactor: 2.0)
              : const StrokePattern.solid(),
          color: lineColor,
          borderStrokeWidth: isOneOffPinNavigation
              ? 1.0
              : (isDimmed ? 1.0 : (isWalk ? 1.5 : 2.0)),
          borderColor: (isDimmed && !isOneOffPinNavigation)
              ? Colors.white.withAlpha(140)
              : Colors.white,
        );
        if (isHighlighted) {
          highlightedLegPolylines.add(polyline);
        } else if (isDimmed) {
          dimmedLegPolylines.add(polyline);
        } else {
          normalLegPolylines.add(polyline);
        }
      }
    }

    // 2. Active navigation legs (either whole-trip or one-off GPS -> pin route)
    if (uiState.isNavigating && navState != null) {
      for (var i = 0; i < navState.legs.length; i++) {
        final pts = navState.legs[i].routeCoordinates;
        if (pts.length < 2) continue;
        final isNavLegActive =
            !navState.isShowingSummary && !navState.isCompleted;
        final isUpcomingNavLeg = isNavLegActive && i > navState.currentLegIndex;
        final isCompletedNavLeg = isNavLegActive && i < navState.currentLegIndex;
        final isHighlighted =
            navState.isShowingSummary || navState.currentLegIndex == i;
        final isWalk = navState.legs[i].mode == ExploreOptionMode.walk;

        final navLegBrandColor = _brandColorForMode(
          navState.legs[i].mode,
          route: navState.legs[i].jeepneyRoute,
        );

        final Color lineColor;
        if (isUpcomingNavLeg) {
          lineColor = const Color(0xFF757575);
        } else if (isCompletedNavLeg) {
          lineColor = const Color(0xFFA5ADBA);
        } else {
          lineColor = navLegBrandColor;
        }

        final polyline = Polyline(
          points: pts,
          strokeWidth: isHighlighted ? 6.5 : 5.0,
          pattern: isWalk
              ? const StrokePattern.dotted(spacingFactor: 2.0)
              : const StrokePattern.solid(),
          color: lineColor,
          borderStrokeWidth: isUpcomingNavLeg ? 1.5 : (isWalk ? 1.5 : 2.0),
          borderColor: Colors.white,
        );
        if (isHighlighted) {
          highlightedLegPolylines.add(polyline);
        } else {
          dimmedLegPolylines.add(polyline);
        }
      }
    }

    final nav = uiState.activeNavigation;
    final isNavCameraTilted =
        nav != null &&
        !nav.isShowingSummary &&
        nav.isCameraFollowing &&
        !reduceMotion;
    final mapTransform = isNavCameraTilted
        ? (Matrix4.identity()
            ..setEntry(3, 2, 0.0007)
            ..rotateX(0.32))
        : Matrix4.identity();

    return Stack(
      children: [
        // OpenStreetMap tile map via flutter_map
        Positioned.fill(
          child: RepaintBoundary(
            child: AnimatedContainer(
              duration: reduceMotion ? Duration.zero : kThemeAnimationDuration,
              curve: Curves.easeOutCubic,
              transformAlignment: Alignment.center,
              transform: mapTransform,
              child: FlutterMap(
              key: _mapKey,
              mapController: _mapController,
              options: MapOptions(
                initialCenter: initialCenter,
                initialZoom: 12.0,
                minZoom: 1.0,
                maxZoom: 18.0,
                interactionOptions: InteractionOptions(
                  flags: uiState.isDraggingSelectedStop
                      ? (InteractiveFlag.all & ~InteractiveFlag.drag)
                      : InteractiveFlag.all,
                ),
                onMapReady: _syncVisibleMapBounds,
                onMapEvent: (event) {
                  if (event is MapEventMoveEnd ||
                      event is MapEventScrollWheelZoom ||
                      event is MapEventDoubleTapZoomEnd ||
                      event is MapEventFlingAnimationEnd) {
                    _syncVisibleMapBounds();
                  }
                },
                onPositionChanged: (camera, hasGesture) {
                  final zoom = camera.zoom;
                  final thresholdChanged =
                      (zoom >= _minPlaceBubbleZoom) !=
                      (_currentMapZoom >= _minPlaceBubbleZoom);
                  _currentMapZoom = zoom;
                  if (thresholdChanged) {
                    setState(() {});
                  }
                  if (hasGesture &&
                      uiState.isNavigating &&
                      (uiState.activeNavigation?.isCameraFollowing ?? false)) {
                    ref
                        .read(exploreUiProvider.notifier)
                        .setNavigationCameraFollowing(false);
                  }
                },
                onTap: (tapPosition, _) {
                  if (uiState.sheetMode == ExploreSheetMode.search) {
                    ref.read(exploreUiProvider.notifier).closeOverlay();
                    return;
                  }
                  if (uiState.isNavigating || uiState.isDraggingSelectedStop) {
                    return;
                  }
                  final rel = tapPosition.relative;
                  if (rel == null) return;
                  final hitStopId = _hitTestStop(rel, uiState);
                  if (hitStopId != null) {
                    ref.read(exploreUiProvider.notifier).selectStop(hitStopId);
                    return;
                  }
                  final hitLegIdx = _hitTestLeg(rel, uiState);
                  if (hitLegIdx != null) {
                    ref.read(exploreUiProvider.notifier).selectLeg(hitLegIdx);
                    return;
                  }
                  if (uiState.selectionKind != TripSelectionKind.none) {
                    ref.read(exploreUiProvider.notifier).clearTripSelection();
                  } else if (uiState.sheetMode == ExploreSheetMode.createStop ||
                      uiState.sheetMode ==
                          ExploreSheetMode.destinationSelected ||
                      uiState.sheetMode == ExploreSheetMode.navigationPreview ||
                      uiState.droppedPinCoordinate != null) {
                    ref.read(exploreUiProvider.notifier).closeOverlay();
                  }
                },
                onLongPress: (tapPosition, latLng) {
                  if (uiState.isNavigating || uiState.isDraggingSelectedStop) {
                    return;
                  }
                  final rel = tapPosition.relative;
                  if (rel != null &&
                      _hitTestStop(rel, uiState, hitRadius: 36.0) != null) {
                    return;
                  }
                  ref
                      .read(exploreUiProvider.notifier)
                      .dropPinAndCalculateRoute(
                        pinCoordinate: latLng,
                        boundingBox: boundingBox,
                        knownPlaces: places,
                      );
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.sakaysaan.sakaysaan',
                  tileProvider: customTileProvider,
                ),
                // Polylines: selected jeepney route stops + confirmed legs + active preview
                PolylineLayer(
                  polylines: [
                    for (final seg in routeDisplaySegments)
                      if (seg.length >= 2)
                        Polyline(
                          points: seg,
                          strokeWidth: 5.0,
                          color: selectedRouteStyle?.color ?? AppColors.primary,
                          borderStrokeWidth: 2.0,
                          borderColor: Colors.white,
                        ),
                    ...dimmedLegPolylines,
                    ...normalLegPolylines,
                    ...highlightedLegPolylines,
                    if (uiState.routeCoordinates.length >= 2)
                      Polyline(
                        points: uiState.routeCoordinates,
                        strokeWidth:
                            uiState.optionMode == ExploreOptionMode.walk
                            ? 5.5
                            : 5.0,
                        pattern: uiState.optionMode == ExploreOptionMode.walk
                            ? const StrokePattern.dotted(spacingFactor: 2.0)
                            : const StrokePattern.solid(),
                        color: uiState.optionMode.supportsRouteSelection &&
                                selectedRouteStyle != null &&
                                selectedRouteStyle.mode ==
                                    uiState.optionMode.transportMode
                            ? selectedRouteStyle.color
                            : _brandColorForMode(uiState.optionMode),
                        borderStrokeWidth:
                            uiState.optionMode == ExploreOptionMode.walk
                            ? 1.5
                            : 2.0,
                        borderColor: Colors.white,
                      ),
                  ],
                ),
                // Markers: places, tricycle zone places, route stops, user location, confirmed stops, dropped pin
                MarkerLayer(
                  markers: [
                    if (uiState.locationPermissionGranted)
                      Marker(
                        point: userCoord,
                        width: 40,
                        height: 40,
                        child: _UserCurrentLocationDot(
                          headingDegrees: uiState.isNavigating
                              ? uiState.activeNavigation?.headingDegrees
                              : null,
                        ),
                      ),
                    for (final place in visiblePlaces)
                      Marker(
                        point: LatLng(place.latitude!, place.longitude!),
                        width: 120,
                        height: 62,
                        child: GestureDetector(
                          onTap: () => ref
                              .read(exploreUiProvider.notifier)
                              .selectPlace(place),
                          child: _MapPlaceMarker(
                            label: place.name,
                            selected: uiState.selectedPlace?.id == place.id,
                            isTricycleZonePlace: zonePlaceIds.contains(
                              place.id,
                            ),
                          ),
                        ),
                      ),
                    if (uiState.selectedPlace != null &&
                        uiState.selectedPlace!.hasCoordinates &&
                        uiState.droppedPinCoordinate == null &&
                        !uiState.isWholeTripPreview &&
                        !seenPlaceIds.contains(uiState.selectedPlace!.id))
                      Marker(
                        point: LatLng(
                          uiState.selectedPlace!.latitude!,
                          uiState.selectedPlace!.longitude!,
                        ),
                        width: 120,
                        height: 62,
                        child: _MapPlaceMarker(
                          label: uiState.selectedPlace!.name,
                          selected: true,
                          isTricycleZonePlace: false,
                        ),
                      ),
                    for (final stop in selectedRouteStops.where(
                      (s) => s.hasCoordinates,
                    ))
                      Marker(
                        point: LatLng(stop.latitude!, stop.longitude!),
                        width: 34,
                        height: 34,
                        child: Tooltip(
                          message: '${stop.stopOrder}. ${stop.stopName}',
                          child: _RouteStopBadgeMarker(order: stop.stopOrder),
                        ),
                      ),
                    for (var i = 0; i < uiState.createdStops.length; i++)
                      () {
                        final stop = uiState.createdStops[i];
                        final isStopSelected =
                            !uiState.isNavigating &&
                            uiState.selectionKind == TripSelectionKind.stop &&
                            uiState.selectedStopId == stop.id;
                        final canDragSelected =
                            isStopSelected &&
                            !uiState.isNavigating &&
                            !uiState.isEditingSelectedItem;
                        return Marker(
                          point: uiState.displayCoordinateForStop(i),
                          width: 150,
                          height: 84,
                          child: SizedBox(
                            width: 150,
                            height: 84,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Positioned(
                                  top: 0,
                                  child: IgnorePointer(
                                    child: Container(
                                      constraints: const BoxConstraints(
                                        maxWidth: 144,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isStopSelected
                                            ? AppColors.primary
                                            : AppColors.textPrimary,
                                        borderRadius: BorderRadius.circular(10),
                                        boxShadow: AppColors.searchShadow,
                                      ),
                                      child: Text(
                                        stop.place.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                GestureDetector(
                                  key: ValueKey('trip_stop_marker_${stop.id}'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: uiState.isNavigating
                                      ? null
                                      : () => ref
                                            .read(exploreUiProvider.notifier)
                                            .selectStop(stop.id),
                                  onLongPressStart: canDragSelected
                                      ? (_) => ref
                                            .read(exploreUiProvider.notifier)
                                            .startDraggingSelectedStop()
                                      : null,
                                  onLongPressMoveUpdate: canDragSelected
                                      ? (d) => _updateStopDragAtGlobal(
                                          d.globalPosition,
                                        )
                                      : null,
                                  onLongPressEnd: canDragSelected
                                      ? (d) => _finishStopDragAtGlobal(
                                          d.globalPosition,
                                          stop.id,
                                          uiState,
                                          places,
                                        )
                                      : null,
                                  onLongPressCancel: canDragSelected
                                      ? () => ref
                                            .read(exploreUiProvider.notifier)
                                            .cancelDraggingSelectedStop()
                                      : null,
                                  onPanStart: canDragSelected
                                      ? (_) => ref
                                            .read(exploreUiProvider.notifier)
                                            .startDraggingSelectedStop()
                                      : null,
                                  onPanUpdate: canDragSelected
                                      ? (d) => _updateStopDragAtGlobal(
                                          d.globalPosition,
                                        )
                                      : null,
                                  onPanEnd: canDragSelected
                                      ? (d) => _finishStopDragAtGlobal(
                                          d.globalPosition,
                                          stop.id,
                                          uiState,
                                          places,
                                        )
                                      : null,
                                  onPanCancel: canDragSelected
                                      ? () => ref
                                            .read(exploreUiProvider.notifier)
                                            .cancelDraggingSelectedStop()
                                      : null,
                                  child: Opacity(
                                    opacity: isOneOffPinNavigation ? 0.55 : 1.0,
                                    child: SizedBox(
                                      width: 56,
                                      height: 56,
                                      child: Center(
                                        child: _ConfirmedStopDot(
                                          stopNumber: i + 1,
                                          selected: isStopSelected,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }(),
                    if (uiState.isNavigating &&
                        uiState.activeNavigation?.unconfirmedPinCoordinate !=
                            null)
                      Marker(
                        point: uiState
                            .activeNavigation!
                            .unconfirmedPinCoordinate!,
                        width: 150,
                        height: 66,
                        alignment: Alignment.topCenter,
                        child: _DroppedMapPinMarker(
                          label:
                              uiState
                                  .activeNavigation!
                                  .unconfirmedPinPlace
                                  ?.name ??
                              'Destination',
                        ),
                      ),
                    if (uiState.droppedPinCoordinate != null &&
                        !uiState.isNavigating)
                      Marker(
                        point: uiState.droppedPinCoordinate!,
                        width: 150,
                        height: 66,
                        alignment: Alignment.topCenter,
                        child: GestureDetector(
                          key: const ValueKey('unconfirmed_dropped_pin_marker'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => ref
                              .read(exploreUiProvider.notifier)
                              .reopenCreateStopForPendingPin(),
                          child: _DroppedMapPinMarker(
                            label:
                                uiState.droppedPinPlace?.name ?? 'Dropped Pin',
                          ),
                        ),
                      ),
                  ],
                ),
                // Required OpenStreetMap attribution (always visible; moved out of bottom-left during active navigation)
                DefaultTextStyle.merge(
                  style: const TextStyle(fontSize: 7),
                  child: SimpleAttributionWidget(
                    alignment: uiState.isNavigating
                        ? Alignment.topRight
                        : Alignment.bottomLeft,
                    source: const Text(
                      'OpenStreetMap contributors',
                      style: TextStyle(fontSize: 7),
                    ),
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Map data © OpenStreetMap contributors (ODbL).',
                          ),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            ),
          ),
        ),

        // Top Sample Banner + Route Status Banner + Floating Search Bar + Layer Chips
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              SampleDataBanner(visible: hasSample),
              AnimatedSwitcher(
                duration: kThemeAnimationDuration,
                transitionBuilder: (child, animation) =>
                    FadeTransition(opacity: animation, child: child),
                child: uiState.routeStatusMessage != null
                    ? _RouteStatusBanner(
                        key: ValueKey(uiState.routeStatusMessage),
                        message: uiState.routeStatusMessage!,
                        showGrantAction: !uiState.locationPermissionGranted,
                        onGrantPermission: () =>
                            _recenterToGps(showControlsIfUnavailable: true),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 16),
              if (uiState.isNavigating &&
                  uiState.activeNavigation != null &&
                  !uiState.activeNavigation!.isShowingSummary) ...[
                Center(
                  child: FilledButton.icon(
                    key: const ValueKey('stop_navigation_top_button'),
                    onPressed: _confirmStopNavigation,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.background,
                      foregroundColor: const Color(0xFFDE350B),
                      elevation: 4,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                        side: const BorderSide(
                          color: Color(0xFFDE350B),
                          width: 1.5,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    label: const Text(
                      'Stop navigation',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (uiState.activeNavigation!.isGpsWeakOrLost) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: Container(
                      key: const ValueKey('gps_weak_notice_banner'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.background.withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: AppColors.searchShadow,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.gps_off_rounded,
                            size: 16,
                            color: Color(0xFFDE350B),
                          ),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'GPS signal weak — keeping last known position',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ] else if (!uiState.isNavigating) ...[
                Center(
                  child: AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : kThemeAnimationDuration,
                    transitionBuilder: (child, animation) =>
                        FadeTransition(opacity: animation, child: child),
                    child: uiState.sheetMode == ExploreSheetMode.search
                        ? _ActiveSearchBar(
                            key: const ValueKey('active_search_bar'),
                            controller: _searchController,
                            onBack: () {
                              _searchController.clear();
                              ref
                                  .read(exploreUiProvider.notifier)
                                  .closeOverlay();
                            },
                            onChanged: (value) => ref
                                .read(exploreUiProvider.notifier)
                                .setSearchQuery(value),
                            onSubmitted: (value) => ref
                                .read(exploreUiProvider.notifier)
                                .submitSearch(value),
                            onClear: () {
                              _searchController.clear();
                              ref
                                  .read(exploreUiProvider.notifier)
                                  .setSearchQuery('');
                            },
                          )
                        : _IdleSearchBar(
                            key: const ValueKey('idle_search_bar'),
                            onTap: () {
                              _searchController.text = uiState.searchQuery;
                              ref.read(exploreUiProvider.notifier).openSearch();
                            },
                          ),
                  ),
                ),
                if (uiState.sheetMode != ExploreSheetMode.search) ...[
                  const SizedBox(height: 10),
                  _MapLayerControlsRow(
                    selectedRoute: selectedMapRoute,
                    selectedRouteId: uiState.selectedMapRouteId,
                    tripStopCount: uiState.createdStops.length,
                    onSelectEntireTrip: () => ref
                        .read(exploreUiProvider.notifier)
                        .selectEntireRoute(),
                    onPickRoute: (routeId) {
                      ref
                          .read(exploreUiProvider.notifier)
                          .selectMapRoute(routeId);
                    },
                  ),
                ],
              ],
              const SizedBox(height: 6),
              Flexible(
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : kThemeAnimationDuration,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    if (reduceMotion) {
                      return FadeTransition(opacity: animation, child: child);
                    }
                    return FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        alignment: Alignment.topCenter,
                        scale: Tween<double>(
                          begin: 0.95,
                          end: 1.0,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child:
                      !uiState.isNavigating &&
                          uiState.sheetMode == ExploreSheetMode.search
                      ? _SearchDropdownMenu(
                          key: const ValueKey('search_dropdown_menu'),
                          query: uiState.searchQuery,
                          places: places,
                          remotePlaces: uiState.remoteSearchResults,
                          isSearchingRemote: uiState.isSearchingRemote,
                          searchStatusMessage: uiState.searchStatusMessage,
                          recentSearches: uiState.recentSearches,
                          routes: searchRoutes,
                          onSelectPlace: (place) {
                            _searchController.clear();
                            ref
                                .read(exploreUiProvider.notifier)
                                .selectPlace(place);
                            if (place.hasCoordinates) {
                              _mapController.move(
                                LatLng(place.latitude!, place.longitude!),
                                15.5,
                              );
                            }
                          },
                          onSelectRoute: (route) {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    RouteDetailScreen(routeId: route.id),
                              ),
                            );
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),

        // Live Navigation Bottom-Left Circular Badges (Speed & Fare)
        if (uiState.isNavigating &&
            uiState.activeNavigation != null &&
            !uiState.activeNavigation!.isShowingSummary)
          AnimatedPositioned(
            duration: reduceMotion ? Duration.zero : kTabScrollDuration,
            curve: Curves.easeOutCubic,
            left: 16,
            bottom: uiState.activeNavigation!.isSheetExpanded
                ? (MediaQuery.sizeOf(context).height * 0.55).clamp(320.0, 420.0)
                : 232.0,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _NavigationCircularBadge(
                  key: const ValueKey('nav_speed_badge'),
                  valueText:
                      '${uiState.activeNavigation!.speedKmh < 1.0 ? 0 : uiState.activeNavigation!.speedKmh.round()}',
                  unitText: 'km/h',
                ),
                if (uiState.activeNavigation!.showFareBadge) ...[
                  const SizedBox(width: 10),
                  _NavigationCircularBadge(
                    key: const ValueKey('nav_fare_badge'),
                    valueText:
                        '₱${uiState.activeNavigation!.runningFare.toStringAsFixed(2)}',
                    unitText: 'FARE',
                    accentBorder: true,
                  ),
                ],
              ],
            ),
          ),

        // Navigation Recenter Button (right side when manual pan/zoom disengages follow mode)
        if (uiState.isNavigating &&
            uiState.activeNavigation != null &&
            !uiState.activeNavigation!.isShowingSummary &&
            !uiState.activeNavigation!.isCameraFollowing)
          AnimatedPositioned(
            duration: reduceMotion ? Duration.zero : kTabScrollDuration,
            curve: Curves.easeOutCubic,
            right: 16,
            bottom: uiState.activeNavigation!.isSheetExpanded
                ? (MediaQuery.sizeOf(context).height * 0.55).clamp(320.0, 420.0)
                : 232.0,
            child: FilledButton.icon(
              key: const ValueKey('nav_recenter_button'),
              onPressed: () {
                ref.read(exploreUiProvider.notifier).recenterNavigationCamera();
                final pos = uiState.userCoordinate;
                if (pos != null) {
                  _mapController.moveAndRotate(
                    pos,
                    17.0,
                    -uiState.activeNavigation!.headingDegrees,
                  );
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.background,
                foregroundColor: AppColors.primary,
                elevation: 4,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: const BorderSide(color: AppColors.primary, width: 1.5),
                ),
              ),
              icon: const Icon(Icons.navigation_rounded, size: 18),
              label: const Text(
                'Recenter',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ),

        // Floating GPS & Ask AI buttons (hidden during active navigation)
        if (!uiState.isNavigating)
          Positioned(
            right: 15,
            bottom: showTripSummaryPeek ? 84 : 60,
            child: IgnorePointer(
              ignoring: isAiOpen,
              child: AnimatedOpacity(
                duration: reduceMotion
                    ? Duration.zero
                    : kThemeAnimationDuration,
                curve: Curves.easeOutCubic,
                opacity: isAiOpen ? 0.0 : 1.0,
                child: AnimatedSlide(
                  duration: reduceMotion ? Duration.zero : kTabScrollDuration,
                  curve: Curves.easeOutCubic,
                  offset: Offset(0, isBottomSheetOpen ? -2.1 : 0.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _FloatingCircleButton(
                        tooltip: 'Recenter map',
                        backgroundColor: AppColors.background,
                        borderColor: AppColors.stroke,
                        onTap: () =>
                            _recenterToGps(showControlsIfUnavailable: true),
                        child: Icon(
                          uiState.locationPermissionGranted
                              ? Icons.gps_fixed
                              : Icons.location_disabled,
                          size: 28,
                          color: uiState.locationPermissionGranted
                              ? AppColors.textPrimary
                              : AppColors.dimmerText,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _FloatingCircleButton(
                        tooltip: 'Ask SakaySaan AI',
                        backgroundColor: AppColors.primary,
                        onTap: () => ref
                            .read(exploreUiProvider.notifier)
                            .openAiAssistant(),
                        child: const AiSparkleIcon(
                          size: 27,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        if (showTripSummaryPeek)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _CollapsedTripSummaryBar(
              key: const ValueKey('trip_summary_pull_up_bar'),
              uiState: uiState,
              onOpen: () =>
                  ref.read(exploreUiProvider.notifier).selectEntireRoute(),
            ),
          ),

        // Animated Bottom Sheet Host
        _AnimatedExploreBottomSheetHost(
          activeChild: activeSheet,
          blockMapInteraction:
              uiState.sheetMode == ExploreSheetMode.aiAssistant,
          preventDismiss: uiState.isNavigating,
          isExpanded:
              uiState.sheetMode == ExploreSheetMode.entireRoute
              ? _isTripSummaryExpanded
              : (uiState.activeNavigation?.isSheetExpanded ?? false),
          onExpandChanged:
              uiState.isNavigating &&
                  uiState.activeNavigation != null &&
                  !uiState.activeNavigation!.isSingleDestination &&
                  !uiState.activeNavigation!.isShowingSummary
              ? (expanded) => ref
                    .read(exploreUiProvider.notifier)
                    .setNavigationSheetExpanded(expanded)
              : (uiState.sheetMode == ExploreSheetMode.entireRoute
                    ? (expanded) =>
                          setState(() => _isTripSummaryExpanded = expanded)
                    : null),
          onDismiss: () {
            if (!uiState.isNavigating) {
              setState(() => _isTripSummaryExpanded = false);
              ref.read(exploreUiProvider.notifier).closeOverlay();
            }
          },
        ),
      ],
    );
  }

  void _showLocationControlsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final state = ref.watch(exploreUiProvider);
          return Container(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            decoration: const BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              boxShadow: AppColors.floatingShadow,
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 57,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Map & Location Controls',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Long-press anywhere on the map to drop a pin and calculate the shortest route from your current location.',
                    style: TextStyle(fontSize: 14, color: AppColors.dimmerText),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Location permission granted'),
                    subtitle: const Text(
                      'Toggle to test permission-denied handling',
                    ),
                    value: state.locationPermissionGranted,
                    onChanged: (v) => ref
                        .read(exploreUiProvider.notifier)
                        .setLocationPermissionGranted(v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Simulate offline mode (no internet)'),
                    subtitle: const Text(
                      'Uses offline shortest-route fallback on long-press',
                    ),
                    value: state.isOffline,
                    onChanged: (v) =>
                        ref.read(exploreUiProvider.notifier).setOfflineMode(v),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MapLayerControlsRow extends StatelessWidget {
  const _MapLayerControlsRow({
    required this.selectedRoute,
    required this.selectedRouteId,
    required this.tripStopCount,
    required this.onSelectEntireTrip,
    required this.onPickRoute,
  });

  final JeepneyRoute? selectedRoute;
  final String? selectedRouteId;
  final int tripStopCount;
  final VoidCallback onSelectEntireTrip;
  final ValueChanged<String?> onPickRoute;

  @override
  Widget build(BuildContext context) {
    final activeRoute = selectedRoute;
    final activeRouteStyle = activeRoute != null
        ? styleForTransportMode(activeRoute.mode)
        : null;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          _LayerFilterPill(
            icon: activeRouteStyle?.icon ?? Icons.directions_transit_outlined,
            label: activeRoute != null
                ? 'Route: ${activeRoute.code}'
                : 'All Routes',
            active: activeRoute != null,
            activeColor: activeRouteStyle?.color ?? AppColors.primary,
            onTap: () async {
              final chosen = await showModalBottomSheet<String?>(
                context: context,
                isScrollControlled: true,
                builder: (ctx) => _ViewportRoutePickerSheet(
                  selectedRouteId: selectedRouteId,
                ),
              );
              if (chosen == '__none__') {
                onPickRoute(null);
              } else if (chosen != null) {
                onPickRoute(chosen);
              }
            },
          ),
          if (tripStopCount > 0) ...[
            const SizedBox(width: 8),
            _LayerFilterPill(
              icon: Icons.alt_route_rounded,
              label:
                  'Trip ($tripStopCount ${tripStopCount == 1 ? 'stop' : 'stops'})',
              active: true,
              activeColor: AppColors.primary,
              onTap: onSelectEntireTrip,
            ),
          ],
        ],
      ),
    );
  }
}

class _ViewportRoutePickerSheet extends ConsumerStatefulWidget {
  const _ViewportRoutePickerSheet({
    required this.selectedRouteId,
  });

  final String? selectedRouteId;

  @override
  ConsumerState<_ViewportRoutePickerSheet> createState() =>
      _ViewportRoutePickerSheetState();
}

class _ViewportRoutePickerSheetState
    extends ConsumerState<_ViewportRoutePickerSheet> {
  TransportMode? _modeFilter;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final routesAsync = ref.watch(visibleMapRoutesProvider);
    final routes = routesAsync.value ?? const <JeepneyRoute>[];
    if (routesAsync.isLoading && !routesAsync.hasValue) {
      return const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final presentModes = TransportMode.values
        .where((m) => routes.any((r) => r.mode == m))
        .toList(growable: false);
    final q = _query.trim().toLowerCase();
    final matching = routes
        .where((r) {
          if (_modeFilter != null && r.mode != _modeFilter) return false;
          if (q.isEmpty) return true;
          return r.code.toLowerCase().contains(q) ||
              r.name.toLowerCase().contains(q) ||
              r.origin.toLowerCase().contains(q) ||
              r.destination.toLowerCase().contains(q);
        })
        .toList(growable: false);
    final capped = matching.take(60).toList(growable: false);
    final hasMultipleModes = presentModes.length > 1;
    final showSearch = routes.length > 8;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showSearch) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Routes in current map view (${routes.length})',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Pan or zoom the map to see routes in another area.',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      onChanged: (value) => setState(() => _query = value),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search, size: 20),
                        hintText: 'Filter visible routes',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (hasMultipleModes)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text('All'),
                        selected: _modeFilter == null,
                        onSelected: (_) => setState(() => _modeFilter = null),
                      ),
                    ),
                    for (final mode in presentModes)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: VehicleTypeLogo(
                            mode: mode,
                            size: 20,
                            showTag: false,
                          ),
                          label: Text(mode.label),
                          selected: _modeFilter == mode,
                          onSelected: (_) => setState(() => _modeFilter = mode),
                        ),
                      ),
                  ],
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: const Icon(Icons.layers_clear_outlined),
                    title: const Text('Hide route line'),
                    onTap: () => Navigator.pop(context, '__none__'),
                  ),
                  if (capped.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          'No routes in your current map view match this filter.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  else
                    for (final r in capped)
                      ListTile(
                        leading: VehicleTypeLogo(mode: r.mode, size: 36),
                        title: Text('${r.code} • ${r.name}'),
                        subtitle: Text(
                          '${r.mode.label} • ${r.origin} → ${r.destination}',
                        ),
                        trailing: r.id == widget.selectedRouteId
                            ? const Icon(
                                Icons.check,
                                color: AppColors.primary,
                              )
                            : null,
                        onTap: () => Navigator.pop(context, r.id),
                      ),
                  if (matching.length > capped.length)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                      child: Text(
                        'Showing first ${capped.length} of ${matching.length} visible routes. Zoom in or search to narrow down.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LayerFilterPill extends StatelessWidget {
  const _LayerFilterPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.activeColor = AppColors.primary,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? activeColor : AppColors.background,
      borderRadius: BorderRadius.circular(20),
      elevation: 2,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: active ? activeColor : AppColors.stroke),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? Colors.white : AppColors.textPrimary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: active ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RouteStopBadgeMarker extends StatelessWidget {
  const _RouteStopBadgeMarker({required this.order});

  final int order;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: AppColors.searchShadow,
      ),
      child: Text(
        '$order',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// Manages entrance, exit, drag-to-dismiss, background dim fade, and delayed
/// unmounting for all Explore bottom sheets using GPU-friendly transforms.
class _AnimatedExploreBottomSheetHost extends StatefulWidget {
  const _AnimatedExploreBottomSheetHost({
    required this.activeChild,
    required this.onDismiss,
    this.blockMapInteraction = true,
    this.preventDismiss = false,
    this.isExpanded = false,
    this.onExpandChanged,
  });

  final Widget? activeChild;
  final VoidCallback onDismiss;
  final bool blockMapInteraction;
  final bool preventDismiss;
  final bool isExpanded;
  final ValueChanged<bool>? onExpandChanged;

  @override
  State<_AnimatedExploreBottomSheetHost> createState() =>
      _AnimatedExploreBottomSheetHostState();
}

class _AnimatedExploreBottomSheetHostState
    extends State<_AnimatedExploreBottomSheetHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final GlobalKey _sheetBoxKey = GlobalKey();
  Widget? _retainedChild;
  double _accumulatedDragDy = 0.0;
  bool _collapsedThisDrag = false;

  @override
  void initState() {
    super.initState();
    _retainedChild = widget.activeChild;
    _controller =
        AnimationController(
          vsync: this,
          duration: kTabScrollDuration,
          value: widget.activeChild != null ? 1.0 : 0.0,
        )..addStatusListener((status) {
          if (status == AnimationStatus.dismissed &&
              widget.activeChild == null &&
              _retainedChild != null) {
            setState(() {
              _retainedChild = null;
            });
          }
        });
  }

  @override
  void didUpdateWidget(covariant _AnimatedExploreBottomSheetHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeChild != null) {
      _retainedChild = widget.activeChild;
      _controller.forward();
    } else if (oldWidget.activeChild != null && widget.activeChild == null) {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final dy = details.primaryDelta ?? 0.0;
    if (widget.preventDismiss) {
      _accumulatedDragDy += dy;
      if (_accumulatedDragDy < -24.0) {
        widget.onExpandChanged?.call(true);
        _accumulatedDragDy = 0.0;
      } else if (_accumulatedDragDy > 24.0) {
        widget.onExpandChanged?.call(false);
        _accumulatedDragDy = 0.0;
      }
      return;
    }
    if (widget.onExpandChanged != null) {
      if (dy < 0 && _controller.value >= 0.99 && !widget.isExpanded) {
        _accumulatedDragDy += dy;
        if (_accumulatedDragDy < -20.0) {
          widget.onExpandChanged!(true);
          _accumulatedDragDy = 0.0;
        }
        return;
      }
      if (dy > 0 && widget.isExpanded) {
        _accumulatedDragDy += dy;
        if (_accumulatedDragDy > 24.0) {
          widget.onExpandChanged!(false);
          _accumulatedDragDy = 0.0;
          _collapsedThisDrag = true;
        }
        return;
      }
      if (_collapsedThisDrag) return;
    }
    final box = _sheetBoxKey.currentContext?.findRenderObject() as RenderBox?;
    final height = (box?.size.height ?? 320.0).clamp(120.0, 900.0);
    final delta = dy / height;
    _controller.value = (_controller.value - delta).clamp(0.0, 1.0);
  }

  void _handleDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0.0;
    _accumulatedDragDy = 0.0;
    if (widget.preventDismiss) {
      if (velocity < -120.0) {
        widget.onExpandChanged?.call(true);
      } else if (velocity > 120.0) {
        widget.onExpandChanged?.call(false);
      }
      _controller.forward();
      return;
    }
    if (widget.onExpandChanged != null) {
      if (velocity < -120.0 && !widget.isExpanded) {
        widget.onExpandChanged!(true);
        _collapsedThisDrag = false;
        _controller.forward();
        return;
      }
      if (widget.isExpanded && velocity > 120.0) {
        widget.onExpandChanged!(false);
        _collapsedThisDrag = false;
        _controller.forward();
        return;
      }
      if (_collapsedThisDrag) {
        _collapsedThisDrag = false;
        _controller.forward();
        return;
      }
    }
    _collapsedThisDrag = false;
    if (velocity > 550.0 || _controller.value < 0.62) {
      widget.onDismiss();
    } else {
      _controller.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_retainedChild == null) return const SizedBox.shrink();

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _controller.duration = reduceMotion ? Duration.zero : kTabScrollDuration;
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final sheetContent = GestureDetector(
      key: _sheetBoxKey,
      onVerticalDragUpdate: _handleDragUpdate,
      onVerticalDragEnd: _handleDragEnd,
      child: AnimatedSwitcher(
        duration: reduceMotion ? Duration.zero : kThemeAnimationDuration,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: _retainedChild,
      ),
    );

    return Stack(
      children: [
        if (widget.blockMapInteraction &&
            (widget.activeChild != null || _controller.isAnimating))
          Positioned.fill(
            child: IgnorePointer(
              ignoring: widget.activeChild == null,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: widget.onDismiss,
                child: FadeTransition(
                  opacity: curved,
                  child: const ColoredBox(color: Color(0x26000000)),
                ),
              ),
            ),
          ),
        Align(
          alignment: Alignment.bottomCenter,
          child: reduceMotion
              ? FadeTransition(opacity: curved, child: sheetContent)
              : FadeTransition(
                  opacity: curved,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(curved),
                    child: sheetContent,
                  ),
                ),
        ),
      ],
    );
  }
}

class _UserCurrentLocationDot extends StatelessWidget {
  const _UserCurrentLocationDot({this.headingDegrees});

  final double? headingDegrees;

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.22),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: AppColors.primary,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: AppColors.searchShadow,
        ),
      ),
    );
    if (headingDegrees == null) {
      return dot;
    }
    return Transform.rotate(
      angle: headingDegrees! * (math.pi / 180.0),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Positioned(
            top: 0,
            child: Icon(
              Icons.navigation_rounded,
              size: 16,
              color: AppColors.primary,
            ),
          ),
          dot,
        ],
      ),
    );
  }
}

class _DroppedMapPinMarker extends StatelessWidget {
  const _DroppedMapPinMarker({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.textPrimary,
            borderRadius: BorderRadius.circular(10),
            boxShadow: AppColors.searchShadow,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
        const Icon(Icons.location_on, size: 36, color: AppColors.primary),
      ],
    );
  }
}

class _RouteStatusBanner extends StatelessWidget {
  const _RouteStatusBanner({
    super.key,
    required this.message,
    required this.showGrantAction,
    required this.onGrantPermission,
  });

  final String message;
  final bool showGrantAction;
  final VoidCallback onGrantPermission;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: AppColors.textPrimary.withValues(alpha: 0.92),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          if (showGrantAction)
            TextButton(
              onPressed: onGrantPermission,
              child: const Text(
                'Enable',
                style: TextStyle(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MapPlaceMarker extends StatelessWidget {
  const _MapPlaceMarker({
    required this.label,
    required this.selected,
    required this.isTricycleZonePlace,
  });

  final String label;
  final bool selected;
  final bool isTricycleZonePlace;

  @override
  Widget build(BuildContext context) {
    final pinColor = selected
        ? AppColors.primary
        : (isTricycleZonePlace ? AppColors.accent : const Color(0xFF009999));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: pinColor,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: AppColors.searchShadow,
          ),
          child: Icon(
            isTricycleZonePlace
                ? Icons.electric_rickshaw_outlined
                : Icons.bookmark,
            size: 16,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 3),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _IdleSearchBar extends StatelessWidget {
  const _IdleSearchBar({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 265, maxWidth: 320),
        margin: const EdgeInsets.symmetric(horizontal: 24),
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(25),
          border: Border.all(color: AppColors.stroke),
          boxShadow: AppColors.searchShadow,
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search, size: 24, color: AppColors.textSecondary65),
            SizedBox(width: 6),
            Flexible(
              child: Text(
                'Where do you want to go?',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  height: 20 / 16,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary65,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveSearchBar extends StatelessWidget {
  const _ActiveSearchBar({
    super.key,
    required this.controller,
    required this.onBack,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final VoidCallback onBack;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 299,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: AppColors.stroke),
        boxShadow: AppColors.searchShadow,
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back, size: 20),
            color: AppColors.textPrimary,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                hintText: 'Where do you want to go?',
                hintStyle: TextStyle(color: AppColors.textSecondary65),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 6),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              onPressed: onClear,
              icon: const Icon(Icons.close, size: 18),
              color: AppColors.textPrimary,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            ),
        ],
      ),
    );
  }
}

class _SearchDropdownMenu extends StatelessWidget {
  const _SearchDropdownMenu({
    super.key,
    required this.query,
    required this.places,
    required this.remotePlaces,
    required this.isSearchingRemote,
    this.searchStatusMessage,
    required this.recentSearches,
    required this.routes,
    required this.onSelectPlace,
    required this.onSelectRoute,
  });

  final String query;
  final List<Place> places;
  final List<Place> remotePlaces;
  final bool isSearchingRemote;
  final String? searchStatusMessage;
  final List<Place> recentSearches;
  final List<JeepneyRoute> routes;
  final ValueChanged<Place> onSelectPlace;
  final ValueChanged<JeepneyRoute> onSelectRoute;

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final matchingRecent = q.isEmpty
        ? recentSearches
        : recentSearches
              .where((p) => p.name.toLowerCase().contains(q))
              .toList();
    final mergedPlaces = <Place>[];
    final seenIds = <String>{};
    final seenNames = <String>{};
    const maxPlaceResults = 30;
    const maxRouteResults = 25;

    void addUnique(Place candidate) {
      if (mergedPlaces.length >= maxPlaceResults) return;
      final normalizedName = candidate.name.trim().toLowerCase();
      if (seenIds.contains(candidate.id) || seenNames.contains(normalizedName)) {
        return;
      }
      seenIds.add(candidate.id);
      seenNames.add(normalizedName);
      mergedPlaces.add(candidate);
    }

    for (final recent in matchingRecent) {
      addUnique(recent);
      if (mergedPlaces.length >= maxPlaceResults) break;
    }
    if (mergedPlaces.length < maxPlaceResults) {
      for (final local in places) {
        if (q.isEmpty || local.name.toLowerCase().contains(q)) {
          addUnique(local);
          if (mergedPlaces.length >= maxPlaceResults) break;
        }
      }
    }
    if (mergedPlaces.length < maxPlaceResults) {
      for (final remote in remotePlaces) {
        addUnique(remote);
        if (mergedPlaces.length >= maxPlaceResults) break;
      }
    }
    final filteredRoutes = <JeepneyRoute>[];
    for (final r in routes) {
      final matches =
          q.isEmpty ||
          r.code.toLowerCase().contains(q) ||
          r.name.toLowerCase().contains(q) ||
          r.origin.toLowerCase().contains(q) ||
          r.destination.toLowerCase().contains(q);
      if (matches) {
        filteredRoutes.add(r);
        if (filteredRoutes.length >= maxRouteResults) break;
      }
    }

    return Container(
      width: 299,
      constraints: const BoxConstraints(maxHeight: 370),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.stroke),
        boxShadow: AppColors.searchShadow,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Places & Recent Searches',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            if (isSearchingRemote) ...[
              const SizedBox(height: 6),
              const LinearProgressIndicator(minHeight: 2),
            ],
            if (searchStatusMessage != null && mergedPlaces.isEmpty) ...[
              const SizedBox(height: 6),
              Text(
                searchStatusMessage!,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.dimmerText,
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (mergedPlaces.isEmpty && !isSearchingRemote)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  AppStrings.noDataYet,
                  style: TextStyle(color: AppColors.dimmerText),
                ),
              )
            else
              for (final entry in mergedPlaces.indexed) ...[
                if (entry.$1 > 0)
                  const Divider(height: 12, color: AppColors.stroke),
                InkWell(
                  onTap: () => onSelectPlace(entry.$2),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          recentSearches.any((r) => r.id == entry.$2.id)
                              ? Icons.access_time
                              : Icons.location_on_outlined,
                          size: 20,
                          color: AppColors.textPrimary,
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.$2.name,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              if (entry.$2.category != null &&
                                  entry.$2.category!.isNotEmpty)
                                Text(
                                  entry.$2.category!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.dimmerText,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            const SizedBox(height: 12),
            const Text(
              'Search by route',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            if (filteredRoutes.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  AppStrings.noDataYet,
                  style: TextStyle(color: AppColors.dimmerText),
                ),
              )
            else
              for (final entry in filteredRoutes.indexed) ...[
                if (entry.$1 > 0)
                  const Divider(height: 12, color: AppColors.stroke),
                InkWell(
                  onTap: () => onSelectRoute(entry.$2),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.directions_bus_filled_rounded,
                          size: 20,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.$2.code,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                '${entry.$2.origin} ↔ ${entry.$2.destination}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.dimmerText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _FloatingCircleButton extends StatelessWidget {
  const _FloatingCircleButton({
    required this.tooltip,
    required this.backgroundColor,
    required this.onTap,
    required this.child,
    this.borderColor,
  });

  final String tooltip;
  final Color backgroundColor;
  final Color? borderColor;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: CircleBorder(
          side: borderColor != null
              ? BorderSide(color: borderColor!)
              : BorderSide.none,
        ),
        elevation: 6,
        shadowColor: const Color(0x40000000),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(width: 60, height: 60, child: Center(child: child)),
        ),
      ),
    );
  }
}

class _ConfirmedStopDot extends StatelessWidget {
  const _ConfirmedStopDot({required this.stopNumber, this.selected = false});

  final int stopNumber;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final size = selected ? 36.0 : 28.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? AppColors.primary : AppColors.accent,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: selected ? 3.0 : 2.5),
        boxShadow: selected ? AppColors.floatingShadow : AppColors.searchShadow,
      ),
      child: Text(
        '$stopNumber',
        style: TextStyle(
          fontSize: selected ? 14 : 12,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _ModeAndRouteSelector extends StatelessWidget {
  const _ModeAndRouteSelector({
    required this.optionMode,
    required this.availableRoutes,
    required this.selectedJeepneyRouteId,
    required this.onSelectMode,
    required this.onSelectJeepneyRoute,
  });

  final ExploreOptionMode optionMode;
  final List<JeepneyRoute> availableRoutes;
  final String? selectedJeepneyRouteId;
  final ValueChanged<ExploreOptionMode> onSelectMode;
  final ValueChanged<String?> onSelectJeepneyRoute;

  @override
  Widget build(BuildContext context) {
    final activeRouteId =
        selectedJeepneyRouteId ??
        (availableRoutes.isNotEmpty ? availableRoutes.first.id : null);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ExploreModePickerRow(
          selectedMode: optionMode,
          onSelectMode: onSelectMode,
        ),
        if (optionMode.supportsRouteSelection) ...[
          const SizedBox(height: 12),
          Builder(
            builder: (context) {
              final matchingRoutes = availableRoutes
                  .where((r) => r.mode == optionMode.transportMode)
                  .toList(growable: false);
              if (matchingRoutes.isEmpty) {
                return Text(
                  'No ${optionMode.label} routes listed nearby — manual pin route will be used.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.dimmerText,
                  ),
                );
              }
              return SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: matchingRoutes.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final route = matchingRoutes[index];
                    final selected = route.id == activeRouteId;
                    final routeBrand = styleForTransportMode(route.mode).color;
                    return Material(
                      color: selected ? routeBrand : AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: () => onSelectJeepneyRoute(route.id),
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Center(
                            child: Text(
                              '${route.code} • ${route.name}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

class _CreateStopSheet extends StatelessWidget {
  const _CreateStopSheet({
    super.key,
    required this.legNumber,
    required this.fromLabel,
    required this.pinPlace,
    required this.optionMode,
    required this.availableRoutes,
    required this.selectedJeepneyRouteId,
    required this.onSelectMode,
    required this.onSelectJeepneyRoute,
    required this.onClose,
    required this.onConfirmStop,
    required this.onNavigate,
  });

  final int legNumber;
  final String fromLabel;
  final Place pinPlace;
  final ExploreOptionMode optionMode;
  final List<JeepneyRoute> availableRoutes;
  final String? selectedJeepneyRouteId;
  final ValueChanged<ExploreOptionMode> onSelectMode;
  final ValueChanged<String?> onSelectJeepneyRoute;
  final VoidCallback onClose;
  final VoidCallback onConfirmStop;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 11, 24, 24),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: GestureDetector(
              onTap: onClose,
              child: Container(
                width: 57,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textPrimary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pinPlace.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        height: 32 / 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.24,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Leg $legNumber • From $fromLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 20 / 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.dimmerText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _ModeAndRouteSelector(
            optionMode: optionMode,
            availableRoutes: availableRoutes,
            selectedJeepneyRouteId: selectedJeepneyRouteId,
            onSelectMode: onSelectMode,
            onSelectJeepneyRoute: onSelectJeepneyRoute,
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, thickness: 2, color: AppColors.surface),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 60,
                  child: FilledButton.icon(
                    onPressed: onConfirmStop,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 20),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Create stop',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: SizedBox(
                  height: 60,
                  child: FilledButton.icon(
                    onPressed: onNavigate,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.near_me_outlined, size: 20),
                    label: const Text(
                      'Navigate',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StopDetailsSheet extends StatefulWidget {
  const _StopDetailsSheet({
    super.key,
    required this.stopIndex,
    required this.totalStops,
    required this.fromLabel,
    required this.originCoordinate,
    required this.stop,
    required this.availableRoutes,
    required this.isEditing,
    required this.isRecalculating,
    required this.onClose,
    required this.onStartEdit,
    required this.onCancelEdit,
    required this.onSaveEdit,
    required this.onDelete,
  });

  final int stopIndex;
  final int totalStops;
  final String fromLabel;
  final LatLng originCoordinate;
  final CreatedLegStop stop;
  final List<JeepneyRoute> availableRoutes;
  final bool isEditing;
  final bool isRecalculating;
  final VoidCallback onClose;
  final VoidCallback onStartEdit;
  final VoidCallback onCancelEdit;
  final Future<bool> Function(ExploreOptionMode mode, String? routeId)
  onSaveEdit;
  final VoidCallback onDelete;

  @override
  State<_StopDetailsSheet> createState() => _StopDetailsSheetState();
}

class _StopDetailsSheetState extends State<_StopDetailsSheet> {
  late ExploreOptionMode _editMode;
  String? _editRouteId;

  @override
  void initState() {
    super.initState();
    _editMode = widget.stop.mode;
    _editRouteId = widget.stop.jeepneyRoute?.id;
  }

  @override
  void didUpdateWidget(covariant _StopDetailsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isEditing && widget.isEditing) {
      _editMode = widget.stop.mode;
      _editRouteId = widget.stop.jeepneyRoute?.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final km = widget.stop.computedDistanceKm(widget.originCoordinate);
    final mins = widget.stop.estimatedDurationMinutes(widget.originCoordinate);
    final routeLabel = widget.stop.jeepneyRoute != null
        ? ' (${widget.stop.jeepneyRoute!.code})'
        : '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 11, 24, 24),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: GestureDetector(
              onTap: widget.onClose,
              child: Container(
                width: 57,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textPrimary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.stop.place.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        height: 32 / 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.24,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Stop ${widget.stopIndex + 1} of ${widget.totalStops} • Reached from ${widget.fromLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 20 / 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.dimmerText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!widget.isEditing) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    _iconForMode(widget.stop.mode),
                    color: AppColors.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${widget.stop.mode.label}$routeLabel • ${km.toStringAsFixed(2)} km • ~${mins.round()} min',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 2, color: AppColors.surface),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: FilledButton.icon(
                      onPressed: widget.onStartEdit,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(21),
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text(
                        'Edit',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton.icon(
                      onPressed: widget.onDelete,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red.shade700,
                        side: BorderSide(color: Colors.red.shade300),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(21),
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text(
                        'Delete',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            _ModeAndRouteSelector(
              optionMode: _editMode,
              availableRoutes: widget.availableRoutes,
              selectedJeepneyRouteId: _editRouteId,
              onSelectMode: (m) => setState(() {
                _editMode = m;
                if (!m.supportsRouteSelection) {
                  _editRouteId = null;
                }
              }),
              onSelectJeepneyRoute: (id) => setState(() {
                _editRouteId = id;
              }),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 2, color: AppColors.surface),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton(
                      onPressed: widget.isRecalculating
                          ? null
                          : widget.onCancelEdit,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(21),
                        ),
                      ),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: FilledButton(
                      onPressed: widget.isRecalculating
                          ? null
                          : () => widget.onSaveEdit(_editMode, _editRouteId),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(21),
                        ),
                      ),
                      child: const Text(
                        'Save',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LegDetailsSheet extends StatefulWidget {
  const _LegDetailsSheet({
    super.key,
    required this.legIndex,
    required this.fromLabel,
    required this.originCoordinate,
    required this.originStopId,
    required this.destinationStop,
    required this.availableRoutes,
    required this.isEditing,
    required this.isRecalculating,
    required this.onClose,
    required this.onTapStop,
    required this.onStartEdit,
    required this.onCancelEdit,
    required this.onSaveEdit,
    required this.onSelectEntireRoute,
  });

  final int legIndex;
  final String fromLabel;
  final LatLng originCoordinate;
  final String? originStopId;
  final CreatedLegStop destinationStop;
  final List<JeepneyRoute> availableRoutes;
  final bool isEditing;
  final bool isRecalculating;
  final VoidCallback onClose;
  final ValueChanged<String> onTapStop;
  final VoidCallback onStartEdit;
  final VoidCallback onCancelEdit;
  final Future<bool> Function(ExploreOptionMode mode, String? routeId)
  onSaveEdit;
  final VoidCallback onSelectEntireRoute;

  @override
  State<_LegDetailsSheet> createState() => _LegDetailsSheetState();
}

class _LegDetailsSheetState extends State<_LegDetailsSheet> {
  late ExploreOptionMode _editMode;
  String? _editRouteId;

  @override
  void initState() {
    super.initState();
    _editMode = widget.destinationStop.mode;
    _editRouteId = widget.destinationStop.jeepneyRoute?.id;
  }

  @override
  void didUpdateWidget(covariant _LegDetailsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isEditing && widget.isEditing) {
      _editMode = widget.destinationStop.mode;
      _editRouteId = widget.destinationStop.jeepneyRoute?.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final km = widget.destinationStop.computedDistanceKm(
      widget.originCoordinate,
    );
    final mins = widget.destinationStop.estimatedDurationMinutes(
      widget.originCoordinate,
    );
    final routeSuffix = widget.destinationStop.jeepneyRoute != null
        ? ' • ${widget.destinationStop.jeepneyRoute!.code}'
        : '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 11, 24, 24),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: GestureDetector(
              onTap: widget.onClose,
              child: Container(
                width: 57,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textPrimary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              _StopLinkText(
                label: widget.fromLabel,
                onTap: widget.originStopId != null
                    ? () => widget.onTapStop(widget.originStopId!)
                    : null,
              ),
              const Text(
                '→',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              _StopLinkText(
                label: widget.destinationStop.place.name,
                onTap: () => widget.onTapStop(widget.destinationStop.id),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Leg ${widget.legIndex + 1} • ${widget.destinationStop.mode.label}$routeSuffix',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.dimmerText,
            ),
          ),
          const SizedBox(height: 10),
          if (!widget.isEditing) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    _iconForMode(widget.destinationStop.mode),
                    color: AppColors.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${km.toStringAsFixed(2)} km • ~${mins.round()} min',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 2, color: AppColors.surface),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: FilledButton.icon(
                      onPressed: widget.onStartEdit,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(21),
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text(
                        'Edit',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton(
                      onPressed: widget.onSelectEntireRoute,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(21),
                        ),
                      ),
                      child: const Text(
                        'Select entire route',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            _ModeAndRouteSelector(
              optionMode: _editMode,
              availableRoutes: widget.availableRoutes,
              selectedJeepneyRouteId: _editRouteId,
              onSelectMode: (m) => setState(() {
                _editMode = m;
                if (!m.supportsRouteSelection) {
                  _editRouteId = null;
                }
              }),
              onSelectJeepneyRoute: (id) => setState(() {
                _editRouteId = id;
              }),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, thickness: 2, color: AppColors.surface),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: OutlinedButton(
                      onPressed: widget.isRecalculating
                          ? null
                          : widget.onCancelEdit,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(21),
                        ),
                      ),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: SizedBox(
                    height: 54,
                    child: FilledButton(
                      onPressed: widget.isRecalculating
                          ? null
                          : () => widget.onSaveEdit(_editMode, _editRouteId),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(21),
                        ),
                      ),
                      child: const Text(
                        'Save',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StopLinkText extends StatelessWidget {
  const _StopLinkText({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Text(
      label,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: onTap != null ? AppColors.primary : AppColors.textPrimary,
        decoration: onTap != null ? TextDecoration.underline : null,
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
        child: child,
      ),
    );
  }
}

class _CollapsedTripSummaryBar extends StatefulWidget {
  const _CollapsedTripSummaryBar({
    super.key,
    required this.uiState,
    required this.onOpen,
  });

  final ExploreUiState uiState;
  final VoidCallback onOpen;

  @override
  State<_CollapsedTripSummaryBar> createState() =>
      _CollapsedTripSummaryBarState();
}

class _CollapsedTripSummaryBarState extends State<_CollapsedTripSummaryBar> {
  double _dragDy = 0.0;

  @override
  Widget build(BuildContext context) {
    final stops = widget.uiState.createdStops;
    var totalKm = 0.0;
    var totalMins = 0.0;
    for (var i = 0; i < stops.length; i++) {
      final origin = widget.uiState.legOriginCoordinate(i);
      totalKm += stops[i].computedDistanceKm(origin);
      totalMins += stops[i].estimatedDurationMinutes(origin);
    }

    return GestureDetector(
      onTap: widget.onOpen,
      onVerticalDragStart: (_) => _dragDy = 0.0,
      onVerticalDragUpdate: (details) {
        _dragDy += details.primaryDelta ?? 0.0;
        if (_dragDy <= -16.0) {
          _dragDy = 0.0;
          widget.onOpen();
        }
      },
      onVerticalDragEnd: (details) {
        _dragDy = 0.0;
        if ((details.primaryVelocity ?? 0.0) < -120.0) {
          widget.onOpen();
        }
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 8, 16, 12),
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: AppColors.floatingShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 57,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.textPrimary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.route_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Trip Summary',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        '${stops.length} ${stops.length == 1 ? 'stop' : 'stops'} • ${totalKm.toStringAsFixed(2)} km • ~${totalMins.round()} min',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.dimmerText,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: 24,
                  color: AppColors.textPrimary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EntireRouteSummarySheet extends StatelessWidget {
  const _EntireRouteSummarySheet({
    super.key,
    required this.uiState,
    this.isExpanded = false,
    this.onToggleExpand,
    required this.onClose,
    required this.onTapLeg,
    required this.onTapStop,
    required this.onClearTrip,
    required this.onSaveTrip,
    required this.onStartNavigation,
  });

  final ExploreUiState uiState;
  final bool isExpanded;
  final VoidCallback? onToggleExpand;
  final VoidCallback onClose;
  final ValueChanged<int> onTapLeg;
  final ValueChanged<String> onTapStop;
  final VoidCallback onClearTrip;
  final VoidCallback onSaveTrip;
  final VoidCallback onStartNavigation;

  @override
  Widget build(BuildContext context) {
    final stops = uiState.createdStops;
    var totalKm = 0.0;
    var totalMins = 0.0;
    for (var i = 0; i < stops.length; i++) {
      final origin = uiState.legOriginCoordinate(i);
      totalKm += stops[i].computedDistanceKm(origin);
      totalMins += stops[i].estimatedDurationMinutes(origin);
    }
    final listMaxHeight = isExpanded
        ? (MediaQuery.sizeOf(context).height * 0.50).clamp(240.0, 440.0)
        : 190.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 11, 24, 24),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: GestureDetector(
              onTap: onClose,
              child: Container(
                width: 57,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textPrimary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Trip Summary',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (onToggleExpand != null) ...[
                          const SizedBox(width: 4),
                          IconButton(
                            key: const ValueKey('trip_summary_expand_button'),
                            onPressed: onToggleExpand,
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            tooltip: isExpanded
                                ? 'Collapse Trip Summary'
                                : 'Expand Trip Summary',
                            icon: Icon(
                              isExpanded
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.keyboard_arrow_up_rounded,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${stops.length} ${stops.length == 1 ? 'stop' : 'stops'} • ${totalKm.toStringAsFixed(2)} km • ~${totalMins.round()} min',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.dimmerText,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onClearTrip,
                child: const Text('Clear trip'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: listMaxHeight),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: stops.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final stop = stops[i];
                final fromLabel = uiState.legOriginLabel(i);
                final originCoord = uiState.legOriginCoordinate(i);
                final km = stop.computedDistanceKm(originCoord);
                final mins = stop.estimatedDurationMinutes(originCoord);
                return Material(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onTapLeg(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _iconForMode(stop.mode),
                            size: 20,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$fromLabel → ${stop.place.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  '${stop.mode.label} • ${km.toStringAsFixed(2)} km • ~${mins.round()} min',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.dimmerText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => onTapStop(stop.id),
                            child: Text('Stop ${i + 1}'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, thickness: 2, color: AppColors.surface),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: OutlinedButton.icon(
                    onPressed: onSaveTrip,
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: const Text(
                      'Save',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    onPressed: onStartNavigation,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.near_me_outlined, size: 18),
                    label: const Text(
                      'Navigate',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NavigationCircularBadge extends StatelessWidget {
  const _NavigationCircularBadge({
    super.key,
    required this.valueText,
    required this.unitText,
    this.accentBorder = false,
  });

  final String valueText;
  final String unitText;
  final bool accentBorder;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 68,
      height: 68,
      decoration: BoxDecoration(
        color: AppColors.background,
        shape: BoxShape.circle,
        border: Border.all(
          color: accentBorder ? AppColors.primary : AppColors.stroke,
          width: accentBorder ? 2.5 : 1.5,
        ),
        boxShadow: AppColors.floatingShadow,
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              valueText,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
                height: 1.1,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            unitText,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: accentBorder ? AppColors.primary : AppColors.dimmerText,
              height: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveNavigationSheet extends StatelessWidget {
  const _ActiveNavigationSheet({
    super.key,
    required this.uiState,
    required this.onToggleExpand,
    required this.onDismissSummary,
  });

  final ExploreUiState uiState;
  final VoidCallback? onToggleExpand;
  final VoidCallback onDismissSummary;

  static String _formatRemainingTime(double totalMinutes) {
    final mins = totalMinutes.ceil().clamp(0, 9999);
    if (mins < 60) {
      return '$mins min';
    }
    final hours = mins ~/ 60;
    final rem = mins % 60;
    return rem == 0 ? '$hours hr' : '$hours hr $rem min';
  }

  static String _formatClockTime(BuildContext context, DateTime time) {
    final tod = TimeOfDay.fromDateTime(time);
    return MaterialLocalizations.of(context).formatTimeOfDay(tod);
  }

  static DateTime _etaAfterMinutes(double minutes) {
    return DateTime.now().add(Duration(seconds: (minutes * 60).round()));
  }

  @override
  Widget build(BuildContext context) {
    final nav = uiState.activeNavigation!;
    final legs = nav.legs;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (nav.isShowingSummary) {
      final destinationName = legs.isNotEmpty
          ? legs.last.place.name
          : 'Destination';
      final titleText = nav.isCompleted
          ? 'Destination reached'
          : 'Navigation ended';
      final subtitleText = nav.isCompleted
          ? 'You arrived at $destinationName.'
          : 'Here is the summary for what you traveled so far.';

      return Container(
        key: const ValueKey('navigation_summary_sheet'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        decoration: const BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
          boxShadow: AppColors.floatingShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.stroke,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                  nav.isCompleted
                      ? Icons.check_circle_rounded
                      : Icons.flag_circle_rounded,
                  color: AppColors.primary,
                  size: 28,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    titleText,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              subtitleText,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.dimmerText,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.stroke),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'TOTAL DISTANCE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.dimmerText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${nav.totalTraveledDistanceKm.toStringAsFixed(2)} km',
                          key: const ValueKey('nav_summary_distance'),
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!nav.isWalkOnly) ...[
                    Container(width: 1, height: 38, color: AppColors.stroke),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'TOTAL FARE',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.dimmerText,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '₱${nav.runningFare.toStringAsFixed(2)}',
                            key: const ValueKey('nav_summary_fare'),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                key: const ValueKey('navigation_summary_done_btn'),
                onPressed: onDismissSummary,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(21),
                  ),
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final idx = legs.isEmpty
        ? 0
        : nav.currentLegIndex.clamp(0, legs.length - 1);
    final currentLeg = legs[idx];
    final fromLabel = idx == 0 ? 'Your location' : legs[idx - 1].place.name;

    final String instructionTitle;
    final String instructionDetail;
    if (currentLeg.mode == ExploreOptionMode.walk) {
      instructionTitle = 'Walk to ${currentLeg.place.name}';
      instructionDetail =
          'Follow the walking path from $fromLabel to ${currentLeg.place.name}.';
    } else if (currentLeg.mode == ExploreOptionMode.tricycle) {
      instructionTitle = 'Ride Tricycle to ${currentLeg.place.name}';
      instructionDetail =
          'Start at $fromLabel • End at ${currentLeg.place.name}.';
    } else {
      final routeText = currentLeg.jeepneyRoute != null
          ? '${currentLeg.jeepneyRoute!.code} • ${currentLeg.jeepneyRoute!.name}'
          : currentLeg.mode.label;
      instructionTitle = 'Ride ${currentLeg.mode.label} ($routeText)';
      instructionDetail =
          'Board at $fromLabel • Alight at ${currentLeg.place.name}.';
    }

    final remainingTimeText = _formatRemainingTime(nav.remainingMinutes);
    final arrivalTimeText = _formatClockTime(
      context,
      _etaAfterMinutes(nav.remainingMinutes),
    );
    final remainingDistText =
        '${nav.remainingDistanceKm.toStringAsFixed(2)} km';

    return Container(
      key: const ValueKey('active_navigation_trip_sheet'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: AnimatedSize(
        duration: reduceMotion ? Duration.zero : kTabScrollDuration,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              key: const ValueKey('nav_sheet_header_toggle'),
              behavior: HitTestBehavior.opaque,
              onTap: nav.isSingleDestination ? null : onToggleExpand,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 48,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        remainingTimeText,
                        key: const ValueKey('nav_remaining_time_text'),
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '$remainingDistText • Arrive $arrivalTimeText',
                          key: const ValueKey('nav_eta_and_distance_text'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.dimmerText,
                          ),
                        ),
                      ),
                      if (!nav.isSingleDestination)
                        Icon(
                          nav.isSheetExpanded
                              ? Icons.keyboard_arrow_down_rounded
                              : Icons.keyboard_arrow_up_rounded,
                          color: AppColors.textPrimary,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.stroke),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _iconForMode(currentLeg.mode),
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          instructionTitle,
                          key: const ValueKey('nav_current_leg_title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          instructionDetail,
                          key: const ValueKey('nav_current_leg_detail'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: AppColors.dimmerText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (uiState.routeStatusMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                uiState.routeStatusMessage!,
                key: const ValueKey('nav_status_message_text'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.dimmerText,
                ),
              ),
            ],
            if (!nav.isSingleDestination && nav.isSheetExpanded) ...[
              const SizedBox(height: 14),
              const Text(
                'STOPS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.dimmerText,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 190),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: legs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final leg = legs[i];
                    final isDone = i < nav.currentLegIndex || nav.isCompleted;
                    final isCurrent =
                        i == nav.currentLegIndex && !nav.isCompleted;
                    final stopEtaText = isDone
                        ? 'Done'
                        : _formatClockTime(
                            context,
                            _etaAfterMinutes(
                              nav.cumulativeRemainingMinutesToStop(i),
                            ),
                          );
                    return Container(
                      key: ValueKey('nav_stop_row_$i'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isCurrent
                            ? AppColors.primary.withValues(alpha: 0.08)
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isCurrent
                              ? AppColors.primary
                              : AppColors.stroke,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isDone
                                ? Icons.check_circle_rounded
                                : _iconForMode(leg.mode),
                            size: 18,
                            color: isDone
                                ? AppColors.accent
                                : AppColors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  leg.place.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: isDone
                                        ? AppColors.dimmerText
                                        : AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  leg.mode.label,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.dimmerText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isDone
                                  ? AppColors.accent.withValues(alpha: 0.14)
                                  : AppColors.background,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              stopEtaText,
                              key: ValueKey('nav_stop_status_$i'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: isDone
                                    ? AppColors.accent
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

IconData _iconForMode(ExploreOptionMode mode) {
  final tm = mode.transportMode;
  if (tm != null) return styleForTransportMode(tm).icon;
  return walkBrandIcon;
}

Color _brandColorForMode(
  ExploreOptionMode mode, {
  JeepneyRoute? route,
}) {
  if (mode == ExploreOptionMode.walk) return walkBrandColor;
  final tm = route?.mode ?? mode.transportMode ?? TransportMode.jeepney;
  return styleForTransportMode(tm).color;
}

class _ExploreModePickerRow extends StatelessWidget {
  const _ExploreModePickerRow({
    required this.selectedMode,
    required this.onSelectMode,
  });

  final ExploreOptionMode selectedMode;
  final ValueChanged<ExploreOptionMode> onSelectMode;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: ExploreOptionMode.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final mode = ExploreOptionMode.values[index];
          return _ModeOptionChip(
            label: mode.label,
            icon: _iconForMode(mode),
            brandColor: _brandColorForMode(mode),
            selected: selectedMode == mode,
            onTap: () => onSelectMode(mode),
          );
        },
      ),
    );
  }
}

class _SaveTripNameDialog extends StatefulWidget {
  const _SaveTripNameDialog();

  @override
  State<_SaveTripNameDialog> createState() => _SaveTripNameDialogState();
}

class _SaveTripNameDialogState extends State<_SaveTripNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save trip'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: 'Trip name (e.g. Morning Commute)',
        ),
        textInputAction: TextInputAction.done,
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _DestinationSelectedSheet extends ConsumerWidget {
  const _DestinationSelectedSheet({
    super.key,
    required this.place,
    required this.optionMode,
    required this.onSelectMode,
    required this.onClose,
    required this.onCreateStop,
    required this.onNavigate,
  });

  final Place place;
  final ExploreOptionMode optionMode;
  final ValueChanged<ExploreOptionMode> onSelectMode;
  final VoidCallback onClose;
  final VoidCallback onCreateStop;
  final VoidCallback onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isBookmarked = ref.watch(
      bookmarksProvider.select((s) => s.containsPlace(place.id)),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 11, 24, 24),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: onClose,
            child: Container(
              width: 57,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.textPrimary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        height: 32 / 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.24,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${AppStrings.textOrNoData(place.category)} • Verified ${place.lastVerified}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 20 / 14,
                        fontWeight: FontWeight.w500,
                        color: AppColors.dimmerText,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: isBookmarked ? 'Remove bookmark' : 'Bookmark place',
                onPressed: () =>
                    ref.read(bookmarksProvider.notifier).togglePlace(place),
                icon: Icon(
                  isBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_outline_rounded,
                  size: 30,
                  color: isBookmarked
                      ? AppColors.primary
                      : AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _ExploreModePickerRow(
            selectedMode: optionMode,
            onSelectMode: onSelectMode,
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, thickness: 2, color: AppColors.surface),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 60,
                  child: FilledButton.icon(
                    onPressed: onCreateStop,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 20),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Create stop',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: SizedBox(
                  height: 60,
                  child: FilledButton.icon(
                    onPressed: onNavigate,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(21),
                      ),
                    ),
                    icon: const Icon(Icons.near_me_outlined, size: 20),
                    label: const Text(
                      'Navigate',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeOptionChip extends StatelessWidget {
  const _ModeOptionChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.brandColor,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final Color? brandColor;

  @override
  Widget build(BuildContext context) {
    final baseColor = brandColor ?? AppColors.accent;
    return Material(
      color: selected ? baseColor : baseColor.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(21),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(21),
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : baseColor,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  icon,
                  size: 15,
                  color: selected ? Colors.white : baseColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationPreviewSheet extends ConsumerWidget {
  const _NavigationPreviewSheet({
    super.key,
    required this.places,
    this.isWholeTripPreview = false,
    required this.onClose,
    required this.onPickOrigin,
    required this.onStartNavigation,
  });

  final List<Place> places;
  final bool isWholeTripPreview;
  final VoidCallback onClose;
  final ValueChanged<Place?> onPickOrigin;
  final VoidCallback onStartNavigation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewAsync = ref.watch(exploreNavigationPreviewProvider);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 11, 24, 20),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: previewAsync.when(
        loading: () => const SizedBox(
          height: 220,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (err, _) => SizedBox(
          height: 200,
          child: Center(child: Text('Error loading route preview: $err')),
        ),
        data: (preview) {
          if (preview == null) {
            return const SizedBox(
              height: 160,
              child: Center(child: Text(AppStrings.noDataYet)),
            );
          }

          final fareText = preview.fareEstimate == null
              ? (preview.distanceResult == null
                    ? AppStrings.noFareData
                    : AppStrings.noDataYet)
              : (preview.fareEstimate!.fare != null
                    ? AppStrings.formatFare(preview.fareEstimate!.fare)
                    : AppStrings.noFareData);

          final timeText = preview.fareEstimate?.travelTimeMinutes != null
              ? AppStrings.formatDurationMinutes(
                  preview.fareEstimate!.travelTimeMinutes!,
                )
              : AppStrings.noTravelTimeData;

          final routeBadge =
              preview.matchingRoute?.code ??
              (ref.watch(exploreUiProvider).optionMode.label);

          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              GestureDetector(
                onTap: onClose,
                child: Container(
                  width: 57,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.textPrimary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    isWholeTripPreview ? 'Trip Preview' : 'Ride 1',
                    style: const TextStyle(
                      fontSize: 24,
                      height: 32 / 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.24,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      routeBadge,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox(width: 12),
                  const RouteStepsConnector(),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          onTap: (!isWholeTripPreview && places.length > 1)
                              ? () async {
                                  final chosen =
                                      await showModalBottomSheet<Place>(
                                        context: context,
                                        builder: (ctx) => ListView(
                                          shrinkWrap: true,
                                          children: places
                                              .where(
                                                (p) =>
                                                    p.id !=
                                                    preview.destination.id,
                                              )
                                              .map(
                                                (p) => ListTile(
                                                  title: Text(p.name),
                                                  onTap: () =>
                                                      Navigator.pop(ctx, p),
                                                ),
                                              )
                                              .toList(),
                                        ),
                                      );
                                  if (chosen != null) onPickOrigin(chosen);
                                }
                              : null,
                          child: Text(
                            'Board at ${preview.origin?.name ?? AppStrings.noDataYet}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              height: 26 / 18,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          'Get off at ${preview.destination.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            height: 26 / 18,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, thickness: 2, color: AppColors.surface),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Estimated Fare',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            fareText,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Estimated Time',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            timeText,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                preview.distanceResult != null
                    ? '${preview.distanceResult!.distanceKm.toStringAsFixed(2)} km (${preview.distanceResult!.label}). Actual time may be longer.'
                    : 'Straight-line estimate. Actual time may be longer.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.dimmerText,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: onStartNavigation,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(21),
                    ),
                  ),
                  icon: const Icon(Icons.near_me_outlined, size: 18),
                  label: const Text(
                    'Start Navigation',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
            ),
          );
        },
      ),
    );
  }
}

/// Smoothly flowing, continuous 8-second looping gradient widget used only for
/// the AI chat screen's gradient elements. Wrapped in a [RepaintBoundary] so
/// the chat message list never rebuilds or repaints on animation ticks.
class _AnimatedFlowingAiGradient extends StatefulWidget {
  const _AnimatedFlowingAiGradient({
    required this.child,
    this.phaseOffset = 0.0,
  });

  final Widget child;
  final double phaseOffset;

  @override
  State<_AnimatedFlowingAiGradient> createState() =>
      _AnimatedFlowingAiGradientState();
}

class _AnimatedFlowingAiGradientState extends State<_AnimatedFlowingAiGradient>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final angle =
              (_controller.value + widget.phaseOffset) * 2.0 * math.pi;
          final dx = math.cos(angle);
          final dy = math.sin(angle);
          final midStop = 0.5 + 0.22 * math.sin(angle);

          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(-dx, -dy),
              end: Alignment(dx, dy),
              colors: const [
                AppColors.primary,
                AppColors.accent,
                AppColors.primary,
              ],
              stops: [0.0, midStop, 1.0],
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}

class _AiAssistantSheet extends ConsumerWidget {
  const _AiAssistantSheet({
    super.key,
    required this.controller,
    required this.onClose,
  });

  final TextEditingController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chatState = ref.watch(assistantChatProvider);
    final maxHeight = MediaQuery.of(context).size.height * 0.68;

    Future<void> submit() async {
      final text = controller.text.trim();
      if (text.isEmpty) return;
      controller.clear();
      await ref.read(assistantChatProvider.notifier).sendMessage(text);
    }

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        boxShadow: AppColors.floatingShadow,
      ),
      child: Column(
        children: [
          const SizedBox(height: 11),
          Container(
            width: 57,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.textPrimary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(26, 12, 18, 12),
            child: Row(
              children: [
                const _AnimatedFlowingAiGradient(
                  child: Icon(
                    Icons.auto_awesome,
                    size: 32,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Text(
                    'SakaySaan AI',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onClose,
                  icon: const Icon(Icons.close, size: 28),
                  color: AppColors.textPrimary,
                ),
              ],
            ),
          ),
          const _AnimatedFlowingAiGradient(
            phaseOffset: 0.25,
            child: SizedBox(
              width: double.infinity,
              height: 2,
              child: ColoredBox(color: Colors.white),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount:
                  chatState.messages.length + (chatState.isSending ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                if (chatState.isSending && index == chatState.messages.length) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: _AnimatedFlowingAiGradient(
                          child: Icon(
                            Icons.auto_awesome,
                            size: 30,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: AssistantThoughtsPanel(
                            thoughts: chatState.liveThoughts,
                            isLive: true,
                          ),
                        ),
                      ),
                    ],
                  );
                }

                final msg = chatState.messages[index];
                if (msg.isUser) {
                  return Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 260),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Text(
                        msg.text,
                        style: const TextStyle(
                          fontSize: 16,
                          height: 20 / 16,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: _AnimatedFlowingAiGradient(
                        phaseOffset: (index * 0.17) % 1.0,
                        child: const Icon(
                          Icons.auto_awesome,
                          size: 30,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (msg.thoughts.isNotEmpty) ...[
                              AssistantThoughtsPanel(
                                thoughts: msg.thoughts,
                                isLive: false,
                              ),
                              const SizedBox(height: 6),
                            ],
                            FormattedChatText(
                              msg.text,
                              style: const TextStyle(
                                fontSize: 16,
                                height: 20 / 16,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            if (msg.suggestedOptions.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              AssistantRoutePreviewCards(
                                options: msg.suggestedOptions,
                                onPreview: (option) {
                                  ref
                                      .read(exploreUiProvider.notifier)
                                      .loadPlannedTrip(option);
                                  onClose();
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 6, 15, 14),
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(25),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => submit(),
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Ask the AI where do you want to go?',
                        hintStyle: TextStyle(color: AppColors.textSecondary65),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: chatState.isSending ? null : submit,
                    icon: const Icon(Icons.send_outlined),
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
