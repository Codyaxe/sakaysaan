#!/usr/bin/env python3
"""Scrape transit routes from BiyaheLink region/province pages and save as GPX 1.1 files.

Defaults to scraping all three BiyaheLink Philippine regions:
  - https://biyahelink.app/routes/metro-manila
  - https://biyahelink.app/routes/luzon-provincial
  - https://biyahelink.app/routes/visayas-mindanao

Outputs are grouped under <output-dir>/scrape_<vehicle_type>_gpx/ (e.g.
data/scrape_jeepney_gpx/, data/scrape_bus_gpx/).

Examples:
  python tool/scrape_biyahelink_gpx.py --skip-existing
  python tool/scrape_biyahelink_gpx.py --types jeepney,bus --skip-existing
  python tool/scrape_biyahelink_gpx.py --region luzon-provincial --filter lipa
  python tool/scrape_biyahelink_gpx.py --province batangas --types jeepney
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
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

OSM_STOP_ROLES = frozenset({
    'stop',
    'stop_entry_only',
    'stop_exit_only',
    'platform',
    'platform_entry_only',
    'platform_exit_only',
})
OSM_API_BASE = 'https://api.openstreetmap.org/api/0.6'
GPX_NS = {'g': 'http://www.topografix.com/GPX/1/1'}

DEFAULT_REGIONS = (
    'metro-manila',
    'luzon-provincial',
    'visayas-mindanao',
)

DEFAULT_COLOR_BY_TYPE = {
    'jeepney': '1A4FD6',
    'bus': 'E53935',
    'share_taxi': '8E24AA',
    'railway': 'FB8C00',
    'ferry': '00897B',
}

CSS_COLOR_TO_HEX = {
    'red': 'E53935',
    'blue': '1E88E5',
    'green': '43A047',
    'yellow': 'FBC02D',
    'orange': 'FB8C00',
    'purple': '8E24AA',
    'violet': '8E24AA',
    'pink': 'D81B60',
    'magenta': 'C2185B',
    'teal': '00897B',
    'cyan': '00ACC1',
    'brown': '6D4C41',
    'black': '212121',
    'gray': '757575',
    'grey': '757575',
}

RSC_PUSH_RE = re.compile(
    r'self\.__next_f\.push\(\[1,"(.*?)"\]\)</script>',
    re.DOTALL,
)


_HAS_CURL = shutil.which('curl.exe') is not None


def fetch_text(url: str, timeout: int = 20) -> str:
    """Fetch URL fast over IPv4 via curl.exe on Windows (avoids Python IPv6/SSL hangs),
    or urllib on non-Windows hosts."""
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
            return proc.stdout

    req = urllib.request.Request(
        url,
        headers={
            'User-Agent': 'SakaySaanScraper/1.0 (+https://github.com/sakaysaan)',
            'Accept': 'text/html,application/xhtml+xml,application/json',
        },
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode('utf-8', errors='replace')


def _hav_m(a: tuple[float, float], b: tuple[float, float]) -> float:
    r = 6371000.0
    la1, lo1 = math.radians(a[0]), math.radians(a[1])
    la2, lo2 = math.radians(b[0]), math.radians(b[1])
    h = (
        math.sin((la2 - la1) / 2) ** 2
        + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    )
    return 2.0 * r * math.asin(math.sqrt(min(1.0, h)))


def _norm_stop_name(name: str) -> str:
    return re.sub(r'[^a-z0-9]+', ' ', name.lower()).strip()


def _fetch_osm_json(url: str, timeout: int = 30) -> tuple[int, Any | None]:
    user_agent = 'SakaySaanScraper/1.0 (+https://github.com/sakaysaan)'
    for attempt in range(5):
        status = 0
        body = ''
        if os.name == 'nt' and _HAS_CURL:
            proc = subprocess.run(
                [
                    'curl.exe',
                    '-4',
                    '-sS',
                    '-w',
                    '\n%{http_code}',
                    '-m',
                    str(timeout),
                    '-A',
                    user_agent,
                    '-H',
                    'Accept: application/json',
                    url,
                ],
                capture_output=True,
                text=True,
                encoding='utf-8',
                errors='replace',
                check=False,
            )
            if proc.stdout:
                lines = proc.stdout.rsplit('\n', 1)
                if len(lines) == 2 and lines[1].strip().isdigit():
                    body = lines[0]
                    status = int(lines[1].strip())
                elif proc.stdout.strip().isdigit():
                    status = int(proc.stdout.strip())
                    body = ''
        else:
            req = urllib.request.Request(
                url,
                headers={
                    'User-Agent': user_agent,
                    'Accept': 'application/json',
                },
            )
            try:
                with urllib.request.urlopen(req, timeout=timeout) as resp:
                    status = getattr(resp, 'status', 200)
                    body = resp.read().decode('utf-8', errors='replace')
            except urllib.error.HTTPError as exc:
                status = exc.code
                body = exc.read().decode('utf-8', errors='replace')
            except urllib.error.URLError:
                status = 0

        if status == 200:
            try:
                return 200, json.loads(body)
            except json.JSONDecodeError:
                return 502, None
        if status in (404, 410):
            return status, None
        if status in (0, 429, 500, 502, 503, 504):
            time.sleep(min(10.0, 1.5 * (attempt + 1)))
            continue
        return status, None
    return 0, None


def fetch_osm_elements_batch(
    kind: str,
    ids: list[int],
    chunk_size: int,
) -> dict[int, dict[str, Any]]:
    unique_ids = sorted({int(i) for i in ids if isinstance(i, int) and i > 0})
    if not unique_ids:
        return {}

    out: dict[int, dict[str, Any]] = {}

    def fetch_chunk(chunk: list[int]) -> None:
        if not chunk:
            return
        url = f'{OSM_API_BASE}/{kind}.json?{kind}=' + ','.join(map(str, chunk))
        status, payload = _fetch_osm_json(url)
        if status == 200 and isinstance(payload, dict):
            for el in payload.get('elements') or []:
                if isinstance(el, dict) and isinstance(el.get('id'), int):
                    out[el['id']] = el
            return
        if status in (404, 410):
            if len(chunk) == 1:
                return
            mid = len(chunk) // 2
            fetch_chunk(chunk[:mid])
            fetch_chunk(chunk[mid:])
            return
        print(
            f'WARN: OSM {kind} batch failed (status={status}, count={len(chunk)})',
            file=sys.stderr,
        )

    total_chunks = (len(unique_ids) + chunk_size - 1) // chunk_size
    for idx in range(0, len(unique_ids), chunk_size):
        chunk = unique_ids[idx : idx + chunk_size]
        fetch_chunk(chunk)
        if total_chunks > 4 and ((idx // chunk_size) + 1) % 5 == 0:
            print(
                f'  OSM {kind}: {(idx // chunk_size) + 1}/{total_chunks} chunks '
                f'({len(out)} fetched)',
                flush=True,
            )
        time.sleep(0.05)

    return out


def fetch_osm_stops_for_relations(
    relation_ids: list[int],
) -> dict[int, list[dict[str, Any]]]:
    unique_rels = sorted({int(r) for r in relation_ids if isinstance(r, int) and r > 0})
    if not unique_rels:
        return {}

    print(f'Fetching {len(unique_rels)} OSM relations for stop/platform members...', flush=True)
    relations = fetch_osm_elements_batch('relations', unique_rels, chunk_size=80)

    node_ids: set[int] = set()
    way_ids: set[int] = set()
    for rel in relations.values():
        for mem in rel.get('members') or []:
            if not isinstance(mem, dict):
                continue
            if mem.get('role', '') not in OSM_STOP_ROLES:
                continue
            mtype = mem.get('type')
            mref = mem.get('ref')
            if not isinstance(mref, int):
                continue
            if mtype == 'node':
                node_ids.add(mref)
            elif mtype == 'way':
                way_ids.add(mref)

    print(
        f'Fetching {len(way_ids)} platform ways and {len(node_ids)} initial stop nodes...',
        flush=True,
    )
    ways = fetch_osm_elements_batch('ways', sorted(way_ids), chunk_size=100)
    for way in ways.values():
        for nid in way.get('nodes') or []:
            if isinstance(nid, int):
                node_ids.add(nid)

    nodes = fetch_osm_elements_batch('nodes', sorted(node_ids), chunk_size=300)

    stops_by_rel: dict[int, list[dict[str, Any]]] = {}
    for rel_id, rel in relations.items():
        ordered_stops: list[dict[str, Any]] = []
        last_norm = ''
        last_coord: tuple[float, float] | None = None

        for mem in rel.get('members') or []:
            if not isinstance(mem, dict):
                continue
            if mem.get('role', '') not in OSM_STOP_ROLES:
                continue
            mtype = mem.get('type')
            mref = mem.get('ref')
            if not isinstance(mref, int):
                continue

            lat: float | None = None
            lon: float | None = None
            tags: dict[str, Any] = {}

            if mtype == 'node':
                el = nodes.get(mref)
                if not el:
                    continue
                if isinstance(el.get('lat'), (int, float)) and isinstance(
                    el.get('lon'), (int, float)
                ):
                    lat = float(el['lat'])
                    lon = float(el['lon'])
                tags = el.get('tags') or {}
            elif mtype == 'way':
                el = ways.get(mref)
                if not el:
                    continue
                wpts = [
                    nodes[nid]
                    for nid in (el.get('nodes') or [])
                    if nid in nodes
                    and isinstance(nodes[nid].get('lat'), (int, float))
                    and isinstance(nodes[nid].get('lon'), (int, float))
                ]
                if wpts:
                    lat = sum(float(p['lat']) for p in wpts) / len(wpts)
                    lon = sum(float(p['lon']) for p in wpts) / len(wpts)
                tags = el.get('tags') or {}
            else:
                continue

            if lat is None or lon is None:
                continue

            stop_name = ''
            for tag_key in ('name', 'official_name', 'alt_name', 'description', 'ref'):
                val = str(tags.get(tag_key) or '').strip()
                if val and any(ch.isalnum() for ch in val):
                    stop_name = val
                    break
            if not stop_name:
                continue

            norm = _norm_stop_name(stop_name)
            coord = (lat, lon)
            if (
                last_coord is not None
                and norm == last_norm
                and _hav_m(last_coord, coord) <= 400.0
            ):
                continue

            ordered_stops.append({'lat': lat, 'lon': lon, 'name': stop_name})
            last_norm = norm
            last_coord = coord

        if ordered_stops:
            stops_by_rel[rel_id] = ordered_stops

    return stops_by_rel


def extract_rsc_payload(page_html: str) -> str:
    """Decode Next.js App Router self.__next_f.push payload chunks into plain text."""
    parts: list[str] = []
    for raw_chunk in RSC_PUSH_RE.findall(page_html):
        try:
            parts.append(json.loads('"' + raw_chunk + '"'))
        except json.JSONDecodeError:
            parts.append(raw_chunk)
    return '\n'.join(parts)


def extract_json_value_after_key(text: str, key: str) -> Any | None:
    """Find `"key":` in decoded RSC text and parse the JSON value using raw_decode."""
    decoder = json.JSONDecoder()
    marker = f'"{key}":'
    pos = 0
    while True:
        idx = text.find(marker, pos)
        if idx < 0:
            return None
        val_start = idx + len(marker)
        while val_start < len(text) and text[val_start].isspace():
            val_start += 1
        try:
            value, _ = decoder.raw_decode(text, val_start)
            return value
        except json.JSONDecodeError:
            pos = val_start


def sanitize_filename(name: str) -> str:
    cleaned = re.sub(r'[<>:"/\\|?*\x00-\x1f]', '-', name)
    cleaned = re.sub(r'\s+', ' ', cleaned).strip(' .')
    return cleaned or 'route'


def sanitize_folder_type(route_type: str) -> str:
    slug = re.sub(r'[^a-z0-9]+', '_', route_type.strip().lower()).strip('_')
    return slug or 'unknown'


def build_gpx(
    *,
    route: dict[str, Any],
    lines: list[Any],
    stops: list[Any],
) -> str:
    route_id = route.get('id', '')
    ref = str(route.get('ref') or '').strip()
    name = str(route.get('name') or f'Route {route_id}').strip()
    route_type = str(route.get('route_type') or 'jeepney').strip()
    from_stop = str(route.get('from_stop') or '').strip()
    to_stop = str(route.get('to_stop') or '').strip()
    distance_km = route.get('distance_km')
    osm_id = route.get('osm_relation_id')
    raw_colour = str(route.get('colour') or '').strip().lstrip('#').lower()
    if re.fullmatch(r'[0-9a-f]{6}', raw_colour):
        color = raw_colour.upper()
    elif raw_colour in CSS_COLOR_TO_HEX:
        color = CSS_COLOR_TO_HEX[raw_colour]
    else:
        color = DEFAULT_COLOR_BY_TYPE.get(route_type.lower(), '1A4FD6')

    # Normalize track segments: [[lat, lon], ...]
    trk_segments: list[list[tuple[float, float]]] = []
    for seg in lines:
        if not isinstance(seg, list):
            continue
        pts: list[tuple[float, float]] = []
        for coord in seg:
            if (
                isinstance(coord, (list, tuple))
                and len(coord) >= 2
                and isinstance(coord[0], (int, float))
                and isinstance(coord[1], (int, float))
            ):
                # BiyaheLink GeoJSON order is [lng, lat]
                pts.append((float(coord[1]), float(coord[0])))
        if len(pts) >= 2:
            trk_segments.append(pts)

    waypoints: list[tuple[float, float, str]] = []
    for s in stops:
        if not isinstance(s, dict):
            continue
        lat = s.get('lat', s.get('latitude'))
        lon = s.get('lon', s.get('lng', s.get('longitude')))
        sname = str(s.get('name') or s.get('stop_name') or '').strip()
        if isinstance(lat, (int, float)) and isinstance(lon, (int, float)) and sname:
            waypoints.append((float(lat), float(lon), sname))

    if trk_segments:
        first_pt = trk_segments[0][0]
        last_pt = trk_segments[-1][-1]
        if waypoints:
            if (
                from_stop
                and _norm_stop_name(from_stop) != _norm_stop_name(waypoints[0][2])
                and _hav_m(first_pt, (waypoints[0][0], waypoints[0][1])) > 500.0
            ):
                waypoints.insert(0, (first_pt[0], first_pt[1], from_stop))
            if (
                to_stop
                and _norm_stop_name(to_stop) != _norm_stop_name(waypoints[-1][2])
                and _hav_m(last_pt, (waypoints[-1][0], waypoints[-1][1])) > 500.0
            ):
                waypoints.append((last_pt[0], last_pt[1], to_stop))
        else:
            if from_stop:
                waypoints.append((first_pt[0], first_pt[1], from_stop))
            if to_stop and to_stop != from_stop:
                waypoints.append((last_pt[0], last_pt[1], to_stop))

    desc_parts = [
        f'type={route_type}',
        if_part('ref', ref),
        if_part('from', from_stop),
        if_part('to', to_stop),
        if_part('distance_km', distance_km),
        if_part('osm_relation_id', osm_id),
        f'biyahelink_id={route_id}',
    ]
    desc = ', '.join(p for p in desc_parts if p)

    out: list[str] = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<gpx creator="SakaySaan BiyaheLink Scraper" version="1.1"',
        '  xmlns="http://www.topografix.com/GPX/1/1"',
        '  xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"',
        '  xmlns:gpx_style="http://www.topografix.com/GPX/gpx_style/0/2"',
        '  xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd http://www.topografix.com/GPX/gpx_style/0/2 http://www.topografix.com/GPX/gpx_style/0/2/gpx_style.xsd">',
        '  <metadata>',
        f'    <name>{html.escape(name)}</name>',
        f'    <desc>{html.escape(desc)}</desc>',
        '  </metadata>',
    ]

    for lat, lon, wname in waypoints:
        out.append(
            f'  <wpt lat="{lat:.6f}" lon="{lon:.6f}">'
            f'<name>{html.escape(wname)}</name></wpt>'
        )

    out.extend([
        '  <trk>',
        f'    <name>{html.escape(name)}</name>',
        f'    <type>{html.escape(route_type)}</type>',
        '    <extensions>',
        '      <gpx_style:line>',
        f'        <gpx_style:color>{color}</gpx_style:color>',
        '        <gpx_style:opacity>0.9</gpx_style:opacity>',
        '        <gpx_style:width>4</gpx_style:width>',
        '      </gpx_style:line>',
        '    </extensions>',
    ])

    for pts in trk_segments:
        out.append('    <trkseg>')
        for lat, lon in pts:
            out.append(f'      <trkpt lat="{lat:.6f}" lon="{lon:.6f}"/>')
        out.append('    </trkseg>')

    out.append('  </trk>')
    out.append('</gpx>')
    return '\n'.join(out) + '\n'


def if_part(label: str, val: Any) -> str:
    if val is None or str(val).strip() == '':
        return ''
    return f'{label}={val}'


def parse_args() -> argparse.Namespace:
    default_out = str(Path(__file__).resolve().parent.parent / 'data')
    parser = argparse.ArgumentParser(
        description='Scrape BiyaheLink routes into GPX folders grouped by vehicle type.'
    )
    parser.add_argument(
        '--region',
        default=None,
        help=(
            'Comma-separated region slug(s) (metro-manila,luzon-provincial,'
            'visayas-mindanao) or "all". Used by default when --province and --url are omitted.'
        ),
    )
    parser.add_argument(
        '--province',
        default=None,
        help='Optional comma-separated BiyaheLink province slug(s) (e.g. batangas,laguna).',
    )
    parser.add_argument(
        '--url',
        default=None,
        help='Optional comma-separated full BiyaheLink index URL(s).',
    )
    parser.add_argument(
        '--types',
        default='all',
        help='Comma-separated route_type filter (e.g. jeepney,bus,share_taxi) or "all" (default: all).',
    )
    parser.add_argument(
        '--filter',
        default=None,
        help='Optional case-insensitive substring filter on route name, ref, from_stop, or to_stop.',
    )
    parser.add_argument(
        '--output-dir',
        default=default_out,
        help=f'Base output folder (default: {default_out}). Outputs go to <output-dir>/scrape_<type>_gpx/.',
    )
    parser.add_argument(
        '--workers',
        type=int,
        default=12,
        help='Number of parallel download workers (default: 12).',
    )
    parser.add_argument(
        '--delay',
        type=float,
        default=0.0,
        help='Seconds to sleep per worker after a route fetch (default: 0.0).',
    )
    parser.add_argument(
        '--limit',
        type=int,
        default=0,
        help='Optional max number of routes to scrape (0 = no limit).',
    )
    parser.add_argument(
        '--skip-existing',
        action='store_true',
        help='Skip fetching routes whose target GPX file already exists.',
    )
    parser.add_argument(
        '--refresh-osm-stops',
        action='store_true',
        help=(
            'Enrich existing BiyaheLink GPX files under <output-dir>/scrape_*_gpx/ '
            'with ordered intermediate stops fetched from OpenStreetMap via osm_relation_id.'
        ),
    )
    return parser.parse_args()


def _parse_desc_kv(desc: str) -> dict[str, str]:
    fields: dict[str, str] = {}
    key_pattern = re.compile(
        r'(?:^|,\s*)(type|ref|from|to|distance_km|osm_relation_id|biyahelink_id)='
    )
    matches = list(key_pattern.finditer(desc))
    for i, m in enumerate(matches):
        key = m.group(1)
        val_start = m.end()
        val_end = matches[i + 1].start() if i + 1 < len(matches) else len(desc)
        fields[key] = desc[val_start:val_end].strip()
    return fields


def refresh_osm_stops(out_root: Path, filter_needle: str | None) -> int:
    needle = filter_needle.strip().lower() if filter_needle else None
    candidates: list[tuple[Path, int, str, str, tuple[float, float] | None, tuple[float, float] | None, int]] = []
    files_scanned = 0

    for gpx_path in sorted(out_root.glob('scrape_*_gpx/*.gpx')):
        if gpx_path.parent.name == 'scrape_sakay_jeeps_gpx':
            continue
        if needle and needle not in gpx_path.name.lower():
            continue
        files_scanned += 1
        try:
            tree = ET.parse(gpx_path)
        except ET.ParseError as exc:
            print(f'WARN skip broken GPX {gpx_path}: {exc}', file=sys.stderr)
            continue

        root = tree.getroot()
        desc = (root.findtext('g:metadata/g:desc', default='', namespaces=GPX_NS) or '').strip()
        kv = _parse_desc_kv(desc)
        rel_str = kv.get('osm_relation_id', '').strip()
        if not rel_str.isdigit():
            continue
        rel_id = int(rel_str)
        from_stop = kv.get('from', '').strip()
        to_stop = kv.get('to', '').strip()

        existing_wpts = len(root.findall('g:wpt', GPX_NS))
        trkpts = root.findall('.//g:trkpt', GPX_NS)
        first_pt: tuple[float, float] | None = None
        last_pt: tuple[float, float] | None = None
        if trkpts:
            f_lat, f_lon = trkpts[0].attrib.get('lat'), trkpts[0].attrib.get('lon')
            l_lat, l_lon = trkpts[-1].attrib.get('lat'), trkpts[-1].attrib.get('lon')
            if f_lat and f_lon:
                first_pt = (float(f_lat), float(f_lon))
            if l_lat and l_lon:
                last_pt = (float(l_lat), float(l_lon))

        candidates.append((
            gpx_path,
            rel_id,
            from_stop,
            to_stop,
            first_pt,
            last_pt,
            existing_wpts,
        ))

    rel_ids = [c[1] for c in candidates]
    osm_stops_map = fetch_osm_stops_for_relations(rel_ids)

    files_updated = 0
    total_before = sum(c[6] for c in candidates)
    total_after = 0

    wpt_block_re = re.compile(r'(</metadata>\s*\r?\n)(.*?)([ \t]*<trk\b)', re.DOTALL)

    for gpx_path, rel_id, from_stop, to_stop, first_pt, last_pt, existing_wpts in candidates:
        osm_stops = osm_stops_map.get(rel_id)
        if not osm_stops:
            total_after += existing_wpts
            continue

        waypoints: list[tuple[float, float, str]] = [
            (float(s['lat']), float(s['lon']), str(s['name']))
            for s in osm_stops
        ]
        if (
            first_pt is not None
            and from_stop
            and _norm_stop_name(from_stop) != _norm_stop_name(waypoints[0][2])
            and _hav_m(first_pt, (waypoints[0][0], waypoints[0][1])) > 500.0
        ):
            waypoints.insert(0, (first_pt[0], first_pt[1], from_stop))
        if (
            last_pt is not None
            and to_stop
            and _norm_stop_name(to_stop) != _norm_stop_name(waypoints[-1][2])
            and _hav_m(last_pt, (waypoints[-1][0], waypoints[-1][1])) > 500.0
        ):
            waypoints.append((last_pt[0], last_pt[1], to_stop))

        raw_text = gpx_path.read_text(encoding='utf-8')
        wpt_lines = '\n'.join(
            f'  <wpt lat="{lat:.6f}" lon="{lon:.6f}">'
            f'<name>{html.escape(wname)}</name></wpt>'
            for lat, lon, wname in waypoints
        )
        new_text, count = wpt_block_re.subn(
            lambda m: f'{m.group(1)}{wpt_lines}\n{m.group(3)}',
            raw_text,
            count=1,
        )
        if count == 0:
            total_after += existing_wpts
            continue

        if new_text != raw_text:
            gpx_path.write_text(new_text, encoding='utf-8')
            files_updated += 1
        total_after += len(waypoints)

    print(
        f'OSM refresh complete: files_scanned={files_scanned}, '
        f'osm_ids_found={len(set(rel_ids))}, files_updated={files_updated}, '
        f'total_stops_before={total_before} -> total_stops_after={total_after}',
        flush=True,
    )
    return 0


def resolve_index_urls(args: argparse.Namespace) -> list[str]:
    if args.url:
        return [u.strip() for u in args.url.split(',') if u.strip()]
    urls: list[str] = []
    if args.province:
        for p in args.province.split(','):
            slug = p.strip().lower()
            if slug:
                urls.append(f'https://biyahelink.app/routes/provinces/{slug}')
    if args.region:
        raw_regions = (
            DEFAULT_REGIONS
            if args.region.strip().lower() == 'all'
            else [r.strip().lower() for r in args.region.split(',') if r.strip()]
        )
        for r in raw_regions:
            urls.append(f'https://biyahelink.app/routes/{r}')
    if not urls:
        urls = [f'https://biyahelink.app/routes/{r}' for r in DEFAULT_REGIONS]
    return urls


def main() -> int:
    args = parse_args()
    if args.refresh_osm_stops:
        return refresh_osm_stops(Path(args.output_dir), args.filter)

    index_urls = resolve_index_urls(args)

    routes: list[dict[str, Any]] = []
    seen_ids: set[Any] = set()

    for index_url in index_urls:
        print(f'Fetching index: {index_url}')
        index_html = fetch_text(index_url)
        index_rsc = extract_rsc_payload(index_html)
        parsed = extract_json_value_after_key(index_rsc, 'routes')
        if not isinstance(parsed, list):
            print(
                f'WARN: Could not locate routes list in {index_url}',
                file=sys.stderr,
            )
            continue
        added = 0
        for r in parsed:
            if not isinstance(r, dict):
                continue
            rid = r.get('id')
            if rid is not None and rid in seen_ids:
                continue
            if rid is not None:
                seen_ids.add(rid)
            routes.append(r)
            added += 1
        print(f'  -> {len(parsed)} routes listed ({added} unique added)')

    if not routes:
        print('ERROR: No routes found across any index URL.', file=sys.stderr)
        return 1

    want_all = args.types.strip().lower() == 'all'
    wanted_types = {
        t.strip().lower() for t in args.types.split(',') if t.strip()
    }
    needle = args.filter.strip().lower() if args.filter else None

    selected: list[dict[str, Any]] = []
    for r in routes:
        rtype = str(r.get('route_type') or '').strip().lower()
        if not want_all and rtype not in wanted_types:
            continue
        if needle:
            haystack = ' '.join(
                str(r.get(k) or '')
                for k in ('name', 'ref', 'from_stop', 'to_stop')
            ).lower()
            if needle not in haystack:
                continue
        selected.append(r)

    if args.limit > 0:
        selected = selected[: args.limit]

    print(
        f'Total unique routes: {len(routes)}; matching filter: {len(selected)} '
        f'(types={args.types}, filter={args.filter or "none"}).'
    )

    out_root = Path(args.output_dir)

    osm_ids_to_prefetch: list[int] = []
    for r in selected:
        oid = r.get('osm_relation_id')
        if isinstance(oid, int) and oid > 0:
            osm_ids_to_prefetch.append(oid)
    osm_stops_by_rel = (
        fetch_osm_stops_for_relations(osm_ids_to_prefetch)
        if osm_ids_to_prefetch
        else {}
    )

    written_counts: dict[str, int] = {}
    skipped_counts: dict[str, int] = {}
    error_count = 0
    print_lock = threading.Lock()
    counter = 0

    def process_route(r: dict[str, Any]) -> None:
        nonlocal counter, error_count
        rid = r.get('id')
        region = str(r.get('region') or 'luzon-provincial').strip()
        rtype = sanitize_folder_type(str(r.get('route_type') or 'jeepney'))
        rname = str(r.get('name') or f'route_{rid}').strip()
        ref = str(r.get('ref') or '').strip()

        folder = out_root / f'scrape_{rtype}_gpx'
        folder.mkdir(parents=True, exist_ok=True)

        prefix = f'{sanitize_filename(ref)} - ' if ref else ''
        file_stem = sanitize_filename(f'{prefix}{rname} [{rid}]')
        out_path = folder / f'{file_stem}.gpx'

        if args.skip_existing and out_path.exists():
            with print_lock:
                counter += 1
                skipped_counts[folder.name] = skipped_counts.get(folder.name, 0) + 1
                print(
                    f'[{counter}/{len(selected)}] SKIP existing {out_path.name}',
                    flush=True,
                )
            return

        detail_url = f'https://biyahelink.app/routes/{region}/{rid}'
        try:
            detail_html = fetch_text(detail_url)
            detail_rsc = extract_rsc_payload(detail_html)
            lines = extract_json_value_after_key(detail_rsc, 'lines')
            stops = extract_json_value_after_key(detail_rsc, 'stops')
            biyahe_stops = stops if isinstance(stops, list) else []
            oid = r.get('osm_relation_id')
            osm_stops = (
                osm_stops_by_rel.get(int(oid), [])
                if isinstance(oid, int)
                else []
            )
            effective_stops = (
                osm_stops
                if len(biyahe_stops) <= 2 and len(osm_stops) > len(biyahe_stops)
                else biyahe_stops
            )
            if not isinstance(lines, list) or not lines:
                with print_lock:
                    counter += 1
                    print(
                        f'[{counter}/{len(selected)}] WARN no geometry for {rid} ({rname})',
                        flush=True,
                    )
                return

            gpx_text = build_gpx(
                route=r,
                lines=lines,
                stops=effective_stops,
            )
            out_path.write_text(gpx_text, encoding='utf-8')
            pt_count = sum(len(seg) for seg in lines if isinstance(seg, list))
            with print_lock:
                counter += 1
                written_counts[folder.name] = written_counts.get(folder.name, 0) + 1
                print(
                    f'[{counter}/{len(selected)}] Saved {folder.name}/{out_path.name} '
                    f'({pt_count} pts, {r.get("distance_km")} km)',
                    flush=True,
                )
        except Exception as exc:
            with print_lock:
                counter += 1
                error_count += 1
                print(
                    f'[{counter}/{len(selected)}] ERR {detail_url}: {exc}',
                    file=sys.stderr,
                    flush=True,
                )

        if args.delay > 0:
            time.sleep(args.delay)

    workers = max(1, args.workers)
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        list(pool.map(process_route, selected))

    print('Written:', json.dumps(written_counts, indent=2), flush=True)
    if skipped_counts:
        print('Skipped existing:', json.dumps(skipped_counts, indent=2), flush=True)
    if error_count:
        print(f'Errors: {error_count}', file=sys.stderr, flush=True)
    return 0


if __name__ == '__main__':
    os.environ.setdefault('PYTHONIOENCODING', 'utf-8')
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(line_buffering=True)
    raise SystemExit(main())
