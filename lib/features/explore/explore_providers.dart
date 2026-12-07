import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';
import '../../domain/repositories/transit_repository.dart';
import '../../domain/services/distance_service.dart';
import '../../domain/services/fare_calculator.dart';
import '../../domain/services/location_service.dart';
import '../../domain/services/trip_planner_service.dart';

enum ExploreSheetMode {
  none,
  search,
  createStop,
  destinationSelected,
  navigationPreview,
  aiAssistant,
  stopDetails,
  legDetails,
  entireRoute,
  activeNavigation,
}

enum ExploreOptionMode {
  jeepney('Jeepney', TransportMode.jeepney),
  tricycle('Tricycle', TransportMode.tricycle),
  walk('Walk', null),
  bus('Bus', TransportMode.bus),
  shareTaxi('UV Express', TransportMode.shareTaxi),
  van('Van', TransportMode.van),
  lightRail('Light Rail', TransportMode.lightRail),
  subway('Subway', TransportMode.subway),
  railway('Railway', TransportMode.railway),
  train('Train', TransportMode.train),
  ferry('Ferry', TransportMode.ferry),
  motorboat('Motorboat', TransportMode.motorboat);

  const ExploreOptionMode(this.label, this.transportMode);

  final String label;
  final TransportMode? transportMode;

  bool get isWalk => this == ExploreOptionMode.walk;
  bool get supportsRouteSelection =>
      transportMode != null && this != ExploreOptionMode.tricycle;

  static ExploreOptionMode fromTransportMode(TransportMode mode) {
    for (final m in ExploreOptionMode.values) {
      if (m.transportMode == mode) return m;
    }
    return ExploreOptionMode.jeepney;
  }

  static ExploreOptionMode fromValue(String raw) {
    final norm = raw.trim().toLowerCase().replaceAll(' ', '_');
    for (final m in ExploreOptionMode.values) {
      if (m.name.toLowerCase() == norm ||
          m.transportMode?.value == norm ||
          m.label.toLowerCase().replaceAll(' ', '_') == norm) {
        return m;
      }
    }
    return ExploreOptionMode.walk;
  }
}

enum TripSelectionKind { none, stop, leg, entireRoute }

class CreatedLegStop {
  const CreatedLegStop({
    required this.id,
    required this.place,
    required this.coordinate,
    required this.mode,
    required this.routeCoordinates,
    this.jeepneyRoute,
    this.distanceKm,
    this.durationMinutes,
    this.isFallbackEstimate = false,
  });

  final String id;
  final Place place;
  final LatLng coordinate;
  final ExploreOptionMode mode;
  final JeepneyRoute? jeepneyRoute;
  final List<LatLng> routeCoordinates;
  final double? distanceKm;
  final double? durationMinutes;
  final bool isFallbackEstimate;

  double computedDistanceKm(LatLng origin) {
    if (distanceKm != null) return distanceKm!;
    if (routeCoordinates.length >= 2) {
      var sum = 0.0;
      for (var i = 0; i < routeCoordinates.length - 1; i++) {
        sum += HaversineDistanceService.computeHaversineKm(
          routeCoordinates[i].latitude,
          routeCoordinates[i].longitude,
          routeCoordinates[i + 1].latitude,
          routeCoordinates[i + 1].longitude,
        );
      }
      return sum;
    }
    return HaversineDistanceService.computeHaversineKm(
      origin.latitude,
      origin.longitude,
      coordinate.latitude,
      coordinate.longitude,
    );
  }

  double estimatedDurationMinutes(LatLng origin, {double? customSpeedKmh}) {
    if (durationMinutes != null && durationMinutes! > 0) {
      return durationMinutes!;
    }
    final km = computedDistanceKm(origin);
    final speedKmh =
        customSpeedKmh ??
        switch (mode) {
          ExploreOptionMode.jeepney => 18.0,
          ExploreOptionMode.bus => 24.0,
          ExploreOptionMode.shareTaxi => 26.0,
          ExploreOptionMode.van => 28.0,
          ExploreOptionMode.tricycle => 15.0,
          ExploreOptionMode.lightRail => 35.0,
          ExploreOptionMode.subway => 40.0,
          ExploreOptionMode.railway => 40.0,
          ExploreOptionMode.train => 45.0,
          ExploreOptionMode.ferry => 25.0,
          ExploreOptionMode.motorboat => 20.0,
          ExploreOptionMode.walk => 5.0,
        };
    if (speedKmh <= 0) return 0;
    final mins = (km / speedKmh) * 60.0;
    return km > 0.01 && mins < 1.0 ? 1.0 : mins;
  }

  CreatedLegStop copyWith({
    String? id,
    Place? place,
    LatLng? coordinate,
    ExploreOptionMode? mode,
    JeepneyRoute? jeepneyRoute,
    bool clearJeepneyRoute = false,
    List<LatLng>? routeCoordinates,
    double? distanceKm,
    double? durationMinutes,
    bool? isFallbackEstimate,
  }) {
    return CreatedLegStop(
      id: id ?? this.id,
      place: place ?? this.place,
      coordinate: coordinate ?? this.coordinate,
      mode: mode ?? this.mode,
      jeepneyRoute: clearJeepneyRoute
          ? null
          : (jeepneyRoute ?? this.jeepneyRoute),
      routeCoordinates: routeCoordinates ?? this.routeCoordinates,
      distanceKm: distanceKm ?? this.distanceKm,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      isFallbackEstimate: isFallbackEstimate ?? this.isFallbackEstimate,
    );
  }
}

class TripUndoSnapshot {
  const TripUndoSnapshot({
    required this.undoId,
    required this.description,
    required this.createdStops,
    this.tripOriginCoordinate,
    this.tripOriginPlace,
  });

  final int undoId;
  final String description;
  final List<CreatedLegStop> createdStops;
  final LatLng? tripOriginCoordinate;
  final Place? tripOriginPlace;
}

class ActiveTripNavigationState {
  const ActiveTripNavigationState({
    required this.currentLegIndex,
    this.legs = const [],
    this.originCoordinate = const LatLng(13.9411, 121.1631),
    this.originLabel = 'Current Location',
    this.isSingleDestination = false,
    this.isSheetExpanded = false,
    this.isCameraFollowing = true,
    this.isCompleted = false,
    this.isShowingSummary = false,
    this.wasStoppedEarly = false,
    this.isGpsWeakOrLost = false,
    this.askReroutePrompt = false,
    this.headingDegrees = 0.0,
    this.hasHeadingSample = false,
    this.speedKmh = 0.0,
    this.runningFare = 0.0,
    this.completedLegsDistanceKm = 0.0,
    this.currentLegTraveledKm = 0.0,
    this.distanceToTargetMeters,
    this.unconfirmedPinPlace,
    this.unconfirmedPinCoordinate,
    this.unconfirmedPinMode,
    this.unconfirmedJeepneyRouteId,
  });

  final int currentLegIndex;
  final List<CreatedLegStop> legs;
  final LatLng originCoordinate;
  final String originLabel;
  final bool isSingleDestination;
  final bool isSheetExpanded;
  final bool isCameraFollowing;
  final bool isCompleted;
  final bool isShowingSummary;
  final bool wasStoppedEarly;
  final bool isGpsWeakOrLost;
  final bool askReroutePrompt;
  final double headingDegrees;
  final bool hasHeadingSample;
  final double speedKmh;
  final double runningFare;
  final double completedLegsDistanceKm;
  final double currentLegTraveledKm;
  final double? distanceToTargetMeters;
  final Place? unconfirmedPinPlace;
  final LatLng? unconfirmedPinCoordinate;
  final ExploreOptionMode? unconfirmedPinMode;
  final String? unconfirmedJeepneyRouteId;

  bool get isWalkOnly =>
      legs.isNotEmpty &&
      legs.every((leg) => leg.mode == ExploreOptionMode.walk);

  CreatedLegStop? get currentLeg {
    if (legs.isEmpty) return null;
    return legs[currentLegIndex.clamp(0, legs.length - 1)];
  }

  bool get showFareBadge =>
      !isShowingSummary &&
      !isWalkOnly &&
      currentLeg != null &&
      currentLeg!.mode != ExploreOptionMode.walk;

  double get totalTraveledDistanceKm =>
      completedLegsDistanceKm + currentLegTraveledKm;

  LatLng legOriginCoordinate(int index) {
    if (index <= 0) return originCoordinate;
    return legs[index - 1].coordinate;
  }

  String legOriginLabel(int index) {
    if (index <= 0) return originLabel;
    return legs[index - 1].place.name;
  }

  double get remainingDistanceKm {
    if (legs.isEmpty || isCompleted) return 0.0;
    final idx = currentLegIndex.clamp(0, legs.length - 1);
    final curTotal = legs[idx].computedDistanceKm(legOriginCoordinate(idx));
    var sum = math.max(0.0, curTotal - currentLegTraveledKm);
    for (var i = idx + 1; i < legs.length; i++) {
      sum += legs[i].computedDistanceKm(legOriginCoordinate(i));
    }
    return sum;
  }

  double get remainingMinutes {
    if (legs.isEmpty || isCompleted) return 0.0;
    return cumulativeRemainingMinutesToStop(legs.length - 1);
  }

  double cumulativeRemainingMinutesToStop(int stopIndex) {
    if (legs.isEmpty || isCompleted || stopIndex < currentLegIndex) {
      return 0.0;
    }
    final idx = currentLegIndex.clamp(0, legs.length - 1);
    final curStop = legs[idx];
    final curOrigin = legOriginCoordinate(idx);
    final curTotalKm = curStop.computedDistanceKm(curOrigin);
    final curRemKm = math.max(0.0, curTotalKm - currentLegTraveledKm);
    final curTotalMins = curStop.estimatedDurationMinutes(curOrigin);
    var mins = curTotalKm > 1e-4 ? curTotalMins * (curRemKm / curTotalKm) : 0.0;
    for (var i = idx + 1; i <= stopIndex && i < legs.length; i++) {
      mins += legs[i].estimatedDurationMinutes(legOriginCoordinate(i));
    }
    return mins;
  }

  ActiveTripNavigationState copyWith({
    int? currentLegIndex,
    List<CreatedLegStop>? legs,
    LatLng? originCoordinate,
    String? originLabel,
    bool? isSingleDestination,
    bool? isSheetExpanded,
    bool? isCameraFollowing,
    bool? isCompleted,
    bool? isShowingSummary,
    bool? wasStoppedEarly,
    bool? isGpsWeakOrLost,
    bool? askReroutePrompt,
    double? headingDegrees,
    bool? hasHeadingSample,
    double? speedKmh,
    double? runningFare,
    double? completedLegsDistanceKm,
    double? currentLegTraveledKm,
    double? distanceToTargetMeters,
    Place? unconfirmedPinPlace,
    LatLng? unconfirmedPinCoordinate,
    ExploreOptionMode? unconfirmedPinMode,
    String? unconfirmedJeepneyRouteId,
  }) {
    return ActiveTripNavigationState(
      currentLegIndex: currentLegIndex ?? this.currentLegIndex,
      legs: legs ?? this.legs,
      originCoordinate: originCoordinate ?? this.originCoordinate,
      originLabel: originLabel ?? this.originLabel,
      isSingleDestination: isSingleDestination ?? this.isSingleDestination,
      isSheetExpanded: isSheetExpanded ?? this.isSheetExpanded,
      isCameraFollowing: isCameraFollowing ?? this.isCameraFollowing,
      isCompleted: isCompleted ?? this.isCompleted,
      isShowingSummary: isShowingSummary ?? this.isShowingSummary,
      wasStoppedEarly: wasStoppedEarly ?? this.wasStoppedEarly,
      isGpsWeakOrLost: isGpsWeakOrLost ?? this.isGpsWeakOrLost,
      askReroutePrompt: askReroutePrompt ?? this.askReroutePrompt,
      headingDegrees: headingDegrees ?? this.headingDegrees,
      hasHeadingSample: hasHeadingSample ?? this.hasHeadingSample,
      speedKmh: speedKmh ?? this.speedKmh,
      runningFare: runningFare ?? this.runningFare,
      completedLegsDistanceKm:
          completedLegsDistanceKm ?? this.completedLegsDistanceKm,
      currentLegTraveledKm: currentLegTraveledKm ?? this.currentLegTraveledKm,
      distanceToTargetMeters:
          distanceToTargetMeters ?? this.distanceToTargetMeters,
      unconfirmedPinPlace: unconfirmedPinPlace ?? this.unconfirmedPinPlace,
      unconfirmedPinCoordinate:
          unconfirmedPinCoordinate ?? this.unconfirmedPinCoordinate,
      unconfirmedPinMode: unconfirmedPinMode ?? this.unconfirmedPinMode,
      unconfirmedJeepneyRouteId:
          unconfirmedJeepneyRouteId ?? this.unconfirmedJeepneyRouteId,
    );
  }
}

class ExploreUiState {
  const ExploreUiState({
    this.sheetMode = ExploreSheetMode.none,
    this.searchQuery = '',
    this.recentSearches = const [],
    this.remoteSearchResults = const [],
    this.isSearchingRemote = false,
    this.searchStatusMessage,
    this.selectedPlace,
    this.originPlace,
    this.optionMode = ExploreOptionMode.jeepney,
    this.selectedJeepneyRouteId,
    this.selectedMapRouteId,
    this.selectedMapZoneId,
    this.visibleMapBounds,
    this.userCoordinate,
    this.droppedPinCoordinate,
    this.droppedPinPlace,
    this.routeCoordinates = const [],
    this.pendingRouteDistanceKm,
    this.pendingRouteDurationMinutes,
    this.pendingRouteIsFallback = false,
    this.tripOriginCoordinate,
    this.tripOriginPlace,
    this.createdStops = const [],
    this.routeStatusMessage,
    this.locationPermissionGranted = true,
    this.isOffline = false,
    this.selectionKind = TripSelectionKind.none,
    this.selectedStopId,
    this.selectedLegIndex,
    this.isEditingSelectedItem = false,
    this.isDraggingSelectedStop = false,
    this.draggingStopId,
    this.dragPreviewCoordinate,
    this.isRecalculatingRoute = false,
    this.undoSnapshot,
    this.tripCameraFitTrigger = 0,
    this.mapRouteFocusSeq = 0,
    this.isWholeTripPreview = false,
    this.activeNavigation,
  });

