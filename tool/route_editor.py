#!/usr/bin/env python3
"""
SakaySaan Local Route & Waypoint Editor GUI.

Launches a local HTTP server with an interactive Leaflet.js map UI for editing
routes (`jeepney_routes.json`), ordered stops (`route_stops.json`), road
geometries (`route_geometries.json`), places (`places.json`), and metadata
(`meta.json`).

Features:
- Search and inspect any route across all modes, drag stop markers on the map,
  add/reorder/delete stops, edit metadata, and re-snap road polylines via OSRM.
- Search and fix shared places (e.g. moving "Mauban, Quezon" off Cagbalete
  Island back to Mauban town proper), optionally propagating the coordinate fix
  across all matching route stops and re-snapping affected routes.
- Interactive geocode lookup (Photon -> Nominatim) to jump to or snap locations.
- Bump `meta.json` data_version (so Flutter re-imports SQLite on next launch)
  and run `dart run tool/validate_data.dart --release` directly from the UI.

Usage:
    python tool/route_editor.py
    python tool/route_editor.py --port 8765 --no-browser
"""

from __future__ import annotations

import argparse
from datetime import date
import http.server
import json
import os
from pathlib import Path
import re
import socketserver
import subprocess
import sys
import threading
import urllib.error
import urllib.parse
import urllib.request
import webbrowser

ROOT_DIR = Path(__file__).resolve().parent.parent
DEFAULT_DATA_DIR = ROOT_DIR / "assets" / "data"

TRANSPORT_MODES = [
    {"value": "jeepney", "label": "Jeepney", "color": "#1E66F5"},
    {"value": "modern_jeepney", "label": "Modern Jeepney", "color": "#0EA5E9"},
    {"value": "bus", "label": "Bus", "color": "#E64553"},
    {"value": "p2p_bus", "label": "P2P Bus", "color": "#D97706"},
    {"value": "uv_express", "label": "UV Express", "color": "#7C3AED"},
    {"value": "tricycle", "label": "Tricycle", "color": "#16A34A"},
    {"value": "train_lrt1", "label": "LRT-1", "color": "#EAB308"},
    {"value": "train_lrt2", "label": "LRT-2", "color": "#9333EA"},
    {"value": "train_mrt3", "label": "MRT-3", "color": "#2563EB"},
    {"value": "train_pnr", "label": "PNR", "color": "#EA580C"},
    {"value": "ferry", "label": "Ferry", "color": "#0891B2"},
]

DEFAULT_SOURCE = "OpenStreetMap"
USER_AGENT = "SakaySaanRouteEditor/1.0 (+local)"


