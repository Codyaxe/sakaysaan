#!/usr/bin/env python3
"""Normalize and import all GPX transit routes across all 11 vehicle folders
under data/ into SakaySaan's assets/data/*.json + route_geometries.json.
"""

from __future__ import annotations

import json
import math
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

GPX_NS = {'g': 'http://www.topografix.com/GPX/1/1'}
GPXX_NS = {'gpxx': 'http://www.garmin.com/xmlschemas/GpxExtensions/v3'}

# Folder -> (TransportMode value, short code prefix)
FOLDER_SPECS: list[tuple[str, str, str]] = [
    ('proper_lipa_jeepney_gpx', 'jeepney', 'LIPA'),
    ('proper_batangas_city_jeepney_gpx', 'jeepney', 'BAT'),
    ('scrape_jeepney_gpx', 'jeepney', 'PUJ'),
    ('scrape_bus_gpx', 'bus', 'BUS'),
    ('scrape_ferry_gpx', 'ferry', 'FRY'),
    ('scrape_light_rail_gpx', 'light_rail', 'LRT'),
    ('scrape_motorboat_gpx', 'motorboat', 'BOT'),
    ('scrape_railway_gpx', 'railway', 'RLY'),
    ('scrape_share_taxi_gpx', 'share_taxi', 'UV'),
    ('scrape_subway_gpx', 'subway', 'SUB'),
    ('scrape_train_gpx', 'train', 'TRN'),
    ('scrape_tricycle_gpx', 'tricycle', 'TRI'),
    ('scrape_van_gpx', 'van', 'VAN'),
]

PROPER_ROUTE_CODES = {
    'Lipa City - Batangas City': 'LIPA-BATANGAS',
    'Lipa City - Bauan': 'LIPA-BAUAN',
    'Lipa City - Calamba City via Tanauan 1': 'LIPA-CALAMBA-1',
    'Lipa City - Calamba City via Tanauan 2': 'LIPA-CALAMBA-2',
    'Lipa City - Lemery': 'LIPA-LEMERY',
    'Lipa City - Lobo': 'LIPA-LOBO',
    'Lipa City - Malabanan (Balete)': 'LIPA-BALETE',
    'Lipa City - Mataas na Kahoy': 'LIPA-MNK',
    'Lipa City - Rosario 1': 'LIPA-ROSARIO-1',
    'Lipa City - Rosario 2': 'LIPA-ROSARIO-2',
    'Lipa City - San Juan': 'LIPA-SANJUAN',
    'Lipa City - Tanauan 1': 'LIPA-TANAUAN-1',
    'Lipa City - Tanauan 2': 'LIPA-TANAUAN-2',
    'Lipa City - Tiaong (Quezon) 1': 'LIPA-TIAONG-1',
    'Lipa City - Tiaong (Quezon) 2': 'LIPA-TIAONG-2',
    'Batangas City-Lipa City Route': 'BATANGAS-LIPA',
}

BATANGAS_RTE_LABELS = [
    'Alangilan / Diversion Rd (Batangas City)',
    'Batangas City Poblacion',
    'Batangas City Capitolio / Kumintang',
    'Batangas City Grand Terminal (Entry)',
    'Batangas City Grand Terminal',
    'Balagtas (Batangas City)',
    'San Jose Crossing',
    'San Jose Town Proper',
    'Fernando Air Base',
    'SM City Lipa Grand Terminal',
]


def slugify(text: str) -> str:
    return re.sub(r'[^a-z0-9]+', '_', text.lower()).strip('_') or 'item'


def point_to_seg_dist_m(
    p: tuple[float, float],
    a: tuple[float, float],
    b: tuple[float, float],
) -> float:
    lat_scale = 111000.0
    lng_scale = 111000.0 * math.cos(math.radians(p[0]))
    vx = (b[1] - a[1]) * lng_scale
    vy = (b[0] - a[0]) * lat_scale
    wx = (p[1] - a[1]) * lng_scale
    wy = (p[0] - a[0]) * lat_scale
    len_sq = vx * vx + vy * vy
    t = max(0.0, min(1.0, (wx * vx + wy * vy) / len_sq)) if len_sq > 1e-6 else 0.0
    dx = wx - t * vx
    dy = wy - t * vy
    return math.hypot(dx, dy)


def hav_m(a: tuple[float, float], b: tuple[float, float]) -> float:
    r = 6371000.0
    la1, lo1, la2, lo2 = math.radians(a[0]), math.radians(a[1]), math.radians(b[0]), math.radians(b[1])
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2.0 * r * math.asin(math.sqrt(min(1.0, h)))


