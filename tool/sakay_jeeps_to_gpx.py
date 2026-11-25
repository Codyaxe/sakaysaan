#!/usr/bin/env python3
"""Convert scraped explore.sakay.ph/jeeps routes into road-following GPX 1.1 files.

Pipeline:
  1. Match known stop/landmark names against assets/data/places.json & route_stops.json.
  2. Geocode remaining unique stop names via ArcGIS World Geocoder (supporting street
     intersections natively) with HeiGIT Pelias fallback, cached in JSON.
  3. Filter sequential spatial outliers per directional trip so mis-geocoded stops never
     cause zigzag spikes.
  4. Snap ordered stops onto real Philippine roads via OpenRouteService driving-car
     directions (cached + rate-limit safe) and emit GPX 1.1 files into
     data/scrape_sakay_jeeps_gpx/.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import html
import json
import math
import os
import re
import shutil
import statistics
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

_HAS_CURL = shutil.which('curl.exe') is not None

# Greater Mega Manila / Calabarzon / Central Luzon bounding box
MIN_LAT, MAX_LAT = 13.5, 15.35
MIN_LNG, MAX_LNG = 120.4, 121.85


def hav_km(a: tuple[float, float], b: tuple[float, float]) -> float:
    r = 6371.0
    la1, lo1 = math.radians(a[0]), math.radians(a[1])
    la2, lo2 = math.radians(b[0]), math.radians(b[1])
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2.0 * r * math.asin(math.sqrt(min(1.0, h)))


def in_region(lat: float, lng: float) -> bool:
    return MIN_LAT <= lat <= MAX_LAT and MIN_LNG <= lng <= MAX_LNG


def slugify(text: str) -> str:
    return re.sub(r'[^a-z0-9]+', '_', text.lower()).strip('_') or 'route'


def http_get_json(url: str, timeout: int = 12) -> dict[str, Any] | None:
    if os.name == 'nt' and _HAS_CURL:
        proc = subprocess.run(
            ['curl.exe', '-4', '-sS', '-L', '-m', str(timeout), url],
            capture_output=True,
            text=True,
            encoding='utf-8',
            errors='replace',
            check=False,
        )
        if proc.returncode == 0 and proc.stdout:
            try:
                return json.loads(proc.stdout)
            except json.JSONDecodeError:
                return None
        return None
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'SakaySaan-GpxConverter/1.0'})
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode('utf-8', errors='replace'))
    except Exception:
        return None


def http_post_json(
    url: str,
    headers: dict[str, str],
    payload: dict[str, Any],
    timeout: int = 25,
) -> tuple[int, dict[str, Any] | None]:
    body = json.dumps(payload)
    if os.name == 'nt' and _HAS_CURL:
        cmd = ['curl.exe', '-4', '-sS', '-w', '\n__HTTP__:%{http_code}', '-m', str(timeout)]
        for k, v in headers.items():
            cmd.extend(['-H', f'{k}: {v}'])
        cmd.extend(['-d', body, url])
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            encoding='utf-8',
            errors='replace',
            check=False,
        )
        if proc.returncode != 0 or '__HTTP__:' not in proc.stdout:
            return 0, None
        raw_body, code_str = proc.stdout.rsplit('\n__HTTP__:', 1)
        code = int(code_str.strip() or '0')
        try:
            return code, json.loads(raw_body)
        except json.JSONDecodeError:
            return code, None
    req = urllib.request.Request(url, data=body.encode('utf-8'), headers=headers, method='POST')
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, json.loads(resp.read().decode('utf-8', errors='replace'))
    except urllib.error.HTTPError as e:  # type: ignore[attr-defined]
        return e.code, None
    except Exception:
        return 0, None


def load_local_stop_lookup(assets_dir: Path) -> dict[str, tuple[float, float]]:
    lookup: dict[str, tuple[float, float]] = {}
    for fname, name_key, lat_key, lng_key in [
        ('places.json', 'name', 'latitude', 'longitude'),
        ('route_stops.json', 'stop_name', 'latitude', 'longitude'),
    ]:
        fpath = assets_dir / fname
        if not fpath.exists():
            continue
        for row in json.loads(fpath.read_text(encoding='utf-8')):
            lat = row.get(lat_key)
            lng = row.get(lng_key)
            raw_name = str(row.get(name_key) or '').strip()
            if raw_name and isinstance(lat, (int, float)) and isinstance(lng, (int, float)):
                if in_region(float(lat), float(lng)):
                    lookup.setdefault(raw_name.lower(), (float(lat), float(lng)))
    return lookup


def normalize_arcgis_query(stop_name: str) -> str:
    q = re.sub(r'\s+', ' ', stop_name).strip()
    q = re.sub(r'\s+Intersection\b', '', q, flags=re.I)
    q = q.replace(' / ', ' & ').replace('/', ' & ')
    q = re.sub(r'\bcor\.\b', '&', q, flags=re.I)
    if 'philippines' not in q.lower():
        q = f'{q}, Philippines'
    return q


def geocode_stop_arcgis(stop_name: str) -> tuple[float, float, float] | None:
    """Return (lat, lng, score) via ArcGIS World Geocoder."""
    qs = urllib.parse.urlencode({
        'f': 'json',
        'singleLine': normalize_arcgis_query(stop_name),
        'countryCode': 'PHL',
        'location': '121.02,14.60',
        'maxLocations': '2',
    })
    data = http_get_json(
        f'https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates?{qs}',
        timeout=10,
    )
    if not data:
        return None
    for c in data.get('candidates', []):
        loc = c.get('location') or {}
        score = float(c.get('score') or 0.0)
        lat = loc.get('y')
        lng = loc.get('x')
        if isinstance(lat, (int, float)) and isinstance(lng, (int, float)):
            if score >= 78.0 and in_region(float(lat), float(lng)):
                return (float(lat), float(lng), score)
    return None


def geocode_stop_pelias(stop_name: str, ors_key: str) -> tuple[float, float] | None:
    if not ors_key:
        return None
    q = re.sub(r'\s+Intersection\b', '', stop_name, flags=re.I).replace('/', ' ')
    q = re.sub(r'\s+', ' ', q).strip()
    qs = urllib.parse.urlencode({
        'api_key': ors_key,
        'text': q,
        'boundary.country': 'PH',
        'focus.point.lat': '14.60',
        'focus.point.lon': '121.02',
        'size': '2',
    })
    data = http_get_json(f'https://api.heigit.org/pelias/v1/search?{qs}', timeout=10)
    if not data:
        return None
    for feat in data.get('features', []):
        coords = (feat.get('geometry') or {}).get('coordinates') or []
        if len(coords) >= 2:
            lng, lat = float(coords[0]), float(coords[1])
            if in_region(lat, lng):
                return (lat, lng)
    return None


def geocode_stop(stop_name: str, ors_key: str) -> tuple[float, float] | None:
    arc = geocode_stop_arcgis(stop_name)
    if arc is not None and arc[2] >= 88.0:
        return (arc[0], arc[1])
    if ors_key:
        pel = geocode_stop_pelias(stop_name, ors_key)
        if pel is not None:
            return pel
    if arc is not None:
        return (arc[0], arc[1])
    return None


def filter_trip_outliers(
    stops: list[tuple[str, tuple[float, float]]],
) -> list[tuple[str, tuple[float, float]]]:
    """Remove spatially broken geocoded stops while preserving Sakay stop order."""
    if len(stops) < 2:
        return stops
    lats = [c[0] for _, c in stops]
    lngs = [c[1] for _, c in stops]
    med = (statistics.median(lats), statistics.median(lngs))

    # Drop extreme cross-region outliers (> 35 km from median route center)
    pts = [(n, c) for n, c in stops if hav_km(c, med) <= 35.0]
    if len(pts) < 2:
        return pts

    # Iteratively prune obvious spike detours (where curr diverges sharply from neighbors)
    changed = True
    while changed and len(pts) >= 3:
        changed = False
        worst_idx = None
        worst_excess = 0.0
        for i in range(1, len(pts) - 1):
            a = pts[i - 1][1]
            c = pts[i][1]
            b = pts[i + 1][1]
            ab = hav_km(a, b)
            via = hav_km(a, c) + hav_km(c, b)
            excess = via - max(ab * 2.4 + 2.5, 6.0)
            if excess > worst_excess:
                worst_excess = excess
                worst_idx = i
        if worst_idx is not None:
            pts.pop(worst_idx)
            changed = True

    # Deduplicate near-identical consecutive stops (< 40m)
    deduped: list[tuple[str, tuple[float, float]]] = []
    for item in pts:
        if not deduped or hav_km(deduped[-1][1], item[1]) >= 0.04:
            deduped.append(item)
    return deduped


def select_key_stop_names(raw_stops: list[dict[str, Any]], max_per_trip: int = 16) -> list[str]:
    """Pick first, last, and informative intersections/landmarks up to max_per_trip."""
    names = [str(s.get('name') or '').strip() for s in raw_stops if str(s.get('name') or '').strip()]
    if len(names) <= max_per_trip:
        return names
    # Prefer stops with intersections ('/' or 'cor.') or specific landmarks over bare street names
    picked: list[str] = [names[0]]
    mids = names[1:-1]
    distinctive = [
        (i, nm)
        for i, nm in enumerate(mids)
        if ('/' in nm or 'terminal' in nm.lower() or 'station' in nm.lower()
            or 'mall' in nm.lower() or 'market' in nm.lower() or 'school' in nm.lower()
            or 'hospital' in nm.lower() or 'cor.' in nm.lower() or 'bridge' in nm.lower())
    ]
    pool = distinctive if len(distinctive) >= max_per_trip - 2 else list(enumerate(mids))
    need = max_per_trip - 2
    if len(pool) <= need:
        picked.extend(nm for _, nm in pool)
    else:
        step = (len(pool) - 1) / max(1, need - 1)
        idxs = sorted({round(j * step) for j in range(need)})
        picked.extend(pool[j][1] for j in idxs)
    picked.append(names[-1])
    return picked


def build_gpx(
    route: dict[str, Any],
    waypoints: list[tuple[float, float, str]],
    trk_segments: list[list[tuple[float, float]]],
) -> str:
    code = str(route.get('code') or '')
    name = str(route.get('name') or code)
    title = f'{code} • {name}' if code and code != route.get('id') else name
    desc_parts = [
        'mode=jeepney',
        f'conveyance={route.get("conveyance") or "JEEP"}',
        f'ref={code}' if code else '',
        f'from={route.get("origin") or ""}' if route.get('origin') else '',
        f'to={route.get("destination") or ""}' if route.get('destination') else '',
        f'operator={route.get("operator") or ""}' if route.get('operator') else '',
        f'sakay_id={route.get("id")}',
    ]
    desc = ', '.join(p for p in desc_parts if p)
    lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<gpx creator="SakaySaan Explore.Sakay.ph Converter" version="1.1"',
        '  xmlns="http://www.topografix.com/GPX/1/1"',
        '  xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"',
        '  xmlns:gpx_style="http://www.topografix.com/GPX/gpx_style/0/2"',
        '  xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd http://www.topografix.com/GPX/gpx_style/0/2 http://www.topografix.com/GPX/gpx_style/0/2/gpx_style.xsd">',
        '  <metadata>',
        f'    <name>{html.escape(title)}</name>',
        f'    <desc>{html.escape(desc)}</desc>',
        '  </metadata>',
    ]
    for lat, lon, wname in waypoints:
        lines.append(
            f'  <wpt lat="{lat:.6f}" lon="{lon:.6f}">'
            f'<name>{html.escape(wname)}</name></wpt>'
        )
    lines.extend([
        '  <trk>',
        f'    <name>{html.escape(title)}</name>',
        '    <type>jeepney</type>',
        '    <extensions>',
        '      <gpx_style:line>',
        '        <gpx_style:color>1A4FD6</gpx_style:color>',
        '        <gpx_style:opacity>0.9</gpx_style:opacity>',
        '        <gpx_style:width>4</gpx_style:width>',
        '      </gpx_style:line>',
        '    </extensions>',
    ])
    for seg in trk_segments:
        if len(seg) < 2:
            continue
        lines.append('    <trkseg>')
        for lat, lon in seg:
            lines.append(f'      <trkpt lat="{lat:.6f}" lon="{lon:.6f}"/>')
        lines.append('    </trkseg>')
    lines.append('  </trk>')
    lines.append('</gpx>')
    return '\n'.join(lines) + '\n'


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input', default='data/scrape_sakay_jeeps/routes.json')
    parser.add_argument('--out-dir', default='data/scrape_sakay_jeeps_gpx')
    parser.add_argument('--assets-dir', default='assets/data')
    parser.add_argument('--env-file', default='.env.json')
    parser.add_argument('--geocode-workers', type=int, default=6)
    parser.add_argument('--ors-delay', type=float, default=1.65, help='Seconds between ORS directions calls')
    parser.add_argument('--limit', type=int, default=0, help='Max routes to convert (0 = all)')
    parser.add_argument('--skip-existing', action='store_true')
    parser.add_argument('--no-ors', action='store_true', help='Write waypoint-only tracks without calling ORS directions')
    parser.add_argument('--geocode-only', action='store_true')
    args = parser.parse_args()

    routes_path = Path(args.input)
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    geo_cache_path = out_dir / '_geocode_cache.json'
    ors_cache_path = out_dir / '_ors_segment_cache.json'

    routes = json.loads(routes_path.read_text(encoding='utf-8'))
    if args.limit > 0:
        routes = routes[:args.limit]

    env_path = Path(args.env_file)
    ors_key = ''
    if env_path.exists():
        ors_key = str(json.loads(env_path.read_text(encoding='utf-8-sig')).get('ORS_API_KEY') or '').strip()

    local_lookup = load_local_stop_lookup(Path(args.assets_dir))
    geo_cache: dict[str, list[float] | None] = (
        json.loads(geo_cache_path.read_text(encoding='utf-8')) if geo_cache_path.exists() else {}
    )
    ors_cache: dict[str, list[list[float]]] = (
        json.loads(ors_cache_path.read_text(encoding='utf-8')) if ors_cache_path.exists() else {}
    )

    trip_selected_names: dict[tuple[str, int], list[str]] = {}
    needed_stops: list[str] = []
    seen_stop_names: set[str] = set()
    for r in routes:
        rid = str(r.get('id') or '')
        for trip in r.get('trips', []):
            d_idx = int(trip.get('direction_index') or 0)
            chosen = select_key_stop_names(trip.get('stops', []), max_per_trip=16)
            trip_selected_names[(rid, d_idx)] = chosen
            for nm in chosen:
                if nm not in seen_stop_names:
                    seen_stop_names.add(nm)
                    if nm in geo_cache:
                        continue
                    local_hit = local_lookup.get(nm.lower())
                    if local_hit is not None:
                        geo_cache[nm] = [local_hit[0], local_hit[1]]
                    else:
                        needed_stops.append(nm)

    print(
        f'Routes selected: {len(routes)} | Key stops: {len(seen_stop_names)} '
        f'| Cached/local: {len(seen_stop_names) - len(needed_stops)} '
        f'| To geocode: {len(needed_stops)}',
        flush=True,
    )

    if needed_stops:
        lock = threading.Lock()
        done_geo = 0
        hits = 0

        def geo_worker(stop_name: str) -> None:
            nonlocal done_geo, hits
            res = geocode_stop(stop_name, '')
            with lock:
                geo_cache[stop_name] = [res[0], res[1]] if res is not None else None
                done_geo += 1
                if res is not None:
                    hits += 1
                if done_geo % 25 == 0 or done_geo == len(needed_stops):
                    print(f'  geocode: {done_geo}/{len(needed_stops)} (hits={hits})', flush=True)
                    geo_cache_path.write_text(json.dumps(geo_cache, ensure_ascii=False), encoding='utf-8')

        with concurrent.futures.ThreadPoolExecutor(max_workers=args.geocode_workers) as pool:
            list(pool.map(geo_worker, needed_stops))
        geo_cache_path.write_text(json.dumps(geo_cache, ensure_ascii=False), encoding='utf-8')

    if args.geocode_only:
        print('Geocode-only completed.', flush=True)
        return 0

    if not ors_key or args.no_ors:
        print('INFO: Skipping ORS directions — writing cleaned stop tracks directly.', flush=True)

    written = 0
    skipped = 0
    failed_routes: list[str] = []
    last_ors_ts = 0.0

    def route_waypoints_via_ors(pts: list[tuple[float, float]]) -> list[tuple[float, float]]:
        nonlocal last_ors_ts
        if len(pts) < 2:
            return pts
        key = ';'.join(f'{lat:.4f},{lng:.4f}' for lat, lng in pts)
        if key in ors_cache and len(ors_cache[key]) >= 2:
            return [(p[0], p[1]) for p in ors_cache[key]]
        if not ors_key or args.no_ors:
            return pts

        wait = args.ors_delay - (time.monotonic() - last_ors_ts)
        if wait > 0:
            time.sleep(wait)

        coords = [[lng, lat] for lat, lng in pts]
        for attempt in range(3):
            last_ors_ts = time.monotonic()
            status, resp = http_post_json(
                'https://api.heigit.org/openrouteservice/v2/directions/driving-car/geojson',
                headers={
                    'Authorization': ors_key,
                    'Content-Type': 'application/json',
                    'Accept': 'application/geo+json, application/json',
                },
                payload={'coordinates': coords, 'radiuses': [-1] * len(coords)},
            )
            if status == 429:
                backoff = 18 * (attempt + 1)
                print(f'  ORS 429 rate-limit, backing off {backoff}s...', flush=True)
                time.sleep(backoff)
                continue
            if status == 200 and resp:
                feats = resp.get('features') or []
                if feats:
                    line_coords = (feats[0].get('geometry') or {}).get('coordinates') or []
                    if len(line_coords) >= 2:
                        snapped = [(float(c[1]), float(c[0])) for c in line_coords]
                        ors_cache[key] = [[la, lo] for la, lo in snapped]
                        return snapped
            break
        return pts

    for r_idx, route in enumerate(routes, start=1):
        rid = str(route.get('id') or f'route_{r_idx}')
        code = str(route.get('code') or '')
        fname = f'{slugify(code)}_{slugify(rid)}.gpx' if code and code != rid else f'{slugify(rid)}.gpx'
        gpx_path = out_dir / fname
        if args.skip_existing and gpx_path.exists():
            skipped += 1
            continue

        trk_segments: list[list[tuple[float, float]]] = []
        waypoint_map: dict[str, tuple[float, float, str]] = {}

        for trip in route.get('trips', []):
            d_idx = int(trip.get('direction_index') or 0)
            chosen = trip_selected_names.get((rid, d_idx), [])
            resolved: list[tuple[str, tuple[float, float]]] = []
            for nm in chosen:
                c = geo_cache.get(nm)
                if c and len(c) == 2:
                    resolved.append((nm, (float(c[0]), float(c[1]))))
            cleaned = filter_trip_outliers(resolved)
            if len(cleaned) < 2:
                continue
            snapped = route_waypoints_via_ors([c for _, c in cleaned])
            if len(snapped) >= 2:
                trk_segments.append(snapped)
                for nm, c in cleaned:
                    waypoint_map.setdefault(nm, (c[0], c[1], nm))

        if not trk_segments:
            failed_routes.append(rid)
            continue

        gpx_text = build_gpx(route, list(waypoint_map.values()), trk_segments)
        gpx_path.write_text(gpx_text, encoding='utf-8')
        written += 1

        if r_idx % 10 == 0 or r_idx == len(routes):
            ors_cache_path.write_text(json.dumps(ors_cache), encoding='utf-8')
            print(
                f'  gpx progress: {r_idx}/{len(routes)} (written={written}, skipped={skipped}, no_geom={len(failed_routes)})',
                flush=True,
            )

    ors_cache_path.write_text(json.dumps(ors_cache), encoding='utf-8')
    print(f'\nFinished! GPX written: {written}, skipped: {skipped}, failed/no-geom: {len(failed_routes)} -> {out_dir}', flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
