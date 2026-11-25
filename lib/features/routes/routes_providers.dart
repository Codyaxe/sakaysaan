import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';
import '../../domain/repositories/transit_repository.dart';
import '../explore/explore_providers.dart';

class RouteSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;
}

final routeSearchQueryProvider =
    NotifierProvider<RouteSearchQueryNotifier, String>(
  RouteSearchQueryNotifier.new,
);

final jeepneyRoutesProvider = FutureProvider<List<JeepneyRoute>>((ref) {
  final repo = ref.watch(transitRepositoryProvider);
  final query = ref.watch(routeSearchQueryProvider);
  return repo.getJeepneyRoutes(query: query);
});

/// Routes restricted to the area the user is currently looking at on the map
/// (`visibleMapBounds`), optionally filtered by [TransportMode] and search query.
final visibleRoutesProvider =
    FutureProvider.family<List<JeepneyRoute>, TransportMode?>((
  ref,
  modeFilter,
) async {
  final repo = ref.watch(transitRepositoryProvider);
  final query = ref.watch(routeSearchQueryProvider);
  final explicitBounds = ref.watch(
    exploreUiProvider.select((s) => s.visibleMapBounds),
  );
  final effectiveBounds = await resolveEffectiveViewportBounds(
    repo,
    explicitBounds,
  );
  return repo.queryRoutes(
    mode: modeFilter,
    query: query,
    bounds: effectiveBounds,
    limit: 60,
  );
});

/// Live route counts per vehicle mode for the currently visible map viewport.
final visibleRouteCountsByModeProvider =
    FutureProvider<Map<TransportMode, int>>((ref) async {
  final repo = ref.watch(transitRepositoryProvider);
  final explicitBounds = ref.watch(
    exploreUiProvider.select((s) => s.visibleMapBounds),
  );
  final effectiveBounds = await resolveEffectiveViewportBounds(
    repo,
    explicitBounds,
  );
  return repo.countRoutesByMode(bounds: effectiveBounds);
});

/// Nationwide route counts per vehicle mode across the entire local database.
final allRouteCountsByModeProvider =
    FutureProvider<Map<TransportMode, int>>((ref) async {
  final repo = ref.watch(transitRepositoryProvider);
  return repo.countRoutesByMode();
});

class RouteDetailData {
  const RouteDetailData({
    required this.route,
    required this.stops,
  });

  final JeepneyRoute route;
  final List<RouteStop> stops;

  bool get hasSampleData =>
      route.isSample || stops.any((stop) => stop.isSample);
}

final routeDetailProvider =
    FutureProvider.family<RouteDetailData?, String>((ref, routeId) async {
  final repo = ref.watch(transitRepositoryProvider);
  final route = await repo.getJeepneyRouteById(routeId);
  if (route == null) return null;
  final stops = await repo.getRouteStops(routeId);
  return RouteDetailData(route: route, stops: stops);
});