def _merge_pass(
    segs: list[list[tuple[float, float]]], max_gap_m: float
) -> list[list[tuple[float, float]]]:
    unused = list(range(len(segs)))
    chains: list[list[tuple[float, float]]] = []
    while unused:
        idx = unused.pop(0)
        chain = list(segs[idx])
        while unused:
            tail = chain[-1]
            best_pos, best_d, best_rev = -1, max_gap_m, False
            for pos, ui in enumerate(unused):
                s = segs[ui]
                d_fwd = hav_m(tail, s[0])
                d_rev = hav_m(tail, s[-1])
                if d_fwd < best_d:
                    best_d, best_pos, best_rev = d_fwd, pos, False
                if d_rev < best_d:
                    best_d, best_pos, best_rev = d_rev, pos, True
            if best_pos < 0:
                break
            nxt = segs[unused.pop(best_pos)]
            if best_rev:
                nxt = list(reversed(nxt))
            chain.extend(nxt[1:] if hav_m(tail, nxt[0]) < 15.0 else nxt)
        while unused:
            head = chain[0]
            best_pos, best_d, best_rev = -1, max_gap_m, False
            for pos, ui in enumerate(unused):
                s = segs[ui]
                d_fwd = hav_m(s[-1], head)
                d_rev = hav_m(s[0], head)
                if d_fwd < best_d:
                    best_d, best_pos, best_rev = d_fwd, pos, False
                if d_rev < best_d:
                    best_d, best_pos, best_rev = d_rev, pos, True
            if best_pos < 0:
                break
            prv = segs[unused.pop(best_pos)]
            if best_rev:
                prv = list(reversed(prv))
            chain = (prv[:-1] if hav_m(prv[-1], head) < 15.0 else prv) + chain
        chains.append(chain)
    return chains


def split_and_chain_segments(
    raw_segs: list[list[tuple[float, float]]],
    *,
    is_water: bool,
) -> list[list[tuple[float, float]]]:
    """Splits internal discontinuities and stitches reversed/unordered OSM
    <trkseg> ways head-to-tail into clean contiguous polylines."""
    clean_segs: list[list[tuple[float, float]]] = []
    for seg in raw_segs:
        if len(seg) < 2:
            continue
        if is_water:
            clean_segs.append(seg)
            continue
        cur = [seg[0]]
        for pt in seg[1:]:
            if hav_m(cur[-1], pt) > 2000.0:
                if len(cur) >= 2:
                    clean_segs.append(cur)
                cur = [pt]
            else:
                cur.append(pt)
        if len(cur) >= 2:
            clean_segs.append(cur)

    if not clean_segs:
        return []
    if is_water or len(clean_segs) == 1:
        return clean_segs

    # Pass 1: exact OSM shared-node joins (<= 20 m).
    chains = _merge_pass(clean_segs, 20.0)
    # Pass 2: small intersection/split-carriageway joins (<= 100 m).
    if len(chains) > 1:
        chains = _merge_pass(chains, 100.0)
    return chains


def simplify_dp(
    pts: list[tuple[float, float]], tol_meters: float
) -> list[list[float]]:
    if len(pts) <= 2:
        return [[round(p[0], 6), round(p[1], 6)] for p in pts]
    keep = [False] * len(pts)
    keep[0] = True
    keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        s, e = stack.pop()
        max_d = -1.0
        max_i = -1
        for i in range(s + 1, e):
            d = point_to_seg_dist_m(pts[i], pts[s], pts[e])
            if d > max_d:
                max_d = d
                max_i = i
        if max_d > tol_meters and max_i > 0:
            keep[max_i] = True
            stack.append((s, max_i))
            stack.append((max_i, e))
    return [
        [round(pts[i][0], 6), round(pts[i][1], 6)]
        for i in range(len(pts))
        if keep[i]
    ]


def parse_desc_fields(desc: str) -> dict[str, str]:
    fields: dict[str, str] = {}
    for token in desc.split(','):
        if '=' in token:
            k, v = token.split('=', 1)
            fields[k.strip()] = v.strip()
    return fields


