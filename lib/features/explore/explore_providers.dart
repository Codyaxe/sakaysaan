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
  });

  final ExploreSheetMode sheetMode;
  final String searchQuery;
  final List<Place> recentSearches;
  final Place? selectedPlace;
  final Place? originPlace;
  final ExploreOptionMode optionMode;

  ExploreUiState copyWith({
    ExploreSheetMode? sheetMode,
    String? searchQuery,
    List<Place>? recentSearches,
    Place? selectedPlace,
    bool clearSelectedPlace = false,
    Place? originPlace,
    bool clearOriginPlace = false,
    ExploreOptionMode? optionMode,
  }) {
    return ExploreUiState(
      sheetMode: sheetMode ?? this.sheetMode,
      searchQuery: searchQuery ?? this.searchQuery,
      recentSearches: recentSearches ?? this.recentSearches,
      selectedPlace:
          clearSelectedPlace ? null : (selectedPlace ?? this.selectedPlace),
      originPlace: clearOriginPlace ? null : (originPlace ?? this.originPlace),
      optionMode: optionMode ?? this.optionMode,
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
