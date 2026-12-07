<div align="center">

# 🚌 SakaySaan

### Your commute guide for the Philippines

Jeepney · Bus · UV Express · Rail · Ferry · Tricycle · and more, from **Batanes to Tawi-Tawi**.

<br>

![Platform](https://img.shields.io/badge/platform-Android-3DDC84?logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-Dart-02569B?logo=flutter&logoColor=white)
![App](https://img.shields.io/badge/app-v1.1.0%2B2-blue)
![Dataset](https://img.shields.io/badge/dataset-v1.1.3-success)
![Routes](https://img.shields.io/badge/routes-3%2C773-orange)
![Verified](https://img.shields.io/badge/last%20verified-2026--12--07-lightgrey)

[**Overview**](#-overview) ·
[**By the numbers**](#-by-the-numbers) ·
[**Features**](#-features) ·
[**Architecture**](#-stack--architecture) ·
[**Getting started**](#-getting-started) ·
[**Data integrity**](#-data-integrity-policy)

</div>

---

## 📖 Overview

SakaySaan is an **Android-first Flutter (Dart)** commute guide. It ships **3,773 road-snapped & GPX-backed routes** (combining GPX corridors with 2020–2026 LTFRB Memorandum Circulars) inside the app, so riders can:

- 🔍 Find jeepney, bus, UV Express, rail, ferry, tricycle, and other public-transport paths
- 💸 Estimate fares and travel times
- 🗺️ Build multi-stop trips on a map
- 🤖 Ask **SakaySaan AI** to plan a commute

Everything runs on locally verified JSON imported into SQLite, with _optional_ online geocoding, road snapping, and Gemini.

|                     |                                             |
| :------------------ | :------------------------------------------ |
| **App version**     | `1.1.0+2`                                   |
| **Dataset version** | `1.1.3` (read from `assets/data/meta.json`) |
| **Last verified**   | `2026-12-07`                                |

---

## 📊 By the numbers

Bundled offline in the app. No account and no live GTFS feed required.

|                    Stat | What it covers                                                   |
| ----------------------: | :--------------------------------------------------------------- |
|               **3,773** | road-snapped & GPX routes across **11** vehicle types            |
|              **10,046** | geocoded landmarks, terminals, and waypoints                     |
|              **28,707** | ordered stops, stations, and ports                               |
|                  **20** | fare matrices (**9** official LTFRB, **11** estimated fallbacks) |
| **Batanes → Tawi-Tawi** | nationwide bounding box (`4.54°–22.67°N`, `114.31°–126.73°E`)    |

### Routes by mode

| Mode                       |    Routes | Share                        |
| :------------------------- | --------: | :--------------------------- |
| 🚌 Bus                     | **1,661** | `█████████░░░░░░░░░░░` 44.0% |
| 🚐 Jeepney                 | **1,631** | `█████████░░░░░░░░░░░` 43.2% |
| 🚖 Share taxi / UV Express |   **323** | `██░░░░░░░░░░░░░░░░░░` 8.6%  |
| ⛴️ Ferry                   |   **107** | `█░░░░░░░░░░░░░░░░░░░` 2.8%  |
| 🚆 Railway                 |    **29** | `░░░░░░░░░░░░░░░░░░░░` 0.8%  |
| 🚂 Train                   |    **10** | `░░░░░░░░░░░░░░░░░░░░` 0.3%  |
| 🚈 Light rail              |     **6** | `░░░░░░░░░░░░░░░░░░░░` 0.2%  |
| 🚇 Subway                  |     **2** | `░░░░░░░░░░░░░░░░░░░░` <0.1% |
| 🛺 Tricycle                |     **2** | `░░░░░░░░░░░░░░░░░░░░` <0.1% |
| 🚤 Motorboat               |     **1** | `░░░░░░░░░░░░░░░░░░░░` <0.1% |
| 🚐 Van                     |     **1** | `░░░░░░░░░░░░░░░░░░░░` <0.1% |
| **Total**                  | **3,773** |                              |

---

## ✨ Features

### 🗺️ Explore map

- OpenStreetMap base map (`flutter_map`) with light/dark app chrome and Grift typography
- GPS recenter on launch, plus a **Recenter** control when follow mode is disengaged
- **Live heading** during navigation: GPS course blended with device compass, jitter smoothing, and a weak-GPS banner that keeps the last known position
- **Landmark search** in the top bar: local `places.json` first, then online geocoding when a key and network are available
- **Long-press anywhere** to drop a pin, reverse-geocode a label, and preview travel from the current location
- **Multi-stop trip builder:** add, drag, and snap stops; tap a trip polyline to inspect a leg; fit the camera to the whole trip
- **Viewport-filtered overlays:** only GPX-backed routes that cross the current map view are listed; zoom in (~13.5+) to show nearby place bubbles
- **All Routes** picker with search and 11 mode filters, plus a **Trip (N stops)** pill when a planned trip is active
- **Navigation preview** with estimated fare, time, and distance (road network when online, straight-line fallback offline)
- **Start Navigation** for GPS → pin or a full multi-stop itinerary, including walk vs. ride legs drawn on the map
- **Save the current trip** to Bookmarks by name (unique names; overwrite or keep both)
- **Map & location controls** sheet: location-permission toggle and a simulate-offline mode for testing fallbacks
- Reduce-motion aware page transitions (fade only when system animations are disabled)

### 🚍 Eleven transport modes

Jeepney, bus, ferry, light rail, motorboat, railway, share taxi (UV Express), subway, train, tricycle, and van.

> [!NOTE]
> **Jeepney** uses flexible-route boarding along the road corridor (hail or alight anywhere the jeepney passes). All other modes are **stop-based**: stations, terminals, ports, or defined stops.

Each mode has its own vehicle logo, color, and directory title in **Settings → Vehicle Routes**, with nationwide search and one-tap **Show on Map** from route cards or route details.

### 🔖 Bookmarks

- Save **destinations** (places), **transit routes**, and **named multi-stop trips**
- Filter chips: **All**, **Destinations**, **Routes**
- Empty state that jumps back to Explore search
- Saved trips persist in SQLite (`saved_trips`)

### 🤖 SakaySaan AI

Opened from the Explore **Ask SakaySaan AI** button. Powered by Gemini; requires `GEMINI_API_KEY` and internet.

- Chat with formatted replies and source citations
- **Tools:** `get_user_location`, `search_place`, `plan_trip` (up to five ranked options), `load_trip_on_map`
- Applies **Settings → Personal profile** automatically: PWD/Senior/Student discount, max budget, preferred vehicles, money vs. speed, walking threshold
- Loads a chosen option into the Explore trip builder so you can edit stops, bookmark, or navigate
- Clear offline and missing-key messages when Gemini cannot run

### 💰 Fare estimator

Found at **Settings → Personal → Fare Estimator**.

- Origin and destination place pickers (viewport-biased when many places exist), with swap
- All 11 modes, plus **service class** where multiple matrices exist (e.g. Traditional vs. Modern Jeepney; provincial / city / P2P bus)
- Regular vs. discounted passenger type
- **Official**, **Operator**, and **Estimated** confidence badges
- Distance-based and flat rules, point-to-point **fixed fares** when present (these win over rules), fare ranges, and a 20% discount when configured
- Travel-time estimate from `travel_time_rules.json` average speeds
- Rail notice when a station-to-station matrix is not populated yet

### 🧭 Vehicle routes & route details

- **Settings → Vehicle Routes:** counts of routes in the current map view, per mode
- Searchable, viewport-filtered route lists
- **Route detail:** origin, destination, notes, ordered stops, metadata footer, and a sample-data banner when needed
- **Tricycle TODA / zone browser** and zone detail (places in a zone) when `tricycle_zones.json` has records

### 🔔 Fare alerts & history

Found at **Settings → Notification**.

- Newest-first official fare-history cards (`fare_history.json`)
- Subscribe/unsubscribe toggle (in-app stub until Firebase Cloud Messaging arrives in a later phase)

### ⚙️ Settings, accessibility & help

| Section                           | What you get                                                                                                                                                                 |
| :-------------------------------- | :--------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Personal**                      | PWD/Senior/Student fare (20%), max trip budget (presets or custom PHP), preferred transport chips, money vs. speed slider, walking threshold (0.2–3.0 km with presets)       |
| **Accessibility**                 | System, light, or dark theme                                                                                                                                                 |
| **Language**                      | English (default)                                                                                                                                                            |
| **About SakaySaan / Data Status** | App version, dataset version, geographic bounds, sample vs. production state, active commute profile, routes-by-mode counts, per-table record counts, oldest `last_verified` |
| **Help**                          | Pin/search, jeepney vs. stop-based boarding, viewport lists, personalization, fare confidence, offline vs. online                                                            |

A visible **Sample data - not real** banner appears on any screen showing placeholder rows.

### 🧮 Trip planning & distance (engine)

- Local routing engine ranks options by **cheapest**, **fastest**, or **balanced** (from the money/speed slider), with transfer and walking caps
- OpenRouteService driving-car snapping and geocoding when `ORS_API_KEY` is set; otherwise Haversine / straight-line
- SQLite distance cache, so repeated origin–destination pairs skip the network

> [!TIP]
> **Offline:** bundled routes, places, GPX tracks, bookmarks, and fare math all keep working. Only live snapping, geocoding, and AI need a connection.

### 🔄 Data pipeline

- Bundled JSON in `assets/data/` is imported into SQLite on first launch and whenever `data_version` changes
- `route_geometries.json` keeps full road-following GPX polylines for map drawing (not copied into every SQL route row)
- `dart run tool/validate_data.dart` validates the data (add `--release` to forbid `"is_sample": true`)
- Missing fields render as **No data yet**; release builds refuse sample rows

---

## 🏗️ Stack & Architecture

| Layer                | Technology                                                            |
| :------------------- | :-------------------------------------------------------------------- |
| **Framework**        | Flutter + Dart (null-safe), Material 3, Grift font, light & dark mode |
| **State management** | `flutter_riverpod`                                                    |
| **Maps**             | `flutter_map` + `latlong2` (OSM tiles)                                |
| **Local database**   | `sqflite` (SQLite with `PRAGMA foreign_keys = ON`)                    |
| **Network**          | `http` for OpenRouteService and Gemini                                |

### Folder layout

```text
.
├── lib/
│   ├── core/          # theme, string helpers, shared widgets
│   │                  # (SampleDataBanner, MetadataFooter, vehicle logos), Riverpod providers
│   ├── data/          # AppDatabase (SQLite schema), JsonDataLoader, SqliteTransitRepository,
│   │                  # ORS distance/geocoding, Gemini assistant, GPX geometry store,
│   │                  # saved-trip and distance-cache stores
│   ├── domain/        # models, DataValidator, FareCalculator, TripPlannerService,
│   │                  # distance/location/assistant/notification interfaces
│   └── features/
│       ├── explore/
│       ├── bookmarks/
│       ├── routes/
│       ├── tricycle_areas/
│       ├── fare_estimator/
│       ├── assistant/
│       ├── alerts/
│       └── settings/  # Personal, Data Status, Help
├── assets/data/       # bundled JSON (+ route_geometries.json polylines)
├── tool/
│   └── validate_data.dart   # standalone data validator CLI
└── .env.example.json  # ORS_API_KEY, GEMINI_API_KEY, GEMINI_MODEL
```

---

## 🚀 Getting started

### 1. Install dependencies

```bash
flutter pub get
```

### 2. Validate data files

```bash
dart run tool/validate_data.dart
```

Check release readiness (fails if any record has `"is_sample": true`):

```bash
dart run tool/validate_data.dart --release
```

### 3. Run static analysis

```bash
flutter analyze
```

### 4. Run unit & widget tests

Includes validator checks.

```bash
flutter test
```

### 5. Run on the Android emulator

Launch `Medium_Phone_API_37.0` (if it is not already running), then run the app on it or on any connected device:

```powershell
flutter emulators --launch Medium_Phone_API_37.0
flutter run -d emulator-5554
flutter run -d emulator-5554 --dart-define-from-file=.env.json
```

<details>
<summary><b>Emulator won't launch?</b></summary>

<br>

If `flutter emulators --launch` fails with exit code 1 due to a saved snapshot, start it without the snapshot first, then run `flutter run -d emulator-5554`:

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -avd Medium_Phone_API_37.0 -no-snapshot-load
```

</details>

### 6. Add API keys _(optional)_

Copy `.env.example.json` to `.env.json` and set:

| Key                               | Powers                    |
| :-------------------------------- | :------------------------ |
| `ORS_API_KEY`                     | Road snapping & geocoding |
| `GEMINI_API_KEY` / `GEMINI_MODEL` | SakaySaan AI              |

> [!NOTE]
> Keys are optional for running the app, but required for online features. The app still runs fully offline without them.

### 7. Build a release APK

With your `.env.json` API keys:

```powershell
flutter build apk --release --dart-define-from-file=.env.json
```

The APK is written to `build\app\outputs\flutter-apk\app-release.apk`.

---

## 🛠️ Data & Route Tooling

- **Interactive Route & Waypoint Editor (`tool/route_editor.py`)**: Local web GUI (`python tool/route_editor.py`) with an interactive Leaflet map to edit route metadata, drag/add/reorder stops, fix misplaced places (propagating to affected route stops), re-snap road polylines via OSRM, bump `data_version`, and run release validation.
- **LTFRB Circular Ingestion (`tool/ingest_ltfrb_mc.py`)**: Parses LTFRB Memorandum Circular PDFs/CSVs, geocodes endpoints/waypoints (`ArcGIS → Photon → ORS Pelias → Nominatim`), snaps corridors via OSRM/Valhalla, and merges validated records into `assets/data/`.

---

## 🛡️ Data Integrity Policy

1. All transit data comes **strictly** from `assets/data/*.json`.
2. Missing or null fields are shown as **`No data yet`**.
3. Every sample placeholder record is marked `"is_sample": true`, which triggers a visible **`Sample data - not real`** banner in the UI and causes release builds (and `--release` validation) to fail.

> [!IMPORTANT]
> Whenever you update the JSON files, **bump `data_version`** in `assets/data/meta.json` so the app re-imports all tables atomically on next launch.
