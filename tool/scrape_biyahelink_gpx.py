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
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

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

    if not waypoints and trk_segments:
        first_pt = trk_segments[0][0]
        last_pt = trk_segments[-1][-1]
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
    return parser.parse_args()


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
                stops=stops if isinstance(stops, list) else [],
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
