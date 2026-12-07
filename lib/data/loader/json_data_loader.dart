import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import '../../domain/validation/data_validator.dart';

class DataLoadException implements Exception {
  DataLoadException(this.message, [this.issues = const []]);

  final String message;
  final List<ValidationIssue> issues;

  @override
  String toString() {
    if (issues.isEmpty) return 'DataLoadException: $message';
    final buffer = StringBuffer('DataLoadException: $message\n');
    for (final issue in issues) {
      buffer.writeln(' - $issue');
    }
    return buffer.toString();
  }
}

abstract interface class AssetDataSource {
  Future<String> loadString(String assetPath);
}

class FlutterAssetDataSource implements AssetDataSource {
  const FlutterAssetDataSource();

  @override
  Future<String> loadString(String assetPath) {
    return rootBundle.loadString(assetPath);
  }
}

class JsonDataLoader {
  const JsonDataLoader({
    this.assetSource = const FlutterAssetDataSource(),
    this.assetPrefix = 'assets/data',
  });

  final AssetDataSource assetSource;
  final String assetPrefix;

  Future<bool> importIfNeeded(
    Database db, {
    bool isRelease = kReleaseMode,
  }) async {
    final metaRaw = await _decodeAsset('meta.json');
    if (metaRaw is! Map<String, dynamic>) {
      throw DataLoadException('meta.json must be a JSON object.');
    }

    final incomingVersion = metaRaw['data_version']?.toString().trim();
    if (incomingVersion == null || incomingVersion.isEmpty) {
      throw DataLoadException('meta.json is missing "data_version".');
    }

    final existingMeta = await db.query('app_meta', where: 'id = 1', limit: 1);
    final storedVersion = existingMeta.isNotEmpty
        ? existingMeta.first['data_version'] as String?
        : null;

    if (storedVersion == incomingVersion) {
      if (isRelease) {
        final hasSample = await _databaseHasSampleRows(db);
        if (hasSample) {
          throw DataLoadException(
            'Sample records are not allowed in release builds.',
          );
        }
      }
      return false;
    }

    final dataset = <String, dynamic>{
      'meta.json': metaRaw,
    };

    for (final fileName in DataValidator.requiredFiles) {
      if (fileName == 'meta.json') continue;
      dataset[fileName] = await _decodeAsset(fileName);
    }

    final validation = DataValidator.validateDataset(
      dataset,
      isRelease: isRelease,
    );
    if (!validation.isValid) {
      throw DataLoadException(
        'Data validation failed (${validation.issues.length} issue(s)).',
        validation.issues,
      );
    }

    await _replaceAllData(db, dataset);
    return true;
  }

  Future<dynamic> _decodeAsset(String fileName) async {
    final path = '$assetPrefix/$fileName';
    try {
      final rawString = await assetSource.loadString(path);
      if (rawString.length > 64 * 1024) {
        return await compute(_decodeJsonInIsolate, rawString);
      }
      return jsonDecode(rawString);
    } catch (e) {
      throw DataLoadException('Failed to load or parse "$path": $e');
    }
  }

  static dynamic _decodeJsonInIsolate(String raw) => jsonDecode(raw);

