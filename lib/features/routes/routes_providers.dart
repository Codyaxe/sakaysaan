import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';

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
