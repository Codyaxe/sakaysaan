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

abstract interface class FareRuleQueryableRepository {
  Future<List<FareRule>> getFareRulesForMode(TransportMode mode);
  Future<FareRule?> getFareRuleForClass(
    TransportMode mode, {
    String? serviceClass,
  });
}

extension TransitRepositoryFareQueryX on TransitRepository {
  Future<List<FareRule>> getFareRulesForMode(TransportMode mode) async {
    if (this is FareRuleQueryableRepository) {
      return (this as FareRuleQueryableRepository).getFareRulesForMode(mode);
    }
    final single = await getActiveFareRule(mode);
    return single != null ? [single] : const [];
  }

  Future<FareRule?> getFareRuleForClass(
    TransportMode mode, {
    String? serviceClass,
  }) async {
    if (this is FareRuleQueryableRepository) {
      return (this as FareRuleQueryableRepository).getFareRuleForClass(
        mode,
        serviceClass: serviceClass,
      );
    }
    return getActiveFareRule(mode);
  }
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
    final anyHasBounds = all.any((r) => r.hasBounds);
    final filtered = <JeepneyRoute>[];
    for (final route in all) {
      if (mode != null && route.mode != mode) continue;
      if (bounds != null) {
        if (route.hasBounds) {
          if (!route.intersectsBounds(bounds)) continue;
        } else if (anyHasBounds) {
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
    final anyHasBounds = all.any((r) => r.hasBounds);
    final counts = <TransportMode, int>{
      for (final mode in TransportMode.values) mode: 0,
    };
    for (final route in all) {
      if (bounds != null) {
        if (route.hasBounds) {
          if (!route.intersectsBounds(bounds)) continue;
        } else if (anyHasBounds) {
          continue;
        }
      }
      counts[route.mode] = (counts[route.mode] ?? 0) + 1;
    }
    return counts;
  }
}

abstract interface class BatchRouteStopsRepository {
  Future<Map<String, List<RouteStop>>> getRouteStopsBatch(
    Iterable<String> routeIds,
  );
}

extension TransitRepositoryBatchStopsX on TransitRepository {
  /// Loads ordered stops for multiple routes in one batch when supported by the
  /// underlying repository, falling back to per-route lookups otherwise.
  Future<Map<String, List<RouteStop>>> getRouteStopsBatch(
    Iterable<String> routeIds,
  ) async {
    final ids = routeIds.toSet().toList(growable: false);
    if (ids.isEmpty) return const {};
    if (this is BatchRouteStopsRepository) {
      return (this as BatchRouteStopsRepository).getRouteStopsBatch(ids);
    }
    final result = <String, List<RouteStop>>{};
    for (final id in ids) {
      result[id] = await getRouteStops(id);
    }
    return result;
  }
}

abstract interface class BatchFixedFareRepository {
  Future<List<FixedFare>> getFixedFaresForPlaceIds(Iterable<String> placeIds);
}

extension TransitRepositoryBatchFixedFaresX on TransitRepository {
  /// Returns fixed fares whose origin and destination both lie in [placeIds],
  /// using a single SQLite query when supported and capping fallback lookups
  /// to keep in-memory repositories fast.
  Future<List<FixedFare>> getFixedFaresForPlaceIds(
    Iterable<String> placeIds,
  ) async {
    final ids = placeIds.toSet().toList(growable: false);
    if (ids.length < 2) return const [];
    if (this is BatchFixedFareRepository) {
      return (this as BatchFixedFareRepository).getFixedFaresForPlaceIds(ids);
    }
    final limited = ids.take(6).toList(growable: false);
    final fares = <FixedFare>[];
    for (var i = 0; i < limited.length; i++) {
      for (var j = 0; j < limited.length; j++) {
        if (i == j) continue;
        for (final mode in TransportMode.values) {
          final ff = await getFixedFare(
            mode: mode,
            originPlaceId: limited[i],
            destinationPlaceId: limited[j],
          );
          if (ff != null) fares.add(ff);
        }
      }
    }
    return fares;
  }
}
