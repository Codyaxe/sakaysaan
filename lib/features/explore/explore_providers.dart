import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';
import '../../domain/services/distance_service.dart';
import '../../domain/services/fare_calculator.dart';
import '../../domain/services/location_service.dart';

enum ExploreSheetMode {
  none,
  search,
  createStop,
  destinationSelected,
  navigationPreview,
  aiAssistant,
}

enum ExploreOptionMode {
  jeepney('Jeepney'),
  tricycle('Tricycle'),
  walk('Walk');

  const ExploreOptionMode(this.label);

  final String label;
}

class CreatedLegStop {
  const CreatedLegStop({
    required this.place,
    required this.coordinate,
    required this.mode,
    required this.routeCoordinates,
    this.jeepneyRoute,
  });

  final Place place;
  final LatLng coordinate;
  final ExploreOptionMode mode;
  final JeepneyRoute? jeepneyRoute;
  final List<LatLng> routeCoordinates;
}

class ExploreUiState {
  const ExploreUiState({
    this.sheetMode = ExploreSheetMode.none,
    this.searchQuery = '',
    this.recentSearches = const [],
    this.selectedPlace,
    this.originPlace,
    this.optionMode = ExploreOptionMode.jeepney,
    this.selectedJeepneyRouteId,
    this.selectedMapRouteId,
    this.selectedMapZoneId,
    this.userCoordinate,
    this.droppedPinCoordinate,
    this.droppedPinPlace,
    this.routeCoordinates = const [],
    this.createdStops = const [],
    this.routeStatusMessage,
    this.locationPermissionGranted = true,
    this.isOffline = false,
  });

  final ExploreSheetMode sheetMode;
  final String searchQuery;
  final List<Place> recentSearches;
  final Place? selectedPlace;
  final Place? originPlace;
  final ExploreOptionMode optionMode;
  final String? selectedJeepneyRouteId;

  /// Selected jeepney route whose stops are drawn as a polyline on the map.
  final String? selectedMapRouteId;

  /// Selected tricycle zone whose covered places are shown as markers on the map.
  final String? selectedMapZoneId;

  /// Geographic coordinate of the user's current location on the map.
  final LatLng? userCoordinate;

  /// Geographic coordinate of the active long-pressed pin, if any.
  final LatLng? droppedPinCoordinate;

  /// Synthetic or snapped Place representing the dropped pin.
  final Place? droppedPinPlace;

  /// Ordered geographic polyline points from current leg start to pin.
  final List<LatLng> routeCoordinates;

  /// Confirmed stops created by the user; the next leg starts from the last one.
  final List<CreatedLegStop> createdStops;

  /// Error or status banner message for route calculation (e.g. permission
  /// denied, offline fallback, or no route found).
  final String? routeStatusMessage;

  final bool locationPermissionGranted;
  final bool isOffline;

  LatLng? get currentLegStartCoordinate => createdStops.isNotEmpty
      ? createdStops.last.coordinate
      : userCoordinate;

  String get currentLegStartLabel => createdStops.isNotEmpty
      ? createdStops.last.place.name
      : 'Current Location';

  ExploreUiState copyWith({
    ExploreSheetMode? sheetMode,
    String? searchQuery,
    List<Place>? recentSearches,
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
    LatLng? userCoordinate,
    LatLng? droppedPinCoordinate,
    bool clearDroppedPin = false,
    Place? droppedPinPlace,
    List<LatLng>? routeCoordinates,
    List<CreatedLegStop>? createdStops,
    String? routeStatusMessage,
    bool clearRouteStatusMessage = false,
    bool? locationPermissionGranted,
    bool? isOffline,
  }) {
    return ExploreUiState(
      sheetMode: sheetMode ?? this.sheetMode,
      searchQuery: searchQuery ?? this.searchQuery,
      recentSearches: recentSearches ?? this.recentSearches,
      selectedPlace:
          clearSelectedPlace ? null : (selectedPlace ?? this.selectedPlace),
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
      userCoordinate: userCoordinate ?? this.userCoordinate,
      droppedPinCoordinate: clearDroppedPin
          ? null
          : (droppedPinCoordinate ?? this.droppedPinCoordinate),
      droppedPinPlace:
          clearDroppedPin ? null : (droppedPinPlace ?? this.droppedPinPlace),
      routeCoordinates: routeCoordinates ?? this.routeCoordinates,
      createdStops: createdStops ?? this.createdStops,
      routeStatusMessage: clearRouteStatusMessage
          ? null
          : (routeStatusMessage ?? this.routeStatusMessage),
      locationPermissionGranted:
          locationPermissionGranted ?? this.locationPermissionGranted,
      isOffline: isOffline ?? this.isOffline,
    );
  }
}

