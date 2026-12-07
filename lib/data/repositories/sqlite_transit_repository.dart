import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import '../../domain/models/data_models.dart';
import '../../domain/repositories/transit_repository.dart';

class SqliteTransitRepository
    implements
        TransitRepository,
        RouteQueryableRepository,
        BatchRouteStopsRepository,
        BatchFixedFareRepository,
        FareRuleQueryableRepository {
  const SqliteTransitRepository(this._db);

  final Database _db;

  static const List<String> _dataTables = [
    'places',
    'jeepney_routes',
    'route_stops',
    'tricycle_zones',
    'tricycle_zone_places',
    'fare_rules',
    'fixed_fares',
    'fare_history',
    'travel_time_rules',
  ];

  @override
  Future<DataMeta?> getMeta() async {
    final rows = await _db.query('app_meta', where: 'id = 1', limit: 1);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return DataMeta(
      dataVersion: r['data_version'] as String,
      boundingBox: BoundingBox(
        minLat: (r['min_lat'] as num).toDouble(),
        maxLat: (r['max_lat'] as num).toDouble(),
        minLng: (r['min_lng'] as num).toDouble(),
        maxLng: (r['max_lng'] as num).toDouble(),
      ),
      source: r['source'] as String?,
      lastVerified: r['last_verified'] as String?,
      isSample: (r['is_sample'] as int) == 1,
    );
  }

  @override
  Future<List<Place>> getPlaces() async {
    final rows = await _db.query('places', orderBy: 'name ASC');
    return rows.map(_mapPlace).toList();
  }

  @override
  Future<List<JeepneyRoute>> getJeepneyRoutes({String? query}) async {
    final trimmed = query?.trim();
    final List<Map<String, Object?>> rows;
    if (trimmed == null || trimmed.isEmpty) {
      rows = await _db.query('jeepney_routes', orderBy: 'code ASC, name ASC');
    } else {
      final like = '%$trimmed%';
      rows = await _db.query(
        'jeepney_routes',
        where:
            'LOWER(code) LIKE LOWER(?) OR LOWER(name) LIKE LOWER(?) '
            'OR LOWER(origin) LIKE LOWER(?) OR LOWER(destination) LIKE LOWER(?)',
        whereArgs: [like, like, like, like],
        orderBy: 'code ASC, name ASC',
      );
    }
    return rows.map(_mapJeepneyRoute).toList();
  }

  @override
  Future<JeepneyRoute?> getJeepneyRouteById(String routeId) async {
    final rows = await _db.query(
      'jeepney_routes',
      where: 'id = ?',
      whereArgs: [routeId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _mapJeepneyRoute(rows.first);
  }

  /// Queries routes directly in SQLite by optional [mode], text [query],
  /// intersecting map [bounds], and [limit].
  @override
  Future<List<JeepneyRoute>> queryRoutes({
    TransportMode? mode,
    String? query,
    BoundingBox? bounds,
    int? limit,
  }) async {
    final whereClauses = <String>[];
    final whereArgs = <Object?>[];

    if (mode != null) {
      whereClauses.add('mode = ?');
      whereArgs.add(mode.value);
    }

    final trimmed = query?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%$trimmed%';
      whereClauses.add(
        '(LOWER(code) LIKE LOWER(?) OR LOWER(name) LIKE LOWER(?) '
        'OR LOWER(origin) LIKE LOWER(?) OR LOWER(destination) LIKE LOWER(?))',
      );
      whereArgs.addAll([like, like, like, like]);
    }

    if (bounds != null) {
      whereClauses.add(
        '(max_lat IS NOT NULL AND min_lat IS NOT NULL AND '
        'max_lng IS NOT NULL AND min_lng IS NOT NULL AND '
        'max_lat >= ? AND min_lat <= ? AND max_lng >= ? AND min_lng <= ?)',
      );
      whereArgs.addAll([
        bounds.minLat,
        bounds.maxLat,
        bounds.minLng,
        bounds.maxLng,
      ]);
    }

    final rows = await _db.query(
      'jeepney_routes',
      where: whereClauses.isEmpty ? null : whereClauses.join(' AND '),
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: 'code ASC, name ASC',
      limit: limit,
    );
    return rows.map(_mapJeepneyRoute).toList();
  }

  /// Counts routes grouped by [TransportMode] using SQL aggregation.
  @override
  Future<Map<TransportMode, int>> countRoutesByMode({
    BoundingBox? bounds,
  }) async {
    final counts = <TransportMode, int>{
      for (final mode in TransportMode.values) mode: 0,
    };
    final whereClauses = <String>[];
    final whereArgs = <Object?>[];
    if (bounds != null) {
      whereClauses.add(
        'max_lat IS NOT NULL AND min_lat IS NOT NULL AND '
        'max_lng IS NOT NULL AND min_lng IS NOT NULL AND '
        'max_lat >= ? AND min_lat <= ? AND max_lng >= ? AND min_lng <= ?',
      );
      whereArgs.addAll([
        bounds.minLat,
        bounds.maxLat,
        bounds.minLng,
        bounds.maxLng,
      ]);
    }
    final whereSql = whereClauses.isEmpty
        ? ''
        : ' WHERE ${whereClauses.join(' AND ')}';
    final rows = await _db.rawQuery(
      'SELECT mode, COUNT(*) AS cnt FROM jeepney_routes$whereSql GROUP BY mode',
      whereArgs,
    );
    for (final row in rows) {
      final mode = TransportMode.tryParse(row['mode'] as String?);
      if (mode != null) {
        counts[mode] = (row['cnt'] as int?) ?? 0;
      }
    }
    return counts;
  }

  @override
  Future<List<RouteStop>> getRouteStops(String routeId) async {
    final rows = await _db.query(
      'route_stops',
      where: 'route_id = ?',
      whereArgs: [routeId],
      orderBy: 'stop_order ASC',
    );
    return rows.map(_mapRouteStop).toList();
  }

  @override
  Future<Map<String, List<RouteStop>>> getRouteStopsBatch(
    Iterable<String> routeIds,
  ) async {
    final ids = routeIds.toSet().toList(growable: false);
    if (ids.isEmpty) return const {};
    final result = <String, List<RouteStop>>{
      for (final id in ids) id: <RouteStop>[],
    };
    const chunkSize = 400;
    for (var i = 0; i < ids.length; i += chunkSize) {
      final chunk = ids.sublist(i, math.min(i + chunkSize, ids.length));
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await _db.query(
        'route_stops',
        where: 'route_id IN ($placeholders)',
        whereArgs: chunk,
        orderBy: 'route_id ASC, stop_order ASC',
      );
      for (final row in rows) {
        final stop = _mapRouteStop(row);
        result[stop.routeId]?.add(stop);
      }
    }
    return result;
  }

  @override
  Future<List<TricycleZone>> getTricycleZones({String? query}) async {
    final trimmed = query?.trim();
    final List<Map<String, Object?>> rows;
    if (trimmed == null || trimmed.isEmpty) {
      rows = await _db.query('tricycle_zones', orderBy: 'name ASC');
    } else {
      final like = '%$trimmed%';
      rows = await _db.query(
        'tricycle_zones',
        where:
            'LOWER(name) LIKE LOWER(?) OR LOWER(COALESCE(description, \'\')) LIKE LOWER(?) '
            'OR LOWER(COALESCE(boundary_notes, \'\')) LIKE LOWER(?)',
        whereArgs: [like, like, like],
        orderBy: 'name ASC',
      );
    }
    return rows.map(_mapTricycleZone).toList();
  }

  @override
  Future<TricycleZone?> getTricycleZoneById(String zoneId) async {
    final rows = await _db.query(
      'tricycle_zones',
      where: 'id = ?',
      whereArgs: [zoneId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _mapTricycleZone(rows.first);
  }

  @override
  Future<List<Place>> getPlacesForTricycleZone(String zoneId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT p.*
      FROM places p
      INNER JOIN tricycle_zone_places tzp ON tzp.place_id = p.id
      WHERE tzp.zone_id = ?
      ORDER BY p.name ASC
      ''',
      [zoneId],
    );
    return rows.map(_mapPlace).toList();
  }

  @override
  Future<FixedFare?> getFixedFare({
    required TransportMode mode,
    required String originPlaceId,
    required String destinationPlaceId,
  }) async {
    final rows = await _db.query(
      'fixed_fares',
      where: 'mode = ? AND origin_place_id = ? AND destination_place_id = ?',
      whereArgs: [mode.value, originPlaceId, destinationPlaceId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _mapFixedFare(rows.first);
  }

  @override
  Future<List<FixedFare>> getFixedFaresForPlaceIds(
    Iterable<String> placeIds,
  ) async {
    final ids = placeIds.toSet().take(200).toList(growable: false);
    if (ids.length < 2) return const [];
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await _db.query(
      'fixed_fares',
      where:
          'origin_place_id IN ($placeholders) AND '
          'destination_place_id IN ($placeholders)',
      whereArgs: [...ids, ...ids],
    );
    return rows.map(_mapFixedFare).toList();
  }

  @override
  Future<FareRule?> getActiveFareRule(TransportMode mode) async {
    final rows = await _db.query(
      'fare_rules',
      where: 'mode = ?',
      whereArgs: [mode.value],
      orderBy: 'is_default DESC, effective_date DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _mapFareRule(rows.first);
  }

  @override
  Future<List<FareRule>> getFareRulesForMode(TransportMode mode) async {
    final rows = await _db.query(
      'fare_rules',
      where: 'mode = ?',
      whereArgs: [mode.value],
      orderBy: 'is_default DESC, base_fare ASC',
    );
    return rows.map(_mapFareRule).toList();
  }

  @override
  Future<FareRule?> getFareRuleForClass(
    TransportMode mode, {
    String? serviceClass,
  }) async {
    if (serviceClass != null && serviceClass.trim().isNotEmpty) {
      final rows = await _db.query(
        'fare_rules',
        where: 'mode = ? AND service_class = ?',
        whereArgs: [mode.value, serviceClass],
        orderBy: 'effective_date DESC',
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return _mapFareRule(rows.first);
      }
    }
    return getActiveFareRule(mode);
  }

  @override
  Future<TravelTimeRule?> getTravelTimeRule(TransportMode mode) async {
    final rows = await _db.query(
      'travel_time_rules',
      where: 'mode = ?',
      whereArgs: [mode.value],
      orderBy: 'last_verified DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _mapTravelTimeRule(rows.first);
  }

  @override
  Future<List<FareHistoryItem>> getFareHistoryNewestFirst() async {
    final rows = await _db.query(
      'fare_history',
      orderBy: 'effective_date DESC, id DESC',
    );
    return rows.map(_mapFareHistoryItem).toList();
  }

  @override
  Future<DataStatusSummary> getDataStatusSummary() async {
    final meta = await getMeta();

    final tableCounts = <String, int>{};
    var hasSampleData = meta?.isSample ?? false;
    String? oldestLastVerified;

    for (final table in _dataTables) {
      final countResult = await _db.rawQuery('SELECT COUNT(*) AS c FROM $table');
      tableCounts[table] = Sqflite.firstIntValue(countResult) ?? 0;

      if (!hasSampleData) {
        final sampleCheck = await _db.rawQuery(
          'SELECT 1 FROM $table WHERE is_sample = 1 LIMIT 1',
        );
        if (sampleCheck.isNotEmpty) {
          hasSampleData = true;
        }
      }

      final minResult = await _db.rawQuery(
        "SELECT MIN(last_verified) AS oldest FROM $table "
        "WHERE last_verified IS NOT NULL AND TRIM(last_verified) != ''",
      );
      final candidate = minResult.first['oldest'] as String?;
      if (candidate != null && candidate.isNotEmpty) {
        if (oldestLastVerified == null ||
            candidate.compareTo(oldestLastVerified) < 0) {
          oldestLastVerified = candidate;
        }
      }
    }

    final zeroStopsResult = await _db.rawQuery('''
      SELECT COUNT(*) AS c
      FROM jeepney_routes r
      WHERE NOT EXISTS (
        SELECT 1 FROM route_stops s WHERE s.route_id = r.id
      )
    ''');
    final routesWithZeroStops = Sqflite.firstIntValue(zeroStopsResult) ?? 0;

    final missingCoordsResult = await _db.rawQuery('''
      SELECT COUNT(*) AS c
      FROM places
      WHERE latitude IS NULL OR longitude IS NULL
    ''');
    final placesLackingCoordinates =
        Sqflite.firstIntValue(missingCoordsResult) ?? 0;

    return DataStatusSummary(
      dataVersion: meta?.dataVersion,
      tableCounts: tableCounts,
      routesWithZeroStops: routesWithZeroStops,
      placesLackingCoordinates: placesLackingCoordinates,
      oldestLastVerified: oldestLastVerified,
      hasSampleData: hasSampleData,
    );
  }

  Place _mapPlace(Map<String, Object?> row) {
    return Place(
      id: row['id'] as String,
      name: row['name'] as String,
      category: row['category'] as String?,
      latitude: (row['latitude'] as num?)?.toDouble(),
      longitude: (row['longitude'] as num?)?.toDouble(),
      source: row['source'] as String,
      lastVerified: row['last_verified'] as String,
      isSample: (row['is_sample'] as int) == 1,
    );
  }

  JeepneyRoute _mapJeepneyRoute(Map<String, Object?> row) {
    return JeepneyRoute(
      id: row['id'] as String,
      code: row['code'] as String,
      name: row['name'] as String,
      origin: row['origin'] as String,
      destination: row['destination'] as String,
      mode: TransportMode.tryParse(row['mode'] as String?) ??
          TransportMode.jeepney,
      minLat: (row['min_lat'] as num?)?.toDouble(),
      maxLat: (row['max_lat'] as num?)?.toDouble(),
      minLng: (row['min_lng'] as num?)?.toDouble(),
      maxLng: (row['max_lng'] as num?)?.toDouble(),
      notes: row['notes'] as String?,
      source: row['source'] as String,
      lastVerified: row['last_verified'] as String,
      isSample: (row['is_sample'] as int) == 1,
    );
  }

  RouteStop _mapRouteStop(Map<String, Object?> row) {
    return RouteStop(
      id: row['id'] as String,
      routeId: row['route_id'] as String,
      stopOrder: row['stop_order'] as int,
      stopName: row['stop_name'] as String,
      latitude: (row['latitude'] as num?)?.toDouble(),
      longitude: (row['longitude'] as num?)?.toDouble(),
      source: row['source'] as String?,
      lastVerified: row['last_verified'] as String?,
      isSample: (row['is_sample'] as int) == 1,
    );
  }

  TricycleZone _mapTricycleZone(Map<String, Object?> row) {
    return TricycleZone(
      id: row['id'] as String,
      name: row['name'] as String,
      description: row['description'] as String?,
      boundaryNotes: row['boundary_notes'] as String?,
      source: row['source'] as String,
      lastVerified: row['last_verified'] as String,
      isSample: (row['is_sample'] as int) == 1,
    );
  }

  FixedFare _mapFixedFare(Map<String, Object?> row) {
    return FixedFare(
      id: row['id'] as String,
      mode: TransportMode.tryParse(row['mode'] as String)!,
      originPlaceId: row['origin_place_id'] as String,
      destinationPlaceId: row['destination_place_id'] as String,
      fare: (row['fare'] as num).toDouble(),
      source: row['source'] as String,
      lastVerified: row['last_verified'] as String,
      isSample: (row['is_sample'] as int) == 1,
    );
  }

  FareRule _mapFareRule(Map<String, Object?> row) {
    return FareRule(
      id: row['id'] as String,
      mode: TransportMode.tryParse(row['mode'] as String)!,
      serviceClass: (row['service_class'] as String?) ?? 'default',
      serviceLabel: row['service_label'] as String?,
      fareType: FareType.tryParse(row['fare_type'] as String)!,
      baseFare: (row['base_fare'] as num).toDouble(),
      maxBaseFare: (row['max_base_fare'] as num?)?.toDouble(),
      baseDistanceKm: (row['base_distance_km'] as num?)?.toDouble(),
      perAdditionalKm: (row['per_additional_km'] as num?)?.toDouble(),
      maxPerAdditionalKm: (row['max_per_additional_km'] as num?)?.toDouble(),
      isDefault: (row['is_default'] as int? ?? 1) == 1,
      confidence: FareConfidence.tryParse(row['confidence'] as String?),
      sourceUrl: row['source_url'] as String?,
      discountPct: (row['discount_pct'] as num?)?.toDouble(),
      effectiveDate: row['effective_date'] as String,
      source: row['source'] as String,
      lastVerified: row['last_verified'] as String,
      isSample: (row['is_sample'] as int) == 1,
    );
  }

  TravelTimeRule _mapTravelTimeRule(Map<String, Object?> row) {
    return TravelTimeRule(
      id: row['id'] as String,
      mode: TransportMode.tryParse(row['mode'] as String)!,
      avgSpeedKmh: (row['avg_speed_kmh'] as num).toDouble(),
      notes: row['notes'] as String?,
      source: row['source'] as String,
      lastVerified: row['last_verified'] as String,
      isSample: (row['is_sample'] as int) == 1,
    );
  }

  FareHistoryItem _mapFareHistoryItem(Map<String, Object?> row) {
    return FareHistoryItem(
      id: row['id'] as String,
      mode: TransportMode.tryParse(row['mode'] as String)!,
      oldFare: (row['old_fare'] as num?)?.toDouble(),
      newFare: (row['new_fare'] as num?)?.toDouble(),
      effectiveDate: row['effective_date'] as String,
      announcementText: row['announcement_text'] as String,
      source: row['source'] as String,
      lastVerified: row['last_verified'] as String?,
      isSample: (row['is_sample'] as int) == 1,
    );
  }
}