def atomic_write_json(path: Path, payload: object, compact: bool = False) -> None:
    """Writes JSON atomically via a temporary sibling file."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with tmp.open("w", encoding="utf-8", newline="\n") as f:
        if compact:
            json.dump(payload, f, ensure_ascii=False, separators=(",", ":"))
        else:
            json.dump(payload, f, ensure_ascii=False, indent=2)
            f.write("\n")
    os.replace(tmp, path)


def normalize_segments(raw_geom: object) -> list[list[list[float]]]:
    """Normalizes single or multi-segment polylines into List[List[[lat, lng]]]."""
    if not isinstance(raw_geom, list) or not raw_geom:
        return []
    first = raw_geom[0]
    if isinstance(first, list) and first and isinstance(first[0], list):
        segs: list[list[list[float]]] = []
        for seg in raw_geom:
            if not isinstance(seg, list):
                continue
            pts = [
                [round(float(pt[0]), 6), round(float(pt[1]), 6)]
                for pt in seg
                if isinstance(pt, list)
                and len(pt) >= 2
                and isinstance(pt[0], (int, float))
                and isinstance(pt[1], (int, float))
            ]
            if len(pts) >= 2:
                segs.append(pts)
        return segs
    pts = [
        [round(float(pt[0]), 6), round(float(pt[1]), 6)]
        for pt in raw_geom
        if isinstance(pt, list)
        and len(pt) >= 2
        and isinstance(pt[0], (int, float))
        and isinstance(pt[1], (int, float))
    ]
    return [pts] if len(pts) >= 2 else []


def compute_route_bbox(
    stops: list[dict],
    segments: list[list[list[float]]],
) -> tuple[float | None, float | None, float | None, float | None]:
    """Computes min_lat, max_lat, min_lng, max_lng from geometry and stop points."""
    lats: list[float] = []
    lngs: list[float] = []
    for seg in segments:
        for pt in seg:
            lats.append(float(pt[0]))
            lngs.append(float(pt[1]))
    for stop in stops:
        lat = stop.get("latitude")
        lng = stop.get("longitude")
        if isinstance(lat, (int, float)) and isinstance(lng, (int, float)):
            lats.append(float(lat))
            lngs.append(float(lng))
    if not lats or not lngs:
        return None, None, None, None
    return (
        round(min(lats), 6),
        round(max(lats), 6),
        round(min(lngs), 6),
        round(max(lngs), 6),
    )


def bump_patch_version(version: str) -> str:
    """Increments semantic patch version (e.g. 1.1.3 -> 1.1.4)."""
    parts = [p for p in version.strip().split(".") if p]
    if len(parts) == 3 and all(p.isdigit() for p in parts):
        return f"{parts[0]}.{parts[1]}.{int(parts[2]) + 1}"
    m = re.search(r"(\d+)$", version.strip())
    if m:
        prefix = version[: m.start()]
        return f"{prefix}{int(m.group(1)) + 1}"
    return "1.1.4"


def _load_ors_api_key() -> str:
    env_key = os.environ.get("ORS_API_KEY", "").strip()
    if env_key:
        return env_key
    env_file = ROOT_DIR / ".env.json"
    if env_file.exists():
        try:
            data = json.loads(env_file.read_text(encoding="utf-8"))
            return str(data.get("ORS_API_KEY", "")).strip()
        except Exception:
            return ""
    return ""


def _osrm_snap_with_base(
    points: list[tuple[float, float]],
    base_url: str,
) -> list[list[float]]:
    all_pts: list[list[float]] = []
    chunk_size = 60
    idx = 0
    while idx < len(points) - 1:
        end = min(len(points), idx + chunk_size)
        chunk = points[idx:end]
        coord_str = ";".join(f"{lng:.6f},{lat:.6f}" for lat, lng in chunk)
        url = (
            f"{base_url.rstrip('/')}/route/v1/driving/{coord_str}"
            "?overview=full&geometries=geojson"
        )
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=20) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        if data.get("code") != "Ok" or not data.get("routes"):
            raise RuntimeError(
                f"OSRM failed ({data.get('code', 'unknown')}): {data.get('message', '')}"
            )
        coords = data["routes"][0]["geometry"]["coordinates"]
        converted = [[round(float(c[1]), 6), round(float(c[0]), 6)] for c in coords]
        if all_pts and converted and all_pts[-1] == converted[0]:
            converted = converted[1:]
        all_pts.extend(converted)
        if end == len(points):
            break
        idx = end - 1
    return all_pts


def _ors_snap_points(
    points: list[tuple[float, float]],
    api_key: str,
) -> list[list[float]]:
    all_pts: list[list[float]] = []
    chunk_size = 45
    idx = 0
    while idx < len(points) - 1:
        end = min(len(points), idx + chunk_size)
        chunk = points[idx:end]
        body = json.dumps(
            {"coordinates": [[lng, lat] for lat, lng in chunk]}
        ).encode("utf-8")
        req = urllib.request.Request(
            "https://api.openrouteservice.org/v2/directions/driving-car/geojson",
            data=body,
            method="POST",
            headers={
                "Authorization": api_key,
                "Content-Type": "application/json",
                "User-Agent": USER_AGENT,
            },
        )
        with urllib.request.urlopen(req, timeout=25) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        features = data.get("features") or []
        if not features:
            raise RuntimeError("ORS returned no route features.")
        coords = (features[0].get("geometry") or {}).get("coordinates") or []
        converted = [[round(float(c[1]), 6), round(float(c[0]), 6)] for c in coords]
        if all_pts and converted and all_pts[-1] == converted[0]:
            converted = converted[1:]
        all_pts.extend(converted)
        if end == len(points):
            break
        idx = end - 1
    return all_pts


def osrm_snap_points(points: list[tuple[float, float]]) -> list[list[float]]:
    """Snaps ordered (lat, lng) points onto roads via OSRM HTTPS, ORS HTTPS, or OSRM HTTP."""
    if len(points) < 2:
        raise ValueError("At least 2 stop coordinates are required to snap road geometry.")
    errors: list[str] = []
    try:
        return _osrm_snap_with_base(points, "https://router.project-osrm.org")
    except Exception as exc:
        errors.append(f"OSRM HTTPS: {exc}")

    ors_key = _load_ors_api_key()
    if ors_key:
        try:
            return _ors_snap_points(points, ors_key)
        except Exception as exc:
            errors.append(f"ORS HTTPS: {exc}")

    try:
        return _osrm_snap_with_base(points, "http://router.project-osrm.org")
    except Exception as exc:
        errors.append(f"OSRM HTTP: {exc}")

    raise RuntimeError(" | ".join(errors))


def _arcgis_geocode(query: str, limit: int = 6) -> list[dict]:
    params = urllib.parse.urlencode(
        {
            "SingleLine": f"{query}, Philippines"
            if "philippines" not in query.lower()
            else query,
            "countryCode": "PHL",
            "f": "json",
            "maxLocations": str(limit),
            "outFields": "Match_addr,Place_addr,Type",
        }
    )
    req = urllib.request.Request(
        f"https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates?{params}",
        headers={"User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(req, timeout=10) as resp:
        payload = json.loads(resp.read().decode("utf-8"))
    out: list[dict] = []
    for cand in payload.get("candidates", []):
        loc = cand.get("location") or {}
        lat = loc.get("y")
        lng = loc.get("x")
        if not isinstance(lat, (int, float)) or not isinstance(lng, (int, float)):
            continue
        if not (4.0 <= lat <= 22.0 and 114.0 <= lng <= 128.0):
            continue
        out.append(
            {
                "label": str(cand.get("address") or query),
                "lat": round(float(lat), 6),
                "lng": round(float(lng), 6),
                "provider": "ArcGIS",
            }
        )
    return out


def _photon_geocode(query: str, limit: int = 6) -> list[dict]:
    params = urllib.parse.urlencode(
        {
            "q": f"{query}, Philippines" if "philippines" not in query.lower() else query,
            "limit": str(limit),
            "lat": "12.8797",
            "lon": "121.7740",
        }
    )
    req = urllib.request.Request(
        f"https://photon.komoot.io/api/?{params}",
        headers={"User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(req, timeout=10) as resp:
        payload = json.loads(resp.read().decode("utf-8"))
    out: list[dict] = []
    for feat in payload.get("features", []):
        geom = feat.get("geometry") or {}
        coords = geom.get("coordinates") or []
        props = feat.get("properties") or {}
        if len(coords) >= 2:
            lng, lat = float(coords[0]), float(coords[1])
            if not (4.0 <= lat <= 22.0 and 114.0 <= lng <= 128.0):
                continue
            parts = [
                props.get("name"),
                props.get("city") or props.get("town") or props.get("municipality"),
                props.get("state") or props.get("county"),
            ]
            label = ", ".join(dict.fromkeys(str(p) for p in parts if p))
            out.append(
                {
                    "label": label or query,
                    "lat": round(lat, 6),
                    "lng": round(lng, 6),
                    "provider": "Photon",
                }
            )
    return out


def _nominatim_geocode(query: str, limit: int = 6) -> list[dict]:
    params = urllib.parse.urlencode(
        {
            "q": query,
            "countrycodes": "ph",
            "format": "jsonv2",
            "limit": str(limit),
        }
    )
    req = urllib.request.Request(
        f"https://nominatim.openstreetmap.org/search?{params}",
        headers={"User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(req, timeout=10) as resp:
        items = json.loads(resp.read().decode("utf-8"))
    out: list[dict] = []
    for item in items:
        lat = float(item["lat"])
        lng = float(item["lon"])
        out.append(
            {
                "label": item.get("display_name", query),
                "lat": round(lat, 6),
                "lng": round(lng, 6),
                "provider": "Nominatim",
            }
        )
    return out


def geocode_query(query: str, limit: int = 12) -> list[dict]:
    """Queries ArcGIS, Photon, and Nominatim and returns deduplicated PH candidates."""
    q = query.strip()
    if not q:
        return []
    combined: list[dict] = []
    for fn in (_arcgis_geocode, _photon_geocode, _nominatim_geocode):
        try:
            combined.extend(fn(q, limit=5))
        except Exception:
            pass

    deduped: list[dict] = []
    for item in combined:
        too_close = any(
            abs(existing["lat"] - item["lat"]) < 0.001
            and abs(existing["lng"] - item["lng"]) < 0.001
            for existing in deduped
        )
        if not too_close:
            deduped.append(item)
        if len(deduped) >= limit:
            break
    return deduped


class DatasetStore:
    """Thread-safe in-memory + JSON persistence store for `assets/data`."""

    def __init__(self, data_dir: Path) -> None:
        self.data_dir = Path(data_dir)
        self.lock = threading.RLock()
        self.meta: dict = {}
        self.places: list[dict] = []
        self.routes: list[dict] = []
        self.stops: list[dict] = []
        self.geometries: dict = {}
        self.reload()

    def reload(self) -> None:
        with self.lock:
            self.meta = self._read_json("meta.json", {})
            self.places = self._read_json("places.json", [])
            self.routes = self._read_json("jeepney_routes.json", [])
            self.stops = self._read_json("route_stops.json", [])
            self.geometries = self._read_json("route_geometries.json", {})

    def _read_json(self, filename: str, default: object) -> object:
        path = self.data_dir / filename
        if not path.exists():
            return default
        with path.open("r", encoding="utf-8") as f:
            return json.load(f)

    def _refresh_meta_bbox(self) -> None:
        lats: list[float] = []
        lngs: list[float] = []
        for p in self.places:
            lat, lng = p.get("latitude"), p.get("longitude")
            if isinstance(lat, (int, float)) and isinstance(lng, (int, float)):
                lats.append(float(lat))
                lngs.append(float(lng))
        for r in self.routes:
            for k_lat in ("min_lat", "max_lat"):
                v = r.get(k_lat)
                if isinstance(v, (int, float)):
                    lats.append(float(v))
            for k_lng in ("min_lng", "max_lng"):
                v = r.get(k_lng)
                if isinstance(v, (int, float)):
                    lngs.append(float(v))
        if lats and lngs:
            self.meta["bounding_box"] = {
                "min_lat": round(min(lats), 4),
                "max_lat": round(max(lats), 4),
                "min_lng": round(min(lngs), 4),
                "max_lng": round(max(lngs), 4),
            }
        self.meta["last_verified"] = date.today().isoformat()

    @staticmethod
    def _matches_source(source_val: str, source_filter: str) -> bool:
        sf = source_filter.strip()
        if not sf:
            return True
        sv = (source_val or "").strip()
        if sf == "__LTFRB__":
            return "ltfrb" in sv.lower()
        if sf == "__OSM__":
            return "openstreetmap" in sv.lower() or sv.lower() == "osm"
        return sv.lower() == sf.lower()

    def get_sources(self) -> dict:
        with self.lock:
            route_counts: dict[str, int] = {}
            place_counts: dict[str, int] = {}
            ltfrb_routes = 0
            osm_routes = 0
            ltfrb_places = 0
            osm_places = 0
            for r in self.routes:
                src = str(r.get("source") or "").strip()
                route_counts[src] = route_counts.get(src, 0) + 1
                if "ltfrb" in src.lower():
                    ltfrb_routes += 1
                elif "openstreetmap" in src.lower():
                    osm_routes += 1
            for p in self.places:
                src = str(p.get("source") or "").strip()
                place_counts[src] = place_counts.get(src, 0) + 1
                if "ltfrb" in src.lower():
                    ltfrb_places += 1
                elif "openstreetmap" in src.lower():
                    osm_places += 1

            all_sources = sorted(
                set(route_counts) | set(place_counts),
                key=lambda s: (-(route_counts.get(s, 0) + place_counts.get(s, 0)), s),
            )
            return {
                "groups": [
                    {
                        "value": "__LTFRB__",
                        "label": f"LTFRB (All) — {ltfrb_routes} routes, {ltfrb_places} places",
                    },
                    {
                        "value": "__OSM__",
                        "label": f"OpenStreetMap (OSM) — {osm_routes} routes, {osm_places} places",
                    },
                ],
                "specific": [
                    {
                        "value": s,
                        "label": f"{s} ({route_counts.get(s, 0)}r / {place_counts.get(s, 0)}p)",
                    }
                    for s in all_sources[:40]
                    if s
                ],
            }

    def search_routes(
        self,
        query: str = "",
        mode: str = "",
        source: str = "",
        limit: int = 80,
        offset: int = 0,
    ) -> dict:
        with self.lock:
            q = query.strip().lower()
            m = mode.strip().lower()
            stop_counts: dict[str, int] = {}
            for s in self.stops:
                rid = s.get("route_id", "")
                stop_counts[rid] = stop_counts.get(rid, 0) + 1

            matched: list[dict] = []
            for r in self.routes:
                if m and r.get("mode", "") != m:
                    continue
                if not self._matches_source(str(r.get("source", "")), source):
                    continue
                if q:
                    hay = " ".join(
                        [
                            str(r.get("id", "")),
                            str(r.get("code", "")),
                            str(r.get("name", "")),
                            str(r.get("origin", "")),
                            str(r.get("destination", "")),
                            str(r.get("source", "")),
                        ]
                    ).lower()
                    if q not in hay:
                        continue
                item = dict(r)
                item["stop_count"] = stop_counts.get(r["id"], 0)
                item["has_geometry"] = bool(self.geometries.get(r["id"]))
                matched.append(item)

            matched.sort(key=lambda x: (str(x.get("code", "")), str(x.get("name", ""))))
            total = len(matched)
            sliced = matched[offset : offset + limit]
            return {"total": total, "routes": sliced}

    def get_route_detail(self, route_id: str) -> dict | None:
        with self.lock:
            route = next((r for r in self.routes if r.get("id") == route_id), None)
            if route is None:
                return None
            stops = [
                dict(s) for s in self.stops if s.get("route_id") == route_id
            ]
            stops.sort(key=lambda s: int(s.get("stop_order", 0)))
            raw_geom = self.geometries.get(route_id)
            segments = normalize_segments(raw_geom)
            return {
                "route": dict(route),
                "stops": stops,
                "segments": segments,
            }

    def save_route(self, payload: dict) -> dict:
        with self.lock:
            route_in = payload.get("route") or {}
            route_id = str(route_in.get("id", "")).strip()
            if not route_id:
                raise ValueError("Route id is required.")
            for required_key in ("mode", "code", "name", "origin", "destination"):
                if not str(route_in.get(required_key, "")).strip():
                    raise ValueError(f"Route '{required_key}' cannot be empty.")

            stops_in = payload.get("stops")
            if not isinstance(stops_in, list):
                raise ValueError("'stops' must be a list.")
            segments_in = payload.get("segments")
            segments = normalize_segments(segments_in) if segments_in is not None else []

            today = date.today().isoformat()
            clean_stops: list[dict] = []
            for idx, st in enumerate(stops_in, start=1):
                stop_name = str(st.get("stop_name", "")).strip()
                if not stop_name:
                    raise ValueError(f"Stop #{idx} must have a non-empty stop_name.")
                lat = st.get("latitude")
                lng = st.get("longitude")
                lat_val = round(float(lat), 6) if lat is not None and lat != "" else None
                lng_val = round(float(lng), 6) if lng is not None and lng != "" else None
                stop_id = str(st.get("id", "")).strip() or f"stop_{route_id}_{idx}"
                clean_stops.append(
                    {
                        "id": stop_id,
                        "route_id": route_id,
                        "stop_order": idx,
                        "stop_name": stop_name,
                        "latitude": lat_val,
                        "longitude": lng_val,
                        "source": str(st.get("source") or route_in.get("source") or DEFAULT_SOURCE),
                        "last_verified": str(st.get("last_verified") or today),
                        "is_sample": bool(st.get("is_sample", False)),
                    }
                )

            # Ensure unique stop ids within file
            used_stop_ids = {
                s["id"] for s in self.stops if s.get("route_id") != route_id
            }
            for st in clean_stops:
                if st["id"] in used_stop_ids:
                    suffix = st["stop_order"]
                    candidate = f"stop_{route_id}_{suffix}"
                    while candidate in used_stop_ids:
                        suffix += 1
                        candidate = f"stop_{route_id}_{suffix}"
                    st["id"] = candidate
                used_stop_ids.add(st["id"])

            min_lat, max_lat, min_lng, max_lng = compute_route_bbox(clean_stops, segments)
            clean_route = {
                "id": route_id,
                "mode": str(route_in["mode"]).strip(),
                "code": str(route_in["code"]).strip(),
                "name": str(route_in["name"]).strip(),
                "origin": str(route_in["origin"]).strip(),
                "destination": str(route_in["destination"]).strip(),
                "min_lat": min_lat,
                "max_lat": max_lat,
                "min_lng": min_lng,
                "max_lng": max_lng,
                "notes": (str(route_in["notes"]).strip() or None)
                if route_in.get("notes") is not None
                else None,
                "source": str(route_in.get("source") or DEFAULT_SOURCE).strip(),
                "last_verified": today,
                "is_sample": bool(route_in.get("is_sample", False)),
            }

            existing_idx = next(
                (i for i, r in enumerate(self.routes) if r.get("id") == route_id),
                None,
            )
            if existing_idx is None:
                self.routes.append(clean_route)
            else:
                self.routes[existing_idx] = clean_route

            self.stops = [s for s in self.stops if s.get("route_id") != route_id]
            self.stops.extend(clean_stops)

            if segments:
                self.geometries[route_id] = (
                    segments[0] if len(segments) == 1 else segments
                )
            elif route_id in self.geometries:
                del self.geometries[route_id]

            synced_places = 0
            if payload.get("sync_places"):
                synced_places = self._sync_stops_to_places_locked(clean_stops, today)

            self._refresh_meta_bbox()
            atomic_write_json(self.data_dir / "jeepney_routes.json", self.routes)
            atomic_write_json(self.data_dir / "route_stops.json", self.stops)
            atomic_write_json(
                self.data_dir / "route_geometries.json", self.geometries, compact=True
            )
            atomic_write_json(self.data_dir / "meta.json", self.meta)
            if synced_places:
                atomic_write_json(self.data_dir / "places.json", self.places)

            return {
                "route": clean_route,
                "stops": clean_stops,
                "segments": segments,
                "synced_places": synced_places,
            }

    def _sync_stops_to_places_locked(self, clean_stops: list[dict], today: str) -> int:
        place_by_name = {
            str(p.get("name", "")).strip().lower(): p for p in self.places
        }
        updated = 0
        for st in clean_stops:
            if st["latitude"] is None or st["longitude"] is None:
                continue
            p = place_by_name.get(st["stop_name"].strip().lower())
            if p is not None:
                if (
                    p.get("latitude") != st["latitude"]
                    or p.get("longitude") != st["longitude"]
                ):
                    p["latitude"] = st["latitude"]
                    p["longitude"] = st["longitude"]
                    p["last_verified"] = today
                    updated += 1
        return updated

    def delete_route(self, route_id: str) -> dict:
        with self.lock:
            before = len(self.routes)
            self.routes = [r for r in self.routes if r.get("id") != route_id]
            if len(self.routes) == before:
                raise ValueError(f"Route '{route_id}' not found.")
            self.stops = [s for s in self.stops if s.get("route_id") != route_id]
            self.geometries.pop(route_id, None)
            self._refresh_meta_bbox()
            atomic_write_json(self.data_dir / "jeepney_routes.json", self.routes)
            atomic_write_json(self.data_dir / "route_stops.json", self.stops)
            atomic_write_json(
                self.data_dir / "route_geometries.json", self.geometries, compact=True
            )
            atomic_write_json(self.data_dir / "meta.json", self.meta)
            return {"deleted": route_id}

    def search_places(
        self,
        query: str = "",
        source: str = "",
        sort_by: str = "most_routes",
        limit: int = 80,
        offset: int = 0,
    ) -> dict:
        with self.lock:
            q = query.strip().lower()
            stop_route_map: dict[str, set[str]] = {}
            for s in self.stops:
                sname = str(s.get("stop_name", "")).strip().lower()
                if sname:
                    stop_route_map.setdefault(sname, set()).add(s.get("route_id", ""))

            matched: list[dict] = []
            for p in self.places:
                if not self._matches_source(str(p.get("source", "")), source):
                    continue
                if q:
                    hay = " ".join(
                        [
                            str(p.get("id", "")),
                            str(p.get("name", "")),
                            str(p.get("category", "")),
                            str(p.get("source", "")),
                        ]
                    ).lower()
                    if q not in hay:
                        continue
                item = dict(p)
                key = str(p.get("name", "")).strip().lower()
                item["affected_route_count"] = len(stop_route_map.get(key, ()))
                matched.append(item)

            if sort_by == "most_routes":
                matched.sort(
                    key=lambda x: (-x["affected_route_count"], str(x.get("name", "")))
                )
            else:
                matched.sort(key=lambda x: str(x.get("name", "")))
            total = len(matched)
            return {"total": total, "places": matched[offset : offset + limit]}

    def get_place_detail(self, place_id: str) -> dict | None:
        with self.lock:
            place = next((p for p in self.places if p.get("id") == place_id), None)
            if place is None:
                return None
            target_name = str(place.get("name", "")).strip().lower()
            route_by_id = {r["id"]: r for r in self.routes}
            affected: list[dict] = []
            seen_routes: set[str] = set()
            for s in self.stops:
                if str(s.get("stop_name", "")).strip().lower() == target_name:
                    rid = s.get("route_id", "")
                    if rid in route_by_id and rid not in seen_routes:
                        seen_routes.add(rid)
                        r = route_by_id[rid]
                        affected.append(
                            {
                                "id": r["id"],
                                "code": r["code"],
                                "name": r["name"],
                                "mode": r["mode"],
                                "stop_order": s["stop_order"],
                                "stop_lat": s.get("latitude"),
                                "stop_lng": s.get("longitude"),
                            }
                        )
            return {"place": dict(place), "affected_routes": affected}

    def save_place(self, payload: dict) -> dict:
        with self.lock:
            place_in = payload.get("place") or {}
            place_id = str(place_in.get("id", "")).strip()
            name = str(place_in.get("name", "")).strip()
            if not place_id or not name:
                raise ValueError("Place id and name are required.")
            lat = place_in.get("latitude")
            lng = place_in.get("longitude")
            if lat is None or lng is None:
                raise ValueError("Latitude and longitude are required.")
            lat_f = round(float(lat), 6)
            lng_f = round(float(lng), 6)
            today = date.today().isoformat()

            existing = next((p for p in self.places if p.get("id") == place_id), None)
            old_name = str(existing.get("name", name)).strip() if existing else name
            clean_place = {
                "id": place_id,
                "name": name,
                "category": (str(place_in["category"]).strip() or None)
                if place_in.get("category") is not None
                else None,
                "latitude": lat_f,
                "longitude": lng_f,
                "source": str(place_in.get("source") or DEFAULT_SOURCE).strip(),
                "last_verified": today,
                "is_sample": bool(place_in.get("is_sample", False)),
            }

            if existing is None:
                self.places.append(clean_place)
            else:
                existing.update(clean_place)

            propagate = bool(payload.get("propagate_to_stops", True))
            resnap_affected = bool(payload.get("resnap_affected_routes", False))
            updated_stops = 0
            affected_route_ids: list[str] = []
            resnap_errors: list[str] = []

            if propagate:
                match_names = {old_name.lower(), name.lower()}
                seen_rids: set[str] = set()
                for s in self.stops:
                    sname = str(s.get("stop_name", "")).strip().lower()
                    if sname in match_names:
                        s["stop_name"] = name
                        s["latitude"] = lat_f
                        s["longitude"] = lng_f
                        s["last_verified"] = today
                        updated_stops += 1
                        rid = s.get("route_id", "")
                        if rid and rid not in seen_rids:
                            seen_rids.add(rid)
                            affected_route_ids.append(rid)

                route_map = {r["id"]: r for r in self.routes}
                for rid in affected_route_ids:
                    route_stops = sorted(
                        [s for s in self.stops if s.get("route_id") == rid],
                        key=lambda s: int(s.get("stop_order", 0)),
                    )
                    segs = normalize_segments(self.geometries.get(rid))
                    if resnap_affected:
                        pts = [
                            (float(s["latitude"]), float(s["longitude"]))
                            for s in route_stops
                            if isinstance(s.get("latitude"), (int, float))
                            and isinstance(s.get("longitude"), (int, float))
                        ]
                        if len(pts) >= 2:
                            try:
                                snapped = osrm_snap_points(pts)
                                segs = [snapped]
                                self.geometries[rid] = snapped
                            except Exception as exc:
                                resnap_errors.append(f"{rid}: {exc}")
                    r = route_map.get(rid)
                    if r is not None:
                        min_lat, max_lat, min_lng, max_lng = compute_route_bbox(
                            route_stops, segs
                        )
                        r["min_lat"] = min_lat
                        r["max_lat"] = max_lat
                        r["min_lng"] = min_lng
                        r["max_lng"] = max_lng
                        r["last_verified"] = today

            self._refresh_meta_bbox()
            atomic_write_json(self.data_dir / "places.json", self.places)
            if updated_stops:
                atomic_write_json(self.data_dir / "jeepney_routes.json", self.routes)
                atomic_write_json(self.data_dir / "route_stops.json", self.stops)
                if resnap_affected:
                    atomic_write_json(
                        self.data_dir / "route_geometries.json",
                        self.geometries,
                        compact=True,
                    )
            atomic_write_json(self.data_dir / "meta.json", self.meta)

            return {
                "place": clean_place,
                "updated_stops": updated_stops,
                "affected_route_ids": affected_route_ids,
                "resnap_errors": resnap_errors,
            }

    def bump_version(self) -> dict:
        with self.lock:
            old_ver = str(self.meta.get("data_version", "1.1.3"))
            new_ver = bump_patch_version(old_ver)
            self.meta["data_version"] = new_ver
            self.meta["last_verified"] = date.today().isoformat()
            atomic_write_json(self.data_dir / "meta.json", self.meta)
            return {"old_version": old_ver, "data_version": new_ver}

    def validate_dataset(self) -> dict:
        rel_dir = os.path.relpath(self.data_dir, ROOT_DIR)
        cmd = ["dart", "run", "tool/validate_data.dart", "--release", "--dir", rel_dir]
        try:
            proc = subprocess.run(
                cmd,
                cwd=str(ROOT_DIR),
                capture_output=True,
                text=True,
                timeout=90,
            )
            return {
                "ok": proc.returncode == 0,
                "exit_code": proc.returncode,
                "output": (proc.stdout + "\n" + proc.stderr).strip(),
            }
        except Exception as exc:
            return {"ok": False, "exit_code": -1, "output": str(exc)}


EDITOR_HTML = r"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>SakaySaan Route & Waypoint Editor</title>
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<style>
  :root {
    --bg: #0f172a;
    --panel: #111827;
    --card: #1e293b;
    --border: #334155;
    --text: #f8fafc;
    --muted: #94a3b8;
    --accent: #38bdf8;
    --primary: #2563eb;
    --ok: #22c55e;
    --warn: #f59e0b;
    --danger: #ef4444;
  }
  * { box-sizing: border-box; }
  html, body { margin: 0; height: 100%; font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif; background: var(--bg); color: var(--text); }
  .app { display: grid; grid-template-rows: 52px 1fr; height: 100vh; }
  .topbar {
    display: flex; align-items: center; gap: 10px; padding: 0 14px;
    background: var(--panel); border-bottom: 1px solid var(--border);
  }
  .topbar h1 { font-size: 15px; margin: 0; font-weight: 700; white-space: nowrap; }
  .badge { font-size: 12px; padding: 3px 8px; border-radius: 999px; background: var(--card); border: 1px solid var(--border); color: var(--muted); }
  .spacer { flex: 1; }
  .btn {
    border: 1px solid var(--border); background: var(--card); color: var(--text);
    padding: 6px 11px; border-radius: 8px; font-size: 12px; font-weight: 600;
    cursor: pointer; display: inline-flex; align-items: center; gap: 6px;
  }
  .btn:hover { border-color: var(--accent); }
  .btn.primary { background: var(--primary); border-color: var(--primary); color: #fff; }
  .btn.ok { background: #15803d; border-color: #16a34a; color: #fff; }
  .btn.danger { background: #991b1b; border-color: #dc2626; color: #fff; }
  .btn.warn { background: #b45309; border-color: #d97706; color: #fff; }
  .btn:disabled { opacity: 0.5; cursor: not-allowed; }
  .main { display: grid; grid-template-columns: 320px 1fr 390px; min-height: 0; }
  .sidebar, .inspector {
    background: var(--panel); border-right: 1px solid var(--border);
    display: flex; flex-direction: column; min-height: 0;
  }
  .inspector { border-right: none; border-left: 1px solid var(--border); }
  .tabs { display: grid; grid-template-columns: 1fr 1fr; border-bottom: 1px solid var(--border); }
  .tab {
    padding: 10px; text-align: center; font-size: 13px; font-weight: 700;
    cursor: pointer; color: var(--muted); border-bottom: 2px solid transparent;
  }
  .tab.active { color: var(--accent); border-bottom-color: var(--accent); background: rgba(56,189,248,0.06); }
  .searchbox { padding: 10px; border-bottom: 1px solid var(--border); display: flex; flex-direction: column; gap: 8px; }
  input, select, textarea {
    width: 100%; background: var(--bg); color: var(--text); border: 1px solid var(--border);
    border-radius: 8px; padding: 7px 9px; font-size: 13px; outline: none;
  }
  input:focus, select:focus, textarea:focus { border-color: var(--accent); }
  .list { overflow-y: auto; flex: 1; padding: 8px; display: flex; flex-direction: column; gap: 6px; }
  .list-item {
    padding: 9px 10px; border-radius: 9px; background: var(--card);
    border: 1px solid transparent; cursor: pointer;
  }
  .list-item:hover { border-color: var(--border); }
  .list-item.selected { border-color: var(--accent); background: rgba(56,189,248,0.12); }
  .list-title { font-size: 13px; font-weight: 700; display: flex; align-items: center; gap: 6px; }
  .list-sub { font-size: 11px; color: var(--muted); margin-top: 3px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .mode-dot { width: 9px; height: 9px; border-radius: 50%; flex-shrink: 0; }
  .map-wrap { position: relative; min-height: 0; }
  #map { width: 100%; height: 100%; background: #1e293b; }
  .map-overlay {
    position: absolute; top: 10px; left: 54px; right: 12px; z-index: 900;
    display: flex; gap: 8px; flex-wrap: wrap; align-items: flex-start; pointer-events: none;
  }
  .map-card {
    pointer-events: auto; background: rgba(15, 23, 42, 0.94); border: 1px solid var(--border);
    border-radius: 10px; padding: 8px; backdrop-filter: blur(8px);
    box-shadow: 0 8px 24px rgba(0,0,0,0.35);
  }
  .geocode-results {
    margin-top: 6px; max-height: 220px; overflow-y: auto; display: flex; flex-direction: column; gap: 4px;
  }
  .geo-row {
    padding: 6px 8px; border-radius: 6px; background: var(--card); font-size: 12px;
    display: flex; justify-content: space-between; align-items: center; gap: 8px;
  }
  .inspector-body { overflow-y: auto; flex: 1; padding: 12px; display: flex; flex-direction: column; gap: 12px; }
  .field-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
  .field label { display: block; font-size: 11px; color: var(--muted); margin-bottom: 3px; font-weight: 600; }
  .section-hdr { display: flex; align-items: center; justify-content: space-between; gap: 8px; margin-top: 4px; }
  .section-hdr h3 { margin: 0; font-size: 13px; }
  .stop-card {
    background: var(--card); border: 1px solid var(--border); border-radius: 9px; padding: 8px;
    display: flex; flex-direction: column; gap: 6px;
  }
  .stop-card.active { border-color: var(--accent); }
  .stop-top { display: flex; align-items: center; gap: 6px; }
  .stop-num {
    width: 22px; height: 22px; border-radius: 50%; background: var(--primary); color: #fff;
    font-size: 11px; font-weight: 700; display: grid; place-items: center; flex-shrink: 0;
  }
  .stop-actions { display: flex; gap: 4px; flex-wrap: wrap; }
  .mini-btn {
    border: 1px solid var(--border); background: var(--bg); color: var(--text);
    border-radius: 6px; padding: 3px 6px; font-size: 11px; cursor: pointer;
  }
  .mini-btn:hover { border-color: var(--accent); }
  .mini-btn.active { background: var(--warn); border-color: var(--warn); color: #111; font-weight: 700; }
  .status-toast {
    position: fixed; bottom: 14px; left: 50%; transform: translateX(-50%); z-index: 2000;
    background: #0f172a; border: 1px solid var(--accent); padding: 9px 14px;
    border-radius: 10px; font-size: 13px; box-shadow: 0 10px 28px rgba(0,0,0,0.45);
    display: none; max-width: 720px;
  }
  .stop-marker-icon {
    width: 26px; height: 26px; border-radius: 50%; background: #2563eb; color: #fff;
    border: 2px solid #fff; font-size: 11px; font-weight: 800;
    display: flex; align-items: center; justify-content: center;
    box-shadow: 0 2px 6px rgba(0,0,0,0.45);
  }
  .stop-marker-icon.selected { background: #f59e0b; color: #111; transform: scale(1.15); }
  .place-marker-icon {
    width: 24px; height: 24px; border-radius: 50%; background: #ef4444; color: #fff;
    border: 2px solid #fff; font-size: 11px; font-weight: 800;
    display: flex; align-items: center; justify-content: center;
    box-shadow: 0 2px 8px rgba(0,0,0,0.5);
  }
  .candidate-marker-icon {
    width: 26px; height: 26px; border-radius: 50%; background: #16a34a; color: #fff;
    border: 2px solid #fff; font-size: 11px; font-weight: 800;
    display: flex; align-items: center; justify-content: center;
    box-shadow: 0 2px 8px rgba(0,0,0,0.5);
  }
  .source-pill {
    font-size: 10px; font-weight: 700; padding: 1px 6px; border-radius: 999px;
    border: 1px solid var(--border); flex-shrink: 0;
  }
  .source-pill.ltfrb { background: rgba(245,158,11,0.16); color: #fbbf24; border-color: rgba(245,158,11,0.4); }
  .source-pill.osm { background: rgba(34,197,94,0.16); color: #4ade80; border-color: rgba(34,197,94,0.4); }
  .checkline { display: flex; align-items: center; gap: 8px; font-size: 12px; color: var(--text); }
  .checkline input { width: auto; }
</style>
</head>
<body>
<div class="app">
  <header class="topbar">
    <h1>SakaySaan Route & Waypoint Editor</h1>
    <span id="metaBadge" class="badge">Loading…</span>
    <span id="dirtyBadge" class="badge" style="display:none;color:#fbbf24;border-color:#f59e0b;">Unsaved changes</span>
    <div class="spacer"></div>
    <button class="btn" onclick="createNewRoute()">+ New Route</button>
    <button class="btn" onclick="bumpVersion()">Bump Version</button>
    <button class="btn ok" onclick="runValidate()">Validate Dataset</button>
  </header>

  <div class="main">
    <aside class="sidebar">
      <div class="tabs">
        <div id="tabRoutes" class="tab active" onclick="switchTab('routes')">Routes</div>
        <div id="tabPlaces" class="tab" onclick="switchTab('places')">Places / Fixes</div>
      </div>

      <div id="routesSearchPane" class="searchbox">
        <input id="routeQuery" placeholder="Search code, name, origin, dest…" oninput="debouncedLoadRoutes()" />
        <div style="display:grid;grid-template-columns:1fr 1fr;gap:6px;">
          <select id="modeFilter" onchange="loadRoutes()">
            <option value="">All modes</option>
          </select>
          <select id="routeSourceFilter" onchange="loadRoutes()">
            <option value="">All sources</option>
          </select>
        </div>
        <div id="routeCountLabel" style="font-size:11px;color:var(--muted);"></div>
      </div>

      <div id="placesSearchPane" class="searchbox" style="display:none;">
        <input id="placeQuery" placeholder="Search waypoint/place (e.g. Mauban)…" oninput="debouncedLoadPlaces()" />
        <div style="display:grid;grid-template-columns:1fr 1fr;gap:6px;">
          <select id="placeSourceFilter" onchange="loadPlaces()">
            <option value="">All sources</option>
          </select>
          <select id="placeSort" onchange="loadPlaces()">
            <option value="most_routes">Most routes first</option>
            <option value="name">Name (A–Z)</option>
          </select>
        </div>
        <div id="placeCountLabel" style="font-size:11px;color:var(--muted);"></div>
      </div>

      <div id="sidebarList" class="list"></div>
    </aside>

    <section class="map-wrap">
      <div id="map"></div>
      <div class="map-overlay">
        <div class="map-card" style="width: 340px;">
          <div style="display:flex;gap:6px;">
            <input id="geoQuery" placeholder="Search real coordinates (e.g. Mauban, Quezon)" onkeydown="if(event.key==='Enter') searchGeocode()" />
            <button class="btn primary" onclick="searchGeocode()">Find</button>
          </div>
          <div id="geoResults" class="geocode-results" style="display:none;"></div>
        </div>
        <div class="map-card" id="pickBanner" style="display:none;border-color:var(--warn);">
          <span id="pickText" style="font-size:12px;font-weight:700;color:#fbbf24;"></span>
          <button class="mini-btn" style="margin-left:8px;" onclick="cancelMapPick()">Cancel</button>
        </div>
      </div>
    </section>

    <aside class="inspector">
      <div class="inspector-body" id="inspectorBody">
        <div style="color:var(--muted);font-size:13px;padding:12px;">
          Select a route or place from the left sidebar to view and edit stops, coordinates, and snapped road polylines.
          <br><br>
          Tip: To fix a misplaced town like <b>Mauban</b> (currently on Cagbalete Island), switch to the <b>Places / Fixes</b> tab, search <b>Mauban</b>, drag its pin onto Mauban town proper (or use the Find box), and click <b>Save Place & Propagate</b>.
        </div>
      </div>
    </aside>
  </div>
</div>

<div id="toast" class="status-toast"></div>

<script>
const MODES = __MODES_JSON__;
const modeMap = Object.fromEntries(MODES.map(m => [m.value, m]));

const state = {
  tab: 'routes',
  routes: [],
  places: [],
  activeRoute: null, // { route, stops, segments }
  activePlace: null, // { place, affected_routes }
  candidates: [], // [{ label, lat, lng, provider }]
  selectedStopIndex: -1,
  mapPickMode: null, // null | 'stop-existing' | 'stop-add' | 'place'
  dirty: false,
};

// Populate mode dropdown
const modeSel = document.getElementById('modeFilter');
for (const m of MODES) {
  const opt = document.createElement('option');
  opt.value = m.value;
  opt.textContent = m.label;
  modeSel.appendChild(opt);
}

// Init Leaflet map
const map = L.map('map').setView([13.94, 121.16], 7);
L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
  maxZoom: 19,
  attribution: '© OpenStreetMap contributors',
}).addTo(map);
const layerGroup = L.layerGroup().addTo(map);

map.on('click', (e) => {
  if (!state.mapPickMode) return;
  const lat = Number(e.latlng.lat.toFixed(6));
  const lng = Number(e.latlng.lng.toFixed(6));
  if (state.mapPickMode === 'stop-existing' && state.activeRoute && state.selectedStopIndex >= 0) {
    const st = state.activeRoute.stops[state.selectedStopIndex];
    st.latitude = lat;
    st.longitude = lng;
    markDirty(true);
    cancelMapPick();
    renderRouteInspector();
    renderMapLayers(false);
    toast(`Moved stop #${state.selectedStopIndex + 1} to ${lat}, ${lng}`);
  } else if (state.mapPickMode === 'stop-add' && state.activeRoute) {
    const idx = state.activeRoute.stops.length + 1;
    state.activeRoute.stops.push({
      id: `stop_${state.activeRoute.route.id}_${idx}`,
      route_id: state.activeRoute.route.id,
      stop_order: idx,
      stop_name: `Stop ${idx}`,
      latitude: lat,
      longitude: lng,
      source: state.activeRoute.route.source || 'OpenStreetMap',
      is_sample: false,
    });
    state.selectedStopIndex = state.activeRoute.stops.length - 1;
    markDirty(true);
    cancelMapPick();
    renderRouteInspector();
    renderMapLayers(false);
    toast(`Added stop #${idx} at ${lat}, ${lng}`);
  } else if (state.mapPickMode === 'place' && state.activePlace) {
    state.activePlace.place.latitude = lat;
    state.activePlace.place.longitude = lng;
    markDirty(true);
    cancelMapPick();
    renderPlaceInspector();
    renderMapLayers(false);
    toast(`Updated place coordinates to ${lat}, ${lng}`);
  }
});

let toastTimer = null;
function toast(msg, isError = false) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.style.borderColor = isError ? 'var(--danger)' : 'var(--accent)';
  el.style.display = 'block';
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { el.style.display = 'none'; }, 4500);
}

function markDirty(val) {
  state.dirty = val;
  document.getElementById('dirtyBadge').style.display = val ? 'inline-block' : 'none';
}

async function api(url, opts = {}) {
  const res = await fetch(url, {
    headers: { 'Content-Type': 'application/json' },
    ...opts,
  });
  const data = await res.json();
  if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
  return data;
}

async function refreshMeta() {
  const meta = await api('/api/meta');
  document.getElementById('metaBadge').textContent =
    `v${meta.data_version} • ${meta.route_count} routes • ${meta.place_count} places`;
}

function switchTab(tab) {
  state.tab = tab;
  cancelMapPick();
  document.getElementById('tabRoutes').classList.toggle('active', tab === 'routes');
  document.getElementById('tabPlaces').classList.toggle('active', tab === 'places');
  document.getElementById('routesSearchPane').style.display = tab === 'routes' ? 'flex' : 'none';
  document.getElementById('placesSearchPane').style.display = tab === 'places' ? 'flex' : 'none';
  if (tab === 'routes') loadRoutes();
  else loadPlaces();
}

let routeDebounce = null;
function debouncedLoadRoutes() {
  clearTimeout(routeDebounce);
  routeDebounce = setTimeout(loadRoutes, 180);
}

let placeDebounce = null;
function debouncedLoadPlaces() {
  clearTimeout(placeDebounce);
  placeDebounce = setTimeout(loadPlaces, 180);
}

function sourcePillHtml(sourceStr) {
  const s = String(sourceStr || '');
  if (s.toLowerCase().includes('ltfrb')) {
    return `<span class="source-pill ltfrb" title="${esc(s)}">LTFRB</span>`;
  }
  if (s.toLowerCase().includes('openstreetmap')) {
    return `<span class="source-pill osm" title="${esc(s)}">OSM</span>`;
  }
  return s ? `<span class="source-pill">${esc(s)}</span>` : '';
}

async function loadSources() {
  const data = await api('/api/sources');
  for (const id of ['routeSourceFilter', 'placeSourceFilter']) {
    const sel = document.getElementById(id);
    const current = sel.value;
    sel.innerHTML = '<option value="">All sources</option>';
    const grp1 = document.createElement('optgroup');
    grp1.label = 'Groups';
    for (const g of data.groups) {
      const opt = document.createElement('option');
      opt.value = g.value;
      opt.textContent = g.label;
      grp1.appendChild(opt);
    }
    sel.appendChild(grp1);
    const grp2 = document.createElement('optgroup');
    grp2.label = 'Specific Sources';
    for (const sp of data.specific) {
      const opt = document.createElement('option');
      opt.value = sp.value;
      opt.textContent = sp.label;
      grp2.appendChild(opt);
    }
    sel.appendChild(grp2);
    sel.value = current;
  }
}

async function loadRoutes() {
  const q = document.getElementById('routeQuery').value;
  const mode = document.getElementById('modeFilter').value;
  const source = document.getElementById('routeSourceFilter').value;
  const data = await api(`/api/routes?q=${encodeURIComponent(q)}&mode=${encodeURIComponent(mode)}&source=${encodeURIComponent(source)}&limit=100`);
  state.routes = data.routes;
  document.getElementById('routeCountLabel').textContent =
    `Showing ${data.routes.length} of ${data.total} matching routes`;
  const list = document.getElementById('sidebarList');
  list.innerHTML = '';
  for (const r of data.routes) {
    const div = document.createElement('div');
    const selected = state.activeRoute?.route.id === r.id;
    div.className = 'list-item' + (selected ? ' selected' : '');
    const color = modeMap[r.mode]?.color || '#38bdf8';
    div.innerHTML = `
      <div class="list-title">
        <span class="mode-dot" style="background:${color}"></span>
        <span style="flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">${esc(r.code)} • ${esc(r.name)}</span>
        ${sourcePillHtml(r.source)}
      </div>
      <div class="list-sub">${esc(modeMap[r.mode]?.label || r.mode)} • ${r.stop_count} stops • ${esc(r.origin)} → ${esc(r.destination)}</div>
    `;
    div.onclick = () => selectRoute(r.id);
    list.appendChild(div);
  }
}

async function loadPlaces() {
  const q = document.getElementById('placeQuery').value;
  const source = document.getElementById('placeSourceFilter').value;
  const sort = document.getElementById('placeSort').value;
  const data = await api(`/api/places?q=${encodeURIComponent(q)}&source=${encodeURIComponent(source)}&sort=${encodeURIComponent(sort)}&limit=100`);
  state.places = data.places;
  document.getElementById('placeCountLabel').textContent =
    `Showing ${data.places.length} of ${data.total} matching places`;
  const list = document.getElementById('sidebarList');
  list.innerHTML = '';
  for (const p of data.places) {
    const div = document.createElement('div');
    const selected = state.activePlace?.place.id === p.id;
    div.className = 'list-item' + (selected ? ' selected' : '');
    div.innerHTML = `
      <div class="list-title">
        <span class="mode-dot" style="background:#ef4444"></span>
        <span style="flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">${esc(p.name)}</span>
        ${sourcePillHtml(p.source)}
      </div>
      <div class="list-sub">${Number(p.latitude).toFixed(5)}, ${Number(p.longitude).toFixed(5)} • ${p.affected_route_count} route(s)</div>
    `;
    div.onclick = () => selectPlace(p.id);
    list.appendChild(div);
  }
}

async function selectRoute(routeId) {
  cancelMapPick();
  const data = await api(`/api/routes/${encodeURIComponent(routeId)}`);
  state.activePlace = null;
  state.activeRoute = data;
  state.selectedStopIndex = data.stops.length > 0 ? 0 : -1;
  markDirty(false);
  loadRoutes();
  renderRouteInspector();
  renderMapLayers(true);
}

async function selectPlace(placeId, keepCandidates = false) {
  cancelMapPick();
  const data = await api(`/api/places/${encodeURIComponent(placeId)}`);
  state.activeRoute = null;
  state.activePlace = data;
  if (!keepCandidates) state.candidates = [];
  markDirty(false);
  loadPlaces();
  renderPlaceInspector();
  renderMapLayers(true);
}

function createNewRoute() {
  state.tab = 'routes';
  switchTab('routes');
  const id = `route_custom_${Date.now()}`;
  state.activePlace = null;
  state.activeRoute = {
    route: {
      id,
      mode: 'bus',
      code: 'CUSTOM-1',
      name: 'New Custom Route',
      origin: 'Origin',
      destination: 'Destination',
      notes: '',
      source: 'OpenStreetMap',
      is_sample: false,
    },
    stops: [],
    segments: [],
  };
  state.selectedStopIndex = -1;
  markDirty(true);
  renderRouteInspector();
  renderMapLayers(false);
}

function renderMapLayers(fitBounds) {
  layerGroup.clearLayers();
  const boundsPts = [];

  if (state.activeRoute) {
    const color = modeMap[state.activeRoute.route.mode]?.color || '#2563eb';
    for (const seg of state.activeRoute.segments || []) {
      if (seg.length >= 2) {
        L.polyline(seg, { color: '#ffffff', weight: 7, opacity: 0.9 }).addTo(layerGroup);
        L.polyline(seg, { color, weight: 4, opacity: 0.95 }).addTo(layerGroup);
        for (const pt of seg) boundsPts.push(pt);
      }
    }
    const stopLatLngs = [];
    state.activeRoute.stops.forEach((st, idx) => {
      if (st.latitude == null || st.longitude == null) return;
      const pt = [st.latitude, st.longitude];
      boundsPts.push(pt);
      stopLatLngs.push(pt);
      const isSel = idx === state.selectedStopIndex;
      const icon = L.divIcon({
        className: '',
        html: `<div class="stop-marker-icon ${isSel ? 'selected' : ''}">${idx + 1}</div>`,
        iconSize: [26, 26],
        iconAnchor: [13, 13],
      });
      const marker = L.marker(pt, { draggable: true, icon }).addTo(layerGroup);
      marker.bindTooltip(`${idx + 1}. ${st.stop_name}`, { direction: 'top' });
      marker.on('click', () => {
        state.selectedStopIndex = idx;
        renderRouteInspector();
        renderMapLayers(false);
      });
      marker.on('dragend', () => {
        const pos = marker.getLatLng();
        st.latitude = Number(pos.lat.toFixed(6));
        st.longitude = Number(pos.lng.toFixed(6));
        state.selectedStopIndex = idx;
        markDirty(true);
        renderRouteInspector();
        toast(`Dragged stop #${idx + 1} to ${st.latitude}, ${st.longitude}`);
      });
    });
    if ((!state.activeRoute.segments || state.activeRoute.segments.length === 0) && stopLatLngs.length >= 2) {
      L.polyline(stopLatLngs, { color, weight: 3, dashArray: '6 6' }).addTo(layerGroup);
    }
  } else if (state.activePlace) {
    const p = state.activePlace.place;
    const pt = [p.latitude, p.longitude];
    boundsPts.push(pt);
    const icon = L.divIcon({
      className: '',
      html: `<div class="place-marker-icon">P</div>`,
      iconSize: [22, 22],
      iconAnchor: [11, 11],
    });
    const marker = L.marker(pt, { draggable: true, icon }).addTo(layerGroup);
    marker.bindTooltip(`${p.name} (current — drag to fix)`, { permanent: true, direction: 'top' });
    marker.on('dragend', () => {
      const pos = marker.getLatLng();
      p.latitude = Number(pos.lat.toFixed(6));
      p.longitude = Number(pos.lng.toFixed(6));
      markDirty(true);
      renderPlaceInspector();
      toast(`Moved "${p.name}" to ${p.latitude}, ${p.longitude}`);
    });
  }

  // Draw geocoded candidate pins in green so user can compare & click to confirm
  (state.candidates || []).forEach((cand, idx) => {
    const pt = [cand.lat, cand.lng];
    boundsPts.push(pt);
    const icon = L.divIcon({
      className: '',
      html: `<div class="candidate-marker-icon">${idx + 1}</div>`,
      iconSize: [26, 26],
      iconAnchor: [13, 13],
    });
    const m = L.marker(pt, { icon }).addTo(layerGroup);
    m.bindTooltip(`#${idx + 1}: ${cand.label} (${cand.provider})`, { direction: 'top' });
    m.bindPopup(`
      <div style="color:#111;min-width:210px;">
        <b>#${idx + 1} ${esc(cand.label)}</b><br/>
        <small>${cand.lat}, ${cand.lng} • ${esc(cand.provider)}</small><br/><br/>
        <button style="background:#16a34a;color:#fff;border:none;border-radius:6px;padding:6px 10px;font-weight:700;cursor:pointer;width:100%;" onclick="confirmCandidate(${idx})">
          Confirm & Update Routes
        </button>
      </div>
    `);
    if (state.activePlace) {
      L.polyline([[state.activePlace.place.latitude, state.activePlace.place.longitude], pt], {
        color: '#16a34a',
        weight: 2,
        dashArray: '5 5',
        opacity: 0.7,
      }).addTo(layerGroup);
    }
  });

  if (fitBounds && boundsPts.length > 0) {
    if (boundsPts.length === 1) {
      map.setView(boundsPts[0], 14);
    } else {
      map.fitBounds(boundsPts, { padding: [45, 45], maxZoom: 15 });
    }
  }
}

function startMapPick(mode, label) {
  state.mapPickMode = mode;
  document.getElementById('pickText').textContent = label;
  document.getElementById('pickBanner').style.display = 'flex';
}
function cancelMapPick() {
  state.mapPickMode = null;
  document.getElementById('pickBanner').style.display = 'none';
}

function renderRouteInspector() {
  const host = document.getElementById('inspectorBody');
  const { route, stops, segments } = state.activeRoute;
  const modeOptions = MODES.map(
    m => `<option value="${m.value}" ${m.value === route.mode ? 'selected' : ''}>${esc(m.label)}</option>`
  ).join('');

  const segPts = (segments || []).reduce((acc, s) => acc + s.length, 0);

  host.innerHTML = `
    <div class="section-hdr">
      <h3>Route Metadata</h3>
      <div style="display:flex;gap:6px;">
        <button class="btn primary" onclick="saveCurrentRoute()">Save Route</button>
        <button class="btn danger" onclick="deleteCurrentRoute()">Delete</button>
      </div>
    </div>
    <div class="field-grid">
      <div class="field"><label>ID</label><input value="${esc(route.id)}" disabled /></div>
      <div class="field"><label>Mode</label><select onchange="updateRouteField('mode', this.value)">${modeOptions}</select></div>
      <div class="field"><label>Code</label><input value="${esc(route.code)}" oninput="updateRouteField('code', this.value)" /></div>
      <div class="field"><label>Source</label><input value="${esc(route.source)}" oninput="updateRouteField('source', this.value)" /></div>
    </div>
    <div class="field"><label>Name</label><input value="${esc(route.name)}" oninput="updateRouteField('name', this.value)" /></div>
    <div class="field-grid">
      <div class="field"><label>Origin</label><input value="${esc(route.origin)}" oninput="updateRouteField('origin', this.value)" /></div>
      <div class="field"><label>Destination</label><input value="${esc(route.destination)}" oninput="updateRouteField('destination', this.value)" /></div>
    </div>
    <div class="field"><label>Notes</label><input value="${esc(route.notes || '')}" oninput="updateRouteField('notes', this.value)" /></div>

    <div style="display:flex;gap:6px;flex-wrap:wrap;align-items:center;">
      <button class="btn ok" onclick="resnapRoute()">Re-snap Road Polyline (OSRM)</button>
      <span class="badge">${segPts} geometry pts</span>
    </div>
    <label class="checkline">
      <input type="checkbox" id="syncPlacesCheck" checked />
      <span>Also update matching entries in places.json</span>
    </label>

    <div class="section-hdr">
      <h3>Ordered Stops (${stops.length})</h3>
      <button class="mini-btn" onclick="startMapPick('stop-add', 'Click anywhere on map to add a new stop')">+ Add Stop on Map</button>
    </div>
    <div id="stopsContainer" style="display:flex;flex-direction:column;gap:8px;"></div>
  `;

  const container = document.getElementById('stopsContainer');
  stops.forEach((st, idx) => {
    const card = document.createElement('div');
    card.className = 'stop-card' + (idx === state.selectedStopIndex ? ' active' : '');
    card.innerHTML = `
      <div class="stop-top">
        <span class="stop-num">${idx + 1}</span>
        <input value="${esc(st.stop_name)}" oninput="updateStopField(${idx}, 'stop_name', this.value)" />
      </div>
      <div class="field-grid">
        <div class="field"><label>Lat</label><input type="number" step="0.000001" value="${st.latitude ?? ''}" onchange="updateStopCoord(${idx}, 'latitude', this.value)" /></div>
        <div class="field"><label>Lng</label><input type="number" step="0.000001" value="${st.longitude ?? ''}" onchange="updateStopCoord(${idx}, 'longitude', this.value)" /></div>
      </div>
      <div class="stop-actions">
        <button class="mini-btn" onclick="focusStop(${idx})">Focus</button>
        <button class="mini-btn" onclick="pickStopOnMap(${idx})">Move on Map</button>
        <button class="mini-btn" onclick="moveStop(${idx}, -1)" ${idx === 0 ? 'disabled' : ''}>↑</button>
        <button class="mini-btn" onclick="moveStop(${idx}, 1)" ${idx === stops.length - 1 ? 'disabled' : ''}>↓</button>
        <button class="mini-btn" onclick="removeStop(${idx})" style="color:#fca5a5;">Remove</button>
      </div>
    `;
    container.appendChild(card);
  });
}

function updateRouteField(key, val) {
  state.activeRoute.route[key] = val;
  markDirty(true);
}
function updateStopField(idx, key, val) {
  state.activeRoute.stops[idx][key] = val;
  markDirty(true);
}
function updateStopCoord(idx, key, val) {
  state.activeRoute.stops[idx][key] = val === '' ? null : Number(Number(val).toFixed(6));
  markDirty(true);
  renderMapLayers(false);
}
function focusStop(idx) {
  state.selectedStopIndex = idx;
  const st = state.activeRoute.stops[idx];
  renderRouteInspector();
  renderMapLayers(false);
  if (st.latitude != null && st.longitude != null) {
    map.setView([st.latitude, st.longitude], Math.max(map.getZoom(), 14));
  }
}
function pickStopOnMap(idx) {
  state.selectedStopIndex = idx;
  renderRouteInspector();
  renderMapLayers(false);
  startMapPick('stop-existing', `Click map to place stop #${idx + 1} (${state.activeRoute.stops[idx].stop_name})`);
}
function moveStop(idx, delta) {
  const arr = state.activeRoute.stops;
  const target = idx + delta;
  if (target < 0 || target >= arr.length) return;
  [arr[idx], arr[target]] = [arr[target], arr[idx]];
  state.selectedStopIndex = target;
  markDirty(true);
  renderRouteInspector();
  renderMapLayers(false);
}
function removeStop(idx) {
  state.activeRoute.stops.splice(idx, 1);
  if (state.selectedStopIndex >= state.activeRoute.stops.length) {
    state.selectedStopIndex = state.activeRoute.stops.length - 1;
  }
  markDirty(true);
  renderRouteInspector();
  renderMapLayers(false);
}

async function resnapRoute() {
  const pts = state.activeRoute.stops
    .filter(s => s.latitude != null && s.longitude != null)
    .map(s => [Number(s.latitude), Number(s.longitude)]);
  if (pts.length < 2) {
    toast('Need at least 2 stop coordinates to snap via OSRM.', true);
    return;
  }
  toast('Snapping road polyline via OSRM…');
  try {
    const res = await api('/api/osrm-snap', {
      method: 'POST',
      body: JSON.stringify({ points: pts }),
    });
    state.activeRoute.segments = [res.polyline];
    markDirty(true);
    renderRouteInspector();
    renderMapLayers(true);
    toast(`Snapped road polyline (${res.polyline.length} points). Click Save Route to persist.`);
  } catch (e) {
    toast(`OSRM error: ${e.message}`, true);
  }
}

async function saveCurrentRoute() {
  try {
    const syncPlaces = Boolean(document.getElementById('syncPlacesCheck')?.checked);
    const saved = await api(`/api/routes/${encodeURIComponent(state.activeRoute.route.id)}`, {
      method: 'PUT',
      body: JSON.stringify({
        route: state.activeRoute.route,
        stops: state.activeRoute.stops,
        segments: state.activeRoute.segments,
        sync_places: syncPlaces,
      }),
    });
    state.activeRoute = {
      route: saved.route,
      stops: saved.stops,
      segments: saved.segments,
    };
    markDirty(false);
    await refreshMeta();
    await loadRoutes();
    renderRouteInspector();
    renderMapLayers(false);
    toast(`Saved ${saved.route.code} (${saved.stops.length} stops, ${saved.synced_places} place(s) synced).`);
  } catch (e) {
    toast(`Save failed: ${e.message}`, true);
  }
}

async function deleteCurrentRoute() {
  const r = state.activeRoute.route;
  if (!confirm(`Delete route "${r.code} • ${r.name}" and its stops?`)) return;
  try {
    await api(`/api/routes/${encodeURIComponent(r.id)}`, { method: 'DELETE' });
    state.activeRoute = null;
    markDirty(false);
    document.getElementById('inspectorBody').innerHTML = '';
    layerGroup.clearLayers();
    await refreshMeta();
    await loadRoutes();
    toast(`Deleted route ${r.id}`);
  } catch (e) {
    toast(`Delete failed: ${e.message}`, true);
  }
}

function renderPlaceInspector() {
  const host = document.getElementById('inspectorBody');
  const { place, affected_routes } = state.activePlace;
  const affectedHtml = affected_routes.length === 0
    ? '<div style="font-size:12px;color:var(--muted);">No route stops currently match this exact place name.</div>'
    : affected_routes.map(r => `
        <div class="stop-card" style="cursor:pointer;" onclick="switchTab('routes'); selectRoute('${esc(r.id)}');">
          <div class="list-title">
            <span class="mode-dot" style="background:${modeMap[r.mode]?.color || '#38bdf8'}"></span>
            <span>${esc(r.code)} • ${esc(r.name)}</span>
          </div>
          <div class="list-sub">Stop #${r.stop_order} • Open route →</div>
        </div>
      `).join('');

  host.innerHTML = `
    <div class="section-hdr">
      <h3>Place / Waypoint Fix</h3>
      <button class="btn primary" onclick="saveCurrentPlace()">Save Place</button>
    </div>
    <div class="field"><label>ID</label><input value="${esc(place.id)}" disabled /></div>
    <div class="field"><label>Name</label><input value="${esc(place.name)}" oninput="updatePlaceField('name', this.value)" /></div>
    <div class="field-grid">
      <div class="field"><label>Category</label><input value="${esc(place.category || '')}" oninput="updatePlaceField('category', this.value)" /></div>
      <div class="field"><label>Source</label><input value="${esc(place.source || '')}" oninput="updatePlaceField('source', this.value)" /></div>
      <div class="field"><label>Latitude</label><input type="number" step="0.000001" value="${place.latitude}" onchange="updatePlaceCoord('latitude', this.value)" /></div>
      <div class="field"><label>Longitude</label><input type="number" step="0.000001" value="${place.longitude}" onchange="updatePlaceCoord('longitude', this.value)" /></div>
    </div>
    <div style="display:flex;gap:6px;flex-wrap:wrap;">
      <button class="btn ok" onclick="findCandidatesForActivePlace()">Find Candidates on Map</button>
      <button class="btn" onclick="startMapPick('place', 'Click map to set exact location for ${esc(place.name)}')">Pick on Map</button>
      <button class="btn" onclick="map.setView([${place.latitude}, ${place.longitude}], 14)">Center Here</button>
    </div>
    <label class="checkline">
      <input type="checkbox" id="propStopsCheck" checked />
      <span>Update all matching route stops in route_stops.json</span>
    </label>
    <label class="checkline">
      <input type="checkbox" id="resnapAffectedCheck" checked />
      <span>Re-snap affected route polylines via OSRM</span>
    </label>
    ${state.candidates.length ? `
      <div class="section-hdr">
        <h3>Map Candidates (${state.candidates.length})</h3>
        <button class="mini-btn" onclick="state.candidates=[]; renderPlaceInspector(); renderMapLayers(false);">Clear Pins</button>
      </div>
      <div style="display:flex;flex-direction:column;gap:5px;">
        ${state.candidates.map((c, idx) => `
          <div class="geo-row">
            <div style="min-width:0;flex:1;">
              <div style="font-weight:700;">#${idx + 1} ${esc(c.label)}</div>
              <div style="color:var(--muted);font-size:11px;">${c.lat}, ${c.lng} (${esc(c.provider)})</div>
            </div>
            <button class="btn ok" style="padding:4px 8px;" onclick="confirmCandidate(${idx})">Confirm</button>
          </div>
        `).join('')}
      </div>
    ` : ''}
    <div class="section-hdr">
      <h3>Routes Using This Place (${affected_routes.length})</h3>
    </div>
    <div style="display:flex;flex-direction:column;gap:6px;">${affectedHtml}</div>
  `;
}

function updatePlaceField(k, v) {
  state.activePlace.place[k] = v;
  markDirty(true);
}
function updatePlaceCoord(k, v) {
  state.activePlace.place[k] = Number(Number(v).toFixed(6));
  markDirty(true);
  renderMapLayers(false);
}

async function saveCurrentPlace() {
  try {
    const propagate = Boolean(document.getElementById('propStopsCheck')?.checked);
    const resnap = Boolean(document.getElementById('resnapAffectedCheck')?.checked);
    toast('Saving place & updating routes…');
    const res = await api(`/api/places/${encodeURIComponent(state.activePlace.place.id)}`, {
      method: 'PUT',
      body: JSON.stringify({
        place: state.activePlace.place,
        propagate_to_stops: propagate,
        resnap_affected_routes: resnap,
      }),
    });
    markDirty(false);
    await refreshMeta();
    await selectPlace(res.place.id);
    toast(`Saved "${res.place.name}". Updated ${res.updated_stops} stop(s) across ${res.affected_route_ids.length} route(s).`);
  } catch (e) {
    toast(`Save place failed: ${e.message}`, true);
  }
}

async function findCandidatesForActivePlace() {
  if (!state.activePlace) return;
  const q = state.activePlace.place.name;
  document.getElementById('geoQuery').value = q;
  await searchGeocode();
}

async function confirmCandidate(idx) {
  const c = state.candidates[idx];
  if (!c) return;
  if (state.activePlace) {
    state.activePlace.place.latitude = c.lat;
    state.activePlace.place.longitude = c.lng;
    state.candidates = [];
    await saveCurrentPlace();
  } else if (state.activeRoute && state.selectedStopIndex >= 0) {
    const st = state.activeRoute.stops[state.selectedStopIndex];
    st.latitude = c.lat;
    st.longitude = c.lng;
    state.candidates = [];
    markDirty(true);
    renderRouteInspector();
    renderMapLayers(true);
    toast(`Set stop #${state.selectedStopIndex + 1} to #${idx + 1} (${c.lat}, ${c.lng}). Click Save Route to persist.`);
  }
}

async function searchGeocode() {
  const q = document.getElementById('geoQuery').value.trim();
  const box = document.getElementById('geoResults');
  if (!q) { box.style.display = 'none'; state.candidates = []; renderMapLayers(false); return; }
  box.style.display = 'flex';
  box.innerHTML = '<div style="font-size:12px;color:var(--muted);">Searching ArcGIS + Photon + Nominatim…</div>';
  try {
    const data = await api(`/api/geocode?q=${encodeURIComponent(q)}`);
    state.candidates = data.results || [];
    renderMapLayers(true);
    if (state.activePlace) renderPlaceInspector();
    if (!state.candidates.length) {
      box.innerHTML = '<div style="font-size:12px;color:var(--muted);">No matches found.</div>';
      return;
    }
    box.innerHTML = '';
    state.candidates.forEach((r, idx) => {
      const row = document.createElement('div');
      row.className = 'geo-row';
      row.innerHTML = `
        <div style="min-width:0;flex:1;">
          <div style="font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;" title="${esc(r.label)}">#${idx + 1} ${esc(r.label)}</div>
          <div style="color:var(--muted);font-size:11px;">${r.lat}, ${r.lng} (${esc(r.provider)})</div>
        </div>
        <div style="display:flex;gap:4px;">
          <button class="mini-btn" onclick="map.setView([${r.lat}, ${r.lng}], 14)">Go</button>
          <button class="mini-btn" style="background:#15803d;color:#fff;border-color:#16a34a;" onclick="confirmCandidate(${idx})">Confirm</button>
        </div>
      `;
      box.appendChild(row);
    });
  } catch (e) {
    box.innerHTML = `<div style="color:#fca5a5;font-size:12px;">${esc(e.message)}</div>`;
  }
}

function applyGeocodeToSelection(lat, lng) {
  if (state.activePlace) {
    state.activePlace.place.latitude = lat;
    state.activePlace.place.longitude = lng;
    markDirty(true);
    renderPlaceInspector();
    renderMapLayers(true);
    toast(`Set "${state.activePlace.place.name}" to ${lat}, ${lng}`);
  } else if (state.activeRoute && state.selectedStopIndex >= 0) {
    const st = state.activeRoute.stops[state.selectedStopIndex];
    st.latitude = lat;
    st.longitude = lng;
    markDirty(true);
    renderRouteInspector();
    renderMapLayers(false);
    map.setView([lat, lng], 14);
    toast(`Set stop #${state.selectedStopIndex + 1} to ${lat}, ${lng}`);
  } else {
    map.setView([lat, lng], 14);
    toast(`Centered map on ${lat}, ${lng}`);
  }
}

async function bumpVersion() {
  try {
    const res = await api('/api/bump-version', { method: 'POST' });
    await refreshMeta();
    toast(`Bumped data_version: ${res.old_version} → ${res.data_version}`);
  } catch (e) {
    toast(`Bump failed: ${e.message}`, true);
  }
}

async function runValidate() {
  toast('Running dart run tool/validate_data.dart --release…');
  try {
    const res = await api('/api/validate', { method: 'POST' });
    toast(res.output || (res.ok ? 'Validation passed!' : 'Validation failed'), !res.ok);
  } catch (e) {
    toast(`Validate error: ${e.message}`, true);
  }
}

function esc(v) {
  return String(v ?? '').replace(/[&<>"']/g, c => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  }[c]));
}

refreshMeta();
loadSources().then(loadRoutes);
</script>
</body>
</html>
"""


