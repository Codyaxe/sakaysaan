import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';
import '../../domain/services/fare_calculator.dart';

class FareEstimatorSelection {
  const FareEstimatorSelection({
    this.originId,
    this.destinationId,
    this.mode = TransportMode.jeepney,
    this.passengerType = PassengerType.regular,
  });

  final String? originId;
  final String? destinationId;
  final TransportMode mode;
  final PassengerType passengerType;

  FareEstimatorSelection copyWith({
    String? originId,
    String? destinationId,
    TransportMode? mode,
    PassengerType? passengerType,
  }) {
    return FareEstimatorSelection(
      originId: originId ?? this.originId,
      destinationId: destinationId ?? this.destinationId,
      mode: mode ?? this.mode,
      passengerType: passengerType ?? this.passengerType,
    );
  }
}

class FareEstimatorSelectionNotifier extends Notifier<FareEstimatorSelection> {
  @override
  FareEstimatorSelection build() => const FareEstimatorSelection();

  void setOrigin(String? id) => state = state.copyWith(originId: id);
  void setDestination(String? id) => state = state.copyWith(destinationId: id);
  void setMode(TransportMode mode) => state = state.copyWith(mode: mode);
  void setPassengerType(PassengerType type) =>
      state = state.copyWith(passengerType: type);

  void swap() {
    state = FareEstimatorSelection(
      originId: state.destinationId,
      destinationId: state.originId,
      mode: state.mode,
      passengerType: state.passengerType,
    );
  }
}

final fareEstimatorSelectionProvider =
    NotifierProvider<FareEstimatorSelectionNotifier, FareEstimatorSelection>(
  FareEstimatorSelectionNotifier.new,
);

final fareEstimateProvider = FutureProvider<FareEstimateResult?>((ref) async {
  final selection = ref.watch(fareEstimatorSelectionProvider);
  final places = await ref.watch(placesProvider.future);
  if (selection.originId == null || selection.destinationId == null) {
    return null;
  }

  Place? origin;
  Place? destination;
  for (final place in places) {
    if (place.id == selection.originId) origin = place;
    if (place.id == selection.destinationId) destination = place;
  }
  if (origin == null || destination == null) return null;

  final repo = ref.watch(transitRepositoryProvider);
  final distanceService = ref.watch(distanceServiceProvider);
  final calculator = ref.watch(fareCalculatorProvider);

  final distanceResult = await distanceService.getDistance(origin, destination);
  final fixedFare = await repo.getFixedFare(
    mode: selection.mode,
    originPlaceId: origin.id,
    destinationPlaceId: destination.id,
  );
  final fareRule = await repo.getActiveFareRule(selection.mode);
  final travelTimeRule = await repo.getTravelTimeRule(selection.mode);

  return calculator.estimate(
    origin: origin,
    destination: destination,
    mode: selection.mode,
    passengerType: selection.passengerType,
    distanceResult: distanceResult,
    matchingFixedFare: fixedFare,
    activeFareRule: fareRule,
    travelTimeRule: travelTimeRule,
  );
});
