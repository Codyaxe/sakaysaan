import '../models/data_models.dart';

abstract interface class TransitRepository {
  Future<DataMeta?> getMeta();
  Future<List<Place>> getPlaces();
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query});
  Future<JeepneyRoute?> getJeepneyRouteById(String routeId);
  Future<List<RouteStop>> getRouteStops(String routeId);
  Future<List<TricycleZone>> getTricycleZones({String? query});
  Future<TricycleZone?> getTricycleZoneById(String zoneId);
  Future<List<Place>> getPlacesForTricycleZone(String zoneId);
  Future<FixedFare?> getFixedFare({
    required TransportMode mode,
    required String originPlaceId,
    required String destinationPlaceId,
  });
  Future<FareRule?> getActiveFareRule(TransportMode mode);
  Future<TravelTimeRule?> getTravelTimeRule(TransportMode mode);
  Future<List<FareHistoryItem>> getFareHistoryNewestFirst();
  Future<DataStatusSummary> getDataStatusSummary();
}

abstract interface class RouteQueryableRepository {
  Future<List<JeepneyRoute>> queryRoutes({
    TransportMode? mode,
    String? query,
    BoundingBox? bounds,
    int? limit,
  });

  Future<Map<TransportMode, int>> countRoutesByMode({BoundingBox? bounds});
}

extension TransitRepositoryRouteQueryX on TransitRepository {
  /// Returns routes optionally filtered by [mode], [query], and visible map
  /// [bounds] (plus optional [limit]), avoiding UI overload when thousands of
  /// nationwide routes are loaded.
  Future<List<JeepneyRoute>> queryRoutes({
    TransportMode? mode,
    String? query,
    BoundingBox? bounds,
    int? limit,
  }) async {
    if (this is RouteQueryableRepository) {
      return (this as RouteQueryableRepository).queryRoutes(
        mode: mode,
        query: query,
        bounds: bounds,
        limit: limit,
      );
    }
    final all = await getJeepneyRoutes(query: query);
    final allowUnboundedFallback = all.length <= 50;
    final filtered = <JeepneyRoute>[];
    for (final route in all) {
      if (mode != null && route.mode != mode) continue;
      if (bounds != null) {
        if (route.hasBounds) {
          if (!route.intersectsBounds(bounds)) continue;
        } else if (!allowUnboundedFallback) {
          continue;
        }
      }
      filtered.add(route);
      if (limit != null && filtered.length >= limit) break;
    }
    return filtered;
  }

  /// Counts routes grouped by [TransportMode], optionally restricted to
  /// routes intersecting [bounds].
  Future<Map<TransportMode, int>> countRoutesByMode({
    BoundingBox? bounds,
  }) async {
    if (this is RouteQueryableRepository) {
      return (this as RouteQueryableRepository).countRoutesByMode(
        bounds: bounds,
      );
    }
    final all = await getJeepneyRoutes();
    final allowUnboundedFallback = all.length <= 50;
    final counts = <TransportMode, int>{
      for (final mode in TransportMode.values) mode: 0,
    };
    for (final route in all) {
      if (bounds != null) {
        if (route.hasBounds) {
          if (!route.intersectsBounds(bounds)) continue;
        } else if (!allowUnboundedFallback) {
          continue;
        }
      }
      counts[route.mode] = (counts[route.mode] ?? 0) + 1;
    }
    return counts;
  }
}