def make_handler(store: DatasetStore) -> type[http.server.BaseHTTPRequestHandler]:
    class EditorHandler(http.server.BaseHTTPRequestHandler):
        def log_message(self, format: str, *args: object) -> None:  # noqa: A002
            return

        def _send_json(self, payload: object, status: int = 200) -> None:
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def _read_json(self) -> dict:
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length > 0 else b"{}"
            return json.loads(raw.decode("utf-8"))

        def do_GET(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path
            qs = urllib.parse.parse_qs(parsed.query)

            try:
                if path == "/":
                    html = EDITOR_HTML.replace(
                        "__MODES_JSON__", json.dumps(TRANSPORT_MODES)
                    ).encode("utf-8")
                    self.send_response(200)
                    self.send_header("Content-Type", "text/html; charset=utf-8")
                    self.send_header("Content-Length", str(len(html)))
                    self.end_headers()
                    self.wfile.write(html)
                    return

                if path == "/api/meta":
                    with store.lock:
                        payload = {
                            "data_version": store.meta.get("data_version", "1.0.0"),
                            "route_count": len(store.routes),
                            "stop_count": len(store.stops),
                            "place_count": len(store.places),
                        }
                    self._send_json(payload)
                    return

                if path == "/api/sources":
                    self._send_json(store.get_sources())
                    return

                if path == "/api/routes":
                    q = qs.get("q", [""])[0]
                    mode = qs.get("mode", [""])[0]
                    source = qs.get("source", [""])[0]
                    limit = int(qs.get("limit", ["80"])[0])
                    offset = int(qs.get("offset", ["0"])[0])
                    self._send_json(store.search_routes(q, mode, source, limit, offset))
                    return

                if path.startswith("/api/routes/"):
                    route_id = urllib.parse.unquote(path[len("/api/routes/") :])
                    detail = store.get_route_detail(route_id)
                    if detail is None:
                        self._send_json({"error": "Route not found"}, status=404)
                    else:
                        self._send_json(detail)
                    return

                if path == "/api/places":
                    q = qs.get("q", [""])[0]
                    source = qs.get("source", [""])[0]
                    sort_by = qs.get("sort", ["most_routes"])[0]
                    limit = int(qs.get("limit", ["80"])[0])
                    offset = int(qs.get("offset", ["0"])[0])
                    self._send_json(store.search_places(q, source, sort_by, limit, offset))
                    return

                if path.startswith("/api/places/"):
                    place_id = urllib.parse.unquote(path[len("/api/places/") :])
                    detail = store.get_place_detail(place_id)
                    if detail is None:
                        self._send_json({"error": "Place not found"}, status=404)
                    else:
                        self._send_json(detail)
                    return

                if path == "/api/geocode":
                    q = qs.get("q", [""])[0]
                    self._send_json({"results": geocode_query(q)})
                    return

                self._send_json({"error": f"Unknown endpoint: {path}"}, status=404)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=400)

        def do_PUT(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path
            try:
                body = self._read_json()
                if path.startswith("/api/routes/"):
                    route_id = urllib.parse.unquote(path[len("/api/routes/") :])
                    body.setdefault("route", {})["id"] = route_id
                    self._send_json(store.save_route(body))
                    return
                if path.startswith("/api/places/"):
                    place_id = urllib.parse.unquote(path[len("/api/places/") :])
                    body.setdefault("place", {})["id"] = place_id
                    self._send_json(store.save_place(body))
                    return
                self._send_json({"error": f"Unknown endpoint: {path}"}, status=404)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=400)

        def do_POST(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path
            try:
                if path == "/api/osrm-snap":
                    body = self._read_json()
                    raw_pts = body.get("points") or []
                    pts = [(float(p[0]), float(p[1])) for p in raw_pts]
                    self._send_json({"polyline": osrm_snap_points(pts)})
                    return
                if path == "/api/bump-version":
                    self._send_json(store.bump_version())
                    return
                if path == "/api/validate":
                    self._send_json(store.validate_dataset())
                    return
                self._send_json({"error": f"Unknown endpoint: {path}"}, status=404)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=400)

        def do_DELETE(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path
            try:
                if path.startswith("/api/routes/"):
                    route_id = urllib.parse.unquote(path[len("/api/routes/") :])
                    self._send_json(store.delete_route(route_id))
                    return
                self._send_json({"error": f"Unknown endpoint: {path}"}, status=404)
            except Exception as exc:
                self._send_json({"error": str(exc)}, status=400)

    return EditorHandler


class ThreadingHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


def main() -> int:
    parser = argparse.ArgumentParser(description="SakaySaan Route & Waypoint Editor GUI")
    parser.add_argument("--data-dir", type=Path, default=DEFAULT_DATA_DIR)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--no-browser", action="store_true")
    args = parser.parse_args()

    store = DatasetStore(args.data_dir)
    handler = make_handler(store)

    server = None
    for candidate_port in [args.port, 0]:
        try:
            server = ThreadingHTTPServer(("127.0.0.1", candidate_port), handler)
            break
        except OSError:
            continue
    if server is None:
        print("Failed to bind local HTTP server.", file=sys.stderr)
        return 1

    host, port = server.server_address
    url = f"http://{host}:{port}/"
    print(f"SakaySaan Route & Waypoint Editor running at {url}")
    print(f"Editing dataset: {args.data_dir.resolve()}")
    print("Press Ctrl+C to stop.")

    if not args.no_browser:
        threading.Timer(0.4, lambda: webbrowser.open(url)).start()

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down editor.")
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