class ExploreUiNotifier extends Notifier<ExploreUiState> {
  @override
  ExploreUiState build() => const ExploreUiState();

  void openSearch() {
    state = state.copyWith(sheetMode: ExploreSheetMode.search);
  }

  void closeOverlay() {
    state = state.copyWith(
      sheetMode: ExploreSheetMode.none,
      searchQuery: '',
    );
  }

  void setSearchQuery(String value) {
    state = state.copyWith(searchQuery: value);
  }

  void selectMapRoute(String? routeId) {
    state = state.copyWith(
      selectedMapRouteId: routeId,
      clearSelectedMapRouteId: routeId == null,
    );
  }

  void selectMapZone(String? zoneId) {
    state = state.copyWith(
      selectedMapZoneId: zoneId,
      clearSelectedMapZoneId: zoneId == null,
    );
  }

  void selectPlace(Place place) {
    final updatedRecent = [
      place,
      ...state.recentSearches.where((p) => p.id != place.id),
    ].take(5).toList();

    state = state.copyWith(
      sheetMode: ExploreSheetMode.destinationSelected,
      selectedPlace: place,
      recentSearches: updatedRecent,
      searchQuery: '',
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearRouteStatusMessage: true,
    );
  }

  void setOriginPlace(Place? place) {
    state = state.copyWith(
      originPlace: place,
      clearOriginPlace: place == null,
    );
  }

  void setOptionMode(ExploreOptionMode mode) {
    state = state.copyWith(
      optionMode: mode,
      clearSelectedJeepneyRouteId: mode != ExploreOptionMode.jeepney,
    );
  }

  void setSelectedJeepneyRouteId(String? routeId) {
    state = state.copyWith(
      selectedJeepneyRouteId: routeId,
      clearSelectedJeepneyRouteId: routeId == null,
    );
  }

  void openCreateStopForSelectedPlace(BoundingBox? boundingBox) {
    final place = state.selectedPlace;
    if (place == null) return;
    final coord = place.hasCoordinates
        ? LatLng(place.latitude!, place.longitude!)
        : _defaultCenter(boundingBox);
    state = state.copyWith(
      sheetMode: ExploreSheetMode.createStop,
      droppedPinPlace: place,
      droppedPinCoordinate: coord,
    );
  }

  void openNavigationPreview() {
    state = state.copyWith(sheetMode: ExploreSheetMode.navigationPreview);
  }

  void openAiAssistant() {
    state = state.copyWith(sheetMode: ExploreSheetMode.aiAssistant);
  }

  Future<LatLng?> refreshUserLocation() async {
    final result =
        await ref.read(locationServiceProvider).getCurrentLocation();
    if (result.status == LocationFetchStatus.ok && result.coordinate != null) {
      state = state.copyWith(
        userCoordinate: result.coordinate,
        locationPermissionGranted: true,
        clearRouteStatusMessage: true,
      );
      return result.coordinate;
    }
    if (result.status == LocationFetchStatus.permissionDenied) {
      state = state.copyWith(
        locationPermissionGranted: false,
        routeStatusMessage:
            'Location permission denied. Enable location access to calculate a route from your current position.',
        routeCoordinates: const [],
      );
      return null;
    }
    return null;
  }

