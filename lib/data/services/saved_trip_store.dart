import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/data_models.dart';

abstract interface class SavedTripStore {
  Future<List<SavedTrip>> getAll();
  Future<SavedTrip?> findByName(String name);
  Future<void> upsert(SavedTrip trip);
  Future<void> deleteById(String id);
}

class InMemorySavedTripStore implements SavedTripStore {
  final List<SavedTrip> _trips = [];

  @override
  Future<List<SavedTrip>> getAll() async {
    final sorted = [..._trips]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return sorted;
  }

  @override
  Future<SavedTrip?> findByName(String name) async {
    final target = name.trim().toLowerCase();
    for (final trip in _trips) {
      if (trip.name.trim().toLowerCase() == target) {
        return trip;
      }
    }
    return null;
  }

  @override
  Future<void> upsert(SavedTrip trip) async {
    final idx = _trips.indexWhere((t) => t.id == trip.id);
    if (idx >= 0) {
      _trips[idx] = trip;
    } else {
      _trips.add(trip);
    }
  }

  @override
  Future<void> deleteById(String id) async {
    _trips.removeWhere((t) => t.id == id);
  }
}

class SqliteSavedTripStore implements SavedTripStore {
  const SqliteSavedTripStore(this._db);

  final Database _db;

  @override
  Future<List<SavedTrip>> getAll() async {
    final rows = await _db.query(
      'saved_trips',
      orderBy: 'updated_at DESC, created_at DESC',
    );
    return rows.map(_mapRow).toList();
  }

  @override
  Future<SavedTrip?> findByName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final rows = await _db.query(
      'saved_trips',
      where: 'LOWER(TRIM(name)) = LOWER(?)',
      whereArgs: [trimmed],
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _mapRow(rows.first);
  }

  @override
  Future<void> upsert(SavedTrip trip) async {
    final encodedStops = jsonEncode(
      trip.stops.map((s) => s.toJson()).toList(),
    );
    await _db.insert(
      'saved_trips',
      {
        'id': trip.id,
        'name': trip.name,
        'origin_name': trip.originName,
        'origin_lat': trip.originLatitude,
        'origin_lng': trip.originLongitude,
        'stops_json': encodedStops,
        'created_at': trip.createdAt,
        'updated_at': trip.updatedAt,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteById(String id) async {
    await _db.delete(
      'saved_trips',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  SavedTrip _mapRow(Map<String, Object?> row) {
    final rawStops = jsonDecode(row['stops_json'] as String) as List<dynamic>;
    final stops = rawStops
        .whereType<Map<String, dynamic>>()
        .map(SavedTripStop.fromJson)
        .toList();

    return SavedTrip(
      id: row['id'] as String,
      name: row['name'] as String,
      originName: row['origin_name'] as String,
      originLatitude: (row['origin_lat'] as num).toDouble(),
      originLongitude: (row['origin_lng'] as num).toDouble(),
      stops: stops,
      createdAt: row['created_at'] as String,
      updatedAt: row['updated_at'] as String,
    );
  }
}
