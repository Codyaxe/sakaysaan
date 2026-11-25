import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/asset_route_geometry_store.dart';
import '../../data/services/saved_trip_store.dart';
import '../../domain/models/data_models.dart';
import '../../domain/repositories/transit_repository.dart';
import '../../domain/services/assistant_service.dart';
import '../../domain/services/distance_service.dart';
import '../../domain/services/fare_calculator.dart';
import '../../domain/services/location_service.dart';
import '../../domain/services/notification_service.dart';
import '../../domain/services/trip_planner_service.dart';

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  void setThemeMode(ThemeMode mode) {
    state = mode;
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class PassengerTypeNotifier extends Notifier<PassengerType> {
  @override
  PassengerType build() => PassengerType.regular;

  void setPassengerType(PassengerType type) {
    state = type;
  }

  void toggleDiscounted() {
    state = state == PassengerType.discounted
        ? PassengerType.regular
        : PassengerType.discounted;
  }
}

final passengerTypeProvider =
    NotifierProvider<PassengerTypeNotifier, PassengerType>(
      PassengerTypeNotifier.new,
    );

class CommutePreferencesNotifier extends Notifier<CommutePreferences> {
  @override
  CommutePreferences build() => const CommutePreferences();

  void setMaxBudgetPhp(double? budget) {
    if (budget == null || budget <= 0) {
      state = state.copyWith(clearMaxBudget: true);
    } else {
      state = state.copyWith(maxBudgetPhp: budget);
    }
  }

  void togglePreferredMode(TransportMode mode) {
    final next = Set<TransportMode>.from(state.preferredModes);
    if (!next.add(mode)) {
      next.remove(mode);
    }
    state = state.copyWith(preferredModes: next);
  }

  void clearPreferredModes() {
    state = state.copyWith(preferredModes: const <TransportMode>{});
  }

  void setMoneyVsSpeedRatio(double ratio) {
    state = state.copyWith(moneyVsSpeedRatio: ratio.clamp(0.0, 1.0).toDouble());
  }

  void setMaxWalkingKm(double km) {
    state = state.copyWith(maxWalkingKm: km.clamp(0.2, 5.0).toDouble());
  }
}

final commutePreferencesProvider =
    NotifierProvider<CommutePreferencesNotifier, CommutePreferences>(
      CommutePreferencesNotifier.new,
    );

class SelectedTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setTab(int index) {
    state = index;
  }
}

final selectedTabProvider = NotifierProvider<SelectedTabNotifier, int>(
  SelectedTabNotifier.new,
);

final transitRepositoryProvider = Provider<TransitRepository>((ref) {
  throw UnimplementedError(
    'transitRepositoryProvider must be overridden at app startup.',
  );
});

final distanceServiceProvider = Provider<DistanceService>(
  (ref) => const HaversineDistanceService(),
);

final roadRouteServiceProvider = Provider<RoadRouteService>(
  (ref) => const HaversineDistanceService(),
);

final geocodingServiceProvider = Provider<GeocodingService>(
  (ref) => const NoOpGeocodingService(),
);

final mapTileProviderProvider = Provider<TileProvider?>(
  (ref) => null,
);

final locationServiceProvider = Provider<LocationService>(
  (ref) => const MethodChannelLocationService(),
);

final fareCalculatorProvider = Provider<FareCalculator>(
  (ref) => const FareCalculator(),
);

final routeGeometryStoreProvider = Provider<RouteGeometryStore>(
  (ref) => AssetRouteGeometryStore(),
);

final tripPlannerServiceProvider = Provider<TripPlannerService>((ref) {
  return DefaultTripPlannerService(
    repository: ref.watch(transitRepositoryProvider),
    roadRouteService: ref.watch(roadRouteServiceProvider),
    fareCalculator: ref.watch(fareCalculatorProvider),
    routeGeometryStore: ref.watch(routeGeometryStoreProvider),
  );
});

final assistantServiceProvider = Provider<AssistantService>(
  (ref) => const StubAssistantService(),
);

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => StubNotificationService(),
);

final savedTripStoreProvider = Provider<SavedTripStore>(
  (ref) => InMemorySavedTripStore(),
);

final metaProvider = FutureProvider<DataMeta?>((ref) {
  return ref.watch(transitRepositoryProvider).getMeta();
});

final placesProvider = FutureProvider<List<Place>>((ref) {
  return ref.watch(transitRepositoryProvider).getPlaces();
});

final dataStatusProvider = FutureProvider<DataStatusSummary>((ref) {
  return ref.watch(transitRepositoryProvider).getDataStatusSummary();
});
