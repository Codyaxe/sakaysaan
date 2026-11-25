#!/usr/bin/env python3
"""Scrape Metro Manila & regional jeepney routes from https://explore.sakay.ph/jeeps.

Extracts route metadata (id, code, name, conveyance type, operator, origin/destination),
fare matrix text, schedules, and ordered stops per trip direction into JSON under
data/scrape_sakay_jeeps/.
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
import time
import urllib.request
from pathlib import Path
from typing import Any

INDEX_URL = 'https://explore.sakay.ph/jeeps'
BASE_URL = 'https://explore.sakay.ph'
_HAS_CURL = shutil.which('curl.exe') is not None


def fetch_text(url: str, timeout: int = 25, retries: int = 2) -> str:
    """Fetch UTF-8 HTML using curl.exe -4 on Windows (reliable IPv4/TLS) or urllib."""
    for attempt in range(retries + 1):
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
        else:
            try:
                req = urllib.request.Request(
                    url,
                    headers={'User-Agent': 'SakaySaan-DataScraper/1.0'},
                )
                with urllib.request.urlopen(req, timeout=timeout) as resp:
                    return resp.read().decode('utf-8', errors='replace')
            except Exception:
                pass
        if attempt < retries:
            time.sleep(0.5 * (attempt + 1))
    raise RuntimeError(f'Failed to fetch {url}')


def _strip_tags(raw: str) -> str:
    text = re.sub(r'<[^>]+>', ' ', raw)
    text = html.unescape(text)
    return re.sub(r'\s+', ' ', text).strip()


def parse_index(index_html: str) -> list[dict[str, str]]:
    """Extract unique /routes/... links and titles from https://explore.sakay.ph/jeeps."""
    clean = re.sub(r'data:image/[^"\']+', '', index_html)
    seen: set[str] = set()
    entries: list[dict[str, str]] = []
    for href, inner in re.findall(
        r'<a[^>]+href="(/routes/[^"]+)"[^>]*>(.*?)</a>',
        clean,
        re.S,
    ):
        if any(href.endswith(ext) for ext in ('.css', '.js', '.png', '.jpg', '.svg')):
            continue
        if href in seen:
            continue
        seen.add(href)
        entries.append({'href': href, 'title': _strip_tags(inner)})
    return entries