def normalize_route_name(raw_name: str, ref: str, mode: str) -> str:
    name = raw_name.strip()
    # Remove trailing [id] if leaked into name
    name = re.sub(r'\s*\[\d+\]\s*$', '', name).strip()
    # Balance accidental unmatched trailing ')'
    if name.endswith(')') and name.count(')') > name.count('('):
        name = name[:-1].strip()
    # Strip redundant mode prefixes like "Jeepney Route 11: ", "PUJ: ", "UV Express: ", "Van route: "
    prefixes = [
        r'^(?:PUJ|Jeepney Route|Jeepney|City Bus|Bus Route|Bus|UV Express|Van route|Tricycle|Ferry|Railway|Train|Subway)\s*[^:]*:\s*',
    ]
    for pat in prefixes:
        cleaned = re.sub(pat, '', name, flags=re.IGNORECASE).strip()
        if cleaned:
            name = cleaned
            break
    # Strip leading duplicate ref if name starts with "<ref>: " or "<ref> - "
    if ref:
        escaped = re.escape(ref)
        cleaned = re.sub(rf'^{escaped}\s*[:\-–]\s*', '', name, flags=re.IGNORECASE).strip()
        if cleaned:
            name = cleaned
    # Normalize arrows and dashes
    name = name.replace('↔', ' - ').replace('–', ' - ').replace('—', ' - ')
    name = re.sub(r'\s*→\s*', ' → ', name)
    name = re.sub(r'\s{2,}', ' ', name).strip()
    # Clean "Route 1314" -> descriptive label
    if re.fullmatch(r'Route\s+\d+', name, re.IGNORECASE):
        mode_label = mode.replace('_', ' ').title()
        name = f'{mode_label} {name}'
    return name or f'{mode.replace("_", " ").title()} Route'


def normalize_code(ref: str, prefix: str, mode: str, name: str, route_idx: int) -> str:
    if name in PROPER_ROUTE_CODES:
        return PROPER_ROUTE_CODES[name]
    clean_ref = re.sub(r'\s+', ' ', ref).strip()
    if clean_ref and len(clean_ref) <= 14:
        return clean_ref.upper()
    if clean_ref:
        words = [w for w in re.split(r'[^A-Za-z0-9]+', clean_ref) if w]
        if words:
            acronym = ''.join(w[0] for w in words[:4]).upper()
            if len(acronym) >= 2:
                return f'{prefix}-{acronym}'
    return f'{prefix}-{route_idx:03d}'


def infer_endpoints(
    name: str, desc_fields: dict[str, str], wpts: list[tuple[str, float, float]]
) -> tuple[str, str]:
    origin = desc_fields.get('from', '').strip()
    dest = desc_fields.get('to', '').strip()
    if origin and dest:
        return origin, dest
    if len(wpts) >= 2:
        return wpts[0][0], wpts[-1][0]
    for sep in (' → ', ' - ', ' to '):
        if sep in name:
            parts = [p.strip() for p in name.split(sep) if p.strip()]
            if len(parts) >= 2:
                return parts[0], parts[-1]
    return (origin or name, dest or name)


