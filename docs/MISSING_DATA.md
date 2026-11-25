# Data Coverage & Pending Enhancements (`assets/data/`)

Last audited: `2026-11-25` (dataset version `1.0.0`)

All synthetic sample placeholders have been removed (`"is_sample": false` across all files, passing `dart run tool/validate_data.dart --release`).

---

## 1. Included Production & Reference Data

- **`assets/data/meta.json`** — `data_version: "1.0.0"`, nationwide bounding box (`4.5387..22.6694`, `114.3101..126.7288`), `"is_sample": false`.
- **`assets/data/jeepney_routes.json`** & **`assets/data/route_geometries.json`** — **1,670** stitched road-following GPX routes across 11 modes (`bus`: 1,123, `jeepney`: 338, `ferry`: 107, `share_taxi`: 51, `railway`: 29, `train`: 10, `light_rail`: 6, `subway`: 2, `tricycle`: 2, `motorboat`: 1, `van`: 1).
- **`assets/data/places.json`** — **1,168** geocoded landmarks and stops.
- **`assets/data/fare_rules.json`** — **20** tiered rules normalized from [FARE_ESTIMATED.md](file:///c:/Users/Windows%2010/Documents/Coding%20Projects/SakaySaan/FARE_ESTIMATED.md) (Sept 28, 2026 LTFRB official Jeepney/Bus matrices flagged `confidence: "official"`, plus `confidence: "estimated"` range models for UV Express, P2P, Tricycle, Ferry, Motorboat, and Rail distance fallbacks).
- **`assets/data/travel_time_rules.json`** — Average operating speed profiles for all **11** modes (`"is_sample": false`).
- **`assets/data/fare_history.json`** — September 28, 2026 LTFRB Jeepney & Bus adjustment notices (`"is_sample": false`).
- **`assets/data/tricycle_zones.json`** — Cleared (`[]`).

---

## 2. Optional Future Additions (Not Blocking)

- **Point-to-point Fixed Fares (`assets/data/fixed_fares.json`, currently `[]`)**: Station-to-station rail tables (LRT-1, LRT-2, MRT-3, PNR), P2P express fixed tariffs, and port-to-port ferry fares. Until populated, rail and ferry routes fall back cleanly to distance-based rules in `fare_rules.json`.
- **Intermediate Named Stops (`assets/data/route_stops.json`)**: Jeepney and bus pickup/drop-off points are dynamic along roads (`route_geometries.json` retains full highway paths); explicit stops are only needed for major terminals, hubs, and key landmarks.
- **Regional Local GPX Expansion**: Additional municipal jeepney, tricycle (`2` routes), van (`1` route), and pumpboat (`1` route) GPX tracks outside Metro Manila and Lipa/Batangas.