  final ExploreSheetMode sheetMode;
  final String searchQuery;
  final List<Place> recentSearches;
  final List<Place> remoteSearchResults;
  final bool isSearchingRemote;
  final String? searchStatusMessage;
  final Place? selectedPlace;
  final Place? originPlace;
  final ExploreOptionMode optionMode;
  final String? selectedJeepneyRouteId;

  /// Selected jeepney route whose stops are drawn as a polyline on the map.
  final String? selectedMapRouteId;

  /// Selected tricycle zone whose covered places are shown as markers on the map.
  final String? selectedMapZoneId;

  /// Geographic bounds currently visible in the Explore map viewport.
  final BoundingBox? visibleMapBounds;

  /// Geographic coordinate of the user's current location on the map.
  final LatLng? userCoordinate;

  /// Geographic coordinate of the active long-pressed pin, if any.
  final LatLng? droppedPinCoordinate;

  /// Synthetic or snapped Place representing the dropped pin.
  final Place? droppedPinPlace;

  /// Ordered geographic polyline points from current leg start to pin.
  final List<LatLng> routeCoordinates;
  final double? pendingRouteDistanceKm;
  final double? pendingRouteDurationMinutes;
  final bool pendingRouteIsFallback;

  /// Starting point & label for Leg 1 of the active trip builder.
  final LatLng? tripOriginCoordinate;
  final Place? tripOriginPlace;

  /// Confirmed stops created by the user; the next leg starts from the last one.
  final List<CreatedLegStop> createdStops;

  /// Error or status banner message for route calculation (e.g. permission
  /// denied, offline fallback, or no route found).
  final String? routeStatusMessage;

  final bool locationPermissionGranted;
  final bool isOffline;

  final TripSelectionKind selectionKind;
  final String? selectedStopId;
  final int? selectedLegIndex;
  final bool isEditingSelectedItem;
  final bool isDraggingSelectedStop;
  final String? draggingStopId;
  final LatLng? dragPreviewCoordinate;
  final bool isRecalculatingRoute;
  final TripUndoSnapshot? undoSnapshot;
  final int tripCameraFitTrigger;
  final int mapRouteFocusSeq;
  final bool isWholeTripPreview;
  final ActiveTripNavigationState? activeNavigation;

  bool get isNavigating => activeNavigation != null;

  LatLng? get currentLegStartCoordinate =>
      createdStops.isNotEmpty ? createdStops.last.coordinate : userCoordinate;

  String get currentLegStartLabel => createdStops.isNotEmpty
      ? createdStops.last.place.name
      : 'Current Location';

  LatLng legOriginCoordinate(int legIndex) {
    if (legIndex <= 0) {
      return tripOriginCoordinate ??
          userCoordinate ??
          (createdStops.isNotEmpty
              ? createdStops.first.coordinate
              : const LatLng(13.9411, 121.1631));
    }
    return createdStops[legIndex - 1].coordinate;
  }

  String legOriginLabel(int legIndex) {
    if (legIndex <= 0) {
      return tripOriginPlace?.name ?? 'Current Location';
    }
    return createdStops[legIndex - 1].place.name;
  }

  int get selectedStopIndex {
    if (selectionKind != TripSelectionKind.stop || selectedStopId == null) {
      return -1;
    }
    return createdStops.indexWhere((s) => s.id == selectedStopId);
  }

  CreatedLegStop? get selectedStop {
    final idx = selectedStopIndex;
    if (idx < 0 || idx >= createdStops.length) return null;
    return createdStops[idx];
  }

  int? get activeEditLegIndex {
    if (selectionKind == TripSelectionKind.leg &&
        selectedLegIndex != null &&
        selectedLegIndex! >= 0 &&
        selectedLegIndex! < createdStops.length) {
      return selectedLegIndex;
    }
    if (selectionKind == TripSelectionKind.stop) {
      final idx = selectedStopIndex;
      if (idx >= 0) return idx;
    }
    return null;
  }

  LatLng displayCoordinateForStop(int index) {
    final stop = createdStops[index];
    if (isDraggingSelectedStop &&
        draggingStopId == stop.id &&
        dragPreviewCoordinate != null) {
      return dragPreviewCoordinate!;
    }
    return stop.coordinate;
  }

  List<LatLng> displayPolylineForLeg(int index) {
    return createdStops[index].routeCoordinates;
  }

  ExploreUiState copyWith({
    ExploreSheetMode? sheetMode,
    String? searchQuery,
    List<Place>? recentSearches,
    List<Place>? remoteSearchResults,
    bool? isSearchingRemote,
    String? searchStatusMessage,
    bool clearSearchStatusMessage = false,
    Place? selectedPlace,
    bool clearSelectedPlace = false,
    Place? originPlace,
    bool clearOriginPlace = false,
    ExploreOptionMode? optionMode,
    String? selectedJeepneyRouteId,
    bool clearSelectedJeepneyRouteId = false,
    String? selectedMapRouteId,
    bool clearSelectedMapRouteId = false,
    String? selectedMapZoneId,
    bool clearSelectedMapZoneId = false,
    BoundingBox? visibleMapBounds,
    bool clearVisibleMapBounds = false,
    LatLng? userCoordinate,
    LatLng? droppedPinCoordinate,
    bool clearDroppedPin = false,
    Place? droppedPinPlace,
    List<LatLng>? routeCoordinates,
    double? pendingRouteDistanceKm,
    bool clearPendingMetrics = false,
    double? pendingRouteDurationMinutes,
    bool? pendingRouteIsFallback,
    LatLng? tripOriginCoordinate,
    Place? tripOriginPlace,
    bool clearTripOrigin = false,
    List<CreatedLegStop>? createdStops,
    String? routeStatusMessage,
    bool clearRouteStatusMessage = false,
    bool? locationPermissionGranted,
    bool? isOffline,
    TripSelectionKind? selectionKind,
    String? selectedStopId,
    bool clearSelectedStopId = false,
    int? selectedLegIndex,
    bool clearSelectedLegIndex = false,
    bool? isEditingSelectedItem,
    bool? isDraggingSelectedStop,
    String? draggingStopId,
    LatLng? dragPreviewCoordinate,
    bool clearDragState = false,
    bool? isRecalculatingRoute,
    TripUndoSnapshot? undoSnapshot,
    bool clearUndoSnapshot = false,
    int? tripCameraFitTrigger,
    int? mapRouteFocusSeq,
    bool? isWholeTripPreview,
    ActiveTripNavigationState? activeNavigation,
    bool clearActiveNavigation = false,
  }) {
    return ExploreUiState(
      sheetMode: sheetMode ?? this.sheetMode,
      searchQuery: searchQuery ?? this.searchQuery,
      recentSearches: recentSearches ?? this.recentSearches,
      remoteSearchResults: remoteSearchResults ?? this.remoteSearchResults,
      isSearchingRemote: isSearchingRemote ?? this.isSearchingRemote,
      searchStatusMessage: clearSearchStatusMessage
          ? null
          : (searchStatusMessage ?? this.searchStatusMessage),
      selectedPlace: clearSelectedPlace
          ? null
          : (selectedPlace ?? this.selectedPlace),
      originPlace: clearOriginPlace ? null : (originPlace ?? this.originPlace),
      optionMode: optionMode ?? this.optionMode,
      selectedJeepneyRouteId: clearSelectedJeepneyRouteId
          ? null
          : (selectedJeepneyRouteId ?? this.selectedJeepneyRouteId),
      selectedMapRouteId: clearSelectedMapRouteId
          ? null
          : (selectedMapRouteId ?? this.selectedMapRouteId),
      selectedMapZoneId: clearSelectedMapZoneId
          ? null
          : (selectedMapZoneId ?? this.selectedMapZoneId),
      visibleMapBounds: clearVisibleMapBounds
          ? null
          : (visibleMapBounds ?? this.visibleMapBounds),
      userCoordinate: userCoordinate ?? this.userCoordinate,
      droppedPinCoordinate: clearDroppedPin
          ? null
          : (droppedPinCoordinate ?? this.droppedPinCoordinate),
      droppedPinPlace: clearDroppedPin
          ? null
          : (droppedPinPlace ?? this.droppedPinPlace),
      routeCoordinates: routeCoordinates ?? this.routeCoordinates,
      pendingRouteDistanceKm: clearPendingMetrics
          ? null
          : (pendingRouteDistanceKm ?? this.pendingRouteDistanceKm),
      pendingRouteDurationMinutes: clearPendingMetrics
          ? null
          : (pendingRouteDurationMinutes ?? this.pendingRouteDurationMinutes),
      pendingRouteIsFallback: clearPendingMetrics
          ? false
          : (pendingRouteIsFallback ?? this.pendingRouteIsFallback),
      tripOriginCoordinate: clearTripOrigin
          ? null
          : (tripOriginCoordinate ?? this.tripOriginCoordinate),
      tripOriginPlace: clearTripOrigin
          ? null
          : (tripOriginPlace ?? this.tripOriginPlace),
      createdStops: createdStops ?? this.createdStops,
      routeStatusMessage: clearRouteStatusMessage
          ? null
          : (routeStatusMessage ?? this.routeStatusMessage),
      locationPermissionGranted:
          locationPermissionGranted ?? this.locationPermissionGranted,
      isOffline: isOffline ?? this.isOffline,
      selectionKind: selectionKind ?? this.selectionKind,
      selectedStopId: clearSelectedStopId
          ? null
          : (selectedStopId ?? this.selectedStopId),
      selectedLegIndex: clearSelectedLegIndex
          ? null
          : (selectedLegIndex ?? this.selectedLegIndex),
      isEditingSelectedItem:
          isEditingSelectedItem ?? this.isEditingSelectedItem,
      isDraggingSelectedStop: clearDragState
          ? false
          : (isDraggingSelectedStop ?? this.isDraggingSelectedStop),
      draggingStopId: clearDragState
          ? null
          : (draggingStopId ?? this.draggingStopId),
      dragPreviewCoordinate: clearDragState
          ? null
          : (dragPreviewCoordinate ?? this.dragPreviewCoordinate),
      isRecalculatingRoute: isRecalculatingRoute ?? this.isRecalculatingRoute,
      undoSnapshot: clearUndoSnapshot
          ? null
          : (undoSnapshot ?? this.undoSnapshot),
      tripCameraFitTrigger: tripCameraFitTrigger ?? this.tripCameraFitTrigger,
      mapRouteFocusSeq: mapRouteFocusSeq ?? this.mapRouteFocusSeq,
      isWholeTripPreview: isWholeTripPreview ?? this.isWholeTripPreview,
      activeNavigation: clearActiveNavigation
          ? null
          : (activeNavigation ?? this.activeNavigation),
    );
  }
}

class ExploreUiNotifier extends Notifier<ExploreUiState> {
  static const double _corridorThresholdKm = 2.5;
  static const double _minMotorizedKm = 0.08;
  static const double _maxTricycleKm = 8.0;
  static const double _arrivalThresholdMeters = 60.0;

  int _routeRequestCounter = 0;
  bool _isPendingRouteInFlight = false;
  int _tripMutationSeq = 0;
  int _stopIdSeq = 0;
  int _undoIdSeq = 0;
  int _searchSeq = 0;
  Timer? _searchDebounceTimer;

  @override
  ExploreUiState build() {
    final locationService = ref.read(locationServiceProvider);
    ref.onDispose(() {
      _searchDebounceTimer?.cancel();
      locationService.stopNavigationUpdates();
    });
    ref.listen<PassengerType>(passengerTypeProvider, (prev, next) {
      if (prev != next && state.isNavigating) {
        _refreshActiveNavigationFare();
      }
    });
    return const ExploreUiState();
  }

  void openSearch() {
    if (state.isNavigating) return;
    state = state.copyWith(sheetMode: ExploreSheetMode.search);
  }

  void closeOverlay() {
    _routeRequestCounter++;
    _searchSeq++;
    _searchDebounceTimer?.cancel();
    _isPendingRouteInFlight = false;
    if (state.isNavigating) return;
    state = state.copyWith(
      sheetMode: ExploreSheetMode.none,
      isWholeTripPreview: false,
      searchQuery: '',
      remoteSearchResults: const [],
      isSearchingRemote: false,
      clearSearchStatusMessage: true,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
      clearDragState: true,
      clearDroppedPin: true,
      clearOriginPlace: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
    );
  }

  void clearTripSelection() {
    if (state.isNavigating) return;
    final isTripOrOverlaySheet =
        state.sheetMode == ExploreSheetMode.stopDetails ||
        state.sheetMode == ExploreSheetMode.legDetails ||
        state.sheetMode == ExploreSheetMode.entireRoute ||
        state.sheetMode == ExploreSheetMode.search;
    state = state.copyWith(
      sheetMode: isTripOrOverlaySheet ? ExploreSheetMode.none : state.sheetMode,
      searchQuery: '',
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
      clearDragState: true,
    );
  }

  void setSearchQuery(String value) {
    _searchDebounceTimer?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 2 || state.isOffline) {
      _searchSeq++;
      state = state.copyWith(
        searchQuery: value,
        remoteSearchResults: const [],
        isSearchingRemote: false,
        clearSearchStatusMessage: true,
      );
      return;
    }