def main() -> int:
    data_root = Path('data')
    assets_dir = Path('assets/data')
    assets_dir.mkdir(parents=True, exist_ok=True)

    places_by_norm: dict[str, dict[str, Any]] = {}
    routes_out: list[dict[str, Any]] = []
    stops_out: list[dict[str, Any]] = []
    geometries_out: dict[str, list[list[float]]] = {}

    seen_biyahe_ids: set[str] = set()
    seen_proper_lipa_keys: set[str] = set()

    def register_place(name: str, lat: float, lng: float, category: str, source: str) -> str:
        norm = re.sub(r'\s+', ' ', name.strip()).lower()
        if norm not in places_by_norm:
            pid = f'place_{slugify(name)}'
            # Prevent ID collision across distinct names normalizing to same slug
            while any(p['id'] == pid and re.sub(r'\s+', ' ', p['name'].strip()).lower() != norm for p in places_by_norm.values()):
                pid = f'{pid}_{len(places_by_norm)}'
            places_by_norm[norm] = {
                'id': pid,
                'name': name.strip(),
                'category': category,
                'latitude': round(lat, 6),
                'longitude': round(lng, 6),
                'source': source,
                'last_verified': '2026-11-25',
                'is_sample': False,
            }
        return places_by_norm[norm]['id']

    g_min_lat = 90.0
    g_max_lat = -90.0
    g_min_lng = 180.0
    g_max_lng = -180.0

    mode_counts: dict[str, int] = {}

    for folder_name, mode, prefix in FOLDER_SPECS:
        folder = data_root / folder_name
        if not folder.exists():
            continue
        is_proper = folder_name.startswith('proper_')
        files = sorted(folder.glob('*.gpx'))

        for f in files:
            try:
                tree = ET.parse(f)
            except ET.ParseError as exc:
                print(f'WARN skip broken GPX {f}: {exc}')
                continue
            gpx = tree.getroot()
            meta_name = (gpx.findtext('g:metadata/g:name', default='', namespaces=GPX_NS) or '').strip()
            desc = (gpx.findtext('g:metadata/g:desc', default='', namespaces=GPX_NS) or '').strip()
            desc_fields = parse_desc_fields(desc)

            bid = desc_fields.get('biyahelink_id', '').strip()
            if bid:
                if bid in seen_biyahe_ids:
                    continue
                seen_biyahe_ids.add(bid)

            # Skip Batangas-Lipa scrape duplicate if we already loaded proper Batangas-Lipa GPX
            if not is_proper and mode == 'jeepney' and 'lipa' in f.stem.lower() and 'batangas' in f.stem.lower():
                continue

            # Extract polyline points grouped per <trkseg> so reversed/unordered
            # OSM relation segments stitch cleanly without spiderweb jumps.
            raw_segs: list[list[tuple[float, float]]] = []
            for seg in gpx.findall('.//g:trkseg', GPX_NS):
                seg_pts: list[tuple[float, float]] = []
                for pt in seg.findall('g:trkpt', GPX_NS):
                    lat_s, lon_s = pt.attrib.get('lat'), pt.attrib.get('lon')
                    if lat_s and lon_s:
                        seg_pts.append((float(lat_s), float(lon_s)))
                if len(seg_pts) >= 2:
                    raw_segs.append(seg_pts)
            if not raw_segs:
                flat_pts: list[tuple[float, float]] = []
                for pt in gpx.findall('.//g:trkpt', GPX_NS):
                    lat_s, lon_s = pt.attrib.get('lat'), pt.attrib.get('lon')
                    if lat_s and lon_s:
                        flat_pts.append((float(lat_s), float(lon_s)))
                if len(flat_pts) >= 2:
                    raw_segs.append(flat_pts)
            if not raw_segs:
                rte_pts: list[tuple[float, float]] = []
                for rp in gpx.findall('.//g:rtept', GPX_NS):
                    lat_s, lon_s = rp.attrib.get('lat'), rp.attrib.get('lon')
                    if lat_s and lon_s:
                        rte_pts.append((float(lat_s), float(lon_s)))
                    for sub in rp.findall('.//gpxx:rpt', GPXX_NS):
                        slat, slon = sub.attrib.get('lat'), sub.attrib.get('lon')
                        if slat and slon:
                            rte_pts.append((float(slat), float(slon)))
                if len(rte_pts) >= 2:
                    raw_segs.append(rte_pts)
            is_water = mode in {'ferry', 'motorboat'}
            chains = split_and_chain_segments(raw_segs, is_water=is_water)
            if not chains:
                continue

            raw_name = f.stem if is_proper else (meta_name or f.stem)
            ref = desc_fields.get('ref', '')
            norm_name = raw_name if is_proper else normalize_route_name(raw_name, ref, mode)
            mode_counts[mode] = mode_counts.get(mode, 0) + 1
            code = normalize_code(ref, prefix, mode, norm_name, mode_counts[mode])

            route_id = f'route_{mode}_{bid}' if bid else f'route_{slugify(f.stem)}'
            while route_id in geometries_out:
                route_id = f'{route_id}_{len(routes_out)}'

            # Simplify geometry per contiguous chain: tighter tolerance for local jeepneys.
            total_raw_pts = sum(len(c) for c in chains)
            tol_m = 12.0 if is_proper else (18.0 if total_raw_pts < 400 else 30.0)
            simp_chains = [simplify_dp(c, tol_m) for c in chains]
            simp_chains = [c for c in simp_chains if len(c) >= 2]
            if not simp_chains:
                continue
            geometries_out[route_id] = simp_chains[0] if len(simp_chains) == 1 else simp_chains
            simp = [p for c in simp_chains for p in c]

            r_min_lat = min(p[0] for p in simp)
            r_max_lat = max(p[0] for p in simp)
            r_min_lng = min(p[1] for p in simp)
            r_max_lng = max(p[1] for p in simp)
            g_min_lat = min(g_min_lat, r_min_lat)
            g_max_lat = max(g_max_lat, r_max_lat)
            g_min_lng = min(g_min_lng, r_min_lng)
            g_max_lng = max(g_max_lng, r_max_lng)

            # Extract named waypoints
            wpts: list[tuple[str, float, float]] = []
            for w in gpx.findall('g:wpt', GPX_NS):
                lat_s, lon_s = w.attrib.get('lat'), w.attrib.get('lon')
                wname = (w.findtext('g:name', default='', namespaces=GPX_NS) or '').strip()
                if lat_s and lon_s and wname:
                    wpts.append((wname, float(lat_s), float(lon_s)))

            if f.stem == 'Batangas City-Lipa City Route':
                rtepts = gpx.findall('.//g:rtept', GPX_NS)
                wpts = []
                for idx, rp in enumerate(rtepts):
                    lat_s, lon_s = rp.attrib.get('lat'), rp.attrib.get('lon')
                    if lat_s and lon_s and idx < len(BATANGAS_RTE_LABELS):
                        wpts.append((BATANGAS_RTE_LABELS[idx], float(lat_s), float(lon_s)))

            origin_name, dest_name = infer_endpoints(norm_name, desc_fields, wpts)

            if not wpts:
                wpts = [
                    (origin_name, simp[0][0], simp[0][1]),
                    (dest_name, simp[-1][0], simp[-1][1]),
                ]

            # Order waypoints along polyline direction for proper_* GPXs; preserve
            # exact OSM PTv2 stop order for BiyaheLink/OSM GPXs and align track direction.
            if not is_proper:
                if (
                    len(simp_chains) == 1
                    and len(wpts) >= 2
                    and hav_m((wpts[0][1], wpts[0][2]), (wpts[-1][1], wpts[-1][2])) > 500.0
                ):
                    orig_pt = (wpts[0][1], wpts[0][2])
                    dest_pt = (wpts[-1][1], wpts[-1][2])
                    start_pt = (simp_chains[0][0][0], simp_chains[0][0][1])
                    end_pt = (simp_chains[0][-1][0], simp_chains[0][-1][1])
                    if (
                        hav_m(start_pt, dest_pt) + hav_m(end_pt, orig_pt)
                        < hav_m(start_pt, orig_pt) + hav_m(end_pt, dest_pt)
                    ):
                        simp_chains[0] = list(reversed(simp_chains[0]))
                        geometries_out[route_id] = simp_chains[0]
                        simp = [p for c in simp_chains for p in c]
                indexed_wpts = [
                    (idx, wname, wlat, wlng)
                    for idx, (wname, wlat, wlng) in enumerate(wpts)
                ]
            else:
                indexed_wpts = []
                for wname, wlat, wlng in wpts:
                    best_i = 0
                    best_d2 = float('inf')
                    for pi, (plat, plng) in enumerate(simp):
                        d2 = (plat - wlat) ** 2 + (plng - wlng) ** 2
                        if d2 < best_d2:
                            best_d2 = d2
                            best_i = pi
                    indexed_wpts.append((best_i, wname, wlat, wlng))
                indexed_wpts.sort(key=lambda x: x[0])

            cat_label = f'{mode.replace("_", " ").title()} Stop'
            source_label = folder_name if is_proper else 'BiyaheLink / OSM'
            for order_i, (_, sname, slat, slng) in enumerate(indexed_wpts, start=1):
                register_place(sname, slat, slng, cat_label, source_label)
                stops_out.append({
                    'id': f'stop_{route_id}_{order_i}',
                    'route_id': route_id,
                    'stop_order': order_i,
                    'stop_name': sname,
                    'latitude': round(slat, 6),
                    'longitude': round(slng, 6),
                    'source': source_label,
                    'last_verified': '2026-11-25',
                    'is_sample': False,
                })

            origin_name = indexed_wpts[0][1]
            dest_name = indexed_wpts[-1][1]
            dist_note = desc_fields.get('distance_km', '')
            routes_out.append({
                'id': route_id,
                'mode': mode,
                'code': code,
                'name': norm_name,
                'origin': origin_name,
                'destination': dest_name,
                'min_lat': round(r_min_lat, 6),
                'max_lat': round(r_max_lat, 6),
                'min_lng': round(r_min_lng, 6),
                'max_lng': round(r_max_lng, 6),
                'notes': f'{dist_note} km ({source_label})'.strip() if dist_note else source_label,
                'source': source_label,
                'last_verified': '2026-11-25',
                'is_sample': False,
            })

    # Re-enrich proper Lipa/Batangas routes with known local corridor stops within 120m
    # (keeps Batangas-Lipa 21 intermediate stops intact for RouteDetailScreen & fallback)
    local_places = [
        p for p in places_by_norm.values()
        if p['source'].startswith('proper_')
    ]
    stops_by_route: dict[str, set[str]] = {}
    for st in stops_out:
        stops_by_route.setdefault(st['route_id'], set()).add(st['stop_name'].lower())

    for route in routes_out:
        if not route['source'].startswith('proper_'):
            continue
        rid = route['id']
        raw_geom = geometries_out[rid]
        poly = (
            raw_geom
            if isinstance(raw_geom[0][0], (int, float))
            else [p for seg in raw_geom for p in seg]
        )
        existing = stops_by_route.get(rid, set())
        extra: list[tuple[int, str, float, float]] = []
        for lp in local_places:
            if lp['name'].lower() in existing:
                continue
            plat, plng = lp['latitude'], lp['longitude']
            best_km = float('inf')
            best_i = 0
            for pi, (glat, glng) in enumerate(poly):
                dkm = math.hypot((glat - plat) * 111.0, (glng - plng) * 107.0)
                if dkm < best_km:
                    best_km = dkm
                    best_i = pi
            if best_km <= 0.12:
                extra.append((best_i, lp['name'], plat, plng))
                existing.add(lp['name'].lower())
        if extra:
            current = [s for s in stops_out if s['route_id'] == rid]
            stops_out = [s for s in stops_out if s['route_id'] != rid]
            merged: list[tuple[int, str, float, float]] = []
            for s in current:
                slat, slng = s['latitude'], s['longitude']
                bi = min(
                    range(len(poly)),
                    key=lambda pi: (poly[pi][0] - slat) ** 2 + (poly[pi][1] - slng) ** 2,
                )
                merged.append((bi, s['stop_name'], slat, slng))
            merged.extend(extra)
            merged.sort(key=lambda x: x[0])
            for oi, (_, sname, slat, slng) in enumerate(merged, start=1):
                stops_out.append({
                    'id': f'stop_{rid}_{oi}',
                    'route_id': rid,
                    'stop_order': oi,
                    'stop_name': sname,
                    'latitude': slat,
                    'longitude': slng,
                    'source': route['source'],
                    'last_verified': '2026-11-25',
                    'is_sample': False,
                })

    places_list = sorted(places_by_norm.values(), key=lambda p: p['name'].lower())

    meta = {
        'data_version': '1.1.0',
        'bounding_box': {
            'min_lat': round(g_min_lat - 0.05, 4),
            'max_lat': round(g_max_lat + 0.05, 4),
            'min_lng': round(g_min_lng - 0.05, 4),
            'max_lng': round(g_max_lng + 0.05, 4),
        },
        'source': 'GPX Route Import (proper_* & BiyaheLink scraped GPX)',
        'last_verified': '2026-12-07',
        'is_sample': False,
    }

    # Tiered fare rules normalized from FARE_ESTIMATED.md (Sept 28, 2026 matrices + fallback estimates)
    fare_rules = [
        # Jeepney
        {'id': 'fare_jeepney_traditional', 'mode': 'jeepney', 'service_class': 'traditional', 'service_label': 'Traditional Jeepney', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 14.0, 'base_distance_km': 4.0, 'per_additional_km': 2.0, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB Official Fare Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_jeepney_modern', 'mode': 'jeepney', 'service_class': 'modern', 'service_label': 'Modern Jeepney', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 17.0, 'base_distance_km': 4.0, 'per_additional_km': 2.4, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB Official Fare Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        # Bus
        {'id': 'fare_bus_prov_aircon', 'mode': 'bus', 'service_class': 'provincial_aircon', 'service_label': 'Provincial Aircon', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 12.25, 'base_distance_km': 5.0, 'per_additional_km': 2.45, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB Provincial Bus Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_bus_prov_ordinary', 'mode': 'bus', 'service_class': 'provincial_ordinary', 'service_label': 'Provincial Ordinary', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 12.0, 'base_distance_km': 5.0, 'per_additional_km': 2.2, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB Provincial Bus Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_bus_city_ordinary', 'mode': 'bus', 'service_class': 'ordinary_city', 'service_label': 'City Ordinary', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 15.0, 'base_distance_km': 5.0, 'per_additional_km': 2.49, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB City Bus Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_bus_city_aircon', 'mode': 'bus', 'service_class': 'aircon_city', 'service_label': 'City Aircon', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 18.0, 'base_distance_km': 5.0, 'per_additional_km': 2.98, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB City Bus Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_bus_prov_deluxe', 'mode': 'bus', 'service_class': 'provincial_deluxe', 'service_label': 'Provincial Deluxe', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 13.0, 'base_distance_km': 5.0, 'per_additional_km': 2.6, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB Provincial Bus Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_bus_prov_super_deluxe', 'mode': 'bus', 'service_class': 'provincial_super_deluxe', 'service_label': 'Provincial Super Deluxe', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 13.5, 'base_distance_km': 5.0, 'per_additional_km': 2.7, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB Provincial Bus Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_bus_prov_luxury', 'mode': 'bus', 'service_class': 'provincial_luxury', 'service_label': 'Provincial Luxury', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 16.75, 'base_distance_km': 5.0, 'per_additional_km': 3.35, 'discount_pct': 20.0, 'confidence': 'official', 'effective_date': '2026-09-28', 'source': 'LTFRB Provincial Bus Matrix (Sept 2026)', 'source_url': 'https://ltfrb.gov.ph/', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_bus_p2p', 'mode': 'bus', 'service_class': 'p2p', 'service_label': 'P2P Express Bus', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 80.0, 'max_base_fare': 200.0, 'base_distance_km': 5.0, 'per_additional_km': 10.0, 'max_per_additional_km': 20.0, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'Estimated P2P Express Tariff Range', 'last_verified': '2026-11-25', 'is_sample': False},
        # Share Taxi / UV Express & Van
        {'id': 'fare_uv_traditional', 'mode': 'share_taxi', 'service_class': 'traditional_uv', 'service_label': 'Traditional UV Express', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 15.0, 'max_base_fare': 25.0, 'base_distance_km': 4.0, 'per_additional_km': 2.6, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'Estimated Traditional UV Express Range', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_uv_modern', 'mode': 'share_taxi', 'service_class': 'modern_uv', 'service_label': 'Modern UV Express', 'is_default': False, 'fare_type': 'distance_based', 'base_fare': 18.0, 'max_base_fare': 30.0, 'base_distance_km': 4.0, 'per_additional_km': 3.0, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'Estimated Modern UV Express Range', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_van_standard', 'mode': 'van', 'service_class': 'commuter_van', 'service_label': 'Commuter Van', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 25.0, 'max_base_fare': 45.0, 'base_distance_km': 4.0, 'per_additional_km': 3.0, 'max_per_additional_km': 4.5, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'Estimated Provincial Van Range', 'last_verified': '2026-11-25', 'is_sample': False},
        # Tricycle
        {'id': 'fare_tricycle_toda', 'mode': 'tricycle', 'service_class': 'toda_standard', 'service_label': 'City / Municipal TODA', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 20.0, 'max_base_fare': 40.0, 'base_distance_km': 2.0, 'per_additional_km': 5.0, 'max_per_additional_km': 15.0, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'Municipal Ordinance / Est. Matrix', 'source_url': 'https://www.batangascity.gov.ph/web/images/Ordinances2021/ORD2021-14.pdf', 'last_verified': '2026-11-25', 'is_sample': False},
        # Rail (station matrix via fixed_fares prioritized; distance fallback here)
        {'id': 'fare_light_rail', 'mode': 'light_rail', 'service_class': 'station_distance_fallback', 'service_label': 'LRT / MRT Distance Fallback', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 15.0, 'base_distance_km': 2.0, 'per_additional_km': 1.2, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'DOTr Rail Distance Fallback (pending station matrix)', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_subway', 'mode': 'subway', 'service_class': 'station_distance_fallback', 'service_label': 'Rapid Rail Distance Fallback', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 15.0, 'base_distance_km': 2.0, 'per_additional_km': 1.2, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'DOTr Rail Distance Fallback (pending station matrix)', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_railway', 'mode': 'railway', 'service_class': 'commuter_rail_fallback', 'service_label': 'Railway Distance Fallback', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 15.0, 'base_distance_km': 5.0, 'per_additional_km': 1.5, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'PNR / NSCR Distance Fallback (pending station matrix)', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_train', 'mode': 'train', 'service_class': 'commuter_rail_fallback', 'service_label': 'Train Distance Fallback', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 15.0, 'base_distance_km': 5.0, 'per_additional_km': 1.5, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'PNR Distance Fallback (pending station matrix)', 'last_verified': '2026-11-25', 'is_sample': False},
        # Ferry & Motorboat
        {'id': 'fare_ferry', 'mode': 'ferry', 'service_class': 'passenger_ferry', 'service_label': 'Ferry / RORO Passenger', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 100.0, 'max_base_fare': 300.0, 'base_distance_km': 5.0, 'per_additional_km': 10.0, 'max_per_additional_km': 25.0, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'Estimated Maritime / Operator Tariff Range', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'fare_motorboat', 'mode': 'motorboat', 'service_class': 'pumpboat', 'service_label': 'Pumpboat / Motorboat', 'is_default': True, 'fare_type': 'distance_based', 'base_fare': 35.0, 'max_base_fare': 120.0, 'base_distance_km': 3.0, 'per_additional_km': 7.0, 'max_per_additional_km': 15.0, 'discount_pct': 20.0, 'confidence': 'estimated', 'effective_date': '2026-09-28', 'source': 'Estimated Pumpboat / Local Tariff Range', 'last_verified': '2026-11-25', 'is_sample': False},
    ]

    travel_times = [
        {'id': 'speed_jeepney', 'mode': 'jeepney', 'avg_speed_kmh': 20.0, 'notes': 'Estimated urban/highway jeepney speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_bus', 'mode': 'bus', 'avg_speed_kmh': 28.0, 'notes': 'Estimated city/provincial bus speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_tricycle', 'mode': 'tricycle', 'avg_speed_kmh': 15.0, 'notes': 'Estimated tricycle neighborhood speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_share_taxi', 'mode': 'share_taxi', 'avg_speed_kmh': 26.0, 'notes': 'Estimated UV Express / share taxi speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_van', 'mode': 'van', 'avg_speed_kmh': 32.0, 'notes': 'Estimated commuter van speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_light_rail', 'mode': 'light_rail', 'avg_speed_kmh': 35.0, 'notes': 'Estimated LRT/MRT speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_subway', 'mode': 'subway', 'avg_speed_kmh': 35.0, 'notes': 'Estimated rapid transit speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_railway', 'mode': 'railway', 'avg_speed_kmh': 40.0, 'notes': 'Estimated commuter rail speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_train', 'mode': 'train', 'avg_speed_kmh': 40.0, 'notes': 'Estimated train speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_ferry', 'mode': 'ferry', 'avg_speed_kmh': 24.0, 'notes': 'Estimated RORO / ferry speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
        {'id': 'speed_motorboat', 'mode': 'motorboat', 'avg_speed_kmh': 18.0, 'notes': 'Estimated motorboat speed.', 'source': 'SakaySaan Speed Profile', 'last_verified': '2026-11-25', 'is_sample': False},
    ]

    fare_history = [
        {
            'id': 'ltfrb_2026_09_jeepney',
            'mode': 'jeepney',
            'old_fare': 13.0,
            'new_fare': 14.0,
            'effective_date': '2026-09-28',
            'announcement_text': 'LTFRB Traditional PUJ minimum fare adjustment (first 4 km: PHP 14.00 regular; Modern PUJ PHP 17.00).',
            'source': 'https://ltfrb.gov.ph/',
            'last_verified': '2026-11-25',
            'is_sample': False,
        },
        {
            'id': 'ltfrb_2026_09_bus',
            'mode': 'bus',
            'old_fare': None,
            'new_fare': 15.0,
            'effective_date': '2026-09-28',
            'announcement_text': 'LTFRB City & Provincial Bus updated base fare matrix (City Ordinary PHP 15.00; Provincial Aircon PHP 12.25 for first 5 km).',
            'source': 'https://ltfrb.gov.ph/',
            'last_verified': '2026-11-25',
            'is_sample': False,
        },
    ]

    def write_json(fname: str, data: Any, indent: int | None = 2) -> None:
        raw = json.dumps(data, ensure_ascii=False, indent=indent)
        (assets_dir / fname).write_text(raw, encoding='utf-8')

    write_json('meta.json', meta)
    write_json('places.json', places_list)
    write_json('jeepney_routes.json', routes_out)
    write_json('route_stops.json', stops_out)
    write_json('fare_rules.json', fare_rules)
    write_json('travel_time_rules.json', travel_times)
    write_json('fare_history.json', fare_history)
    write_json('tricycle_zones.json', [])
    write_json('tricycle_zone_places.json', [])
    write_json('fixed_fares.json', [])
    write_json('route_geometries.json', geometries_out, indent=None)

    geom_kb = (assets_dir / 'route_geometries.json').stat().st_size / 1024.0
    print(f'Routes by mode: {json.dumps(mode_counts, indent=2)}')
    print(f'TOTAL: {len(places_list)} places, {len(routes_out)} routes, {len(stops_out)} stops')
    print(f'route_geometries.json size: {geom_kb:.1f} KB')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
