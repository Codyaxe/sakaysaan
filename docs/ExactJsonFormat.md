# Exact JSON Format (`assets/data/`)

Schema for the bundled transit files imported into SQLite. Coverage gaps and pending datasets live in [MissingData.md](MissingData.md).

All dates (`effective_date`, `last_verified`) must use ISO-8601 format (e.g. `"2026-01-15"`). Optional `"is_sample"` defaults to `false` when omitted.

Validate with:

```bash
dart run tool/validate_data.dart
dart run tool/validate_data.dart --release
```

Whenever you update these files, bump `data_version` in `assets/data/meta.json` so the app re-imports all tables atomically on next launch.

## 1. `assets/data/meta.json` (JSON object)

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

## 2. `assets/data/places.json` (JSON array)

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

## 3. `assets/data/jeepney_routes.json` (JSON array)

```json
[
  {
    "id": "route_001",
    "mode": "jeepney",
    "code": "CODE-01",
    "name": "Route Display Name",
    "origin": "Origin Name",
    "destination": "Destination Name",
    "min_lat": 0.1,
    "max_lat": 0.2,
    "min_lng": 0.1,
    "max_lng": 0.2,
    "notes": "Optional operating notes",
    "source": "Survey / official source",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `code`, `name`, `origin`, `destination`, `source`, `last_verified`.
- Optional: `mode` (`jeepney` | `bus` | `ferry` | `light_rail` | `motorboat` | `railway` | `share_taxi` | `subway` | `train` | `tricycle` | `van`; defaults to `"jeepney"`), bounding box (`min_lat`/`max_lat`/`min_lng`/`max_lng` for viewport filtering), `notes`.
- Road-following polylines for drawing and routing live in `assets/data/route_geometries.json` (keyed by route id; not a SQL table).

## 4. `assets/data/route_stops.json` (JSON array)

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

## 5. `assets/data/tricycle_zones.json` (JSON array)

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

## 6. `assets/data/tricycle_zone_places.json` (JSON array)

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

## 7. `assets/data/fare_rules.json` (JSON array)

```json
[
  {
    "id": "rule_001",
    "mode": "jeepney",
    "service_class": "traditional",
    "service_label": "Traditional Jeepney",
    "is_default": true,
    "fare_type": "distance_based",
    "base_fare": 14.0,
    "base_distance_km": 4.0,
    "per_additional_km": 2.0,
    "discount_pct": 20.0,
    "confidence": "official",
    "effective_date": "2026-09-28",
    "source": "Official fare matrix",
    "source_url": "https://ltfrb.gov.ph/",
    "last_verified": "2026-01-15",
    "is_sample": false
  }
]
```

- Required: `id` (unique), `mode` (any of the 11 transport modes), `fare_type` (`"distance_based"` | `"flat"`), `base_fare` (`>= 0`), `effective_date` (ISO date), `source`, `last_verified`.
- Required when `fare_type == "distance_based"`: `base_distance_km` (`>= 0`), `per_additional_km` (`>= 0`).
- Optional: `service_class`, `service_label`, `is_default`, `max_base_fare` / `max_per_additional_km` (range estimates), `confidence` (`"official"` | `"operator_published"` | `"estimated"`), `source_url`.
- Nullable: `discount_pct` (`0..100`; applied only to `Discounted` passengers when non-null).

## 8. `assets/data/fixed_fares.json` (JSON array)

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

- Required: `id` (unique), `mode` (any of the 11 transport modes), `origin_place_id` (FK -> `places.id`), `destination_place_id` (FK -> `places.id`), `fare` (`>= 0`), `source`, `last_verified`.
- Note: Fixed fares are matched strictly by `(mode, origin_place_id, destination_place_id)` and take precedence over `fare_rules.json`. Add reverse pairs explicitly if fares apply in both directions.

## 9. `assets/data/fare_history.json` (JSON array)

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

- Required: `id` (unique), `mode` (any of the 11 transport modes), `effective_date` (ISO date), `announcement_text`, `source`.
- Nullable: `old_fare` (`>= 0`), `new_fare` (`>= 0`), `last_verified` (ISO date).

## 10. `assets/data/travel_time_rules.json` (JSON array)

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

- Required: `id` (unique), `mode` (any of the 11 transport modes), `avg_speed_kmh` (`> 0`), `source`, `last_verified`.
- Nullable: `notes`.