    state = state.copyWith(
      searchQuery: value,
      isSearchingRemote: true,
      clearSearchStatusMessage: true,
    );
    _searchDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      _runRemoteSearch(trimmed);
    });
  }

  Future<void> submitSearch(String value) async {
    _searchDebounceTimer?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 2 || state.isOffline) {
      setSearchQuery(value);
      return;
    }
    state = state.copyWith(
      searchQuery: value,
      isSearchingRemote: true,
      clearSearchStatusMessage: true,
    );
    await _runRemoteSearch(trimmed);
  }

  Future<void> _runRemoteSearch(String query) async {
    final seq = ++_searchSeq;
    final res = await ref
        .read(geocodingServiceProvider)
        .searchPlaces(query: query, focusPoint: state.userCoordinate);
    if (seq != _searchSeq || state.searchQuery.trim() != query) return;
    state = state.copyWith(
      remoteSearchResults: res.places,
      isSearchingRemote: false,
      searchStatusMessage: res.statusMessage,
      clearSearchStatusMessage: res.statusMessage == null,
    );
  }

  void selectMapRoute(String? routeId, {bool dismissSearch = false}) {
    final shouldDismissSearch =
        dismissSearch && state.sheetMode == ExploreSheetMode.search;
    state = state.copyWith(
      selectedMapRouteId: routeId,
      clearSelectedMapRouteId: routeId == null,
      mapRouteFocusSeq:
          routeId != null ? state.mapRouteFocusSeq + 1 : state.mapRouteFocusSeq,
      sheetMode: shouldDismissSearch ? ExploreSheetMode.none : null,
      searchQuery: shouldDismissSearch ? '' : null,
      remoteSearchResults: shouldDismissSearch ? const [] : null,
      isSearchingRemote: shouldDismissSearch ? false : null,
      clearSearchStatusMessage: shouldDismissSearch,
    );
  }

  void selectMapZone(String? zoneId) {
    state = state.copyWith(
      selectedMapZoneId: zoneId,
      clearSelectedMapZoneId: zoneId == null,
    );
  }

  void setVisibleMapBounds(BoundingBox bounds) {
    final prev = state.visibleMapBounds;
    if (prev != null &&
        (prev.minLat - bounds.minLat).abs() < 1e-4 &&
        (prev.maxLat - bounds.maxLat).abs() < 1e-4 &&
        (prev.minLng - bounds.minLng).abs() < 1e-4 &&
        (prev.maxLng - bounds.maxLng).abs() < 1e-4) {
      return;
    }
    state = state.copyWith(visibleMapBounds: bounds);
  }

  void selectPlace(Place place) {
    if (state.isNavigating) return;
    _routeRequestCounter++;
    _searchSeq++;
    _searchDebounceTimer?.cancel();
    final updatedRecent = [
      place,
      ...state.recentSearches.where((p) => p.id != place.id),
    ].take(5).toList();

    state = state.copyWith(
      sheetMode: ExploreSheetMode.destinationSelected,
      isWholeTripPreview: false,
      selectedPlace: place,
      clearOriginPlace: true,
      recentSearches: updatedRecent,
      searchQuery: '',
      remoteSearchResults: const [],
      isSearchingRemote: false,
      clearSearchStatusMessage: true,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
      clearRouteStatusMessage: true,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
    );
  }

  void setOriginPlace(Place? place, {BoundingBox? boundingBox}) {
    state = state.copyWith(originPlace: place, clearOriginPlace: place == null);
    if (state.sheetMode == ExploreSheetMode.navigationPreview &&
        !state.isWholeTripPreview &&
        state.selectedPlace?.hasCoordinates == true) {
      final dest = state.selectedPlace!;
      final originCoord = (place?.hasCoordinates == true)
          ? LatLng(place!.latitude!, place.longitude!)
          : (state.userCoordinate ?? _defaultCenter(boundingBox));
      _fetchRoadRoute(
        origin: originCoord,
        destination: LatLng(dest.latitude!, dest.longitude!),
        mode: state.optionMode,
      );
    }
  }

  void setOptionMode(ExploreOptionMode mode, {BoundingBox? boundingBox}) {
    final modeChanged = state.optionMode != mode;
    state = state.copyWith(
      optionMode: mode,
      clearSelectedJeepneyRouteId: !mode.supportsRouteSelection || modeChanged,
    );
    if (!modeChanged) return;
    if (state.sheetMode == ExploreSheetMode.createStop &&
        state.droppedPinCoordinate != null &&
        (state.locationPermissionGranted || state.createdStops.isNotEmpty)) {
      final origin = state.createdStops.isNotEmpty
          ? state.createdStops.last.coordinate
          : state.userCoordinate;
      if (origin != null) {
        _fetchRoadRoute(
          origin: origin,
          destination: state.droppedPinCoordinate!,
          mode: mode,
        );
      }
    } else if (state.sheetMode == ExploreSheetMode.navigationPreview &&
        !state.isWholeTripPreview &&
        state.selectedPlace?.hasCoordinates == true) {
      final dest = state.selectedPlace!;
      final originCoord = (state.originPlace?.hasCoordinates == true)
          ? LatLng(state.originPlace!.latitude!, state.originPlace!.longitude!)
          : (state.userCoordinate ?? _defaultCenter(boundingBox));
      _fetchRoadRoute(
        origin: originCoord,
        destination: LatLng(dest.latitude!, dest.longitude!),
        mode: mode,
      );
    }
  }

  void setSelectedJeepneyRouteId(String? routeId) {
    state = state.copyWith(
      selectedJeepneyRouteId: routeId,
      clearSelectedJeepneyRouteId: routeId == null,
    );
  }

  Future<void> createStopForSelectedPlace({
    required List<JeepneyRoute> availableRoutes,
    BoundingBox? boundingBox,
  }) async {
    if (state.isNavigating) return;
    final place = state.selectedPlace;
    if (place == null) return;
    final coord = place.hasCoordinates
        ? LatLng(place.latitude!, place.longitude!)
        : _defaultCenter(boundingBox);

    if (state.createdStops.isEmpty && state.userCoordinate == null) {
      await refreshUserLocation();
    }

    final origin = state.currentLegStartCoordinate ?? _defaultCenter(boundingBox);
    state = state.copyWith(
      droppedPinPlace: place,
      droppedPinCoordinate: coord,
      routeCoordinates: [origin, coord],
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
    );
    confirmCurrentStop(availableRoutes: availableRoutes);
  }

  /// Opens the navigation preview for a one-off destination pin.
  /// Always routes from the user's current GPS location and never changes
  /// [createdStops]; any active stop/leg selection is cleared.
  Future<void> openNavigationPreview({BoundingBox? boundingBox}) async {
    if (state.isNavigating) return;
    final dest = state.droppedPinPlace ?? state.selectedPlace;
    if (dest == null) return;

    final destCoord =
        state.droppedPinCoordinate ??
        (dest.hasCoordinates ? LatLng(dest.latitude!, dest.longitude!) : null);
    final hasValidPendingRoute =
        state.createdStops.isEmpty &&
        state.routeCoordinates.length >= 2 &&
        state.pendingRouteDistanceKm != null &&
        state.originPlace == null;

    state = state.copyWith(
      sheetMode: ExploreSheetMode.navigationPreview,
      isWholeTripPreview: false,
      selectedPlace: dest,
      droppedPinPlace: dest,
      droppedPinCoordinate: destCoord,
      clearOriginPlace: true,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
      routeCoordinates: hasValidPendingRoute
          ? state.routeCoordinates
          : const [],
      clearPendingMetrics: !hasValidPendingRoute,
      clearRouteStatusMessage: true,
      tripCameraFitTrigger: hasValidPendingRoute
          ? state.tripCameraFitTrigger + 1
          : state.tripCameraFitTrigger,
    );

    if (hasValidPendingRoute) return;

    if (state.userCoordinate == null) {
      await refreshUserLocation();
      if (state.sheetMode != ExploreSheetMode.navigationPreview) return;
    }

    if (destCoord == null) return;
    final originCoord = state.userCoordinate ?? _defaultCenter(boundingBox);

    await _fetchRoadRoute(
      origin: originCoord,
      destination: destCoord,
      mode: state.optionMode,
    );
  }

  /// Opens the navigation preview for the entire planned multi-stop trip
  /// before starting live navigation.
  void openEntireTripNavigationPreview() {
    if (state.isNavigating || state.createdStops.isEmpty) return;
    state = state.copyWith(
      sheetMode: ExploreSheetMode.navigationPreview,
      isWholeTripPreview: true,
      selectedPlace: state.createdStops.last.place,
      selectionKind: TripSelectionKind.entireRoute,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      clearDroppedPin: true,
      clearOriginPlace: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
      clearRouteStatusMessage: true,
      tripCameraFitTrigger: state.tripCameraFitTrigger + 1,
    );
  }

  /// Reopens the "Create stop" / "Navigate" sheet when tapping an unconfirmed pin.
  void reopenCreateStopForPendingPin() {
    if (state.isNavigating) return;
    if (state.droppedPinCoordinate == null || state.droppedPinPlace == null) {
      return;
    }
    state = state.copyWith(
      sheetMode: ExploreSheetMode.createStop,
      isWholeTripPreview: false,
      selectedPlace: state.droppedPinPlace,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
    );
    if (state.createdStops.isNotEmpty && state.routeCoordinates.length < 2) {
      _fetchRoadRoute(
        origin: state.createdStops.last.coordinate,
        destination: state.droppedPinCoordinate!,
        mode: state.optionMode,
      );
    } else if (state.createdStops.isEmpty &&
        state.userCoordinate != null &&
        state.routeCoordinates.length < 2) {
      _fetchRoadRoute(
        origin: state.userCoordinate!,
        destination: state.droppedPinCoordinate!,
        mode: state.optionMode,
      );
    }
  }

  void openAiAssistant() {
    state = state.copyWith(sheetMode: ExploreSheetMode.aiAssistant);
  }

  Future<LatLng?> refreshUserLocation() async {
    final result = await ref.read(locationServiceProvider).getCurrentLocation();
    if (result.status == LocationFetchStatus.ok && result.coordinate != null) {
      if (state.isNavigating) {
        updateNavigationTelemetry(
          coordinate: result.coordinate,
          speedMps: result.speedMps,
          gpsBearingDegrees: result.bearingDegrees,
          compassHeadingDegrees: result.compassHeadingDegrees,
        );
      }
      state = state.copyWith(
        userCoordinate: result.coordinate,
        locationPermissionGranted: true,
        clearRouteStatusMessage: !state.isNavigating,
      );
      return result.coordinate;
    }
    if (result.status == LocationFetchStatus.permissionDenied) {
      state = state.copyWith(
        locationPermissionGranted: false,
        routeStatusMessage: 'Location permission denied. Enable location access to calculate a route from your current position.',
        routeCoordinates: state.createdStops.isEmpty
            ? const []
            : state.routeCoordinates,
      );
      return null;
    }
    if (state.isNavigating) {
      markNavigationGpsWeakOrLost(
        compassHeadingDegrees: result.compassHeadingDegrees,
      );
    }
    return null;
  }

  void setLocationPermissionGranted(bool granted) {
    state = state.copyWith(
      locationPermissionGranted: granted,
      routeStatusMessage: granted ? null : 'Location permission denied. Enable location access to calculate a route from your current position.',
      clearRouteStatusMessage: granted,
      routeCoordinates: granted ? state.routeCoordinates : const [],
    );
  }

  void setOfflineMode(bool offline) {
    state = state.copyWith(isOffline: offline);
  }

  /// Confirms the pending dropped pin as a stop for the current leg.
  /// The next leg will start from this confirmed stop.
  void confirmCurrentStop({required List<JeepneyRoute> availableRoutes}) {
    final shouldResolveRoadRoute =
        !state.isOffline &&
        (_isPendingRouteInFlight || state.routeCoordinates.length <= 2);
    _routeRequestCounter++;
    _isPendingRouteInFlight = false;
    final pinPlace = state.droppedPinPlace;
    final pinCoord = state.droppedPinCoordinate;
    if (pinPlace == null || pinCoord == null) return;

    JeepneyRoute? chosenRoute;
    if (state.optionMode.supportsRouteSelection &&
        availableRoutes.isNotEmpty) {
      final modeRoutes = availableRoutes
          .where((r) => r.mode == state.optionMode.transportMode)
          .toList(growable: false);
      chosenRoute =
          modeRoutes
              .where((r) => r.id == state.selectedJeepneyRouteId)
              .firstOrNull ??
          modeRoutes.firstOrNull;
    }

    final isFirstStop = state.createdStops.isEmpty;
    final originCoord =
        state.tripOriginCoordinate ??
        state.userCoordinate ??
        (state.originPlace?.hasCoordinates == true
            ? LatLng(
                state.originPlace!.latitude!,
                state.originPlace!.longitude!,
              )
            : pinCoord);
    final originPlace =
        state.tripOriginPlace ??
        state.originPlace ??
        Place(
          id: 'user_current_location',
          name: 'Current Location',
          category: 'GPS Location',
          latitude: originCoord.latitude,
          longitude: originCoord.longitude,
          source: 'Device location',
          lastVerified: pinPlace.lastVerified,
          isSample: pinPlace.isSample,
        );

    final legOrigin = isFirstStop
        ? originCoord
        : state.createdStops.last.coordinate;
    final legCoords = state.routeCoordinates.length >= 2
        ? state.routeCoordinates
        : [legOrigin, pinCoord];

    final stop = CreatedLegStop(
      id: 'stop_${++_stopIdSeq}',
      place: pinPlace,
      coordinate: pinCoord,
      mode: state.optionMode,
      jeepneyRoute: chosenRoute,
      routeCoordinates: legCoords,
      distanceKm: state.pendingRouteDistanceKm,
      durationMinutes: state.pendingRouteDurationMinutes,
      isFallbackEstimate: state.pendingRouteIsFallback,
    );

    state = state.copyWith(
      sheetMode: ExploreSheetMode.none,
      clearSelectedPlace: true,
      tripOriginCoordinate: isFirstStop
          ? originCoord
          : state.tripOriginCoordinate,
      tripOriginPlace: isFirstStop ? originPlace : state.tripOriginPlace,
      createdStops: [...state.createdStops, stop],
      originPlace: pinPlace,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
      clearSelectedJeepneyRouteId: true,
      clearRouteStatusMessage: true,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
    );

    if (shouldResolveRoadRoute) {
      _resolveConfirmedStopRoute(
        stopId: stop.id,
        origin: legOrigin,
        destination: pinCoord,
        mode: stop.mode,
      );
    }
  }

  Future<void> _resolveConfirmedStopRoute({
    required String stopId,
    required LatLng origin,
    required LatLng destination,
    required ExploreOptionMode mode,
  }) async {
    final baselineSeq = _tripMutationSeq;
    final result = await ref
        .read(roadRouteServiceProvider)
        .getRoadRoute(
          origin: origin,
          destination: destination,
          profile: _orsProfileFor(mode),
        );

    if (baselineSeq != _tripMutationSeq) return;
    final idx = state.createdStops.indexWhere((s) => s.id == stopId);
    if (idx < 0) return;

    final updatedStops = [...state.createdStops];
    updatedStops[idx] = updatedStops[idx].copyWith(
      routeCoordinates: result.points,
      distanceKm: result.distanceKm,
      durationMinutes: result.durationMinutes,
      isFallbackEstimate: !result.isRoadRouted,
    );
    state = state.copyWith(
      createdStops: updatedStops,
      routeStatusMessage: result.isRoadRouted ? null : result.statusMessage,
      clearRouteStatusMessage: result.isRoadRouted,
    );
  }

  /// Selects a stop on the map or from a sheet (mutually exclusive selection).
  void selectStop(String stopId) {
    if (state.isNavigating) return;
    final exists = state.createdStops.any((s) => s.id == stopId);
    if (!exists) return;
    state = state.copyWith(
      sheetMode: ExploreSheetMode.stopDetails,
      selectionKind: TripSelectionKind.stop,
      selectedStopId: stopId,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
    );
  }

  /// Selects a leg on the map or from the trip summary (mutually exclusive).
  void selectLeg(int legIndex) {
    if (state.isNavigating) return;
    if (legIndex < 0 || legIndex >= state.createdStops.length) return;
    state = state.copyWith(
      sheetMode: ExploreSheetMode.legDetails,
      selectionKind: TripSelectionKind.leg,
      selectedLegIndex: legIndex,
      clearSelectedStopId: true,
      isEditingSelectedItem: false,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
    );
  }

  /// Selects the entire trip route, fits camera bounds, and opens summary.
  void selectEntireRoute() {
    if (state.isNavigating) return;
    if (state.createdStops.isEmpty) return;
    state = state.copyWith(
      sheetMode: ExploreSheetMode.entireRoute,
      selectionKind: TripSelectionKind.entireRoute,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
      tripCameraFitTrigger: state.tripCameraFitTrigger + 1,
    );
  }

  void startEditingSelectedItem() {
    if (state.isNavigating) return;
    if (state.activeEditLegIndex == null) return;
    state = state.copyWith(isEditingSelectedItem: true);
  }

  void cancelEditingSelectedItem() {
    state = state.copyWith(isEditingSelectedItem: false);
  }

  /// Recalculates the edited leg with [mode] / [jeepneyRouteId] without changing
  /// stop locations. Keeps old route visible on offline/failure.
  Future<bool> saveEditedLegMode({
    required ExploreOptionMode mode,
    String? jeepneyRouteId,
    required List<JeepneyRoute> availableRoutes,
  }) async {
    if (state.isNavigating) return false;
    final legIdx = state.activeEditLegIndex;
    if (legIdx == null || legIdx >= state.createdStops.length) return false;

    final targetStop = state.createdStops[legIdx];
    final origin = state.legOriginCoordinate(legIdx);

    if (state.isOffline) {
      state = state.copyWith(
        routeStatusMessage: 'No internet connection — kept existing leg route.',
      );
      return false;
    }

    JeepneyRoute? chosenRoute;
    if (mode.supportsRouteSelection && availableRoutes.isNotEmpty) {
      final modeRoutes = availableRoutes
          .where((r) => r.mode == mode.transportMode)
          .toList(growable: false);
      chosenRoute =
          modeRoutes.where((r) => r.id == jeepneyRouteId).firstOrNull ??
          (targetStop.jeepneyRoute?.mode == mode.transportMode
              ? targetStop.jeepneyRoute
              : null) ??
          modeRoutes.firstOrNull;
    }

    final seq = ++_tripMutationSeq;
    state = state.copyWith(
      isRecalculatingRoute: true,
      routeStatusMessage: 'Updating leg route...',
    );

    final result = await ref
        .read(roadRouteServiceProvider)
        .getRoadRoute(
          origin: origin,
          destination: targetStop.coordinate,
          profile: _orsProfileFor(mode),
        );

    if (seq != _tripMutationSeq) return false;

    if (result.isHardFailure || result.points.length < 2) {
      state = state.copyWith(
        isRecalculatingRoute: false,
        routeStatusMessage:
            '${result.statusMessage ?? "Could not recalculate leg."} Kept existing route.',
      );
      return false;
    }

    final currentIdx = state.createdStops.indexWhere(
      (s) => s.id == targetStop.id,
    );
    if (currentIdx < 0) {
      state = state.copyWith(isRecalculatingRoute: false);
      return false;
    }

    final updatedStops = [...state.createdStops];
    updatedStops[currentIdx] = updatedStops[currentIdx].copyWith(
      mode: mode,
      jeepneyRoute: chosenRoute,
      clearJeepneyRoute: !mode.supportsRouteSelection,
      routeCoordinates: result.points,
      distanceKm: result.distanceKm,
      durationMinutes: result.durationMinutes,
      isFallbackEstimate: !result.isRoadRouted,
    );

    final stillOnSameItem =
        (state.selectionKind == TripSelectionKind.stop &&
            state.selectedStopId == targetStop.id) ||
        (state.selectionKind == TripSelectionKind.leg &&
            state.selectedLegIndex == currentIdx);

    state = state.copyWith(
      createdStops: updatedStops,
      isRecalculatingRoute: false,
      isEditingSelectedItem: stillOnSameItem
          ? false
          : state.isEditingSelectedItem,
      clearRouteStatusMessage: true,
    );
    return true;
  }

  /// Begins hold-and-drag on the currently selected stop only.
  bool startDraggingSelectedStop() {
    if (state.isNavigating || state.isEditingSelectedItem) return false;
    if (state.selectionKind != TripSelectionKind.stop) return false;
    final stop = state.selectedStop;
    if (stop == null) return false;

    state = state.copyWith(
      isDraggingSelectedStop: true,
      draggingStopId: stop.id,
      dragPreviewCoordinate: stop.coordinate,
    );
    return true;
  }

  void updateDragSelectedStop(LatLng coordinate) {
    if (!state.isDraggingSelectedStop) return;
    state = state.copyWith(dragPreviewCoordinate: coordinate);
  }

  void cancelDraggingSelectedStop() {
    if (!state.isDraggingSelectedStop) return;
    state = state.copyWith(clearDragState: true);
  }

  /// Finishes hold-and-drag of the selected stop, validating overlap and
  /// recalculating the incoming and outgoing legs on release.
  Future<bool> finishDraggingSelectedStop({
    required LatLng finalCoordinate,
    required List<Place> knownPlaces,
    bool screenOverlapWithOtherStop = false,
  }) async {
    final draggedId = state.draggingStopId;
    if (!state.isDraggingSelectedStop || draggedId == null) return false;

    final stopIdx = state.createdStops.indexWhere((s) => s.id == draggedId);
    if (stopIdx < 0) {
      state = state.copyWith(clearDragState: true);
      return false;
    }

    final oldStopsSnapshot = [...state.createdStops];
    final draggedStop = oldStopsSnapshot[stopIdx];

    // Check dropping onto another stop (geometric or screen overlap).
    var droppedOnOther = screenOverlapWithOtherStop;
    if (!droppedOnOther) {
      for (final other in oldStopsSnapshot) {
        if (other.id == draggedId) continue;
        final dKm = HaversineDistanceService.computeHaversineKm(
          finalCoordinate.latitude,
          finalCoordinate.longitude,
          other.coordinate.latitude,
          other.coordinate.longitude,
        );
        if (dKm < 0.035) {
          droppedOnOther = true;
          break;
        }
      }
    }

    if (droppedOnOther) {
      state = state.copyWith(
        clearDragState: true,
        routeStatusMessage:
            'Cannot drop a stop onto another stop — move cancelled.',
      );
      return false;
    }

    if (state.isOffline) {
      state = state.copyWith(
        clearDragState: true,
        routeStatusMessage:
            'No internet connection — restored stop position and routes.',
      );
      return false;
    }

    final seq = ++_tripMutationSeq;
    state = state.copyWith(
      clearDragState: true,
      isRecalculatingRoute: true,
      routeStatusMessage: 'Recalculating affected routes...',
    );

    final incomingOrigin = state.legOriginCoordinate(stopIdx);
    final hasOutgoing = stopIdx + 1 < oldStopsSnapshot.length;
    final outgoingStop = hasOutgoing ? oldStopsSnapshot[stopIdx + 1] : null;

    final incomingModeResolution = await _resolveEffectiveModeForLeg(
      origin: incomingOrigin,
      destination: finalCoordinate,
      currentMode: draggedStop.mode,
      jeepneyRoute: draggedStop.jeepneyRoute,
      legNumber: stopIdx + 1,
    );

    ({ExploreOptionMode mode, JeepneyRoute? jeepneyRoute, String? notice})?
    outgoingModeResolution;
    if (outgoingStop != null) {
      outgoingModeResolution = await _resolveEffectiveModeForLeg(
        origin: finalCoordinate,
        destination: outgoingStop.coordinate,
        currentMode: outgoingStop.mode,
        jeepneyRoute: outgoingStop.jeepneyRoute,
        legNumber: stopIdx + 2,
      );
    }

    final roadService = ref.read(roadRouteServiceProvider);
    final futures = <Future<RoadRouteResult>>[
      roadService.getRoadRoute(
        origin: incomingOrigin,
        destination: finalCoordinate,
        profile: _orsProfileFor(incomingModeResolution.mode),
      ),
      if (outgoingStop != null && outgoingModeResolution != null)
        roadService.getRoadRoute(
          origin: finalCoordinate,
          destination: outgoingStop.coordinate,
          profile: _orsProfileFor(outgoingModeResolution.mode),
        ),
    ];

    final results = await Future.wait(futures);
    if (seq != _tripMutationSeq) return false;

    final incomingResult = results[0];
    final outgoingResult = results.length > 1 ? results[1] : null;

    if (incomingResult.isHardFailure ||
        incomingResult.points.length < 2 ||
        (outgoingResult != null &&
            (outgoingResult.isHardFailure ||
                outgoingResult.points.length < 2))) {
      final errMsg = incomingResult.isHardFailure
          ? incomingResult.statusMessage
          : outgoingResult?.statusMessage;
      state = state.copyWith(
        isRecalculatingRoute: false,
        routeStatusMessage:
            '${errMsg ?? "Route recalculation failed."} Restored pin and previous routes.',
      );
      return false;
    }

    final currentIdx = state.createdStops.indexWhere((s) => s.id == draggedId);
    if (currentIdx < 0) {
      state = state.copyWith(isRecalculatingRoute: false);
      return false;
    }

    final undo = TripUndoSnapshot(
      undoId: ++_undoIdSeq,
      description: 'Moved ${draggedStop.place.name}',
      createdStops: [...state.createdStops],
      tripOriginCoordinate: state.tripOriginCoordinate,
      tripOriginPlace: state.tripOriginPlace,
    );

    final updatedPlace = _buildPlaceForCoordinate(
      id: draggedStop.place.id,
      coordinate: finalCoordinate,
      knownPlaces: knownPlaces,
      fallbackVerified: draggedStop.place.lastVerified,
    );

    final updatedStops = [...state.createdStops];
    updatedStops[currentIdx] = updatedStops[currentIdx].copyWith(
      place: updatedPlace,
      coordinate: finalCoordinate,
      mode: incomingModeResolution.mode,
      jeepneyRoute: incomingModeResolution.jeepneyRoute,
      clearJeepneyRoute: !incomingModeResolution.mode.supportsRouteSelection,
      routeCoordinates: incomingResult.points,
      distanceKm: incomingResult.distanceKm,
      durationMinutes: incomingResult.durationMinutes,
      isFallbackEstimate: !incomingResult.isRoadRouted,
    );

    if (outgoingResult != null &&
        outgoingModeResolution != null &&
        currentIdx + 1 < updatedStops.length) {
      updatedStops[currentIdx + 1] = updatedStops[currentIdx + 1].copyWith(
        mode: outgoingModeResolution.mode,
        jeepneyRoute: outgoingModeResolution.jeepneyRoute,
        clearJeepneyRoute: !outgoingModeResolution.mode.supportsRouteSelection,
        routeCoordinates: outgoingResult.points,
        distanceKm: outgoingResult.distanceKm,
        durationMinutes: outgoingResult.durationMinutes,
        isFallbackEstimate: !outgoingResult.isRoadRouted,
      );
    }

    final notices = [
      if (incomingModeResolution.notice != null) incomingModeResolution.notice!,
      if (outgoingModeResolution?.notice != null)
        outgoingModeResolution!.notice!,
    ];

    state = state.copyWith(
      createdStops: updatedStops,
      isRecalculatingRoute: false,
      undoSnapshot: undo,
      routeStatusMessage: notices.isNotEmpty ? notices.join(' ') : null,
      clearRouteStatusMessage: notices.isEmpty,
    );
    return true;
  }

  /// Deletes the selected stop immediately (no confirmation dialog), recalculating
  /// the connecting leg when removing a non-terminal stop, with Undo support.
  Future<bool> deleteSelectedStop() async {
    if (state.isNavigating) return false;
    final stopId = state.selectedStopId;
    if (stopId == null) return false;
    final idx = state.createdStops.indexWhere((s) => s.id == stopId);
    if (idx < 0) return false;

    final targetStop = state.createdStops[idx];
    final isLastStop = idx == state.createdStops.length - 1;

    if (isLastStop) {
      final undo = TripUndoSnapshot(
        undoId: ++_undoIdSeq,
        description: 'Deleted ${targetStop.place.name}',
        createdStops: [...state.createdStops],
        tripOriginCoordinate: state.tripOriginCoordinate,
        tripOriginPlace: state.tripOriginPlace,
      );
      final remaining = [...state.createdStops]..removeAt(idx);
      state = state.copyWith(
        createdStops: remaining,
        clearTripOrigin: remaining.isEmpty,
        sheetMode: ExploreSheetMode.none,
        selectionKind: TripSelectionKind.none,
        clearSelectedStopId: true,
        clearSelectedLegIndex: true,
        isEditingSelectedItem: false,
        undoSnapshot: undo,
        clearRouteStatusMessage: true,
      );
      return true;
    }

    // Deleting a middle (or first when another follows) stop requires
    // reconnecting the previous origin to the next stop.
    if (state.isOffline) {
      state = state.copyWith(
        routeStatusMessage: 'No internet connection — cannot recalculate route after deleting stop.',
      );
      return false;
    }

    final seq = ++_tripMutationSeq;
    state = state.copyWith(
      isRecalculatingRoute: true,
      routeStatusMessage: 'Recalculating route...',
    );

    final nextStop = state.createdStops[idx + 1];
    final newOrigin = idx == 0
        ? state.legOriginCoordinate(0)
        : state.createdStops[idx - 1].coordinate;

    final modeResolution = await _resolveEffectiveModeForLeg(
      origin: newOrigin,
      destination: nextStop.coordinate,
      currentMode: nextStop.mode,
      jeepneyRoute: nextStop.jeepneyRoute,
      legNumber: idx + 1,
    );

    final result = await ref
        .read(roadRouteServiceProvider)
        .getRoadRoute(
          origin: newOrigin,
          destination: nextStop.coordinate,
          profile: _orsProfileFor(modeResolution.mode),
        );

    if (seq != _tripMutationSeq) return false;

    if (result.isHardFailure || result.points.length < 2) {
      state = state.copyWith(
        isRecalculatingRoute: false,
        routeStatusMessage:
            '${result.statusMessage ?? "Could not recalculate connecting leg."} Stop kept.',
      );
      return false;
    }

    final currentIdx = state.createdStops.indexWhere((s) => s.id == stopId);
    if (currentIdx < 0 || currentIdx + 1 >= state.createdStops.length) {
      state = state.copyWith(isRecalculatingRoute: false);
      return false;
    }

    final undo = TripUndoSnapshot(
      undoId: ++_undoIdSeq,
      description: 'Deleted ${targetStop.place.name}',
      createdStops: [...state.createdStops],
      tripOriginCoordinate: state.tripOriginCoordinate,
      tripOriginPlace: state.tripOriginPlace,
    );

    final updated = [...state.createdStops];
    updated[currentIdx + 1] = updated[currentIdx + 1].copyWith(
      mode: modeResolution.mode,
      jeepneyRoute: modeResolution.jeepneyRoute,
      clearJeepneyRoute: !modeResolution.mode.supportsRouteSelection,
      routeCoordinates: result.points,
      distanceKm: result.distanceKm,
      durationMinutes: result.durationMinutes,
      isFallbackEstimate: !result.isRoadRouted,
    );
    updated.removeAt(currentIdx);

    state = state.copyWith(
      createdStops: updated,
      isRecalculatingRoute: false,
      sheetMode: ExploreSheetMode.none,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
      undoSnapshot: undo,
      routeStatusMessage: modeResolution.notice,
      clearRouteStatusMessage: modeResolution.notice == null,
    );
    return true;
  }

  void undoLastTripAction() {
    final snapshot = state.undoSnapshot;
    if (snapshot == null || state.isNavigating) return;
    _tripMutationSeq++;
    state = state.copyWith(
      createdStops: snapshot.createdStops,
      tripOriginCoordinate: snapshot.tripOriginCoordinate,
      tripOriginPlace: snapshot.tripOriginPlace,
      clearTripOrigin: snapshot.createdStops.isEmpty,
      clearUndoSnapshot: true,
      clearDragState: true,
      isRecalculatingRoute: false,
      isEditingSelectedItem: false,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      sheetMode: ExploreSheetMode.none,
      clearRouteStatusMessage: true,
    );
  }

  void clearTrip() {
    if (state.isNavigating) return;
    _tripMutationSeq++;
    _routeRequestCounter++;
    state = state.copyWith(
      createdStops: const [],
      clearTripOrigin: true,
      clearUndoSnapshot: true,
      clearDragState: true,
      isRecalculatingRoute: false,
      isEditingSelectedItem: false,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      sheetMode: ExploreSheetMode.none,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
      clearRouteStatusMessage: true,
    );
  }

  SavedTrip? buildSavedTrip({required String id, required String name}) {
    if (state.createdStops.isEmpty) return null;
    final origin = state.legOriginCoordinate(0);
    final originName = state.tripOriginPlace?.name ?? 'Current Location';
    final now = DateTime.now().toUtc().toIso8601String();
    return SavedTrip(
      id: id,
      name: name.trim(),
      originName: originName,
      originLatitude: origin.latitude,
      originLongitude: origin.longitude,
      createdAt: now,
      updatedAt: now,
      stops: [
        for (var i = 0; i < state.createdStops.length; i++)
          _toSavedTripStop(i, state.createdStops[i]),
      ],
    );
  }

  SavedTripStop _toSavedTripStop(int index, CreatedLegStop stop) {
    final origin = state.legOriginCoordinate(index);
    return SavedTripStop(
      id: stop.id,
      placeId: stop.place.id,
      name: stop.place.name,
      category: stop.place.category,
      latitude: stop.coordinate.latitude,
      longitude: stop.coordinate.longitude,
      source: stop.place.source,
      lastVerified: stop.place.lastVerified,
      isSample: stop.place.isSample,
      modeValue: stop.mode.name,
      jeepneyRouteId: stop.jeepneyRoute?.id,
      jeepneyRouteCode: stop.jeepneyRoute?.code,
      jeepneyRouteName: stop.jeepneyRoute?.name,
      routeCoordinates: [
        for (final pt in stop.routeCoordinates) [pt.latitude, pt.longitude],
      ],
      distanceKm: stop.computedDistanceKm(origin),
      durationMinutes: stop.estimatedDurationMinutes(origin),
      isFallbackEstimate: stop.isFallbackEstimate,
    );
  }

  void loadSavedTrip(SavedTrip trip) {
    if (state.isNavigating) return;

    final originCoord = LatLng(trip.originLatitude, trip.originLongitude);
    final originPlace = Place(
      id: 'saved_origin_${trip.id}',
      name: trip.originName,
      category: 'Trip Origin',
      latitude: trip.originLatitude,
      longitude: trip.originLongitude,
      source: 'Saved trip',
      lastVerified: '2026-01-01',
      isSample: trip.stops.any((s) => s.isSample),
    );

    final restoredStops = <CreatedLegStop>[];
    for (final s in trip.stops) {
      final coord = LatLng(s.latitude, s.longitude);
      final mode = ExploreOptionMode.fromValue(s.modeValue);
      final jeepneyRoute =
          (mode.supportsRouteSelection && s.jeepneyRouteId != null)
          ? JeepneyRoute(
              id: s.jeepneyRouteId!,
              code: s.jeepneyRouteCode ?? s.jeepneyRouteId!,
              name: s.jeepneyRouteName ?? s.jeepneyRouteCode ?? mode.label,
              origin: trip.originName,
              destination: s.name,
              mode: mode.transportMode ?? TransportMode.jeepney,
              notes: null,
              source: 'Saved trip',
              lastVerified: s.lastVerified,
              isSample: s.isSample,
            )
          : null;
      final pts = s.routeCoordinates.length >= 2
          ? [for (final c in s.routeCoordinates) LatLng(c[0], c[1])]
          : [
              restoredStops.isEmpty
                  ? originCoord
                  : restoredStops.last.coordinate,
              coord,
            ];
      restoredStops.add(
        CreatedLegStop(
          id: s.id.isNotEmpty ? s.id : 'stop_${++_stopIdSeq}',
          place: Place(
            id: s.placeId,
            name: s.name,
            category: s.category,
            latitude: s.latitude,
            longitude: s.longitude,
            source: s.source,
            lastVerified: s.lastVerified,
            isSample: s.isSample,
          ),
          coordinate: coord,
          mode: mode,
          jeepneyRoute: jeepneyRoute,
          routeCoordinates: pts,
          distanceKm: s.distanceKm,
          durationMinutes: s.durationMinutes,
          isFallbackEstimate: s.isFallbackEstimate,
        ),
      );
    }

    _applyLoadedTrip(
      originCoord: originCoord,
      originPlace: originPlace,
      stops: restoredStops,
    );
  }

  /// Puts a chosen [TripPlanOption] from the AI assistant's `plan_trip` tool
  /// into the map trip builder so the user can edit, save, and navigate.
  void loadPlannedTrip(TripPlanOption option) {
    if (state.isNavigating || option.legs.isEmpty) return;

    final originCoord = option.origin;
    final originPlace = Place(
      id: 'planned_origin_${option.optionId}',
      name: option.originName,
      category: 'Trip Origin',
      latitude: originCoord.latitude,
      longitude: originCoord.longitude,
      source: 'AI Trip Planner',
      lastVerified: '2026-01-01',
      isSample: option.legs.any((l) => l.isSample),
    );

    final stops = <CreatedLegStop>[];
    for (var i = 0; i < option.legs.length; i++) {
      final leg = option.legs[i];
      final mode = leg.jeepneyRoute != null
          ? ExploreOptionMode.fromTransportMode(leg.jeepneyRoute!.mode)
          : ExploreOptionMode.fromValue(leg.mode.value);
      stops.add(
        CreatedLegStop(
          id: 'stop_${++_stopIdSeq}',
          place: Place(
            id: 'planned_stop_${option.optionId}_$i',
            name: leg.toName,
            category: leg.tricycleZoneName ?? leg.jeepneyRoute?.name,
            latitude: leg.to.latitude,
            longitude: leg.to.longitude,
            source: leg.source ?? 'AI Trip Planner',
            lastVerified: leg.lastVerified ?? '2026-01-01',
            isSample: leg.isSample,
          ),
          coordinate: leg.to,
          mode: mode,
          jeepneyRoute: leg.jeepneyRoute,
          routeCoordinates: leg.polyline.length >= 2
              ? leg.polyline
              : [leg.from, leg.to],
          distanceKm: leg.distanceKm,
          durationMinutes: leg.durationMinutes,
          isFallbackEstimate: leg.isEstimate,
        ),
      );
    }

    _applyLoadedTrip(
      originCoord: originCoord,
      originPlace: originPlace,
      stops: stops,
    );
  }

  void _applyLoadedTrip({
    required LatLng originCoord,
    required Place originPlace,
    required List<CreatedLegStop> stops,
  }) {
    _tripMutationSeq++;
    _routeRequestCounter++;
    state = state.copyWith(
      tripOriginCoordinate: originCoord,
      tripOriginPlace: originPlace,
      createdStops: stops,
      clearUndoSnapshot: true,
      clearDragState: true,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
      clearActiveNavigation: true,
      isEditingSelectedItem: false,
      selectionKind: stops.isNotEmpty
          ? TripSelectionKind.entireRoute
          : TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      sheetMode: stops.isNotEmpty
          ? ExploreSheetMode.entireRoute
          : ExploreSheetMode.none,
      tripCameraFitTrigger: state.tripCameraFitTrigger + 1,
      clearRouteStatusMessage: true,
    );
  }

  /// Entry point 1: Starts one-off live navigation from the user's current
  /// GPS location to the pending pin without changing [createdStops].
  /// Any selected stop or leg is cleared and ignored.
  Future<bool> startNavigationToPendingPin({
    required List<JeepneyRoute> availableRoutes,
    BoundingBox? boundingBox,
  }) async {
    if (!state.locationPermissionGranted) {
      state = state.copyWith(
        routeStatusMessage:
            'Location permission is required to start navigation.',
      );
      return false;
    }

    if (state.userCoordinate == null) {
      await refreshUserLocation();
      if (!state.locationPermissionGranted) {
        return false;
      }
    }

    final pinPlace = state.droppedPinPlace ?? state.selectedPlace;
    final pinCoord =
        state.droppedPinCoordinate ??
        (pinPlace?.hasCoordinates == true
            ? LatLng(pinPlace!.latitude!, pinPlace.longitude!)
            : null);
    if (pinPlace == null || pinCoord == null) {
      state = state.copyWith(
        routeStatusMessage: 'Selected location has no map coordinates.',
      );
      return false;
    }

    final hasCustomOrigin =
        state.sheetMode == ExploreSheetMode.navigationPreview &&
        state.originPlace?.hasCoordinates == true;
    final originCoord = hasCustomOrigin
        ? LatLng(state.originPlace!.latitude!, state.originPlace!.longitude!)
        : (state.userCoordinate ?? _defaultCenter(boundingBox));
    final originLabel = hasCustomOrigin
        ? state.originPlace!.name
        : 'Current Location';

    List<LatLng> routePts = state.routeCoordinates;
    double? distKm = state.pendingRouteDistanceKm;
    double? durMins = state.pendingRouteDurationMinutes;
    var isFallback = state.pendingRouteIsFallback;
    String? offlineNotice;

    final routeMatchesGpsOrigin =
        routePts.length >= 2 &&
        HaversineDistanceService.computeHaversineKm(
              routePts.first.latitude,
              routePts.first.longitude,
              originCoord.latitude,
              originCoord.longitude,
            ) <
            0.05;
    final needsFreshRoute =
        _isPendingRouteInFlight ||
        routePts.length < 2 ||
        !routeMatchesGpsOrigin;

    if (needsFreshRoute) {
      if (state.isOffline) {
        if (!routeMatchesGpsOrigin) {
          state = state.copyWith(
            routeStatusMessage:
                'No internet connection — route data is required before starting navigation.',
          );
          return false;
        }
        offlineNotice = 'Offline — navigating with already calculated route.';
      } else {
        final result = await ref
            .read(roadRouteServiceProvider)
            .getRoadRoute(
              origin: originCoord,
              destination: pinCoord,
              profile: _orsProfileFor(state.optionMode),
            );
        if (result.isHardFailure || result.points.length < 2) {
          state = state.copyWith(
            routeStatusMessage:
                result.statusMessage ??
                'Could not calculate route to start navigation.',
          );
          return false;
        }
        routePts = result.points;
        distKm = result.distanceKm;
        durMins = result.durationMinutes;
        isFallback = !result.isRoadRouted;
      }
    } else if (state.isOffline) {
      offlineNotice = 'Offline — navigating with already calculated route.';
    }

    JeepneyRoute? chosenRoute;
    if (state.optionMode.supportsRouteSelection &&
        availableRoutes.isNotEmpty) {
      final modeRoutes = availableRoutes
          .where((r) => r.mode == state.optionMode.transportMode)
          .toList(growable: false);
      chosenRoute =
          modeRoutes
              .where((r) => r.id == state.selectedJeepneyRouteId)
              .firstOrNull ??
          modeRoutes.firstOrNull;
    }

    final singleLeg = CreatedLegStop(
      id: 'nav_dest_${++_stopIdSeq}',
      place: pinPlace,
      coordinate: pinCoord,
      mode: state.optionMode,
      jeepneyRoute: chosenRoute,
      routeCoordinates: routePts,
      distanceKm: distKm,
      durationMinutes: durMins,
      isFallbackEstimate: isFallback,
    );

    _routeRequestCounter++;
    _isPendingRouteInFlight = false;

    final initialHeading = _bearingBetweenDegrees(
      originCoord,
      singleLeg.routeCoordinates.length >= 2
          ? singleLeg.routeCoordinates[1]
          : singleLeg.coordinate,
    );

    final navState = ActiveTripNavigationState(
      currentLegIndex: 0,
      legs: [singleLeg],
      originCoordinate: originCoord,
      originLabel: originLabel,
      isSingleDestination: true,
      headingDegrees: initialHeading,
      hasHeadingSample: true,
      unconfirmedPinPlace: pinPlace,
      unconfirmedPinCoordinate: pinCoord,
      unconfirmedPinMode: state.optionMode,
      unconfirmedJeepneyRouteId: state.selectedJeepneyRouteId,
    );

    state = state.copyWith(
      sheetMode: ExploreSheetMode.activeNavigation,
      isWholeTripPreview: false,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
      clearDragState: true,
      clearDroppedPin: true,
      clearOriginPlace: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
      activeNavigation: navState,
      routeStatusMessage: offlineNotice,
      clearRouteStatusMessage: offlineNotice == null,
    );

    await _beginNativeNavigationStream();
    await _refreshActiveNavigationFare();
    if (state.userCoordinate != null) {
      updateNavigationLocation(state.userCoordinate!);
    }
    return true;
  }

  /// Entry point 2: Starts step-by-step live navigation along [createdStops]
  /// from the whole-trip summary's "Start navigation" button.
  bool startTripNavigation() {
    if (!state.locationPermissionGranted) {
      state = state.copyWith(
        routeStatusMessage:
            'Location permission is required to start navigation.',
      );
      return false;
    }
    if (state.createdStops.isEmpty ||
        state.createdStops.any((s) => s.routeCoordinates.length < 2)) {
      state = state.copyWith(
        routeStatusMessage: state.isOffline
            ? 'Offline — route data is required before starting navigation.'
            : 'Cannot start navigation: every leg must have a valid route.',
      );
      return false;
    }

    final navOriginCoord = state.legOriginCoordinate(0);
    final navOriginLabel = state.legOriginLabel(0);
    final initialHeading = _bearingBetweenDegrees(
      navOriginCoord,
      state.createdStops.first.routeCoordinates.length >= 2
          ? state.createdStops.first.routeCoordinates[1]
          : state.createdStops.first.coordinate,
    );
    final offlineNotice = state.isOffline
        ? 'Offline — navigating with already calculated route.'
        : null;

    state = state.copyWith(
      sheetMode: ExploreSheetMode.activeNavigation,
      selectionKind: TripSelectionKind.entireRoute,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
      clearDragState: true,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearPendingMetrics: true,
      activeNavigation: ActiveTripNavigationState(
        currentLegIndex: 0,
        legs: state.createdStops,
        originCoordinate: navOriginCoord,
        originLabel: navOriginLabel,
        isSingleDestination: false,
        headingDegrees: initialHeading,
        hasHeadingSample: true,
      ),
      routeStatusMessage: offlineNotice,
      clearRouteStatusMessage: offlineNotice == null,
    );

    _beginNativeNavigationStream();
    _refreshActiveNavigationFare();
    if (state.userCoordinate != null) {
      updateNavigationLocation(state.userCoordinate!);
    }
    return true;
  }

  Future<void> _beginNativeNavigationStream() async {
    await ref.read(locationServiceProvider).startNavigationUpdates((update) {
      if (!state.isNavigating) return;
      if (update.status == LocationFetchStatus.permissionDenied) {
        setLocationPermissionGranted(false);
        return;
      }
      if (update.status == LocationFetchStatus.unavailable &&
          update.coordinate == null) {
        markNavigationGpsWeakOrLost(
          compassHeadingDegrees: update.compassHeadingDegrees,
        );
        return;
      }
      updateNavigationTelemetry(
        coordinate: update.coordinate,
        speedMps: update.speedMps,
        gpsBearingDegrees: update.bearingDegrees,
        compassHeadingDegrees: update.compassHeadingDegrees,
      );
    });
  }

  void setNavigationCameraFollowing(bool following) {
    final nav = state.activeNavigation;
    if (nav == null || nav.isCameraFollowing == following) return;
    state = state.copyWith(
      activeNavigation: nav.copyWith(isCameraFollowing: following),
    );
  }

  void recenterNavigationCamera() {
    final nav = state.activeNavigation;
    if (nav == null) return;
    state = state.copyWith(
      activeNavigation: nav.copyWith(isCameraFollowing: true),
    );
  }

  void setNavigationSheetExpanded(bool expanded) {
    final nav = state.activeNavigation;
    if (nav == null || nav.isSingleDestination) return;
    if (nav.isSheetExpanded == expanded) return;
    state = state.copyWith(
      activeNavigation: nav.copyWith(isSheetExpanded: expanded),
    );
  }

  void markNavigationGpsWeakOrLost({double? compassHeadingDegrees}) {
    final nav = state.activeNavigation;
    if (nav == null || nav.isShowingSummary) return;
    var heading = nav.headingDegrees;
    if (compassHeadingDegrees != null) {
      heading = _smoothHeadingDegrees(
        current: nav.headingDegrees,
        hasSample: nav.hasHeadingSample,
        target: compassHeadingDegrees,
      );
    }
    state = state.copyWith(
      activeNavigation: nav.copyWith(
        isGpsWeakOrLost: true,
        speedKmh: 0.0,
        headingDegrees: heading,
        hasHeadingSample: nav.hasHeadingSample || compassHeadingDegrees != null,
      ),
      routeStatusMessage:
          'GPS signal weak or lost — keeping last known position.',
    );
  }

  void updateNavigationLocation(LatLng gpsCoord) {
    updateNavigationTelemetry(coordinate: gpsCoord);
  }

  void updateNavigationTelemetry({
    LatLng? coordinate,
    double? speedMps,
    double? gpsBearingDegrees,
    double? compassHeadingDegrees,
  }) {
    final nav = state.activeNavigation;
    if (nav == null || nav.isShowingSummary || nav.legs.isEmpty) return;

    // 1. Heading only update (e.g. phone compass rotation while stationary)
    if (coordinate == null) {
      if (compassHeadingDegrees != null) {
        final nextHeading = _smoothHeadingDegrees(
          current: nav.headingDegrees,
          hasSample: nav.hasHeadingSample,
          target: compassHeadingDegrees,
        );
        if ((nextHeading - nav.headingDegrees).abs() >= 0.1) {
          state = state.copyWith(
            activeNavigation: nav.copyWith(
              headingDegrees: nextHeading,
              hasHeadingSample: true,
            ),
          );
        }
      }
      return;
    }

    final prevCoord = state.userCoordinate;
    final rawDeltaKm = prevCoord != null
        ? HaversineDistanceService.computeHaversineKm(
            prevCoord.latitude,
            prevCoord.longitude,
            coordinate.latitude,
            coordinate.longitude,
          )
        : 0.0;

    // Smooth tiny GPS position jitter (< 1.5m when speed is near 0)
    final LatLng effectiveCoord =
        (prevCoord != null &&
            rawDeltaKm * 1000.0 < 1.5 &&
            (speedMps ?? 0.0) < 0.4)
        ? LatLng(
            prevCoord.latitude * 0.7 + coordinate.latitude * 0.3,
            prevCoord.longitude * 0.7 + coordinate.longitude * 0.3,
          )
        : coordinate;

    // 2. Speed in km/h with < 1.0 km/h deadband showing 0
    final rawSpeedKmh = speedMps != null ? speedMps * 3.6 : 0.0;
    final cleanSpeedKmh = rawSpeedKmh < 1.0 ? 0.0 : rawSpeedKmh;

    // 3. Compass vs GPS course blending + circular smoothing + 3° deadband
    final inferredCourse = (prevCoord != null && rawDeltaKm * 1000.0 >= 2.0)
        ? _bearingBetweenDegrees(prevCoord, effectiveCoord)
        : null;
    final effectiveGpsBearing = gpsBearingDegrees ?? inferredCourse;
    final effectiveSpeedMps = speedMps ?? (rawDeltaKm > 0.002 ? 2.0 : 0.0);

    final targetHeading = _blendCompassAndGpsHeading(
      compassDegrees: compassHeadingDegrees,
      gpsCourseDegrees: effectiveGpsBearing,
      speedMps: effectiveSpeedMps,
      fallbackDegrees: nav.headingDegrees,
    );
    final smoothedHeading = _smoothHeadingDegrees(
      current: nav.headingDegrees,
      hasSample: nav.hasHeadingSample,
      target: targetHeading,
    );

    final legIdx = nav.currentLegIndex.clamp(0, nav.legs.length - 1);
    final targetStop = nav.legs[legIdx];
    final legOrigin = nav.legOriginCoordinate(legIdx);
    final legTotalKm = targetStop.computedDistanceKm(legOrigin);
    final distMeters =
        HaversineDistanceService.computeHaversineKm(
          effectiveCoord.latitude,
          effectiveCoord.longitude,
          targetStop.coordinate.latitude,
          targetStop.coordinate.longitude,
        ) *
        1000.0;
    final distFromOriginKm = HaversineDistanceService.computeHaversineKm(
      legOrigin.latitude,
      legOrigin.longitude,
      effectiveCoord.latitude,
      effectiveCoord.longitude,
    );
    final progressedKm = math.max(
      nav.currentLegTraveledKm,
      math.min(
        legTotalKm,
        math.max(distFromOriginKm, legTotalKm - (distMeters / 1000.0)),
      ),
    );

    // 4. Check arrival at current leg target stop
    if (distMeters <= _arrivalThresholdMeters) {
      final newCompletedKm = nav.completedLegsDistanceKm + legTotalKm;
      if (legIdx < nav.legs.length - 1) {
        final nextIdx = legIdx + 1;
        final nextTarget = nav.legs[nextIdx].coordinate;
        final nextDist =
            HaversineDistanceService.computeHaversineKm(
              effectiveCoord.latitude,
              effectiveCoord.longitude,
              nextTarget.latitude,
              nextTarget.longitude,
            ) *
            1000.0;
        state = state.copyWith(
          userCoordinate: effectiveCoord,
          clearRouteStatusMessage: nav.isGpsWeakOrLost,
          activeNavigation: nav.copyWith(
            currentLegIndex: nextIdx,
            completedLegsDistanceKm: newCompletedKm,
            currentLegTraveledKm: 0.0,
            isCompleted: false,
            isGpsWeakOrLost: false,
            askReroutePrompt: false,
            headingDegrees: smoothedHeading,
            hasHeadingSample: true,
            speedKmh: cleanSpeedKmh,
            distanceToTargetMeters: nextDist,
          ),
        );
        _refreshActiveNavigationFare();
      } else {
        ref.read(locationServiceProvider).stopNavigationUpdates();
        state = state.copyWith(
          userCoordinate: effectiveCoord,
          clearRouteStatusMessage: nav.isGpsWeakOrLost,
          activeNavigation: nav.copyWith(
            completedLegsDistanceKm: newCompletedKm,
            currentLegTraveledKm: 0.0,
            isCompleted: true,
            isShowingSummary: true,
            wasStoppedEarly: false,
            isGpsWeakOrLost: false,
            askReroutePrompt: false,
            headingDegrees: smoothedHeading,
            hasHeadingSample: true,
            speedKmh: 0.0,
            distanceToTargetMeters: 0.0,
          ),
        );
        _refreshActiveNavigationFare();
      }
      return;
    }

    // Off-route: keep the current plan, do not silently reroute.
    state = state.copyWith(
      userCoordinate: effectiveCoord,
      clearRouteStatusMessage: nav.isGpsWeakOrLost,
      activeNavigation: nav.copyWith(
        currentLegTraveledKm: progressedKm,
        isGpsWeakOrLost: false,
        headingDegrees: smoothedHeading,
        hasHeadingSample: true,
        speedKmh: cleanSpeedKmh,
        distanceToTargetMeters: distMeters,
      ),
    );
    _refreshActiveNavigationFare();
  }

  Future<void> _refreshActiveNavigationFare() async {
    final nav = state.activeNavigation;
    if (nav == null || nav.legs.isEmpty) return;
    if (nav.isWalkOnly) {
      if (nav.runningFare != 0.0) {
        state = state.copyWith(
          activeNavigation: nav.copyWith(runningFare: 0.0),
        );
      }
      return;
    }

    final repo = ref.read(transitRepositoryProvider);
    final calculator = ref.read(fareCalculatorProvider);
    final passengerType = ref.read(passengerTypeProvider);
    final jeepneyRule =
        await repo.getActiveFareRule(TransportMode.jeepney) ??
        FareCalculator.defaultJeepneyRule;
    final tricycleRule =
        await repo.getActiveFareRule(TransportMode.tricycle) ??
        FareCalculator.defaultTricycleRule;

    final latestNav = state.activeNavigation;
    if (latestNav == null) return;

    var totalFare = 0.0;
    final maxLegIdx = latestNav.isCompleted
        ? latestNav.legs.length - 1
        : latestNav.currentLegIndex.clamp(0, latestNav.legs.length - 1);

    for (var i = 0; i <= maxLegIdx; i++) {
      final leg = latestNav.legs[i];
      if (leg.mode == ExploreOptionMode.walk) continue;

      final isFinishedLeg = latestNav.isCompleted || i < maxLegIdx;
      final legOriginCoord = latestNav.legOriginCoordinate(i);
      final legFullKm = leg.computedDistanceKm(legOriginCoord);
      final legKmForFare = isFinishedLeg
          ? legFullKm
          : latestNav.currentLegTraveledKm.clamp(0.0, legFullKm);

      final transportMode =
          leg.jeepneyRoute?.mode ??
          leg.mode.transportMode ??
          TransportMode.jeepney;
      final originPlace = i == 0
          ? (state.tripOriginPlace ?? leg.place)
          : latestNav.legs[i - 1].place;
      final fixedFare = await repo.getFixedFare(
        mode: transportMode,
        originPlaceId: originPlace.id,
        destinationPlaceId: leg.place.id,
      );
      final rule = switch (transportMode) {
        TransportMode.tricycle => tricycleRule,
        TransportMode.jeepney => jeepneyRule,
        _ => await repo.getActiveFareRule(transportMode) ?? jeepneyRule,
      };

      final estimate = calculator.estimate(
        origin: originPlace,
        destination: leg.place,
        mode: transportMode,
        passengerType: passengerType,
        distanceResult: DistanceResult(
          distanceKm: legKmForFare,
          label: 'live navigation distance',
          isStraightLineEstimate: leg.isFallbackEstimate,
        ),
        matchingFixedFare: fixedFare,
        activeFareRule: rule,
        travelTimeRule: null,
      );
      if (estimate.fare != null) {
        totalFare += estimate.fare!;
      }
    }

    final currentNav = state.activeNavigation;
    if (currentNav == null) return;
    state = state.copyWith(
      activeNavigation: currentNav.copyWith(runningFare: totalFare),
    );
  }

  static double _blendCompassAndGpsHeading({
    double? compassDegrees,
    double? gpsCourseDegrees,
    required double speedMps,
    required double fallbackDegrees,
  }) {
    if (speedMps >= 3.0 && gpsCourseDegrees != null) {
      return (gpsCourseDegrees % 360.0 + 360.0) % 360.0;
    }
    if (speedMps >= 1.5 && gpsCourseDegrees != null && compassDegrees != null) {
      final t = ((speedMps - 1.5) / 1.5).clamp(0.0, 1.0);
      return _circularLerpDegrees(compassDegrees, gpsCourseDegrees, t);
    }
    if (compassDegrees != null) {
      return (compassDegrees % 360.0 + 360.0) % 360.0;
    }
    if (gpsCourseDegrees != null) {
      return (gpsCourseDegrees % 360.0 + 360.0) % 360.0;
    }
    return fallbackDegrees;
  }

  static double _smoothHeadingDegrees({
    required double current,
    required bool hasSample,
    required double target,
  }) {
    final normTarget = (target % 360.0 + 360.0) % 360.0;
    if (!hasSample) return normTarget;
    final diff = ((normTarget - current + 540.0) % 360.0) - 180.0;
    // Ignore tiny heading changes (< 3°) so map doesn't jitter or spin.
    if (diff.abs() < 3.0) return current;
    return (current + diff * 0.35 + 360.0) % 360.0;
  }

  static double _circularLerpDegrees(double a, double b, double t) {
    final diff = ((b - a + 540.0) % 360.0) - 180.0;
    return (a + diff * t + 360.0) % 360.0;
  }

  static double _bearingBetweenDegrees(LatLng from, LatLng to) {
    final lat1 = from.latitude * math.pi / 180.0;
    final lat2 = to.latitude * math.pi / 180.0;
    final dLon = (to.longitude - from.longitude) * math.pi / 180.0;
    final y = math.sin(dLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final brng = math.atan2(y, x) * 180.0 / math.pi;
    return (brng + 360.0) % 360.0;
  }

  Future<bool> confirmNavigationReroute() async {
    final nav = state.activeNavigation;
    if (nav == null || nav.isCompleted) return false;
    final legIdx = nav.currentLegIndex;
    if (legIdx < 0 || legIdx >= nav.legs.length) return false;
    final currentOrigin =
        state.userCoordinate ?? nav.legOriginCoordinate(legIdx);
    final stop = nav.legs[legIdx];

    if (state.isOffline) {
      state = state.copyWith(
        activeNavigation: nav.copyWith(askReroutePrompt: false),
        routeStatusMessage: 'No internet connection — kept existing route.',
      );
      return false;
    }

    final result = await ref
        .read(roadRouteServiceProvider)
        .getRoadRoute(
          origin: currentOrigin,
          destination: stop.coordinate,
          profile: _orsProfileFor(stop.mode),
        );

    final latestNav = state.activeNavigation;
    if (latestNav == null || latestNav.currentLegIndex != legIdx) return false;

    if (result.isHardFailure || result.points.length < 2) {
      state = state.copyWith(
        activeNavigation: latestNav.copyWith(askReroutePrompt: false),
        routeStatusMessage:
            '${result.statusMessage ?? "Reroute failed."} Kept existing route.',
      );
      return false;
    }

    final updatedLegs = [...latestNav.legs];
    updatedLegs[legIdx] = updatedLegs[legIdx].copyWith(
      routeCoordinates: result.points,
      distanceKm: result.distanceKm,
      durationMinutes: result.durationMinutes,
      isFallbackEstimate: !result.isRoadRouted,
    );

    state = state.copyWith(
      activeNavigation: latestNav.copyWith(
        legs: updatedLegs,
        askReroutePrompt: false,
      ),
      clearRouteStatusMessage: true,
    );
    return true;
  }

  void dismissNavigationReroutePrompt() {
    final nav = state.activeNavigation;
    if (nav == null) return;
    state = state.copyWith(
      activeNavigation: nav.copyWith(askReroutePrompt: false),
    );
  }

  /// Ends active navigation early (after user confirms "Stop navigation") and
  /// transitions to the trip summary showing distance and fare traveled so far.
  void stopNavigationEarly() {
    final nav = state.activeNavigation;
    if (nav == null) return;
    ref.read(locationServiceProvider).stopNavigationUpdates();
    state = state.copyWith(
      activeNavigation: nav.copyWith(
        isShowingSummary: true,
        wasStoppedEarly: true,
        speedKmh: 0.0,
        isGpsWeakOrLost: false,
      ),
      clearRouteStatusMessage: true,
    );
  }

  /// Dismisses the navigation summary and returns the map to normal Explore state.
  /// After one-off pin navigation, removes the GPS route line while keeping the
  /// pin as an unconfirmed pin (with normal preview route from the last stop
  /// when stops exist, or no route if there are no stops).
  Future<void> dismissNavigationSummary() async {
    await ref.read(locationServiceProvider).stopNavigationUpdates();
    final nav = state.activeNavigation;
    final hasTripStops = state.createdStops.isNotEmpty;

    if (nav != null &&
        nav.unconfirmedPinPlace != null &&
        nav.unconfirmedPinCoordinate != null) {
      final pinPlace = nav.unconfirmedPinPlace!;
      final pinCoord = nav.unconfirmedPinCoordinate!;
      final pinMode = nav.unconfirmedPinMode ?? state.optionMode;
      final legOriginPlace = hasTripStops
          ? state.createdStops.last.place
          : null;

      state = state.copyWith(
        clearActiveNavigation: true,
        sheetMode: ExploreSheetMode.none,
        isWholeTripPreview: false,
        selectionKind: TripSelectionKind.none,
        clearSelectedStopId: true,
        clearSelectedLegIndex: true,
        droppedPinPlace: pinPlace,
        droppedPinCoordinate: pinCoord,
        selectedPlace: pinPlace,
        originPlace: legOriginPlace,
        clearOriginPlace: legOriginPlace == null,
        optionMode: pinMode,
        selectedJeepneyRouteId: nav.unconfirmedJeepneyRouteId,
        clearSelectedJeepneyRouteId: nav.unconfirmedJeepneyRouteId == null,
        routeCoordinates: const [],
        clearPendingMetrics: true,
        clearRouteStatusMessage: true,
        tripCameraFitTrigger: state.tripCameraFitTrigger + 1,
      );

      if (hasTripStops) {
        await _fetchRoadRoute(
          origin: state.createdStops.last.coordinate,
          destination: pinCoord,
          mode: pinMode,
        );
      }
      return;
    }

    state = state.copyWith(
      clearActiveNavigation: true,
      sheetMode: hasTripStops
          ? ExploreSheetMode.entireRoute
          : ExploreSheetMode.none,
      isWholeTripPreview: false,
      selectionKind: hasTripStops
          ? TripSelectionKind.entireRoute
          : TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      clearRouteStatusMessage: true,
      tripCameraFitTrigger: hasTripStops
          ? state.tripCameraFitTrigger + 1
          : state.tripCameraFitTrigger,
    );
  }

  void endTripNavigation() {
    dismissNavigationSummary();
  }

  static LatLng _defaultCenter(BoundingBox? bbox) {
    if (bbox == null) return const LatLng(0.12, 0.12);
    return LatLng(
      (bbox.minLat + bbox.maxLat) / 2.0,
      (bbox.minLng + bbox.maxLng) / 2.0,
    );
  }

  Place _buildPlaceForCoordinate({
    required String id,
    required LatLng coordinate,
    required List<Place> knownPlaces,
    String fallbackVerified = '2026-01-01',
  }) {
    Place? nearestKnown;
    var nearestDistKm = double.infinity;
    final placesWithCoords = knownPlaces
        .where((p) => p.hasCoordinates)
        .toList();
    for (final candidate in placesWithCoords) {
      final d = HaversineDistanceService.computeHaversineKm(
        coordinate.latitude,
        coordinate.longitude,
        candidate.latitude!,
        candidate.longitude!,
      );
      if (d < nearestDistKm) {
        nearestDistKm = d;
        nearestKnown = candidate;
      }
    }

    final isSample = knownPlaces.any((p) => p.isSample);
    final pinName = (nearestKnown != null && nearestDistKm < 1.2)
        ? 'Near ${nearestKnown.name}'
        : 'Pinned Stop (${coordinate.latitude.toStringAsFixed(3)}, ${coordinate.longitude.toStringAsFixed(3)})';

    return Place(
      id: id,
      name: pinName,
      category:
          'Dropped Pin • ${coordinate.latitude.toStringAsFixed(4)}, ${coordinate.longitude.toStringAsFixed(4)}',
      latitude: coordinate.latitude,
      longitude: coordinate.longitude,
      source: 'Map long-press',
      lastVerified: nearestKnown?.lastVerified ?? fallbackVerified,
      isSample: isSample,
    );
  }

  Future<({ExploreOptionMode mode, JeepneyRoute? jeepneyRoute, String? notice})>
  _resolveEffectiveModeForLeg({
    required LatLng origin,
    required LatLng destination,
    required ExploreOptionMode currentMode,
    required JeepneyRoute? jeepneyRoute,
    required int legNumber,
  }) async {
    if (currentMode == ExploreOptionMode.walk) {
      return (mode: ExploreOptionMode.walk, jeepneyRoute: null, notice: null);
    }

    final distKm = HaversineDistanceService.computeHaversineKm(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );

    if (distKm < _minMotorizedKm) {
      return (
        mode: ExploreOptionMode.walk,
        jeepneyRoute: null,
        notice: 'Leg $legNumber is within walking distance — switched to Walk.',
      );
    }

    if (currentMode == ExploreOptionMode.tricycle) {
      if (distKm > _maxTricycleKm) {
        return (
          mode: ExploreOptionMode.walk,
          jeepneyRoute: null,
          notice:
              'Tricycle no longer applies for Leg $legNumber — switched to Walk.',
        );
      }
      return (
        mode: ExploreOptionMode.tricycle,
        jeepneyRoute: null,
        notice: null,
      );
    }

    // Jeepney validation against route_stops corridor when stop geometry exists.
    if (jeepneyRoute != null) {
      final stops = await ref
          .read(transitRepositoryProvider)
          .getRouteStops(jeepneyRoute.id);
      final stopCoords = stops
          .where((s) => s.hasCoordinates)
          .map((s) => LatLng(s.latitude!, s.longitude!))
          .toList();
      if (stopCoords.isNotEmpty) {
        final originDist = _distanceToPolylineKm(origin, stopCoords);
        final destDist = _distanceToPolylineKm(destination, stopCoords);
        if (originDist > _corridorThresholdKm ||
            destDist > _corridorThresholdKm) {
          return (
            mode: ExploreOptionMode.walk,
            jeepneyRoute: null,
            notice:
                '${currentMode.label} ${jeepneyRoute.code} no longer applies for Leg $legNumber — switched to Walk.',
          );
        }
      }
    }

    return (
      mode: currentMode,
      jeepneyRoute: jeepneyRoute,
      notice: null,
    );
  }

  /// Handles long-pressing any coordinate on the map:
  /// 1. Drops a pin at [pinCoordinate] (replacing any pending pin/route).
  /// 2. Opens the Create Stop bottom sheet immediately and fetches a
  ///    road-snapped route from the current leg start to [pinCoordinate] via
  ///    [roadRouteServiceProvider], falling back to a straight-line estimate if
  ///    offline or unavailable.
  Future<void> dropPinAndCalculateRoute({
    required LatLng pinCoordinate,
    required BoundingBox? boundingBox,
    required List<Place> knownPlaces,
  }) async {
    if (state.isNavigating || state.isDraggingSelectedStop) return;

    final userCoord = state.userCoordinate ?? _defaultCenter(boundingBox);
    final legStartCoord = state.createdStops.isNotEmpty
        ? state.createdStops.last.coordinate
        : userCoord;

    final droppedPlace = _buildPlaceForCoordinate(
      id: 'dropped_pin_${state.createdStops.length + 1}',
      coordinate: pinCoordinate,
      knownPlaces: knownPlaces,
    );

    final isSample = knownPlaces.any((p) => p.isSample);
    final legOriginPlace = state.createdStops.isNotEmpty
        ? state.createdStops.last.place
        : Place(
            id: 'user_current_location',
            name: 'Current Location',
            category: 'GPS Location',
            latitude: legStartCoord.latitude,
            longitude: legStartCoord.longitude,
            source: 'Device location',
            lastVerified: droppedPlace.lastVerified,
            isSample: isSample,
          );

    if (!state.locationPermissionGranted && state.createdStops.isEmpty) {
      _routeRequestCounter++;
      state = state.copyWith(
        sheetMode: ExploreSheetMode.createStop,
        selectedPlace: droppedPlace,
        clearOriginPlace: true,
        userCoordinate: userCoord,
        droppedPinCoordinate: pinCoordinate,
        droppedPinPlace: droppedPlace,
        routeCoordinates: const [],
        clearPendingMetrics: true,
        selectionKind: TripSelectionKind.none,
        clearSelectedStopId: true,
        clearSelectedLegIndex: true,
        routeStatusMessage: 'Location permission denied. Enable location access to calculate a route from your current position.',
      );
      return;
    }

    state = state.copyWith(
      sheetMode: ExploreSheetMode.createStop,
      selectedPlace: droppedPlace,
      originPlace: legOriginPlace,
      userCoordinate: userCoord,
      droppedPinCoordinate: pinCoordinate,
      droppedPinPlace: droppedPlace,
      selectionKind: TripSelectionKind.none,
      clearSelectedStopId: true,
      clearSelectedLegIndex: true,
      isEditingSelectedItem: false,
    );

    await _fetchRoadRoute(
      origin: legStartCoord,
      destination: pinCoordinate,
      mode: state.optionMode,
    );
  }

  static String _orsProfileFor(ExploreOptionMode mode) {
    return mode == ExploreOptionMode.walk ? 'foot-walking' : 'driving-car';
  }

  static double _distanceToPolylineKm(LatLng p, List<LatLng> polyline) {
    if (polyline.isEmpty) return double.infinity;
    if (polyline.length == 1) {
      return HaversineDistanceService.computeHaversineKm(
        p.latitude,
        p.longitude,
        polyline.first.latitude,
        polyline.first.longitude,
      );
    }
    var minDist = double.infinity;
    for (var i = 0; i < polyline.length - 1; i++) {
      final d = _distanceToSegmentKm(p, polyline[i], polyline[i + 1]);
      if (d < minDist) minDist = d;
    }
    return minDist;
  }

  static double _distanceToSegmentKm(LatLng p, LatLng a, LatLng b) {
    const kmPerDegLat = 111.32;
    final avgLatRad = ((a.latitude + b.latitude) / 2.0) * math.pi / 180.0;
    final kmPerDegLng = math.max(1.0, 111.32 * math.cos(avgLatRad));

    final ax = (a.longitude - p.longitude) * kmPerDegLng;
    final ay = (a.latitude - p.latitude) * kmPerDegLat;
    final bx = (b.longitude - p.longitude) * kmPerDegLng;
    final by = (b.latitude - p.latitude) * kmPerDegLat;

    final dx = bx - ax;
    final dy = by - ay;
    final lenSq = dx * dx + dy * dy;
    if (lenSq <= 1e-12) {
      return math.sqrt(ax * ax + ay * ay);
    }
    final t = (-(ax * dx + ay * dy) / lenSq).clamp(0.0, 1.0);
    final projX = ax + t * dx;
    final projY = ay + t * dy;
    return math.sqrt(projX * projX + projY * projY);
  }

  Future<void> _fetchRoadRoute({
    required LatLng origin,
    required LatLng destination,
    required ExploreOptionMode mode,
  }) async {
    final requestId = ++_routeRequestCounter;
    if (state.isOffline) {
      _isPendingRouteInFlight = false;
      final km = HaversineDistanceService.computeHaversineKm(
        origin.latitude,
        origin.longitude,
        destination.latitude,
        destination.longitude,
      );
      state = state.copyWith(
        routeCoordinates: [origin, destination],
        pendingRouteDistanceKm: km,
        pendingRouteDurationMinutes: null,
        pendingRouteIsFallback: true,
        routeStatusMessage:
            'No internet connection — showing offline straight-line estimate.',
      );
      return;
    }

    _isPendingRouteInFlight = true;
    state = state.copyWith(
      routeCoordinates: [origin, destination],
      routeStatusMessage: 'Calculating shortest road route...',
    );

    final result = await ref
        .read(roadRouteServiceProvider)
        .getRoadRoute(
          origin: origin,
          destination: destination,
          profile: _orsProfileFor(mode),
        );

    if (requestId != _routeRequestCounter) return;
    _isPendingRouteInFlight = false;
    final isPreviewing = state.sheetMode == ExploreSheetMode.navigationPreview;
    if (state.droppedPinCoordinate == null && !isPreviewing) return;

    state = state.copyWith(
      routeCoordinates: result.points,
      pendingRouteDistanceKm: result.distanceKm,
      pendingRouteDurationMinutes: result.durationMinutes,
      pendingRouteIsFallback: !result.isRoadRouted,
      routeStatusMessage: result.statusMessage,
      clearRouteStatusMessage: result.statusMessage == null,
      tripCameraFitTrigger: isPreviewing
          ? state.tripCameraFitTrigger + 1
          : state.tripCameraFitTrigger,
    );
  }
}

