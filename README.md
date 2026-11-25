# SakaySaan

Android-first Flutter (Dart) app that helps commuters in Lipa City, Batangas find jeepney routes, tricycle service areas, estimated fares, and travel times using locally verified JSON data imported into SQLite.

## Stack & Architecture

- **Flutter + Dart** (null-safe), Material 3, light & dark mode
- **State management:** `flutter_riverpod`
- **Local database:** `sqflite` (SQLite with `PRAGMA foreign_keys = ON`)
- **Folder layout:**
  - `lib/core/` — theme, string helpers, shared widgets (`SampleDataBanner`, `MetadataCard`), Riverpod providers
  - `lib/data/` — SQLite schema (`AppDatabase`), JSON asset loader (`JsonDataLoader`), repository (`SqliteTransitRepository`)
  - `lib/domain/` — models, `DataValidator`, `DistanceService` (`HaversineDistanceService`), `FareCalculator`, `AssistantService` (stub), `NotificationService` (stub), repository interface
  - `lib/features/` — `routes`, `tricycle_areas`, `fare_estimator`, `assistant`, `alerts`, `settings` (including Data Status)
  - `assets/data/` — bundled JSON data files imported into SQLite on first launch and whenever `meta.json`'s `data_version` changes
  - `tool/validate_data.dart` — standalone data validator CLI

## Setup & Commands

1. **Install dependencies:**
   ```bash
   flutter pub get
   ```
2. **Validate data files:**
   ```bash
   dart run tool/validate_data.dart
   ```
   To verify release readiness (fails if any record has `"is_sample": true`):
   ```bash
   dart run tool/validate_data.dart --release
   ```
3. **Run static analysis:**
   ```bash
   flutter analyze
   ```
4. **Run unit & widget tests (includes validator checks):**
   ```bash
   flutter test
   ```
5. **Run the app on the `Medium_Phone_API_37.0` Android emulator (or any connected device):**
   Launch the emulator (if not already running), then run the app:
   ```powershell
   flutter emulators --launch Medium_Phone_API_37.0
   flutter run -d emulator-5554
   flutter run -d emulator-5554 --dart-define-from-file=.env.json
   ```
   _(If `flutter emulators --launch` fails with exit code 1 due to a saved snapshot, start it without the snapshot first, then run `flutter run -d emulator-5554`:)_
   ```powershell
   & "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -avd Medium_Phone_API_37.0 -no-snapshot-load
   ```
6. **Build a release APK (with `.env.json` API keys):**
   ```powershell
   flutter build apk --release --dart-define-from-file=.env.json
   ```
   The release APK is written to `build\app\outputs\flutter-apk\app-release.apk`.

## Data Integrity Policy

- All transit data comes strictly from `assets/data/*.json`.
- Missing/null fields are shown as `No data yet`.
- Every sample placeholder record is marked `"is_sample": true`, which triggers a visible **`Sample data - not real`** banner in the UI and causes release builds (and `--release` validation) to fail.
- Whenever you update the JSON files, bump `data_version` in `assets/data/meta.json` so the app re-imports all tables atomically on next launch.

## Exact JSON Format (`assets/data/`)

All dates (`effective_date`, `last_verified`) must use ISO-8601 format (e.g. `"2026-01-15"`). Optional `"is_sample"` defaults to `false` when omitted.

### 1. `assets/data/meta.json` (JSON object)

```json
{
  "data_version": "1.0.0",
  "bounding_box": {
    "min_lat": 0.0,
    "max_lat": 1.0,
    "min_lng": 0.0,
    "max_lng": 1.0
  },
  "source": "Official source description",
  "last_verified": "2026-01-15",
  "is_sample": false
}
```

- Required: `data_version` (non-empty string), `bounding_box` (`min_lat < max_lat`, `min_lng < max_lng`).
- Optional: `source`, `last_verified` (ISO date), `is_sample` (bool).

### 2. `assets/data/places.json` (JSON array)

