# Missing Data Checklist (Lipa City, Batangas)

All files currently in `assets/data/` contain **synthetic sample placeholders only** (`"is_sample": true`). No real Lipa City transport data has been invented or inserted.

Before releasing SakaySaan, replace every file in `assets/data/` with verified real data (`"is_sample": false` or omitted), bump `data_version` in `meta.json`, and run `dart run tool/validate_data.dart --release`.

## Missing Real Data by File

- [ ] **`assets/data/meta.json`**
  - Real `data_version` (e.g. `"2026.1.0"`).
  - Verified geographic bounding box (`min_lat`, `max_lat`, `min_lng`, `max_lng`) covering Lipa City, Batangas.
  - Real `source` and `last_verified` date.

- [ ] **`assets/data/places.json`**
  - Verified Lipa City landmarks, terminals, schools, hospitals, malls, barangays, and hubs.
  - Verified `category`, `latitude`, `longitude` (inside Lipa City bounding box), `source`, and `last_verified` for each place.

- [ ] **`assets/data/jeepney_routes.json`**
  - Official/verified Lipa City jeepney routes (`id`, `code`, `name`, `origin`, `destination`, `notes`, `source`, `last_verified`).

- [ ] **`assets/data/route_stops.json`**
  - Ordered stops (`route_id`, `stop_order`, `stop_name`, optional `latitude`/`longitude`) for every jeepney route.

- [ ] **`assets/data/tricycle_zones.json`**
  - Verified Lipa City tricycle TODA / service zones (`id`, `name`, `description`, `boundary_notes`, `source`, `last_verified`).

- [ ] **`assets/data/tricycle_zone_places.json`**
  - Verified mappings linking each tricycle zone (`zone_id`) to the places (`place_id`) it serves.

- [ ] **`assets/data/fare_rules.json`**
  - Official/verified fare matrix rules for `jeepney` and `tricycle` (`fare_type`, `base_fare`, `base_distance_km`, `per_additional_km`, `discount_pct`, `effective_date`, `source`, `last_verified`).
  - Note: Currently there is no sample `fare_rules` entry for `tricycle`.

- [ ] **`assets/data/fixed_fares.json`**
  - Verified point-to-point fixed fares for `jeepney` and/or `tricycle` (both directions where applicable) with `source` and `last_verified`.

- [ ] **`assets/data/fare_history.json`**
  - Verified historical fare adjustments and official announcements (`mode`, `old_fare`, `new_fare`, `effective_date`, `announcement_text`, `source`, `last_verified`).

- [ ] **`assets/data/travel_time_rules.json`**
  - Verified average speed assumptions (`avg_speed_kmh`, `notes`, `source`, `last_verified`) for `jeepney` and `tricycle`.
  - Note: Currently there is no sample `travel_time_rules` entry for `tricycle`.