final exploreUiProvider = NotifierProvider<ExploreUiNotifier, ExploreUiState>(
  ExploreUiNotifier.new,
);

/// Ordered stops for the currently selected map jeepney route.
final selectedMapRouteStopsProvider = FutureProvider<List<RouteStop>>((ref) {
  final routeId = ref.watch(
    exploreUiProvider.select((s) => s.selectedMapRouteId),
  );
  if (routeId == null) return Future.value(const []);
  return ref.watch(transitRepositoryProvider).getRouteStops(routeId);
});

/// Selected route metadata for styling the map polyline with its vehicle color.
final selectedMapRouteProvider = FutureProvider<JeepneyRoute?>((ref) async {
  final routeId = ref.watch(
    exploreUiProvider.select((s) => s.selectedMapRouteId),
  );
  if (routeId == null) return null;
  return ref.watch(transitRepositoryProvider).getJeepneyRouteById(routeId);
});

/// Real GPX/road-following polylines for the selected map route (grouped per
/// contiguous segment so disjoint gaps do not draw straight spiderweb lines),
/// falling back to ordered stop coordinates when no dense geometry exists.
final selectedMapRouteSegmentsProvider = FutureProvider<List<List<LatLng>>>((
  ref,
) async {
  final routeId = ref.watch(
    exploreUiProvider.select((s) => s.selectedMapRouteId),
  );
  if (routeId == null) return const [];
  final segments = await ref
      .watch(routeGeometryStoreProvider)
      .getRouteSegments(routeId);
  if (segments.isNotEmpty) {
    return segments;
  }
  final stops = await ref.watch(selectedMapRouteStopsProvider.future);
  final stopPts = stops
      .where((s) => s.hasCoordinates)
      .map((s) => LatLng(s.latitude!, s.longitude!))
      .toList();
  return stopPts.length >= 2 ? [stopPts] : const [];
});

