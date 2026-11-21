import 'package:sqflite/sqflite.dart';

class CachedDistance {
  const CachedDistance({
    required this.originPlaceId,
    required this.destinationPlaceId,
    required this.distanceKm,
    required this.source,
    required this.cachedAt,
  });

  final String originPlaceId;
  final String destinationPlaceId;
  final double distanceKm;
  final String source;
  final String cachedAt;
}

abstract interface class DistanceCacheStore {
  Future<CachedDistance?> get(String originPlaceId, String destinationPlaceId);
  Future<void> put({
    required String originPlaceId,
    required String destinationPlaceId,
    required double distanceKm,
    required String source,
  });
}

class SqliteDistanceCacheStore implements DistanceCacheStore {
  const SqliteDistanceCacheStore(this._db);

  final Database _db;

  @override
  Future<CachedDistance?> get(
    String originPlaceId,
    String destinationPlaceId,
  ) async {
    final rows = await _db.query(
      'distance_cache',
      where: 'origin_place_id = ? AND destination_place_id = ?',
      whereArgs: [originPlaceId, destinationPlaceId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return CachedDistance(
      originPlaceId: row['origin_place_id'] as String,
      destinationPlaceId: row['destination_place_id'] as String,
      distanceKm: (row['distance_km'] as num).toDouble(),
      source: row['source'] as String,
      cachedAt: row['cached_at'] as String,
    );
  }

  @override
  Future<void> put({
    required String originPlaceId,
    required String destinationPlaceId,
    required double distanceKm,
    required String source,
  }) async {
    await _db.insert(
      'distance_cache',
      {
        'origin_place_id': originPlaceId,
        'destination_place_id': destinationPlaceId,
        'distance_km': distanceKm,
        'source': source,
        'cached_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
