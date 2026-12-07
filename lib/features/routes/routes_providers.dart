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

/// Routes shown in [RoutesScreen] when `viewportOnly` is false: pushes mode
/// and query into SQLite without truncating results.
final directoryRoutesProvider =
    FutureProvider.family<List<JeepneyRoute>, TransportMode?>((
  ref,
  modeFilter,
) {
  final repo = ref.watch(transitRepositoryProvider);
  final query = ref.watch(routeSearchQueryProvider);
  return repo.queryRoutes(
    mode: modeFilter,
    query: query,
  );
});

/// Lightweight route search provider used by Explore's search dropdown so
/// opening or typing in Settings never triggers full Explore rebuilds.
final exploreSearchRoutesProvider =
    FutureProvider.family<List<JeepneyRoute>, String>((ref, query) {
  final repo = ref.watch(transitRepositoryProvider);
  return repo.queryRoutes(query: query, limit: 25);
});

/// Routes restricted to the area the user is currently looking at on the map
/// (`visibleMapBounds`) when browsing with an empty query, or searched across
/// all routes nationwide when [routeSearchQueryProvider] is non-empty.
final visibleRoutesProvider =
    FutureProvider.family<List<JeepneyRoute>, TransportMode?>((
  ref,
  modeFilter,
) async {
  final repo = ref.watch(transitRepositoryProvider);
  final query = ref.watch(routeSearchQueryProvider).trim();
  final BoundingBox? effectiveBounds;
  if (query.isNotEmpty) {
    effectiveBounds = null;
  } else {
    final explicitBounds = ref.watch(
      exploreUiProvider.select((s) => s.visibleMapBounds),
    );
    effectiveBounds = await resolveEffectiveViewportBounds(
      repo,
      explicitBounds,
    );
  }
  return repo.queryRoutes(
    mode: modeFilter,
    query: query,
    bounds: effectiveBounds,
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