/// Flattened GPX polyline convenience provider.
final selectedMapRoutePolylineProvider = FutureProvider<List<LatLng>>((
  ref,
) async {
  final segments = await ref.watch(selectedMapRouteSegmentsProvider.future);
  if (segments.isEmpty) return const [];
  return [for (final s in segments) ...s];
});

/// Default Lipa / Batangas fallback camera bounds used before the live map
/// reports its first visible bounding box.
const BoundingBox defaultExploreViewportBounds = BoundingBox(
  minLat: 13.84,
  maxLat: 14.05,
  minLng: 121.05,
  maxLng: 121.25,
);

/// Resolves the active viewport bounds for querying routes: uses the live map
/// viewport when set, or [defaultExploreViewportBounds] when large datasets
/// (>50 routes) are loaded and the map has not emitted bounds yet.
Future<BoundingBox?> resolveEffectiveViewportBounds(
  TransitRepository repo,
  BoundingBox? explicitBounds,
) async {
  if (explicitBounds != null) return explicitBounds;
  final counts = await repo.countRoutesByMode();
  final total = counts.values.fold<int>(0, (sum, n) => sum + n);
  if (total <= 50) return null;
  return defaultExploreViewportBounds;
}

/// Routes intersecting the user's current map viewport (capped to keep map
/// layer pickers focused and uncluttered).
final visibleMapRoutesProvider = FutureProvider<List<JeepneyRoute>>((
  ref,
) async {
  final repo = ref.watch(transitRepositoryProvider);
  final explicitBounds = ref.watch(
    exploreUiProvider.select((s) => s.visibleMapBounds),
  );
  final effectiveBounds = await resolveEffectiveViewportBounds(
    repo,
    explicitBounds,
  );
  return repo.queryRoutes(bounds: effectiveBounds, limit: 120);
});