```json
[
  {
    "id": "place_001",
    "name": "Place Name",
    "category": "landmark",
    "latitude": 0.1,
    "longitude": 0.1,
    "source": "Survey / official source",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `name`, `source`, `last_verified`.
- Nullable: `category`, `latitude`, `longitude` (if provided, both must be numeric and inside `meta.json`'s `bounding_box`).

### 3. `assets/data/jeepney_routes.json` (JSON array)

```json
[
  {
    "id": "route_001",
    "code": "CODE-01",
    "name": "Route Display Name",
    "origin": "Origin Name",
    "destination": "Destination Name",
    "notes": "Optional operating notes",
    "source": "Survey / official source",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `code`, `name`, `origin`, `destination`, `source`, `last_verified`.
- Nullable: `notes`.

### 4. `assets/data/route_stops.json` (JSON array)

```json
[
  {
    "id": "stop_001",
    "route_id": "route_001",
    "stop_order": 1,
    "stop_name": "First Stop",
    "latitude": 0.1,
    "longitude": 0.1,
    "source": "Survey / official source",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `route_id` (FK -> `jeepney_routes.id`), `stop_order` (integer `>= 1`), `stop_name`.
- Nullable/optional: `latitude`, `longitude` (must be inside `bounding_box` when set), `source`, `last_verified`.

### 5. `assets/data/tricycle_zones.json` (JSON array)

```json
[
  {
    "id": "zone_001",
    "name": "TODA / Zone Name",
    "description": "Service area summary",
    "boundary_notes": "Coverage limits or street boundaries",
    "source": "TODA / city ordinance",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `name`, `source`, `last_verified`.
- Nullable: `description`, `boundary_notes`.

### 6. `assets/data/tricycle_zone_places.json` (JSON array)

```json
[
  {
    "id": "tzp_001",
    "zone_id": "zone_001",
    "place_id": "place_001",
    "source": "TODA / survey",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `zone_id` (FK -> `tricycle_zones.id`), `place_id` (FK -> `places.id`).
- Optional: `source`, `last_verified`.

### 7. `assets/data/fare_rules.json` (JSON array)

```json
[
  {
    "id": "rule_001",
    "mode": "jeepney",
    "fare_type": "distance_based",
    "base_fare": 10.0,
    "base_distance_km": 2.0,
    "per_additional_km": 1.0,
    "discount_pct": 10.0,
    "effective_date": "2026-01-15",
    "source": "Official fare matrix",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `mode` (`"jeepney"` | `"tricycle"`), `fare_type` (`"distance_based"` | `"flat"`), `base_fare` (`>= 0`), `effective_date` (ISO date), `source`, `last_verified`.
- Required when `fare_type == "distance_based"`: `base_distance_km` (`>= 0`), `per_additional_km` (`>= 0`).
- Nullable: `discount_pct` (`0..100`; applied only to `Discounted` passengers when non-null).

### 8. `assets/data/fixed_fares.json` (JSON array)

```json
[
  {
    "id": "fixed_001",
    "mode": "tricycle",
    "origin_place_id": "place_001",
    "destination_place_id": "place_002",
    "fare": 25.0,
    "source": "Official tariff",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `mode` (`"jeepney"` | `"tricycle"`), `origin_place_id` (FK -> `places.id`), `destination_place_id` (FK -> `places.id`), `fare` (`>= 0`), `source`, `last_verified`.
- Note: Fixed fares are matched strictly by `(mode, origin_place_id, destination_place_id)` and take precedence over `fare_rules.json`. Add reverse pairs explicitly if fares apply in both directions.

### 9. `assets/data/fare_history.json` (JSON array)

```json
[
  {
    "id": "hist_001",
    "mode": "jeepney",
    "old_fare": 9.0,
    "new_fare": 10.0,
    "effective_date": "2026-01-15",
    "announcement_text": "Official announcement summary",
    "source": "Official memorandum",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `mode` (`"jeepney"` | `"tricycle"`), `effective_date` (ISO date), `announcement_text`, `source`.
- Nullable: `old_fare` (`>= 0`), `new_fare` (`>= 0`), `last_verified` (ISO date).

### 10. `assets/data/travel_time_rules.json` (JSON array)

```json
[
  {
    "id": "speed_001",
    "mode": "jeepney",
    "avg_speed_kmh": 20.0,
    "notes": "Surveyed average speed notes",
    "source": "Field observation / agency data",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `mode` (`"jeepney"` | `"tricycle"`), `avg_speed_kmh` (`> 0`), `source`, `last_verified`.
- Nullable: `notes`.
