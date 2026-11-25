import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';
import '../../domain/repositories/transit_repository.dart';
import '../../domain/services/fare_calculator.dart';

class FareEstimatorSelection {
  const FareEstimatorSelection({
    this.originId,
    this.destinationId,
    this.mode = TransportMode.jeepney,
    this.serviceClass,
    this.passengerType = PassengerType.regular,
  });

  final String? originId;
  final String? destinationId;
  final TransportMode mode;
  final String? serviceClass;
  final PassengerType passengerType;

  FareEstimatorSelection copyWith({
    String? originId,
    String? destinationId,
    TransportMode? mode,
    String? serviceClass,
    bool clearServiceClass = false,
    PassengerType? passengerType,
  }) {
    return FareEstimatorSelection(
      originId: originId ?? this.originId,
      destinationId: destinationId ?? this.destinationId,
      mode: mode ?? this.mode,
      serviceClass: clearServiceClass
          ? null
          : (serviceClass ?? this.serviceClass),
      passengerType: passengerType ?? this.passengerType,
    );
  }
}

class FareEstimatorSelectionNotifier extends Notifier<FareEstimatorSelection> {
  @override
  FareEstimatorSelection build() => const FareEstimatorSelection();

  void setOrigin(String? id) => state = state.copyWith(originId: id);
  void setDestination(String? id) => state = state.copyWith(destinationId: id);
  void setMode(TransportMode mode) =>
      state = state.copyWith(mode: mode, clearServiceClass: true);
  void setServiceClass(String? serviceClass) => state = state.copyWith(
        serviceClass: serviceClass,
        clearServiceClass: serviceClass == null,
      );
  void setPassengerType(PassengerType type) =>
      state = state.copyWith(passengerType: type);

  void swap() {
    state = FareEstimatorSelection(
      originId: state.destinationId,
      destinationId: state.originId,
      mode: state.mode,
      serviceClass: state.serviceClass,
      passengerType: state.passengerType,
    );
  }
}

final fareEstimatorSelectionProvider =
    NotifierProvider<FareEstimatorSelectionNotifier, FareEstimatorSelection>(
  FareEstimatorSelectionNotifier.new,
);

/// Service classes available for the currently selected [TransportMode].
final fareRulesForSelectedModeProvider = FutureProvider<List<FareRule>>((
  ref,
) async {
  final mode = ref.watch(
    fareEstimatorSelectionProvider.select((s) => s.mode),
  );
  return ref.watch(transitRepositoryProvider).getFareRulesForMode(mode);
});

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
  final fareRule = await repo.getFareRuleForClass(
    selection.mode,
    serviceClass: selection.serviceClass,
  );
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