/// Places covered by the currently selected map tricycle zone.
final selectedMapZonePlacesProvider = FutureProvider<List<Place>>((ref) {
  final zoneId = ref.watch(
    exploreUiProvider.select((s) => s.selectedMapZoneId),
  );
  if (zoneId == null) return Future.value(const []);
  return ref.watch(transitRepositoryProvider).getPlacesForTricycleZone(zoneId);
});

class ExploreNavigationPreviewData {
  const ExploreNavigationPreviewData({
    required this.origin,
    required this.destination,
    required this.matchingRoute,
    required this.fareEstimate,
    required this.distanceResult,
  });

  final Place? origin;
  final Place destination;
  final JeepneyRoute? matchingRoute;
  final FareEstimateResult? fareEstimate;
  final DistanceResult? distanceResult;

  bool get hasSampleData =>
      destination.isSample ||
      (origin?.isSample ?? false) ||
      (matchingRoute?.isSample ?? false) ||
      (fareEstimate?.usedSampleData ?? false);
}

final exploreNavigationPreviewProvider =
    FutureProvider<ExploreNavigationPreviewData?>((ref) async {
      final uiState = ref.watch(exploreUiProvider);
      final destination = uiState.selectedPlace;
      if (destination == null) return null;

      final repo = ref.watch(transitRepositoryProvider);
      final places = await ref.watch(placesProvider.future);
      final routes = await repo.getJeepneyRoutes();
      final passengerType = ref.watch(passengerTypeProvider);
      final calculator = ref.watch(fareCalculatorProvider);

      if (uiState.isWholeTripPreview && uiState.createdStops.isNotEmpty) {
        final stops = uiState.createdStops;
        final origin =
            uiState.tripOriginPlace ??
            Place(
              id: 'trip_origin',
              name: uiState.legOriginLabel(0),
              category: 'Trip Origin',
              latitude: uiState.legOriginCoordinate(0).latitude,
              longitude: uiState.legOriginCoordinate(0).longitude,
              source: 'Device location',
              lastVerified: stops.first.place.lastVerified,
              isSample: stops.any((s) => s.place.isSample),
            );

        final jeepneyRule =
            await repo.getActiveFareRule(TransportMode.jeepney) ??
            FareCalculator.defaultJeepneyRule;
        final tricycleRule =
            await repo.getActiveFareRule(TransportMode.tricycle) ??
            FareCalculator.defaultTricycleRule;

        var totalKm = 0.0;
        var totalMins = 0.0;
        var totalFare = 0.0;
        var hasMotorizedLeg = false;
        JeepneyRoute? firstRoute;

        for (var i = 0; i < stops.length; i++) {
          final leg = stops[i];
          final legOriginCoord = uiState.legOriginCoordinate(i);
          final km = leg.computedDistanceKm(legOriginCoord);
          final mins = leg.estimatedDurationMinutes(legOriginCoord);
          totalKm += km;
          totalMins += mins;
          firstRoute ??= leg.jeepneyRoute;

          if (leg.mode == ExploreOptionMode.walk) continue;
          hasMotorizedLeg = true;
          final mode = leg.mode == ExploreOptionMode.tricycle
              ? TransportMode.tricycle
              : TransportMode.jeepney;
          final originPlace = i == 0 ? origin : stops[i - 1].place;
          final fixedFare = await repo.getFixedFare(
            mode: mode,
            originPlaceId: originPlace.id,
            destinationPlaceId: leg.place.id,
          );
          final rule = mode == TransportMode.tricycle
              ? tricycleRule
              : jeepneyRule;
          final legEst = calculator.estimate(
            origin: originPlace,
            destination: leg.place,
            mode: mode,
            passengerType: passengerType,
            distanceResult: DistanceResult(
              distanceKm: km,
              label: leg.isFallbackEstimate
                  ? 'straight-line estimate'
                  : 'road route',
              isStraightLineEstimate: leg.isFallbackEstimate,
            ),
            matchingFixedFare: fixedFare,
            activeFareRule: rule,
            travelTimeRule: null,
          );
          if (legEst.fare != null) {
            totalFare += legEst.fare!;
          }
        }

        final distResult = DistanceResult(
          distanceKm: totalKm,
          label: 'road route',
          isStraightLineEstimate: stops.any((s) => s.isFallbackEstimate),
        );
        final fareEstimate = FareEstimateResult(
          pricingSource: hasMotorizedLeg
              ? FarePricingSource.fareRule
              : FarePricingSource.none,
          fare: hasMotorizedLeg ? totalFare : null,
          baseFareBeforeDiscount: hasMotorizedLeg ? totalFare : null,
          appliedDiscountPct: passengerType == PassengerType.discounted
              ? 20.0
              : null,
          fareMessage: null,
          fareSource: hasMotorizedLeg ? 'Trip fare summary' : null,
          fareLastVerified: stops.last.place.lastVerified,
          distanceResult: distResult,
          travelTimeMinutes: totalMins,
          travelTimeMessage: null,
          travelTimeSource: 'Trip route estimates',
          travelTimeLastVerified: stops.last.place.lastVerified,
          usedSampleData: stops.any((s) => s.place.isSample),
        );

        return ExploreNavigationPreviewData(
          origin: origin,
          destination: stops.last.place,
          matchingRoute: firstRoute,
          fareEstimate: fareEstimate,
          distanceResult: distResult,
        );
      }

      // One-off pin navigation preview ALWAYS starts from the user's current
      // GPS location (unless the user picks a custom origin in the preview).
      final origin =
          uiState.originPlace ??
          (uiState.userCoordinate != null
              ? Place(
                  id: 'user_current_location',
                  name: 'Current Location',
                  category: 'GPS Location',
                  latitude: uiState.userCoordinate!.latitude,
                  longitude: uiState.userCoordinate!.longitude,
                  source: 'Device location',
                  lastVerified: destination.lastVerified,
                  isSample: false,
                )
              : places
                    .where((p) => p.id != destination.id && p.hasCoordinates)
                    .firstOrNull);

      final matchingRoute =
          (uiState.selectedJeepneyRouteId != null
              ? routes
                    .where((r) => r.id == uiState.selectedJeepneyRouteId)
                    .firstOrNull
              : null) ??
          routes.where((r) {
            final destLower = destination.name.toLowerCase();
            return r.destination.toLowerCase().contains(destLower) ||
                r.origin.toLowerCase().contains(destLower) ||
                r.name.toLowerCase().contains(destLower);
          }).firstOrNull ??
          routes.firstOrNull;

      if (origin == null) {
        return ExploreNavigationPreviewData(
          origin: null,
          destination: destination,
          matchingRoute: matchingRoute,
          fareEstimate: null,
          distanceResult: null,
        );
      }

      final distanceService = ref.watch(distanceServiceProvider);
      final distanceResult =
          (uiState.routeCoordinates.length >= 2 &&
              uiState.pendingRouteDistanceKm != null)
          ? DistanceResult(
              distanceKm: uiState.pendingRouteDistanceKm!,
              label: uiState.pendingRouteIsFallback
                  ? 'straight-line estimate'
                  : 'road route',
              isStraightLineEstimate: uiState.pendingRouteIsFallback,
            )
          : await distanceService.getDistance(origin, destination);

      if (uiState.optionMode == ExploreOptionMode.walk) {
        return ExploreNavigationPreviewData(
          origin: origin,
          destination: destination,
          matchingRoute: null,
          fareEstimate: null,
          distanceResult: distanceResult,
        );
      }

      final transportMode = uiState.optionMode == ExploreOptionMode.tricycle
          ? TransportMode.tricycle
          : TransportMode.jeepney;

      final fixedFare = await repo.getFixedFare(
        mode: transportMode,
        originPlaceId: origin.id,
        destinationPlaceId: destination.id,
      );
      final fareRule =
          await repo.getActiveFareRule(transportMode) ??
          (transportMode == TransportMode.tricycle
              ? FareCalculator.defaultTricycleRule
              : FareCalculator.defaultJeepneyRule);
      final travelTimeRule = await repo.getTravelTimeRule(transportMode);

      final estimate = calculator.estimate(
        origin: origin,
        destination: destination,
        mode: transportMode,
        passengerType: passengerType,
        distanceResult: distanceResult,
        matchingFixedFare: fixedFare,
        activeFareRule: fareRule,
        travelTimeRule: travelTimeRule,
      );

      return ExploreNavigationPreviewData(
        origin: origin,
        destination: destination,
        matchingRoute: matchingRoute,
        fareEstimate: estimate,
        distanceResult: distanceResult,
      );
    });
