import 'dart:io';

import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._();

  static const String databaseName = 'sakaysaan.db';
  static const int databaseVersion = 6;

  static Database? _instance;

  static Future<Database> open() async {
    if (_instance != null && _instance!.isOpen) {
      return _instance!;
    }

    final databasesPath = await getDatabasesPath();
    final dbPath = '$databasesPath${Platform.pathSeparator}$databaseName';

    _instance = await openDatabase(
      dbPath,
      version: databaseVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON;');
      },
      onCreate: (db, version) async {
        await createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createDistanceCacheTable(db);
        }
        if (oldVersion < 3) {
          await _createSavedTripsTable(db);
        }
        if (oldVersion < 4) {
          await _upgradeToMultiModeRoutes(db);
        }
        if (oldVersion < 5) {
          await _upgradeFareRulesServiceClasses(db);
        }
        if (oldVersion < 6) {
          await _createQueryIndexes(db);
        }
      },
    );
    return _instance!;
  }

  static Future<void> _upgradeFareRulesServiceClasses(
    DatabaseExecutor db,
  ) async {
    final cols = await db.rawQuery('PRAGMA table_info(fare_rules)');
    final names = {for (final c in cols) c['name']?.toString(): true};
    if (!names.containsKey('service_class')) {
      await db.execute(
        "ALTER TABLE fare_rules ADD COLUMN service_class TEXT NOT NULL DEFAULT 'default';",
      );
    }
    if (!names.containsKey('service_label')) {
      await db.execute('ALTER TABLE fare_rules ADD COLUMN service_label TEXT;');
    }
    if (!names.containsKey('max_base_fare')) {
      await db.execute('ALTER TABLE fare_rules ADD COLUMN max_base_fare REAL;');
    }
    if (!names.containsKey('max_per_additional_km')) {
      await db.execute(
        'ALTER TABLE fare_rules ADD COLUMN max_per_additional_km REAL;',
      );
    }
    if (!names.containsKey('is_default')) {
      await db.execute(
        'ALTER TABLE fare_rules ADD COLUMN is_default INTEGER NOT NULL DEFAULT 1;',
      );
    }
    if (!names.containsKey('confidence')) {
      await db.execute(
        "ALTER TABLE fare_rules ADD COLUMN confidence TEXT NOT NULL DEFAULT 'estimated';",
      );
    }
    if (!names.containsKey('source_url')) {
      await db.execute('ALTER TABLE fare_rules ADD COLUMN source_url TEXT;');
    }
  }

  static Future<void> _upgradeToMultiModeRoutes(DatabaseExecutor db) async {
    final cols = await db.rawQuery('PRAGMA table_info(jeepney_routes)');
    final names = {for (final c in cols) c['name']?.toString(): true};
    if (!names.containsKey('mode')) {
      await db.execute(
        "ALTER TABLE jeepney_routes ADD COLUMN mode TEXT NOT NULL DEFAULT 'jeepney';",
      );
    }
    if (!names.containsKey('min_lat')) {
      await db.execute('ALTER TABLE jeepney_routes ADD COLUMN min_lat REAL;');
      await db.execute('ALTER TABLE jeepney_routes ADD COLUMN max_lat REAL;');
      await db.execute('ALTER TABLE jeepney_routes ADD COLUMN min_lng REAL;');
      await db.execute('ALTER TABLE jeepney_routes ADD COLUMN max_lng REAL;');
    }
  }

  static Future<void> _createDistanceCacheTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS distance_cache (
        origin_place_id TEXT NOT NULL,
        destination_place_id TEXT NOT NULL,
        distance_km REAL NOT NULL,
        source TEXT NOT NULL,
        cached_at TEXT NOT NULL,
        PRIMARY KEY (origin_place_id, destination_place_id)
      );
    ''');
  }

  static Future<void> _createSavedTripsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS saved_trips (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        origin_name TEXT NOT NULL,
        origin_lat REAL NOT NULL,
        origin_lng REAL NOT NULL,
        stops_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
    ''');
  }

  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE app_meta (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        data_version TEXT NOT NULL,
        min_lat REAL NOT NULL,
        max_lat REAL NOT NULL,
        min_lng REAL NOT NULL,
        max_lng REAL NOT NULL,
        source TEXT,
        last_verified TEXT,
        is_sample INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE places (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        category TEXT,
        latitude REAL,
        longitude REAL,
        source TEXT NOT NULL,
        last_verified TEXT NOT NULL,
        is_sample INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE jeepney_routes (
        id TEXT PRIMARY KEY,
        mode TEXT NOT NULL DEFAULT 'jeepney',
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        origin TEXT NOT NULL,
        destination TEXT NOT NULL,
        min_lat REAL,
        max_lat REAL,
        min_lng REAL,
        max_lng REAL,
        notes TEXT,
        source TEXT NOT NULL,
        last_verified TEXT NOT NULL,
        is_sample INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE route_stops (
        id TEXT PRIMARY KEY,
        route_id TEXT NOT NULL,
        stop_order INTEGER NOT NULL,
        stop_name TEXT NOT NULL,
        latitude REAL,
        longitude REAL,
        source TEXT,
        last_verified TEXT,
        is_sample INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (route_id) REFERENCES jeepney_routes(id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE tricycle_zones (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        boundary_notes TEXT,
        source TEXT NOT NULL,
        last_verified TEXT NOT NULL,
        is_sample INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE tricycle_zone_places (
        id TEXT PRIMARY KEY,
        zone_id TEXT NOT NULL,
        place_id TEXT NOT NULL,
        source TEXT,
        last_verified TEXT,
        is_sample INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (zone_id) REFERENCES tricycle_zones(id) ON DELETE CASCADE,
        FOREIGN KEY (place_id) REFERENCES places(id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE fare_rules (
        id TEXT PRIMARY KEY,
        mode TEXT NOT NULL,
        service_class TEXT NOT NULL DEFAULT 'default',
        service_label TEXT,
        fare_type TEXT NOT NULL,
        base_fare REAL NOT NULL,
        max_base_fare REAL,
        base_distance_km REAL,
        per_additional_km REAL,
        max_per_additional_km REAL,
        is_default INTEGER NOT NULL DEFAULT 1,
        confidence TEXT NOT NULL DEFAULT 'estimated',
        source_url TEXT,
        discount_pct REAL,
        effective_date TEXT NOT NULL,
        source TEXT NOT NULL,
        last_verified TEXT NOT NULL,
        is_sample INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE fixed_fares (
        id TEXT PRIMARY KEY,
        mode TEXT NOT NULL,
        origin_place_id TEXT NOT NULL,
        destination_place_id TEXT NOT NULL,
        fare REAL NOT NULL,
        source TEXT NOT NULL,
        last_verified TEXT NOT NULL,
        is_sample INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (origin_place_id) REFERENCES places(id) ON DELETE CASCADE,
        FOREIGN KEY (destination_place_id) REFERENCES places(id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE fare_history (
        id TEXT PRIMARY KEY,
        mode TEXT NOT NULL,
        old_fare REAL,
        new_fare REAL,
        effective_date TEXT NOT NULL,
        announcement_text TEXT NOT NULL,
        source TEXT NOT NULL,
        last_verified TEXT,
        is_sample INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await db.execute('''
      CREATE TABLE travel_time_rules (
        id TEXT PRIMARY KEY,
        mode TEXT NOT NULL,
        avg_speed_kmh REAL NOT NULL,
        notes TEXT,
        source TEXT NOT NULL,
        last_verified TEXT NOT NULL,
        is_sample INTEGER NOT NULL DEFAULT 0
      );
    ''');

    await _createDistanceCacheTable(db);
    await _createSavedTripsTable(db);

    await db.execute(
      'CREATE INDEX idx_route_stops_route_order ON route_stops(route_id, stop_order);',
    );
    await db.execute(
      'CREATE INDEX idx_tzp_zone ON tricycle_zone_places(zone_id);',
    );
    await db.execute(
      'CREATE INDEX idx_fixed_fares_lookup ON fixed_fares(mode, origin_place_id, destination_place_id);',
    );
    await db.execute(
      'CREATE INDEX idx_fare_history_date ON fare_history(effective_date DESC);',
    );
    await _createQueryIndexes(db);
  }

  static Future<void> _createQueryIndexes(DatabaseExecutor db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_jeepney_routes_mode ON jeepney_routes(mode);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_jeepney_routes_bounds ON jeepney_routes(min_lat, max_lat, min_lng, max_lng);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_places_name ON places(name);',
    );
  }

  static Future<void> close() async {
    await _instance?.close();
    _instance = null;
  }
}
