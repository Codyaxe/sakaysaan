import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';
import '../../domain/services/distance_service.dart';
import '../../domain/services/fare_calculator.dart';

enum ExploreSheetMode {
  none,
  search,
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

class ExploreUiState {
  const ExploreUiState({
    this.sheetMode = ExploreSheetMode.none,
    this.searchQuery = '',
    this.recentSearches = const [],
    this.selectedPlace,
    this.originPlace,
    this.optionMode = ExploreOptionMode.jeepney,
    this.userNormalizedOffset = const Offset(0.28, 0.58),
    this.droppedPinNormalizedOffset,
    this.droppedPinPlace,
    this.routeNormalizedPoints = const [],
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

  /// Normalized (0..1, 0..1) position of the user's current location on the map.
  final Offset userNormalizedOffset;

  /// Normalized (0..1, 0..1) position of the active long-pressed pin, if any.
  final Offset? droppedPinNormalizedOffset;

  /// Synthetic or snapped Place representing the dropped pin.
  final Place? droppedPinPlace;

  /// Ordered normalized (0..1, 0..1) polyline points from user location to pin.
  final List<Offset> routeNormalizedPoints;

  /// Error or status banner message for route calculation (e.g. permission
  /// denied, offline fallback, or no route found).
  final String? routeStatusMessage;

  final bool locationPermissionGranted;
  final bool isOffline;

  ExploreUiState copyWith({
    ExploreSheetMode? sheetMode,
    String? searchQuery,
    List<Place>? recentSearches,
    Place? selectedPlace,
    bool clearSelectedPlace = false,
    Place? originPlace,
    bool clearOriginPlace = false,
    ExploreOptionMode? optionMode,
    Offset? userNormalizedOffset,
    Offset? droppedPinNormalizedOffset,
    bool clearDroppedPin = false,
    Place? droppedPinPlace,
    List<Offset>? routeNormalizedPoints,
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
      userNormalizedOffset: userNormalizedOffset ?? this.userNormalizedOffset,
      droppedPinNormalizedOffset: clearDroppedPin
          ? null
          : (droppedPinNormalizedOffset ?? this.droppedPinNormalizedOffset),
      droppedPinPlace:
          clearDroppedPin ? null : (droppedPinPlace ?? this.droppedPinPlace),
      routeNormalizedPoints:
          routeNormalizedPoints ?? this.routeNormalizedPoints,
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
      routeNormalizedPoints: const [],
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
    state = state.copyWith(optionMode: mode);
  }

  void openNavigationPreview() {
    state = state.copyWith(sheetMode: ExploreSheetMode.navigationPreview);
  }

  void openAiAssistant() {
    state = state.copyWith(sheetMode: ExploreSheetMode.aiAssistant);
  }

  void setLocationPermissionGranted(bool granted) {
    state = state.copyWith(
      locationPermissionGranted: granted,
      routeStatusMessage: granted
          ? null
          : 'Location permission denied. Enable location access to calculate a route from your current position.',
      clearRouteStatusMessage: granted,
      routeNormalizedPoints: granted ? state.routeNormalizedPoints : const [],
    );
  }

  void setOfflineMode(bool offline) {
    state = state.copyWith(isOffline: offline);
  }

  /// Handles long-pressing any point on the map:
  /// 1. Drops a pin at the exact normalized offset (replacing any existing pin/route).
  /// 2. Computes the shortest route from the user's current location to the pin.
  /// 3. Reveals the Destination Selected bottom sheet with that location's details.
  void dropPinAndCalculateRoute({
    required Offset normalizedPinOffset,
    required BoundingBox? boundingBox,
    required List<Place> knownPlaces,
  }) {
    final clampedX = normalizedPinOffset.dx.clamp(0.04, 0.96);
    final clampedY = normalizedPinOffset.dy.clamp(0.06, 0.94);
    final pinOffset = Offset(clampedX, clampedY);

    final bbox = boundingBox ??
        const BoundingBox(
          minLat: 0.0,
          maxLat: 1.0,
          minLng: 0.0,
          maxLng: 1.0,
        );

    final pinLat = bbox.maxLat - clampedY * (bbox.maxLat - bbox.minLat);
    final pinLng = bbox.minLng + clampedX * (bbox.maxLng - bbox.minLng);

    final userLat =
        bbox.maxLat - state.userNormalizedOffset.dy * (bbox.maxLat - bbox.minLat);
    final userLng =
        bbox.minLng + state.userNormalizedOffset.dx * (bbox.maxLng - bbox.minLng);

    // Check if the pin was dropped right next to a known place with coordinates.
    Place? nearestKnown;
    var nearestDistKm = double.infinity;
    final placesWithCoords =
        knownPlaces.where((p) => p.hasCoordinates).toList();
    for (final candidate in placesWithCoords) {
      final d = HaversineDistanceService.computeHaversineKm(
        pinLat,
        pinLng,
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
        : 'Pinned Location (${pinLat.toStringAsFixed(3)}, ${pinLng.toStringAsFixed(3)})';

    final droppedPlace = Place(
      id: 'dropped_pin',
      name: pinName,
      category:
          'Dropped Pin • ${pinLat.toStringAsFixed(4)}, ${pinLng.toStringAsFixed(4)}',
      latitude: pinLat,
      longitude: pinLng,
      source: 'Map long-press',
      lastVerified: nearestKnown?.lastVerified ?? '2026-01-01',
      isSample: isSample,
    );

    final currentLocationPlace = Place(
      id: 'user_current_location',
      name: 'Current Location',
      category: 'GPS Location',
      latitude: userLat,
      longitude: userLng,
      source: 'Device location',
      lastVerified: nearestKnown?.lastVerified ?? '2026-01-01',
      isSample: isSample,
    );

    // Case 1: Location permission denied -> drop pin & open sheet, but cannot
    // compute route from user's current location.
    if (!state.locationPermissionGranted) {
      state = state.copyWith(
        sheetMode: ExploreSheetMode.destinationSelected,
        selectedPlace: droppedPlace,
        clearOriginPlace: true,
        droppedPinNormalizedOffset: pinOffset,
        droppedPinPlace: droppedPlace,
        routeNormalizedPoints: const [],
        routeStatusMessage:
            'Location permission denied. Enable location access to calculate a route from your current position.',
      );
      return;
    }

    // Case 2: No known transit places with coordinates or unreachable target ->
    // "No route found" handling.
    if (placesWithCoords.isEmpty) {
      state = state.copyWith(
        sheetMode: ExploreSheetMode.destinationSelected,
        selectedPlace: droppedPlace,
        originPlace: currentLocationPlace,
        droppedPinNormalizedOffset: pinOffset,
        droppedPinPlace: droppedPlace,
        routeNormalizedPoints: const [],
        routeStatusMessage:
            'No route found for this pinned location (no transit stops with coordinates).',
      );
      return;
    }

    // Compute shortest route path from user's current location through available
    // transit nodes to the dropped pin using Dijkstra's shortest path.
    final routePoints = _computeShortestPathOffsets(
      startOffset: state.userNormalizedOffset,
      endOffset: pinOffset,
      knownPlaces: knownPlaces,
      bbox: bbox,
    );

    if (routePoints.length < 2) {
      state = state.copyWith(
        sheetMode: ExploreSheetMode.destinationSelected,
        selectedPlace: droppedPlace,
        originPlace: currentLocationPlace,
        droppedPinNormalizedOffset: pinOffset,
        droppedPinPlace: droppedPlace,
        routeNormalizedPoints: const [],
        routeStatusMessage: 'No route found to the pinned location.',
      );
      return;
    }

    // Case 3: Offline mode -> keep local shortest path & notify offline fallback.
    final statusMsg = state.isOffline
        ? 'No internet connection — showing offline shortest-route estimate.'
        : null;

    state = state.copyWith(
      sheetMode: ExploreSheetMode.destinationSelected,
      selectedPlace: droppedPlace,
      originPlace: currentLocationPlace,
      droppedPinNormalizedOffset: pinOffset,
      droppedPinPlace: droppedPlace,
      routeNormalizedPoints: routePoints,
      routeStatusMessage: statusMsg,
      clearRouteStatusMessage: statusMsg == null,
    );
  }

  List<Offset> _computeShortestPathOffsets({
    required Offset startOffset,
    required Offset endOffset,
    required List<Place> knownPlaces,
    required BoundingBox bbox,
  }) {
    final waypoints = <Offset>[];
    final latSpan = (bbox.maxLat - bbox.minLat).abs();
    final lngSpan = (bbox.maxLng - bbox.minLng).abs();

    for (var i = 0; i < knownPlaces.length; i++) {
      final p = knownPlaces[i];
      if (!p.hasCoordinates || latSpan == 0 || lngSpan == 0) continue;
      final nx = ((p.longitude! - bbox.minLng) / lngSpan).clamp(0.08, 0.92);
      final ny = ((bbox.maxLat - p.latitude!) / latSpan).clamp(0.10, 0.90);
      waypoints.add(Offset(nx, ny));
    }

    // Node 0 = start, 1..k = waypoints, k+1 = end
    final nodes = <Offset>[startOffset, ...waypoints, endOffset];
    final n = nodes.length;
    final startIdx = 0;
    final endIdx = n - 1;

    final dist = List<double>.filled(n, double.infinity);
    final prev = List<int?>.filled(n, null);
    final visited = List<bool>.filled(n, false);
    dist[startIdx] = 0;

    double euclidean(Offset a, Offset b) {
      final dx = a.dx - b.dx;
      final dy = a.dy - b.dy;
      return math.sqrt(dx * dx + dy * dy);
    }

    final directDist = euclidean(startOffset, endOffset);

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
        final edgeLen = euclidean(nodes[u], nodes[v]);
        // Slight preference for routing via intermediate transit stops when
        // they lie reasonably along the corridor.
        final weight =
            (u == startIdx && v == endIdx && waypoints.isNotEmpty)
                ? edgeLen * 1.18
                : edgeLen;
        if (edgeLen <= math.max(directDist * 0.95, 0.45) ||
            (u == startIdx && v == endIdx)) {
          final alt = dist[u] + weight;
          if (alt < dist[v]) {
            dist[v] = alt;
            prev[v] = u;
          }
        }
      }
    }

    final path = <Offset>[];
    int? cur = endIdx;
    while (cur != null) {
      path.insert(0, nodes[cur]);
      cur = prev[cur];
    }

    if (path.length < 2) {
      return [startOffset, endOffset];
    }
    return path;
  }
}

final exploreUiProvider = NotifierProvider<ExploreUiNotifier, ExploreUiState>(
  ExploreUiNotifier.new,
);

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

  // Use explicit origin if chosen; otherwise pick the first different place.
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