  Future<void> _replaceAllData(
    Database db,
    Map<String, dynamic> dataset,
  ) async {
    await db.transaction((txn) async {
      // Clear tables in reverse FK dependency order.
      await txn.delete('route_stops');
      await txn.delete('tricycle_zone_places');
      await txn.delete('fixed_fares');
      await txn.delete('fare_rules');
      await txn.delete('fare_history');
      await txn.delete('travel_time_rules');
      await txn.delete('jeepney_routes');
      await txn.delete('tricycle_zones');
      await txn.delete('places');
      await txn.delete('app_meta');
      // Clear cached distances if the cache table exists so updated place
      // coordinates never serve stale cached distances.
      final cacheTable = await txn.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='distance_cache'",
      );
      if (cacheTable.isNotEmpty) {
        await txn.delete('distance_cache');
      }

      final batch = txn.batch();

      for (final row in _castList(dataset['places.json'])) {
        batch.insert('places', {
          'id': row['id'] as String,
          'name': row['name'] as String,
          'category': row['category'] as String?,
          'latitude': (row['latitude'] as num?)?.toDouble(),
          'longitude': (row['longitude'] as num?)?.toDouble(),
          'source': row['source'] as String,
          'last_verified': row['last_verified'] as String,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      for (final row in _castList(dataset['jeepney_routes.json'])) {
        batch.insert('jeepney_routes', {
          'id': row['id'] as String,
          'mode': (row['mode'] as String?) ?? 'jeepney',
          'code': row['code'] as String,
          'name': row['name'] as String,
          'origin': row['origin'] as String,
          'destination': row['destination'] as String,
          'min_lat': (row['min_lat'] as num?)?.toDouble(),
          'max_lat': (row['max_lat'] as num?)?.toDouble(),
          'min_lng': (row['min_lng'] as num?)?.toDouble(),
          'max_lng': (row['max_lng'] as num?)?.toDouble(),
          'notes': row['notes'] as String?,
          'source': row['source'] as String,
          'last_verified': row['last_verified'] as String,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      for (final row in _castList(dataset['route_stops.json'])) {
        batch.insert('route_stops', {
          'id': row['id'] as String,
          'route_id': row['route_id'] as String,
          'stop_order': row['stop_order'] as int,
          'stop_name': row['stop_name'] as String,
          'latitude': (row['latitude'] as num?)?.toDouble(),
          'longitude': (row['longitude'] as num?)?.toDouble(),
          'source': row['source'] as String?,
          'last_verified': row['last_verified'] as String?,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      for (final row in _castList(dataset['tricycle_zones.json'])) {
        batch.insert('tricycle_zones', {
          'id': row['id'] as String,
          'name': row['name'] as String,
          'description': row['description'] as String?,
          'boundary_notes': row['boundary_notes'] as String?,
          'source': row['source'] as String,
          'last_verified': row['last_verified'] as String,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      for (final row in _castList(dataset['tricycle_zone_places.json'])) {
        batch.insert('tricycle_zone_places', {
          'id': row['id'] as String,
          'zone_id': row['zone_id'] as String,
          'place_id': row['place_id'] as String,
          'source': row['source'] as String?,
          'last_verified': row['last_verified'] as String?,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      for (final row in _castList(dataset['fare_rules.json'])) {
        batch.insert('fare_rules', {
          'id': row['id'] as String,
          'mode': row['mode'] as String,
          'service_class': (row['service_class'] as String?) ?? 'default',
          'service_label': row['service_label'] as String?,
          'fare_type': row['fare_type'] as String,
          'base_fare': (row['base_fare'] as num).toDouble(),
          'max_base_fare': (row['max_base_fare'] as num?)?.toDouble(),
          'base_distance_km': (row['base_distance_km'] as num?)?.toDouble(),
          'per_additional_km': (row['per_additional_km'] as num?)?.toDouble(),
          'max_per_additional_km':
              (row['max_per_additional_km'] as num?)?.toDouble(),
          'is_default': row['is_default'] == false ? 0 : 1,
          'confidence': (row['confidence'] as String?) ??
              (row['is_sample'] == true ? 'estimated' : 'official'),
          'source_url': row['source_url'] as String?,
          'discount_pct': (row['discount_pct'] as num?)?.toDouble(),
          'effective_date': row['effective_date'] as String,
          'source': row['source'] as String,
          'last_verified': row['last_verified'] as String,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      for (final row in _castList(dataset['fixed_fares.json'])) {
        batch.insert('fixed_fares', {
          'id': row['id'] as String,
          'mode': row['mode'] as String,
          'origin_place_id': row['origin_place_id'] as String,
          'destination_place_id': row['destination_place_id'] as String,
          'fare': (row['fare'] as num).toDouble(),
          'source': row['source'] as String,
          'last_verified': row['last_verified'] as String,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      for (final row in _castList(dataset['fare_history.json'])) {
        batch.insert('fare_history', {
          'id': row['id'] as String,
          'mode': row['mode'] as String,
          'old_fare': (row['old_fare'] as num?)?.toDouble(),
          'new_fare': (row['new_fare'] as num?)?.toDouble(),
          'effective_date': row['effective_date'] as String,
          'announcement_text': row['announcement_text'] as String,
          'source': row['source'] as String,
          'last_verified': row['last_verified'] as String?,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      for (final row in _castList(dataset['travel_time_rules.json'])) {
        batch.insert('travel_time_rules', {
          'id': row['id'] as String,
          'mode': row['mode'] as String,
          'avg_speed_kmh': (row['avg_speed_kmh'] as num).toDouble(),
          'notes': row['notes'] as String?,
          'source': row['source'] as String,
          'last_verified': row['last_verified'] as String,
          'is_sample': row['is_sample'] == true ? 1 : 0,
        });
      }

      final meta = dataset['meta.json'] as Map<String, dynamic>;
      final bbox = meta['bounding_box'] as Map<String, dynamic>;
      batch.insert('app_meta', {
        'id': 1,
        'data_version': meta['data_version'].toString(),
        'min_lat': (bbox['min_lat'] as num).toDouble(),
        'max_lat': (bbox['max_lat'] as num).toDouble(),
        'min_lng': (bbox['min_lng'] as num).toDouble(),
        'max_lng': (bbox['max_lng'] as num).toDouble(),
        'source': meta['source'] as String?,
        'last_verified': meta['last_verified'] as String?,
        'is_sample': meta['is_sample'] == true ? 1 : 0,
      });

      await batch.commit(noResult: true);
    });
  }

  Future<bool> _databaseHasSampleRows(Database db) async {
    const tables = [
      'app_meta',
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
    for (final table in tables) {
      final result = await db.rawQuery(
        'SELECT 1 FROM $table WHERE is_sample = 1 LIMIT 1',
      );
      if (result.isNotEmpty) return true;
    }
    return false;
  }

  List<Map<String, dynamic>> _castList(dynamic raw) {
    return (raw as List<dynamic>).cast<Map<String, dynamic>>();
  }
}