def parse_route_page(href: str, raw_html: str) -> dict[str, Any]:
    """Parse route metadata, fare rules, schedules, and trips from a Sakay route HTML page."""
    body_idx = raw_html.find('<body')
    body = raw_html[body_idx:] if body_idx >= 0 else raw_html
    clean = re.sub(r'data:image/[^"\']+', '', body)

    route_id = href.removeprefix('/routes/')
    h1_m = re.search(r'<h1>(.*?)</h1>', clean, re.S)
    h1_text = _strip_tags(h1_m.group(1)) if h1_m else route_id

    # Split optional route code prefix like "101: Novaliches..." or "T285: Parang..."
    code = ''
    name = h1_text
    if ':' in h1_text:
        prefix, rest = h1_text.split(':', 1)
        if prefix.strip() and len(prefix.strip()) <= 20:
            code = prefix.strip()
            name = rest.strip()

    conv_m = re.search(r'class="conveyance-icon">(.*?)</span>', clean, re.S)
    conveyance = _strip_tags(conv_m.group(1)) if conv_m else 'JEEP'

    operator = None
    origin = None
    destination = None
    details_m = re.search(r'<ul class="route-details">(.*?)</ul>', clean, re.S)
    if details_m:
        for li in re.findall(r'<li>(.*?)</li>', details_m.group(1), re.S):
            li_text = _strip_tags(li)
            if li_text.lower().startswith('operated by '):
                operator = li_text[len('Operated by '):].strip()
            elif li_text.lower().startswith('runs between '):
                between = li_text[len('Runs between '):].strip()
                parts = re.split(r'\s+and\s+', between, maxsplit=1)
                if len(parts) == 2:
                    origin, destination = parts[0].strip(), parts[1].strip()

    fares: list[str] = []
    fare_m = re.search(r'<ul class="fare">(.*?)</ul>', clean, re.S)
    if fare_m:
        for li in re.findall(r'<li[^>]*>(.*?)</li>', fare_m.group(1), re.S):
            txt = _strip_tags(li)
            if txt:
                fares.append(txt)

    schedules: list[dict[str, str]] = []
    sched_m = re.search(r'<div class="schedule">(.*?)</div>\s*</div>\s*</div>', clean, re.S)
    if sched_m:
        for h4, p in re.findall(r'<h4>(.*?)</h4>\s*<p>(.*?)</p>', sched_m.group(1), re.S):
            schedules.append({'heading': _strip_tags(h4), 'text': _strip_tags(p)})

    # Each <div class="trips"> represents one directional trip block.
    trips: list[dict[str, Any]] = []
    trip_splits = clean.split('<div class="trips">')
    for idx, block in enumerate(trip_splits[1:]):
        # Stop at footer/next major section
        end_pos = block.find('Note: </strong>')
        chunk = block[:end_pos] if end_pos >= 0 else block
        rows = re.findall(
            r'<div class="row">\s*'
            r'<div class="stop-name[^"]*">(.*?)</div>\s*'
            r'<div[^>]*>(.*?)</div>\s*'
            r'<div[^>]*>(.*?)</div>\s*</div>',
            chunk,
            re.S,
        )
        stops: list[dict[str, Any]] = []
        for order, (stop_raw, up_raw, down_raw) in enumerate(rows, start=1):
            stop_name = _strip_tags(stop_raw)
            if not stop_name:
                continue
            stops.append({
                'stop_order': order,
                'name': stop_name,
                'pickup': 'fa-chevron-circle-up' in up_raw,
                'dropoff': 'fa-chevron-circle-down' in down_raw,
            })
        heading = schedules[idx]['heading'] if idx < len(schedules) else f'Trip {idx + 1}'
        trips.append({
            'direction_index': idx,
            'heading': heading,
            'stops': stops,
        })

    return {
        'id': route_id,
        'url': BASE_URL + href,
        'code': code or route_id,
        'name': name,
        'conveyance': conveyance,
        'mode': 'jeepney',
        'operator': operator,
        'origin': origin,
        'destination': destination,
        'fare_lines': fares,
        'schedules': schedules,
        'trips': trips,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        '--out-dir',
        default='data/scrape_sakay_jeeps',
        help='Directory to write routes.json and route_stops.json',
    )
    parser.add_argument(
        '--workers',
        type=int,
        default=8,
        help='Parallel worker threads (default: 8)',
    )
    parser.add_argument(
        '--limit',
        type=int,
        default=0,
        help='Optional max routes to scrape (0 = all)',
    )
    args = parser.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    print(f'Fetching index: {INDEX_URL}')
    index_html = fetch_text(INDEX_URL)
    entries = parse_index(index_html)
    if args.limit > 0:
        entries = entries[:args.limit]
    print(f'Found {len(entries)} unique route links.')

    scraped: list[dict[str, Any]] = []
    failed: list[dict[str, str]] = []

    def worker(entry: dict[str, str]) -> dict[str, Any]:
        raw = fetch_text(BASE_URL + entry['href'])
        return parse_route_page(entry['href'], raw)

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        future_map = {pool.submit(worker, e): e for e in entries}
        done = 0
        for fut in concurrent.futures.as_completed(future_map):
            entry = future_map[fut]
            done += 1
            try:
                scraped.append(fut.result())
            except Exception as exc:
                failed.append({'href': entry['href'], 'error': str(exc)})
            if done % 50 == 0 or done == len(entries):
                print(f'  progress: {done}/{len(entries)} (ok={len(scraped)}, failed={len(failed)})')

    scraped.sort(key=lambda r: (r.get('code', ''), r.get('name', ''), r.get('id', '')))

    flat_stops: list[dict[str, Any]] = []
    unique_stop_names: set[str] = set()
    conveyance_counts: dict[str, int] = {}
    for route in scraped:
        conv = route.get('conveyance') or 'UNKNOWN'
        conveyance_counts[conv] = conveyance_counts.get(conv, 0) + 1
        for trip in route.get('trips', []):
            for stop in trip.get('stops', []):
                unique_stop_names.add(stop['name'])
                flat_stops.append({
                    'route_id': route['id'],
                    'route_code': route['code'],
                    'direction_index': trip['direction_index'],
                    'stop_order': stop['stop_order'],
                    'stop_name': stop['name'],
                    'pickup': stop['pickup'],
                    'dropoff': stop['dropoff'],
                })

    routes_path = out_dir / 'routes.json'
    stops_path = out_dir / 'route_stops.json'
    routes_path.write_text(json.dumps(scraped, ensure_ascii=False, indent=2), encoding='utf-8')
    stops_path.write_text(json.dumps(flat_stops, ensure_ascii=False, indent=2), encoding='utf-8')

    print('\nDone!')
    print(f'  Routes saved: {len(scraped)} -> {routes_path}')
    print(f'  Total trip stop rows: {len(flat_stops)} ({len(unique_stop_names)} unique stop names) -> {stops_path}')
    print(f'  Conveyance breakdown: {conveyance_counts}')
    if failed:
        print(f'  Failed ({len(failed)}): {failed[:5]}')
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
