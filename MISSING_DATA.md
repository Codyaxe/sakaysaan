# Missing & Sampled Data Status (`assets/data/`)

Last audited: `2026-11-25` (dataset version `0.3.0-ph-gpx`)

SakaySaan now ships real GPX route geometries, normalized multi-mode routes, and places imported via `tool/import_all_gpx_data.py` (`proper_*` + `scrape_*_gpx`), while pricing, travel-speed, and legacy tricycle/history tables still rely on **sample placeholders** or remain **empty**.

Before a production release (`dart run tool/validate_data.dart --release`), every `"is_sample": true` flag must be replaced with verified real records and set to `false`.

---

## 1. Real Imported Data (Already Present, `is_sample: false`)

- [x] **`assets/data/jeepney_routes.json`** — **1,670 routes** across 11 modes (`1,654` from `BiyaheLink / OSM`, `15` from `proper_lipa_jeepney_gpx`, `1` from `proper_batangas_city_jeepney_gpx`; all have bounding boxes & notes):
  - `bus`: 1,123
  - `jeepney`: 338
  - `ferry`: 107
  - `share_taxi`: 51
  - `railway`: 29
  - `train`: 10
  - `light_rail`: 6
  - `tricycle`: 2
  - `subway`: 2
  - `motorboat`: 1
  - `van`: 1
- [x] **`assets/data/route_geometries.json`** — **1,670 polylines** (`0` routes missing geometry).
- [x] **`assets/data/places.json`** — **1,168 places** (`1,117` from `BiyaheLink / OSM`, `42` from `proper_lipa_jeepney_gpx`, `9` from `proper_batangas_city_jeepney_gpx`; `0` missing coordinates or categories).

---

## 2. Sampled Data (`"is_sample": true` — Placeholder Estimates Only)

- [ ] **`assets/data/meta.json`**
  - Currently marked `"is_sample": true` (`data_version: "0.3.0-ph-gpx"`, bounding box `4.5387..22.6694`, `114.3101..126.7288`). Must be updated to `"is_sample": false` once sampled tables below are replaced with verified data.
- [ ] **`assets/data/fare_rules.json`** — **11 / 11 rules are sampled estimates**
  - Distance-based placeholder matrices exist for all 11 modes (`jeepney` ₱14 base / ₱2 per km, `bus` ₱15 / ₱2.65, `tricycle` ₱20 / ₱5, `share_taxi` ₱20 / ₱3, `van` ₱25 / ₱3, `light_rail` ₱15 / ₱1.20, `subway` ₱15 / ₱1.20, `railway` ₱15 / ₱1.50, `train` ₱15 / ₱1.50, `ferry` ₱50 / ₱8, `motorboat` ₱35 / ₱7; all labeled `... Sample Matrix` / `... Sample Estimate`).
  - Missing: verified LTFRB (PUJ/PUB/UV Express/ordinary vs. aircon), DOTr/LRTA/MRTC/PNR station-to-station or distance brackets, MARINA ferry tariffs, and municipal LGU/TODA tricycle ordinances.
- [ ] **`assets/data/travel_time_rules.json`** — **11 / 11 rules are sampled**
  - Flat placeholder `avg_speed_kmh` values (`source: "sample"`) for all 11 modes (`15`–`40 km/h`).
  - Missing: empirically verified average operating speeds / headway allowances per corridor or mode.
- [ ] **`assets/data/fare_history.json`** — **2 / 2 records are sampled placeholders**
  - Only `sample_history_1` (`jeepney` `9.0 -> 10.0`) and `sample_history_2` (`tricycle` `25.0`), both `"source": "sample"`.
  - Missing: real LTFRB / DOTr / LGU fare adjustment orders and effective dates (and entries for bus, rail, ferry, share taxi, etc.).
- [ ] **`assets/data/tricycle_zones.json`** — **1 / 1 record is a sampled placeholder**
  - Only `sample_zone_1` (`Sample Tricycle Zone 1`, `"source": "sample"`), kept to satisfy repository validation while Tricycle Areas UI has been removed.

---

## 3. Missing / Incomplete Data

- [ ] **Point-to-point Fixed Fares (`assets/data/fixed_fares.json`) — 0 records (completely missing)**
  - Empty array `[]`. Missing flat/station-based fares (e.g., LRT-1/LRT-2/MRT-3 station pairs, P2P buses, ferry port-to-port tariffs, fixed provincial jeep/van/tricycle routes).
- [ ] **Intermediate Named Stops (`assets/data/route_stops.json`) — Dynamic Jeepney/Bus Stops OK; Specific Hubs Optional**
  - Total `3,478` stop rows across `1,670` routes (`min=1`, `max=18` stops):
    - **18** routes have **3 or more** named stops.
    - **1,625** routes only have **2 endpoint stops** (origin & destination inferred from GPX track ends).
    - **27** routes have **only 1 stop**.
  - **Note:** Because Philippine jeepneys and buses pick up and drop off passengers dynamically anywhere along roads (`route_geometries.json` preserves full road tracks for all **1,670** routes), missing intermediate stops on jeepney/bus corridors are **expected and acceptable**; only specific terminals, hubs, and key landmarks need explicit stops.
- [ ] **Tricycle Zone-to-Place Mappings (`assets/data/tricycle_zone_places.json`) — 0 records**
  - Empty array `[]` (no TODA service zones mapped to places; Tricycle Areas directory/map pill has been removed from UI, leaving only `tricycle` GPX routes and distance-based fare matrix).
- [ ] **Local Road-Snapped / Verified Rural Coverage**
  - `tricycle` (**2** routes), `motorboat` (**1** route), `van` (**1** route), and `subway` (**2** routes) currently have very sparse GPX coverage nationwide.
  - Most municipalities outside Lipa City / Metro Manila lack local jeepney, tricycle TODA, and pumpboat GPX tracks.