  void setLocationPermissionGranted(bool granted) {
    state = state.copyWith(
      locationPermissionGranted: granted,
      routeStatusMessage: granted
          ? null
          : 'Location permission denied. Enable location access to calculate a route from your current position.',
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
    final pinPlace = state.droppedPinPlace;
    final pinCoord = state.droppedPinCoordinate;
    if (pinPlace == null || pinCoord == null) return;

    JeepneyRoute? chosenRoute;
    if (state.optionMode == ExploreOptionMode.jeepney &&
        availableRoutes.isNotEmpty) {
      chosenRoute = availableRoutes
              .where((r) => r.id == state.selectedJeepneyRouteId)
              .firstOrNull ??
          availableRoutes.first;
    }

    final stop = CreatedLegStop(
      place: pinPlace,
      coordinate: pinCoord,
      mode: state.optionMode,
      jeepneyRoute: chosenRoute,
      routeCoordinates: state.routeCoordinates,
    );

    state = state.copyWith(
      sheetMode: ExploreSheetMode.none,
      createdStops: [...state.createdStops, stop],
      originPlace: pinPlace,
      clearDroppedPin: true,
      routeCoordinates: const [],
      clearSelectedJeepneyRouteId: true,
      clearRouteStatusMessage: true,
    );
  }

  static LatLng _defaultCenter(BoundingBox? bbox) {
    if (bbox == null) return const LatLng(0.12, 0.12);
    return LatLng(
      (bbox.minLat + bbox.maxLat) / 2.0,
      (bbox.minLng + bbox.maxLng) / 2.0,
    );
  }

  /// Handles long-pressing any coordinate on the map:
  /// 1. Drops a pin at [pinCoordinate] (replacing any pending pin/route).
  /// 2. Computes the shortest route from the current leg start (user's current
  ///    location, or the last confirmed stop) to the pin.
  /// 3. Opens the Create Stop bottom sheet directly.
  void dropPinAndCalculateRoute({
    required LatLng pinCoordinate,
    required BoundingBox? boundingBox,
    required List<Place> knownPlaces,
  }) {
    final userCoord = state.userCoordinate ?? _defaultCenter(boundingBox);
    final legStartCoord = state.createdStops.isNotEmpty
        ? state.createdStops.last.coordinate
        : userCoord;

    Place? nearestKnown;
    var nearestDistKm = double.infinity;
    final placesWithCoords =
        knownPlaces.where((p) => p.hasCoordinates).toList();
    for (final candidate in placesWithCoords) {
      final d = HaversineDistanceService.computeHaversineKm(
        pinCoordinate.latitude,
        pinCoordinate.longitude,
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
        : 'Pinned Stop (${pinCoordinate.latitude.toStringAsFixed(3)}, ${pinCoordinate.longitude.toStringAsFixed(3)})';

    final droppedPlace = Place(
      id: 'dropped_pin_${state.createdStops.length + 1}',
      name: pinName,
      category:
          'Dropped Pin • ${pinCoordinate.latitude.toStringAsFixed(4)}, ${pinCoordinate.longitude.toStringAsFixed(4)}',
      latitude: pinCoordinate.latitude,
      longitude: pinCoordinate.longitude,
      source: 'Map long-press',
      lastVerified: nearestKnown?.lastVerified ?? '2026-01-01',
      isSample: isSample,
    );

    final legOriginPlace = state.createdStops.isNotEmpty
        ? state.createdStops.last.place
        : Place(
            id: 'user_current_location',
            name: 'Current Location',
            category: 'GPS Location',
            latitude: legStartCoord.latitude,
            longitude: legStartCoord.longitude,
            source: 'Device location',
            lastVerified: nearestKnown?.lastVerified ?? '2026-01-01',
            isSample: isSample,
          );

    if (!state.locationPermissionGranted && state.createdStops.isEmpty) {
      state = state.copyWith(
        sheetMode: ExploreSheetMode.createStop,
        selectedPlace: droppedPlace,
        clearOriginPlace: true,
        userCoordinate: userCoord,
        droppedPinCoordinate: pinCoordinate,
        droppedPinPlace: droppedPlace,
        routeCoordinates: const [],
        routeStatusMessage:
            'Location permission denied. Enable location access to calculate a route from your current position.',
      );
      return;
    }

    if (placesWithCoords.isEmpty) {
      state = state.copyWith(
        sheetMode: ExploreSheetMode.createStop,
        selectedPlace: droppedPlace,
        originPlace: legOriginPlace,
        userCoordinate: userCoord,
        droppedPinCoordinate: pinCoordinate,
        droppedPinPlace: droppedPlace,
        routeCoordinates: const [],
        routeStatusMessage:
            'No route found for this pinned location (no transit stops with coordinates).',
      );
      return;
    }

    final routePoints = _computeShortestPathLatLng(
      start: legStartCoord,
      end: pinCoordinate,
      knownPlaces: placesWithCoords,
    );

    if (routePoints.length < 2) {
      state = state.copyWith(
        sheetMode: ExploreSheetMode.createStop,
        selectedPlace: droppedPlace,
        originPlace: legOriginPlace,
        userCoordinate: userCoord,
        droppedPinCoordinate: pinCoordinate,
        droppedPinPlace: droppedPlace,
        routeCoordinates: const [],
        routeStatusMessage: 'No route found to the pinned location.',
      );
      return;
    }

    final statusMsg = state.isOffline
        ? 'No internet connection — showing offline shortest-route estimate.'
        : null;

    state = state.copyWith(
      sheetMode: ExploreSheetMode.createStop,
      selectedPlace: droppedPlace,
      originPlace: legOriginPlace,
      userCoordinate: userCoord,
      droppedPinCoordinate: pinCoordinate,
      droppedPinPlace: droppedPlace,
      routeCoordinates: routePoints,
      routeStatusMessage: statusMsg,
      clearRouteStatusMessage: statusMsg == null,
    );
  }

  List<LatLng> _computeShortestPathLatLng({
    required LatLng start,
    required LatLng end,
    required List<Place> knownPlaces,
  }) {
    final waypoints = knownPlaces
        .map((p) => LatLng(p.latitude!, p.longitude!))
        .toList();

    final nodes = <LatLng>[start, ...waypoints, end];
    final n = nodes.length;
    const startIdx = 0;
    final endIdx = n - 1;

    final dist = List<double>.filled(n, double.infinity);
    final prev = List<int?>.filled(n, null);
    final visited = List<bool>.filled(n, false);
    dist[startIdx] = 0;

    double segKm(LatLng a, LatLng b) {
      return HaversineDistanceService.computeHaversineKm(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
      );
    }

    final directDist = segKm(start, end);

    for (var step = 0; step < n; step++) {
      int? u;
      var best = double.infinity;
      for (var i = 0; i < n; i++) {
        if (!visited[i] && dist[i] < best) {
          best = dist[i];
          u = i;
        }
      }
      if (u == null || u == endIdx) break;
      visited[u] = true;

      for (var v = 0; v < n; v++) {
        if (visited[v] || v == u) continue;
        final edgeLen = segKm(nodes[u], nodes[v]);
        final weight =
            (u == startIdx && v == endIdx && waypoints.isNotEmpty)
                ? edgeLen * 1.18
                : edgeLen;
        if (edgeLen <= math.max(directDist * 0.95, 1.5) ||
            (u == startIdx && v == endIdx)) {
          final alt = dist[u] + weight;
          if (alt < dist[v]) {
            dist[v] = alt;
            prev[v] = u;
          }
        }
      }
    }

    final path = <LatLng>[];
    int? cur = endIdx;
    while (cur != null) {
      path.insert(0, nodes[cur]);
      cur = prev[cur];
    }

    if (path.length < 2) {
      return [start, end];
    }
    return path;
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

  final origin = uiState.originPlace ??
      places.where((p) => p.id != destination.id).firstOrNull;

  final matchingRoute = routes.where((r) {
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
  final distanceResult = await distanceService.getDistance(origin, destination);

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
  final fareRule = await repo.getActiveFareRule(transportMode);
  final travelTimeRule = await repo.getTravelTimeRule(transportMode);
  final calculator = ref.watch(fareCalculatorProvider);

  final estimate = calculator.estimate(
    origin: origin,
    destination: destination,
    mode: transportMode,
    passengerType: PassengerType.regular,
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
