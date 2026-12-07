#!/usr/bin/env python3
"""Standalone LTFRB Memorandum Circular (2020-2026) route ingestion pipeline.

Scrapes route-bearing LTFRB Memorandum Circulars (2020-2026 only), extracts
structured route corridors from selectable-text and scanned PDF annexes via
Gemini vision structured output (temperature=0), normalizes Philippine street
abbreviations and intersections, geocodes waypoints within the Philippines
bounding box (116.9,4.5,126.6,21.2), snaps routes onto roads via OSRM or
Valhalla, flags >15% route length variance, and persists outputs strictly in
SakaySaan's existing schema.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import html
import json
import math
import os
import re
import threading
import time
import urllib.parse
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable
from xml.etree import ElementTree as ET

import fitz  # PyMuPDF
import requests
from bs4 import BeautifulSoup
from google import genai
from google.genai import types

# ---------------------------------------------------------------------------
# Constants & Strict SakaySaan Schema Contracts
# ---------------------------------------------------------------------------

LTFRB_BASE_URL = "https://ltfrb.gov.ph"
LTFRB_ARCHIVE_URLS = (
    "https://ltfrb.gov.ph/memorandum-circulars/",
    "https://ltfrb.gov.ph/issuances/memorandum-circulars/",
)

DATE_AFTER = "2020-01-01T00:00:00"
DATE_BEFORE = "2026-12-31T23:59:59"
MIN_YEAR = 2020
MAX_YEAR = 2026

# Philippines bounding box: (min_lon, min_lat, max_lon, max_lat)
PH_BBOX = (116.9, 4.5, 126.6, 21.2)
PH_MIN_LON, PH_MIN_LAT, PH_MAX_LON, PH_MAX_LAT = PH_BBOX

DEFAULT_OSRM_URL = "https://router.project-osrm.org"
DEFAULT_VALHALLA_URL = "https://valhalla1.openstreetmap.de"
DEFAULT_GEMINI_MODEL = "gemini-2.5-flash"

ROUTE_BEARING_REGEX = re.compile(
    r"(?:\bROUTE\s+RATIONALIZATION\b|\bOPENING\s+OF\b|\bROUTE\b|\bROUTES\b"
    r"|\bLPTRP\b|\bMPUJ\b|\bPUJ\b|\bPUB\b|\bUVE\b|\bP2P\b|\bNAU\b)",
    re.IGNORECASE,
)

MC_YEAR_REGEX = re.compile(
    r"\b(?:MC|MEMORANDUM\s+CIRCULAR)\s*(?:NO\.?\s*)?(19\d{2}|20\d{2})\s*[-–—]\s*\d+\b",
    re.IGNORECASE,
)

# Exact schema keys verified against docs/ExactJsonFormat.md and DataValidator
JEEPNEY_ROUTE_KEYS = (
    "id",
    "mode",
    "code",
    "name",
    "origin",
    "destination",
    "min_lat",
    "max_lat",
    "min_lng",
    "max_lng",
    "notes",
    "source",
    "last_verified",
    "is_sample",
)
ROUTE_STOP_KEYS = (
    "id",
    "route_id",
    "stop_order",
    "stop_name",
    "latitude",
    "longitude",
    "source",
    "last_verified",
    "is_sample",
)
PLACE_KEYS = (
    "id",
    "name",
    "category",
    "latitude",
    "longitude",
    "source",
    "last_verified",
    "is_sample",
)

NCR_CITIES = frozenset({
    "caloocan",
    "las pinas",
    "las piñas",
    "makati",
    "malabon",
    "mandaluyong",
    "manila",
    "marikina",
    "muntinlupa",
    "navotas",
    "paranaque",
    "parañaque",
    "pasay",
    "pasig",
    "pateros",
    "quezon city",
    "san juan",
    "taguig",
    "valenzuela",
})

# Coarse region bounding boxes (min_lon, min_lat, max_lon, max_lat) for outlier checks
REGION_BBOXES: dict[str, tuple[float, float, float, float]] = {
    "metro manila": (120.85, 14.30, 121.18, 14.82),
    "ncr": (120.85, 14.30, 121.18, 14.82),
    "national capital region": (120.85, 14.30, 121.18, 14.82),
    "calabarzon": (120.55, 13.45, 122.40, 14.95),
    "region iv-a": (120.55, 13.45, 122.40, 14.95),
    "batangas": (120.55, 13.45, 121.55, 14.20),
    "cavite": (120.55, 14.05, 121.10, 14.52),
    "laguna": (120.95, 13.95, 121.65, 14.55),
    "rizal": (121.05, 14.30, 121.55, 14.88),
    "quezon": (121.25, 13.10, 122.75, 15.15),
    "central luzon": (119.70, 14.35, 122.35, 16.55),
    "region iii": (119.70, 14.35, 122.35, 16.55),
    "bulacan": (120.65, 14.65, 121.30, 15.30),
    "pampanga": (120.30, 14.80, 121.05, 15.35),
    "ilocos": (119.75, 15.65, 121.05, 18.65),
    "cagayan valley": (120.85, 15.75, 122.55, 21.15),
    "cordillera": (120.40, 16.15, 121.65, 18.55),
    "car": (120.40, 16.15, 121.65, 18.55),
    "mimaropa": (116.90, 7.50, 122.25, 13.65),
    "bicol": (122.40, 12.15, 124.55, 14.45),
    "western visayas": (121.80, 9.40, 123.65, 12.05),
    "central visayas": (122.80, 8.95, 124.75, 11.45),
    "cebu": (123.25, 9.35, 124.65, 11.35),
    "eastern visayas": (124.15, 9.85, 125.95, 12.75),
    "zamboanga": (121.80, 6.45, 123.75, 8.85),
    "northern mindanao": (123.45, 7.35, 125.55, 9.30),
    "davao": (125.05, 5.30, 126.60, 8.05),
    "soccsksargen": (123.85, 5.50, 125.60, 7.65),
    "caraga": (125.15, 7.90, 126.45, 10.55),
    "barmm": (119.30, 4.50, 125.05, 8.20),
}

STREET_SUFFIX_RE = re.compile(
    r"\b(?:Ave\.?|Avenue|St\.?|Street|Rd\.?|Road|Blvd\.?|Boulevard|Highway|Hwy\.?"
    r"|Dr\.?|Drive|Ext\.?|Extension|Bypass|Expy|Expressway|Service\s+Road"
    r"|Circumferential\s+Road|Radial\s+Road|C-?\d|R-?\d|EDSA)\b",
    re.IGNORECASE,
)

LANDMARK_HINT_RE = re.compile(
    r"\b(?:Terminal|Station|Market|Public\s+Market|Mall|Plaza|Rotonda|Circle"
    r"|Park|Hospital|School|University|College|Church|Cathedral|Hall|City\s+Hall"
    r"|Municipal\s+Hall|Capitol|Port|Pier|Airport|Subdivision|Village|Barangay"
    r"|Poblacion|Boundary|Crossing|Junction|Overpass|Underpass|Flyover|Bridge"
    r"|LRT|MRT|PNR|NSCR|City|Town|Proper|Center|Centre|Campus|Portal|Gate"
    r"|SM\b|Robinsons|Ayala|Trinoma|PITX|BGC)\b",
    re.IGNORECASE,
)

BOILERPLATE_LINE_RE = re.compile(
    r"^(?:WHEREAS\b|NOW,?\s+THEREFORE\b|RESOLVED\b|SO\s+ORDERED\b"
    r"|APPROVED\s*:?\s*$|ATTESTED\s*:?\s*$|REPUBLIC\s+OF\s+THE\s+PHILIPPINES\b"
    r"|DEPARTMENT\s+OF\s+TRANSPORTATION\b|LAND\s+TRANSPORTATION\s+FRANCHISING\b"
    r"|MEMORANDUM\s+CIRCULAR\s+NO\.?\s*\d{4}"
    r"|Page\s+\d+\s+of\s+\d+$)",
    re.IGNORECASE,
)

SIGNATURE_STOP_RE = re.compile(
    r"^(?:APPROVED\s+AND\s+SIGNED|DONE\s+this\s+\d+|BY\s+THE\s+BOARD\s*:|"
    r"ATTESTED\s+BY\s*:|Signed\s+and\s+sealed)",
    re.IGNORECASE,
)


class CloudflareChallengeError(RuntimeError):
    """Raised when ltfrb.gov.ph presents an interactive Cloudflare challenge."""


# ---------------------------------------------------------------------------
# Data Structures (Internal Pipeline Only)
# ---------------------------------------------------------------------------

@dataclass
class IssuanceRecord:
    title: str
    date_str: str
    url: str
    pdf_urls: list[str]
    mc_number: str = ""
    source_channel: str = "wp_rest"


@dataclass
class PdfPageContent:
    page_number: int
    raw_text: str
    cleaned_text: str
    needs_vision: bool
    image_bytes: bytes | None = None


@dataclass
class NormalizedWaypoint:
    stop_name: str
    geocode_query: str
    latitude: float | None = None
    longitude: float | None = None
    geocode_source: str | None = None


@dataclass
class ExtractedRoute:
    mc_number: str
    effective_date: str
    route_code: str
    route_name: str
    mode: str
    origin: str
    destination: str
    city_municipality: str
    province_or_region: str
    official_length_km: float | None
    corridor_elements: list[str]
    source_pdf: str = ""
    source_url: str = ""
    waypoints: list[NormalizedWaypoint] = field(default_factory=list)
    snapped_lonlat: list[list[float]] = field(default_factory=list)
    snapped_length_km: float | None = None
    variance_pct: float | None = None
    flagged_for_review: bool = False
    snap_failed: bool = False
    review_reasons: list[str] = field(default_factory=list)


# ---------------------------------------------------------------------------
# General Helpers
# ---------------------------------------------------------------------------

def slugify(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", text.lower()).strip("_") or "item"


def hav_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371.0
    la1, lo1, la2, lo2 = map(math.radians, (lat1, lon1, lat2, lon2))
    h = (
        math.sin((la2 - la1) / 2) ** 2
        + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    )
    return 2.0 * r * math.asin(math.sqrt(min(1.0, h)))


def polyline_length_km(lonlat_coords: list[list[float]]) -> float:
    if len(lonlat_coords) < 2:
        return 0.0
    total = 0.0
    for i in range(1, len(lonlat_coords)):
        lon1, lat1 = lonlat_coords[i - 1]
        lon2, lat2 = lonlat_coords[i]
        total += hav_km(lat1, lon1, lat2, lon2)
    return total


def in_ph_bbox(lat: float, lon: float) -> bool:
    return PH_MIN_LAT <= lat <= PH_MAX_LAT and PH_MIN_LON <= lon <= PH_MAX_LON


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
    return math.hypot(wx - t * vx, wy - t * vy)


def simplify_dp_latlng(
    pts: list[tuple[float, float]],
    tol_meters: float = 18.0,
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


def map_ltfrb_mode(raw_mode: str | None) -> str:
    """Strictly map LTFRB vehicle classes to SakaySaan TransportMode values."""
    norm = re.sub(r"\s+", " ", (raw_mode or "").strip().lower())
    if any(k in norm for k in ("bus", "pub", "p2p", "city bus", "provincial bus")):
        return "bus"
    if any(k in norm for k in ("uv", "uve", "share_taxi", "share taxi", "fx", "aumv")):
        return "share_taxi"
    if any(k in norm for k in ("van", "shuttle van")):
        return "van"
    if any(k in norm for k in ("jeep", "puj", "mpuj", "modern puj", "traditional puj")):
        return "jeepney"
    return "jeepney"


def load_env_config(repo_root: Path) -> dict[str, str]:
    env_path = repo_root / ".env.json"
    data: dict[str, str] = {}
    if env_path.exists():
        try:
            loaded = json.loads(env_path.read_text(encoding="utf-8-sig"))
            if isinstance(loaded, dict):
                data = {str(k): str(v) for k, v in loaded.items() if v}
        except (OSError, json.JSONDecodeError):
            pass
    for key in ("GEMINI_API_KEY", "GEMINI_MODEL", "ORS_API_KEY"):
        if os.environ.get(key):
            data[key] = os.environ[key]
    return data


def filename_year_out_of_range(pdf_path: Path) -> bool:
    """Return True if filename embeds an explicit year outside 2020-2026."""
    m = re.search(r"(19\d{2}|20\d{2})", pdf_path.stem)
    if not m:
        return False
    yr = int(m.group(1))
    return yr < MIN_YEAR or yr > MAX_YEAR


# ---------------------------------------------------------------------------
# Stage 1: LTFRB Crawl & 2020-2026 Cutoff Filtering
# ---------------------------------------------------------------------------

def detect_cloudflare_challenge(
    status_code: int,
    headers: dict[str, str] | Any,
    body: str,
) -> bool:
    hdrs = {str(k).lower(): str(v).lower() for k, v in (headers or {}).items()}
    if hdrs.get("cf-mitigated") == "challenge":
        return True
    low = (body or "")[:8192].lower()
    if status_code in (403, 503) and (
        "just a moment..." in low
        or "/cdn-cgi/challenge-platform" in low
        or "challenges.cloudflare.com" in low
        or "enable javascript and cookies to continue" in low
    ):
        return True
    return False


def is_route_bearing_issuance(text: str) -> bool:
    """Return True only when issuance text carries route-related LTFRB keywords."""
    return bool(ROUTE_BEARING_REGEX.search(text or ""))


def extract_mc_number(text: str) -> str:
    m = MC_YEAR_REGEX.search(text or "")
    if m:
        return re.sub(r"\s+", " ", m.group(0)).upper()
    return ""


def parse_year_from_text_or_date(date_str: str, title: str = "") -> int | None:
    if date_str:
        m = re.search(r"\b(19\d{2}|20\d{2})\b", date_str)
        if m:
            return int(m.group(1))
    m2 = MC_YEAR_REGEX.search(title or "")
    if m2:
        return int(m2.group(1))
    return None


def parse_date_iso(raw_date: str) -> str:
    raw = (raw_date or "").strip()
    if not raw:
        return ""
    m = re.match(r"^(\d{4}-\d{2}-\d{2})", raw)
    if m:
        return m.group(1)
    for fmt in ("%B %d, %Y", "%b %d, %Y", "%d %B %Y", "%m/%d/%Y", "%Y/%m/%d"):
        try:
            return datetime.strptime(raw, fmt).strftime("%Y-%m-%d")
        except ValueError:
            continue
    return ""


def is_within_2020_2026(date_str: str, title: str = "") -> bool:
    yr = parse_year_from_text_or_date(date_str, title)
    if yr is None:
        return False
    if not (MIN_YEAR <= yr <= MAX_YEAR):
        return False
    # If MC number explicitly states an older/newer year (e.g. MC 2019-066 posted in 2020), reject it.
    mc_m = MC_YEAR_REGEX.search(title or "")
    if mc_m:
        mc_yr = int(mc_m.group(1))
        if not (MIN_YEAR <= mc_yr <= MAX_YEAR):
            return False
    return True


def _make_session() -> requests.Session:
    s = requests.Session()
    s.headers.update({
        "User-Agent": (
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
            "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        ),
        "Accept": "application/json, text/html;q=0.9, */*;q=0.8",
    })
    return s


def _extract_pdf_links_from_html(fragment: str, base_url: str) -> list[str]:
    soup = BeautifulSoup(fragment or "", "html.parser")
    pdfs: list[str] = []
    for a in soup.find_all("a", href=True):
        href = str(a["href"]).strip()
        if ".pdf" in href.lower():
            abs_url = urllib.parse.urljoin(base_url, href)
            if abs_url not in pdfs:
                pdfs.append(abs_url)
    return pdfs


def crawl_wp_rest_api(
    session: requests.Session,
    base_url: str = LTFRB_BASE_URL,
    max_pages: int | None = None,
    timeout: int = 20,
) -> list[IssuanceRecord]:
    """Query WP REST posts & PDF media endpoints using after=2020-01-01T00:00:00."""
    records: list[IssuanceRecord] = []
    seen_pdfs: set[str] = set()

    endpoints = (
        ("posts", f"{base_url.rstrip('/')}/wp-json/wp/v2/posts", {}),
        (
            "media",
            f"{base_url.rstrip('/')}/wp-json/wp/v2/media",
            {"mime_type": "application/pdf"},
        ),
    )

    for kind, endpoint, extra_params in endpoints:
        page = 1
        total_pages = 1
        while page <= total_pages:
            if max_pages is not None and page > max_pages:
                break
            params = {
                "after": DATE_AFTER,
                "before": DATE_BEFORE,
                "orderby": "date",
                "order": "desc",
                "per_page": 100,
                "page": page,
                **extra_params,
            }
            resp = session.get(endpoint, params=params, timeout=timeout)
            if detect_cloudflare_challenge(resp.status_code, resp.headers, resp.text):
                raise CloudflareChallengeError(
                    f"ltfrb.gov.ph returned a Cloudflare challenge at {endpoint}. "
                    "Use --local-pdfs or --manifest after downloading PDFs manually in a browser."
                )
            if resp.status_code in (400, 404):
                break
            resp.raise_for_status()

            try:
                items = resp.json()
            except ValueError:
                break
            if not isinstance(items, list) or not items:
                break

            try:
                total_pages = int(resp.headers.get("X-WP-TotalPages", "1"))
            except ValueError:
                total_pages = 1

            stop_early = False
            for item in items:
                raw_date = str(item.get("date") or item.get("date_gmt") or "")
                iso_date = parse_date_iso(raw_date)
                title_html = (item.get("title") or {}).get("rendered") or ""
                title = BeautifulSoup(title_html, "html.parser").get_text(" ", strip=True)
                slug = str(item.get("slug") or "")

                yr = parse_year_from_text_or_date(iso_date, title)
                if yr is not None and yr < MIN_YEAR:
                    stop_early = True
                    break
                if not is_within_2020_2026(iso_date, f"{title} {slug}"):
                    continue

                if kind == "media":
                    pdf_url = str(item.get("source_url") or "").strip()
                    if not pdf_url or ".pdf" not in pdf_url.lower():
                        continue
                    caption = BeautifulSoup(
                        (item.get("caption") or {}).get("rendered") or "",
                        "html.parser",
                    ).get_text(" ", strip=True)
                    match_text = f"{title} {slug} {caption} {pdf_url}"
                    pdf_urls = [pdf_url]
                else:
                    content_html = (item.get("content") or {}).get("rendered") or ""
                    excerpt_html = (item.get("excerpt") or {}).get("rendered") or ""
                    pdf_urls = _extract_pdf_links_from_html(content_html, base_url)
                    content_txt = BeautifulSoup(
                        f"{content_html} {excerpt_html}", "html.parser"
                    ).get_text(" ", strip=True)
                    match_text = f"{title} {slug} {content_txt}"

                if not pdf_urls or not is_route_bearing_issuance(match_text):
                    continue

                fresh_pdfs = [u for u in pdf_urls if u not in seen_pdfs]
                if not fresh_pdfs:
                    continue
                seen_pdfs.update(fresh_pdfs)

                records.append(
                    IssuanceRecord(
                        title=title or slug or Path(fresh_pdfs[0]).stem,
                        date_str=iso_date,
                        url=str(item.get("link") or fresh_pdfs[0]),
                        pdf_urls=fresh_pdfs,
                        mc_number=extract_mc_number(f"{title} {slug}"),
                        source_channel=f"wp_rest_{kind}",
                    )
                )

            if stop_early:
                break
            page += 1

    return records


def _parse_archive_entries(html_text: str, page_url: str) -> tuple[list[dict[str, Any]], str | None]:
    soup = BeautifulSoup(html_text, "html.parser")
    entries: list[dict[str, Any]] = []

    candidates = soup.select("article, .post, .memorandum-item, tr, li")
    if not candidates:
        candidates = [soup]

    for node in candidates:
        links = [
            urllib.parse.urljoin(page_url, str(a["href"]).strip())
            for a in node.find_all("a", href=True)
            if ".pdf" in str(a["href"]).lower()
        ]
        if not links:
            continue

        title_el = node.find(["h1", "h2", "h3", "h4", "td"])
        title = (
            title_el.get_text(" ", strip=True)
            if title_el
            else node.get_text(" ", strip=True)
        )
        time_el = node.find("time")
        raw_date = ""
        if time_el:
            raw_date = str(time_el.get("datetime") or time_el.get_text(" ", strip=True))
        if not raw_date:
            full_txt = node.get_text(" ", strip=True)
            m = re.search(
                r"\b(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|"
                r"Jul(?:y)?|Aug(?:ust)?|Sep(?:tember)?|Oct(?:ober)?|Nov(?:ember)?|"
                r"Dec(?:ember)?)\s+\d{1,2},\s+(19\d{2}|20\d{2})\b"
                r"|\b(19\d{2}|20\d{2})-\d{2}-\d{2}\b",
                full_txt,
                re.IGNORECASE,
            )
            if m:
                raw_date = m.group(0)

        iso_date = parse_date_iso(raw_date)
        entries.append({
            "title": re.sub(r"\s+", " ", title).strip(),
            "date_str": iso_date,
            "raw_text": node.get_text(" ", strip=True),
            "pdf_urls": list(dict.fromkeys(links)),
        })

    next_link = soup.select_one('a[rel="next"], a.next.page-numbers, .nav-previous a')
    next_url = (
        urllib.parse.urljoin(page_url, str(next_link["href"]).strip())
        if next_link and next_link.get("href")
        else None
    )
    return entries, next_url


def crawl_html_archives(
    session: requests.Session,
    urls: tuple[str, ...] = LTFRB_ARCHIVE_URLS,
    max_pages: int | None = None,
    timeout: int = 20,
) -> list[IssuanceRecord]:
    """Paginate HTML archives and immediately terminate when dates drop < 2020-01-01."""
    records: list[IssuanceRecord] = []
    seen_pdfs: set[str] = set()

    for start_url in urls:
        cur_url: str | None = start_url
        visited: set[str] = set()
        page_idx = 0

        while cur_url and cur_url not in visited:
            if max_pages is not None and page_idx >= max_pages:
                break
            visited.add(cur_url)
            page_idx += 1

            resp = session.get(cur_url, timeout=timeout)
            if detect_cloudflare_challenge(resp.status_code, resp.headers, resp.text):
                raise CloudflareChallengeError(
                    f"ltfrb.gov.ph returned a Cloudflare challenge at {cur_url}. "
                    "Use --local-pdfs or --manifest after downloading PDFs manually in a browser."
                )
            if resp.status_code == 404:
                break
            resp.raise_for_status()

            entries, next_url = _parse_archive_entries(resp.text, cur_url)
            if not entries:
                break

            stop_archive = False
            for entry in entries:
                yr = parse_year_from_text_or_date(entry["date_str"], entry["title"])
                if yr is not None and yr < MIN_YEAR:
                    # Immediate cutoff termination: do not fetch any older pages (1987-2019).
                    stop_archive = True
                    break

                if not is_within_2020_2026(entry["date_str"], entry["title"]):
                    continue

                match_text = f"{entry['title']} {entry['raw_text']} {' '.join(entry['pdf_urls'])}"
                if not is_route_bearing_issuance(match_text):
                    continue

                fresh_pdfs = [u for u in entry["pdf_urls"] if u not in seen_pdfs]
                if not fresh_pdfs:
                    continue
                seen_pdfs.update(fresh_pdfs)

                records.append(
                    IssuanceRecord(
                        title=entry["title"] or Path(fresh_pdfs[0]).stem,
                        date_str=entry["date_str"],
                        url=cur_url,
                        pdf_urls=fresh_pdfs,
                        mc_number=extract_mc_number(entry["title"]),
                        source_channel="html_archive",
                    )
                )

            if stop_archive:
                break
            cur_url = next_url

    return records


def crawl_ltfrb_issuances(
    session: requests.Session | None = None,
    base_url: str = LTFRB_BASE_URL,
    archive_urls: tuple[str, ...] = LTFRB_ARCHIVE_URLS,
    max_pages: int | None = None,
) -> list[IssuanceRecord]:
    sess = session or _make_session()
    try:
        wp_records = crawl_wp_rest_api(sess, base_url=base_url, max_pages=max_pages)
        if wp_records:
            return wp_records
    except requests.RequestException:
        pass
    return crawl_html_archives(sess, urls=archive_urls, max_pages=max_pages)


def download_pdf(session: requests.Session, url: str, dest_dir: Path, timeout: int = 30) -> Path:
    dest_dir.mkdir(parents=True, exist_ok=True)
    parsed = urllib.parse.urlparse(url)
    fname = Path(parsed.path).name or f"{slugify(url)}.pdf"
    if not fname.lower().endswith(".pdf"):
        fname += ".pdf"
    out_path = dest_dir / fname
    if out_path.exists() and out_path.stat().st_size > 0:
        return out_path

    resp = session.get(url, timeout=timeout)
    if detect_cloudflare_challenge(resp.status_code, resp.headers, resp.text if "html" in resp.headers.get("content-type", "").lower() else ""):
        raise CloudflareChallengeError(f"Cloudflare challenge blocked PDF download: {url}")
    resp.raise_for_status()
    out_path.write_bytes(resp.content)
    return out_path


# ---------------------------------------------------------------------------
# Stage 2: PDF Inspection, Vision LLM Extraction & PH Corridor Normalization
# ---------------------------------------------------------------------------

def strip_legal_boilerplate(text: str) -> str:
    """Strip WHEREAS clauses, boilerplate headers, and commissioner signature blocks."""
    lines = (text or "").splitlines()
    kept: list[str] = []
    in_whereas = False
    for raw_line in lines:
        line = raw_line.strip()
        if not line:
            if not in_whereas and kept:
                kept.append("")
            continue
        if SIGNATURE_STOP_RE.match(line):
            break
        if re.match(r"^WHEREAS\b", line, re.IGNORECASE):
            in_whereas = True
            continue
        if in_whereas:
            if re.match(r"^(?:NOW,?\s+THEREFORE|ANNEX\b|ROUTE\b|APPENDIX\b)", line, re.IGNORECASE):
                in_whereas = False
            else:
                continue
        if BOILERPLATE_LINE_RE.match(line):
            continue
        kept.append(raw_line)
    return "\n".join(kept).strip()


def _looks_like_broken_ocr(raw_text: str) -> bool:
    non_ws = re.sub(r"\s+", "", raw_text)
    if not non_ws:
        return True
    alnum = sum(1 for ch in non_ws if ch.isalnum())
    symbol_ratio = 1.0 - (alnum / len(non_ws))
    if symbol_ratio > 0.28:
        return True
    words = [w for w in raw_text.split() if w]
    if words and (sum(len(w) for w in words) / len(words)) < 2.3:
        return True
    return False


def _page_has_large_image(page: fitz.Page) -> bool:
    page_area = max(1.0, float(page.rect.width * page.rect.height))
    for img in page.get_images(full=False):
        xref = img[0]
        try:
            for rect in page.get_image_rects(xref):
                if (rect.width * rect.height) / page_area >= 0.35:
                    return True
        except Exception:
            return True
    return False


def inspect_pdf_pages(
    pdf_path: Path,
    min_text_chars: int = 80,
    render_dpi: int = 180,
    force_vision: bool = False,
    image_format: str = "png",
) -> list[PdfPageContent]:
    """Read each PDF page and render image bytes for scanned / noisy-OCR pages."""
    pages: list[PdfPageContent] = []
    doc = fitz.open(str(pdf_path))
    try:
        for idx, page in enumerate(doc, start=1):
            raw_text = page.get_text("text") or ""
            cleaned_text = strip_legal_boilerplate(raw_text)
            non_ws = len(re.sub(r"\s+", "", raw_text))
            has_images = len(page.get_images(full=False)) > 0
            large_img = _page_has_large_image(page) if has_images else False
            broken_ocr = _looks_like_broken_ocr(raw_text) if non_ws >= min_text_chars else False
            needs_vision = (
                force_vision
                or non_ws < min_text_chars
                or (large_img and non_ws < 800)
                or (has_images and non_ws < 250)
                or broken_ocr
            )
            img_bytes: bytes | None = None
            if needs_vision:
                pix = page.get_pixmap(dpi=render_dpi)
                img_bytes = (
                    pix.tobytes("jpeg", jpg_quality=82)
                    if image_format == "jpeg"
                    else pix.tobytes("png")
                )
            pages.append(
                PdfPageContent(
                    page_number=idx,
                    raw_text=raw_text,
                    cleaned_text=cleaned_text,
                    needs_vision=needs_vision,
                    image_bytes=img_bytes,
                )
            )
    finally:
        doc.close()
    return pages


LTFRB_TRIAGE_SCHEMA = types.Schema(
    type=types.Type.OBJECT,
    required=["is_route_bearing", "mc_number"],
    properties={
        "is_route_bearing": types.Schema(
            type=types.Type.BOOLEAN,
            description=(
                "True only if this LTFRB circular opens, rationalizes, modifies, "
                "or lists specific public transport routes/corridors/LPTRP/PUJ/MPUJ/PUB/UVE/P2P/NAU."
            ),
        ),
        "mc_number": types.Schema(type=types.Type.STRING),
        "year": types.Schema(type=types.Type.INTEGER, nullable=True),
    },
)


LTFRB_EXTRACTION_SCHEMA = types.Schema(
    type=types.Type.OBJECT,
    required=["mc_number", "effective_date", "routes"],
    properties={
        "mc_number": types.Schema(type=types.Type.STRING),
        "effective_date": types.Schema(
            type=types.Type.STRING,
            description="ISO-8601 date YYYY-MM-DD of circular issuance or effectivity",
        ),
        "routes": types.Schema(
            type=types.Type.ARRAY,
            items=types.Schema(
                type=types.Type.OBJECT,
                required=[
                    "route_code",
                    "route_name",
                    "mode",
                    "origin",
                    "destination",
                    "city_municipality",
                    "province_or_region",
                    "corridor_elements",
                ],
                properties={
                    "route_code": types.Schema(type=types.Type.STRING),
                    "route_name": types.Schema(type=types.Type.STRING),
                    "mode": types.Schema(
                        type=types.Type.STRING,
                        description="One of: jeepney, bus, share_taxi, van",
                    ),
                    "origin": types.Schema(type=types.Type.STRING),
                    "destination": types.Schema(type=types.Type.STRING),
                    "city_municipality": types.Schema(type=types.Type.STRING),
                    "province_or_region": types.Schema(type=types.Type.STRING),
                    "official_length_km": types.Schema(
                        type=types.Type.NUMBER,
                        nullable=True,
                    ),
                    "corridor_elements": types.Schema(
                        type=types.Type.ARRAY,
                        items=types.Schema(type=types.Type.STRING),
                        description="Ordered streets, intersections, terminals, and landmarks from Origin to Destination",
                    ),
                },
            ),
        ),
    },
)

EXTRACTION_SYSTEM_INSTRUCTION = (
    "You extract Philippine public transit route annexes from LTFRB Memorandum Circulars. "
    "Strictly ignore legal preambles (WHEREAS clauses), document headers/footers, and commissioner signature blocks. "
    "Return an empty routes array [] for fare-only, administrative, consolidation-deadline, or COVID-protocol circulars "
    "that do not define actual transit origin/destination corridors. "
    "Deduplicate identical route corridors listed across multiple operators/case numbers within the same PDF. "
    "Extract only approved routes from annex tables or route descriptions in strict Origin-to-Destination travel order. "
    "Map vehicle classes strictly to: jeepney (PUJ/MPUJ), bus (PUB/P2P/City Bus/Provincial Bus), "
    "share_taxi (UV Express/UVE), or van. Use null for official_length_km if not stated."
)


class _ModelRateLimiter:
    """Thread-safe per-model spacing limiter to stay within free-tier RPM limits."""

    def __init__(self, rpm: float = 13.0) -> None:
        self.min_interval = (60.0 / rpm) if rpm > 0 else 0.0
        self._lock = threading.Lock()
        self._next_allowed: dict[str, float] = {}
        self._exhausted: set[str] = set()
        self._rr_idx = 0

    def pick_model(self, pool: list[str], preferred_offset: int = 0) -> str | None:
        with self._lock:
            active = [m for m in pool if m not in self._exhausted]
            if not active:
                return None
            idx = (self._rr_idx + preferred_offset) % len(active)
            self._rr_idx += 1
            return active[idx]

    def mark_exhausted(self, model: str) -> None:
        with self._lock:
            self._exhausted.add(model)

    def wait_slot(self, model: str) -> None:
        if self.min_interval <= 0:
            return
        while True:
            with self._lock:
                now = time.monotonic()
                target = self._next_allowed.get(model, 0.0)
                if now >= target:
                    self._next_allowed[model] = now + self.min_interval
                    return
                delay = target - now
            time.sleep(min(delay, 2.0))


def _parse_retry_delay_seconds(err_text: str) -> float | None:
    m = re.search(r"retryDelay['\"]?\s*[:=]\s*['\"](\d+(?:\.\d+)?)s", err_text, re.IGNORECASE)
    if m:
        return float(m.group(1))
    m2 = re.search(r"retry\s+in\s+(\d+(?:\.\d+)?)\s*s", err_text, re.IGNORECASE)
    if m2:
        return float(m2.group(1))
    return None


def _is_daily_quota_error(err_text: str) -> bool:
    low = err_text.lower()
    return "perday" in low or "requestsperday" in low or "daily limit" in low


def _generate_with_retry(
    client: Any,
    *,
    model: str,
    contents: list[Any],
    config: types.GenerateContentConfig,
    max_attempts: int = 5,
    model_pool: list[str] | None = None,
    rate_limiter: _ModelRateLimiter | None = None,
) -> Any:
    pool = model_pool if model_pool else [model]
    last_exc: Exception | None = None
    for attempt in range(max_attempts):
        chosen = (
            rate_limiter.pick_model(pool, preferred_offset=attempt)
            if rate_limiter is not None
            else pool[attempt % len(pool)]
        )
        if chosen is None:
            raise RuntimeError(f"All Gemini models exhausted daily quota: {pool}")
        if rate_limiter is not None:
            rate_limiter.wait_slot(chosen)
        try:
            return client.models.generate_content(
                model=chosen,
                contents=contents,
                config=config,
            )
        except Exception as exc:
            last_exc = exc
            err_str = str(exc)
            msg = err_str.lower()
            if _is_daily_quota_error(err_str) and rate_limiter is not None:
                rate_limiter.mark_exhausted(chosen)
                if rate_limiter.pick_model(pool) is not None:
                    continue
                raise
            retriable = any(
                tok in msg for tok in ("429", "500", "502", "503", "504", "rate", "quota", "timeout", "unavailable", "resource")
            )
            if not retriable or attempt == max_attempts - 1:
                raise
            if len(pool) > 1 and rate_limiter is not None:
                alt = rate_limiter.pick_model(pool, preferred_offset=attempt + 1)
                if alt and alt != chosen:
                    continue
            parsed_delay = _parse_retry_delay_seconds(err_str)
            wait_s = min(70.0, (parsed_delay if parsed_delay is not None else (2.0 ** attempt) * 4.0) + 2.0)
            time.sleep(wait_s)
    assert last_exc is not None
    raise last_exc


def _triage_page_one_vision(
    client: Any,
    pdf_path: Path,
    p1: PdfPageContent,
    model_name: str,
    mime_type: str,
    model_pool: list[str] | None = None,
    rate_limiter: _ModelRateLimiter | None = None,
) -> dict[str, Any]:
    contents: list[Any] = [
        f"Inspect Page 1 of LTFRB circular '{pdf_path.name}'. "
        "Determine if it defines/opens/modifies public transport routes (is_route_bearing) and extract mc_number and year."
    ]
    if p1.raw_text.strip():
        contents.append(p1.raw_text[:2000])
    if p1.image_bytes:
        contents.append(types.Part.from_bytes(data=p1.image_bytes, mime_type=mime_type))
    config = types.GenerateContentConfig(
        temperature=0.0,
        response_mime_type="application/json",
        response_schema=LTFRB_TRIAGE_SCHEMA,
    )
    resp = _generate_with_retry(
        client,
        model=model_name,
        contents=contents,
        config=config,
        model_pool=model_pool,
        rate_limiter=rate_limiter,
    )
    raw = (getattr(resp, "text", None) or "").strip()
    try:
        parsed = json.loads(raw) if raw else {}
        return parsed if isinstance(parsed, dict) else {}
    except json.JSONDecodeError:
        return {}


def extract_routes_with_gemini(
    pdf_path: Path,
    api_key: str,
    model_name: str = DEFAULT_GEMINI_MODEL,
    force_vision: bool = False,
    client_factory: Callable[[str], Any] | None = None,
    batch_mode: bool = False,
    fallback_models: list[str] | None = None,
    rate_limiter: _ModelRateLimiter | None = None,
    chunk_size: int = 0,
    chunk_cache_dir: Path | None = None,
) -> dict[str, Any]:
    """Extract structured route corridors from selectable and scanned PDF pages at temperature=0."""
    img_fmt = "jpeg" if batch_mode else "png"
    dpi = 140 if batch_mode else 180
    mime = "image/jpeg" if batch_mode else "image/png"

    pages = inspect_pdf_pages(
        pdf_path,
        render_dpi=dpi,
        force_vision=force_vision,
        image_format=img_fmt,
    )
    if not pages:
        return {"mc_number": "", "effective_date": "", "routes": []}

    # Skip clean selectable-text PDFs that contain zero route-bearing keywords
    if not any(pg.needs_vision for pg in pages):
        full_text = "\n".join(pg.raw_text for pg in pages)
        if not is_route_bearing_issuance(full_text):
            return {"mc_number": extract_mc_number(pdf_path.stem), "effective_date": "", "routes": []}

    client = (
        client_factory(api_key)
        if client_factory
        else genai.Client(api_key=api_key, http_options=types.HttpOptions(timeout=90_000))
    )
    model_pool = [model_name] + [m for m in (fallback_models or []) if m and m != model_name]

    # Fast Page-1 triage on long vision PDFs (>=7 pages) to avoid sending large non-route docs
    if len(pages) >= 7 and pages[0].needs_vision:
        triage = _triage_page_one_vision(
            client,
            pdf_path,
            pages[0],
            model_name,
            mime,
            model_pool=model_pool,
            rate_limiter=rate_limiter,
        )
        t_year = triage.get("year")
        if isinstance(t_year, int) and (t_year < MIN_YEAR or t_year > MAX_YEAR):
            return {"mc_number": str(triage.get("mc_number") or ""), "effective_date": "", "routes": []}
        if triage.get("is_route_bearing") is False:
            return {"mc_number": str(triage.get("mc_number") or ""), "effective_date": "", "routes": []}

    config = types.GenerateContentConfig(
        temperature=0.0,
        system_instruction=EXTRACTION_SYSTEM_INSTRUCTION,
        response_mime_type="application/json",
        response_schema=LTFRB_EXTRACTION_SCHEMA,
    )

    effective_chunk_size = chunk_size if chunk_size > 0 else (2 if len(pages) >= 10 else 8)
    merged_mc = ""
    merged_date = ""
    merged_routes: list[dict[str, Any]] = []

    pdf_chunk_dir = (chunk_cache_dir / pdf_path.stem) if chunk_cache_dir else None
    if pdf_chunk_dir:
        pdf_chunk_dir.mkdir(parents=True, exist_ok=True)

    for start in range(0, len(pages), effective_chunk_size):
        chunk = pages[start : start + effective_chunk_size]
        chunk_tag = f"p{chunk[0].page_number}_{chunk[-1].page_number}_cs{effective_chunk_size}"
        chunk_file = (pdf_chunk_dir / f"{chunk_tag}.json") if pdf_chunk_dir else None

        parsed: Any = None
        if chunk_file and chunk_file.exists():
            try:
                loaded_chunk = json.loads(chunk_file.read_text(encoding="utf-8"))
                if isinstance(loaded_chunk, dict):
                    parsed = loaded_chunk
            except (OSError, json.JSONDecodeError):
                parsed = None

        if parsed is None:
            contents: list[Any] = [
                f"Extract all LTFRB approved public transport routes from PDF '{pdf_path.name}' "
                f"(pages {chunk[0].page_number}-{chunk[-1].page_number}). Return strict JSON matching the schema."
            ]
            for pg in chunk:
                if pg.cleaned_text:
                    contents.append(f"--- Page {pg.page_number} text ---\n{pg.cleaned_text}")
                if pg.needs_vision and pg.image_bytes:
                    contents.append(f"--- Page {pg.page_number} scanned image ---")
                    contents.append(types.Part.from_bytes(data=pg.image_bytes, mime_type=mime))

            response = _generate_with_retry(
                client,
                model=model_name,
                contents=contents,
                config=config,
                model_pool=model_pool,
                rate_limiter=rate_limiter,
            )
            raw_text = (getattr(response, "text", None) or "").strip()
            if raw_text:
                try:
                    parsed = json.loads(raw_text)
                except json.JSONDecodeError:
                    parsed = None
            if chunk_file and isinstance(parsed, dict):
                chunk_file.write_text(json.dumps(parsed, ensure_ascii=False, indent=2), encoding="utf-8")

        parsed_cnt = 0
        if isinstance(parsed, dict):
            if not merged_mc and parsed.get("mc_number"):
                merged_mc = str(parsed["mc_number"])
            if not merged_date and parsed.get("effective_date"):
                merged_date = str(parsed["effective_date"])
            for r in parsed.get("routes") or []:
                if isinstance(r, dict):
                    merged_routes.append(r)
                    parsed_cnt += 1
        if len(pages) >= 10:
            with _PRINT_LOCK:
                print(
                    f"  [Chunk {pdf_path.name} p{chunk[0].page_number}-{chunk[-1].page_number}/{len(pages)}] +{parsed_cnt} routes",
                    flush=True,
                )

    return {
        "mc_number": merged_mc,
        "effective_date": merged_date,
        "routes": merged_routes,
    }


def expand_ph_abbreviations(text: str) -> str:
    """Expand Philippine street/place abbreviations consistently."""
    s = re.sub(r"\s+", " ", (text or "").strip())
    if not s:
        return ""
    replacements = (
        (r"\bCor\.?(?=\s|,|\)|$)", " & "),
        (r"\bBrgy\.?(?=\s|\)|,|$)", "Barangay"),
        (r"\bPob\.?(?=\s|\)|,|$)", "Poblacion"),
        (r"\bPublic\s+Mkt\.?(?=\s|\)|,|$)", "Public Market"),
        (r"\bMkt\.?(?=\s|\)|,|$)", "Public Market"),
        (r"\bHi?-?way\b", "Highway"),
    )
    for pattern, repl in replacements:
        s = re.sub(pattern, repl, s, flags=re.IGNORECASE)
    # Normalize multiple '&' or stray spaces around '&'
    s = re.sub(r"\s*&\s*(?:&\s*)+", " & ", s)
    s = re.sub(r"\s*&\s*", " & ", s)
    s = re.sub(r"\s{2,}", " ", s).strip(" ,;-")
    return s


def _is_bare_street(element: str) -> bool:
    if "&" in element or "/" in element or "," in element:
        return False
    if re.match(r"^edsa\s+\w+", element, re.IGNORECASE):
        return False
    if LANDMARK_HINT_RE.search(element):
        return False
    return bool(STREET_SUFFIX_RE.search(element))


NON_PLACE_FILLER_RE = re.compile(
    r"^(?:ikot|vice\s+versa|and\s+vice\s+versa|loop|loop\s+service|clockwise|"
    r"counterclockwise|u-?turn(?:\s+slot)?|turn\s+around|back\s+to\s+origin|same\s+route|"
    r"underneath\s+of\s+flyover)$",
    re.IGNORECASE,
)

DIRECTIVE_PREFIX_RE = re.compile(
    r"^(?:u-?turn(?:\s+slot)?\s+(?:\(?(?:fronting|near|at|@)\s+)?|"
    r"take\s+|turn\s+(?:left|right)\s+(?:at|to|onto)\s+|"
    r"proceed\s+(?:to|along)\s+|via\s+|along\s+|straight\s+(?:to|along)\s+|back\s+to\s+)",
    re.IGNORECASE,
)

PLACEHOLDER_ENDPOINT_RE = re.compile(
    r"^(?:terminal\s+[a-z]|point\s+[a-z]|origin|destination|sample|n/a|tbd|none)$",
    re.IGNORECASE,
)


def _fix_ph_ocr_glitches(text: str) -> str:
    s = text
    ocr_fixes = (
        (r"\bTagay\b", "Taguig"),
        (r"\bLegaspi\b", "Legazpi"),
        (r"\bPabahayniErap\b", "Pabahay ni Erap"),
        (r"\bSta\.(?=\s|\)|,|$)", "Santa"),
        (r"\bSto\.(?=\s|\)|,|$)", "Santo"),
        (r"\bNat['’]?l\.?(?=\s|\)|,|$)", "National"),
        (r"\bSubd\.?(?=\s|\)|,|/|$)", "Subdivision"),
        (r"\bExtn?\.?(?=\s|\)|,|&|/|$)", "Extension"),
        (r"\bBgy\.?(?=\s|\)|,|$)", "Barangay"),
    )
    for pat, repl in ocr_fixes:
        s = re.sub(pat, repl, s, flags=re.IGNORECASE)
    return re.sub(r"\s{2,}", " ", s).strip()


def clean_corridor_element(raw_el: str) -> list[str]:
    """Clean a raw extracted corridor element into 0+ normalized place/street strings."""
    s = re.sub(r"\s+", " ", (raw_el or "").strip())
    # Strip leading/trailing dashes, bullets, quotes
    s = re.sub(r"^[\s\-–—•*\"'`]+|[\s\-–—•*\"'`]+$", "", s).strip()
    if not s or NON_PLACE_FILLER_RE.match(s):
        return []

    had_directive = bool(DIRECTIVE_PREFIX_RE.match(s))
    if had_directive:
        s = DIRECTIVE_PREFIX_RE.sub("", s).strip()
        if s.endswith(")") and s.count(")") > s.count("("):
            s = s[:-1].strip()

    s = _fix_ph_ocr_glitches(s)
    s = expand_ph_abbreviations(s)
    # Normalize '@' joining two streets/landmarks into '&'
    s = re.sub(r"\s*@\s*", " & ", s)
    s = re.sub(r"\s*&\s*", " & ", s).strip(" ,;-")

    if not s or NON_PLACE_FILLER_RE.match(s):
        return []

    parts: list[str]
    if re.search(r"\s+along\s+", s, re.IGNORECASE):
        parts = [p.strip(" ,;-") for p in re.split(r"\s+along\s+", s, flags=re.IGNORECASE)]
    elif had_directive and re.search(r"\s+to\s+", s, re.IGNORECASE):
        parts = [p.strip(" ,;-") for p in re.split(r"\s+to\s+", s, flags=re.IGNORECASE)]
    else:
        parts = [s]

    cleaned: list[str] = []
    for p in parts:
        p_norm = expand_ph_abbreviations(_fix_ph_ocr_glitches(p)).strip(" ,;-")
        if p_norm and not NON_PLACE_FILLER_RE.match(p_norm):
            cleaned.append(p_norm)
    return cleaned


def _clean_endpoint_label(raw_label: str) -> str:
    s = re.sub(r"\s+", " ", (raw_label or "").strip())
    s = re.sub(r"^[\s\-–—•*\"'`]+|[\s\-–—•*\"'`]+$", "", s).strip()
    s = _fix_ph_ocr_glitches(s)
    return expand_ph_abbreviations(s)


def _expand_geocode_road_words(text: str) -> str:
    s = text
    # Distinguish "St. Ignatius" -> "Saint Ignatius" vs "Lerma St." -> "Lerma Street"
    s = re.sub(
        r"(?:^|(?<=[\s&/\(]))St\.?\s+(?!(?:&|/|Road|Avenue|Street|Boulevard|Drive|Highway|Extension)\b)([A-Z][a-z]{2,})",
        r"Saint \1",
        s,
    )
    for pat, repl in (
        (r"\bAve\.?(?=\s|,|&|/|\)|$)", "Avenue"),
        (r"\bBlvd\.?(?=\s|,|&|/|\)|$)", "Boulevard"),
        (r"\bRd\.?(?=\s|,|&|/|\)|$)", "Road"),
        (r"\bSt\.?(?=\s*(?:,|&|/|\)|$))", "Street"),
        (r"\bDr\.?(?=\s|,|&|/|\)|$)", "Drive"),
        (r"\bExtn?\.?(?=\s|,|&|/|\)|$)", "Extension"),
        (r"\bHwy\.?(?=\s|,|&|/|\)|$)", "Highway"),
    ):
        s = re.sub(pat, repl, s, flags=re.IGNORECASE)
    return re.sub(r"\s{2,}", " ", s).strip()


def _format_location_anchor(city_municipality: str, province_or_region: str) -> str:
    city_raw = _fix_ph_ocr_glitches(expand_ph_abbreviations(city_municipality))
    prov_raw = _fix_ph_ocr_glitches(expand_ph_abbreviations(province_or_region))
    multi_city = bool(re.search(r"/|;|\band\b", city_raw, re.IGNORECASE))
    city = "" if multi_city else city_raw.strip()
    prov = re.split(r"\s*(?:/|;|\band\b)\s*", prov_raw, flags=re.IGNORECASE)[0].strip() if prov_raw else ""
    if not prov and city.lower() in NCR_CITIES:
        prov = "Metro Manila"
    elif prov.lower() in {"ncr", "national capital region"}:
        prov = "Metro Manila"
    parts: list[str] = []
    for p in (city, prov, "Philippines"):
        if p and p.lower() not in {x.lower() for x in parts}:
            parts.append(p)
    return ", ".join(parts)


def _anchor_query(label: str, city_municipality: str, province_or_region: str) -> str:
    q_label = _expand_geocode_road_words(label)
    low = q_label.lower()
    if "philippines" in low:
        return q_label
    if "," in q_label:
        return f"{q_label}, Philippines"
    anchor = _format_location_anchor(city_municipality, province_or_region)
    city_raw = _fix_ph_ocr_glitches(expand_ph_abbreviations(city_municipality))
    prov_raw = _fix_ph_ocr_glitches(expand_ph_abbreviations(province_or_region))
    multi_city = bool(re.search(r"/|;|\band\b", city_raw, re.IGNORECASE))
    city = "" if multi_city else city_raw.strip()
    prov = re.split(r"\s*(?:/|;|\band\b)\s*", prov_raw, flags=re.IGNORECASE)[0].strip() if prov_raw else ""
    if not prov and city.lower() in NCR_CITIES:
        prov = "Metro Manila"
    elif prov.lower() in {"ncr", "national capital region"}:
        prov = "Metro Manila"
    if city and city.lower() in low:
        suffix = ", ".join(p for p in (prov, "Philippines") if p and p.lower() not in low)
        return f"{q_label}, {suffix}" if suffix else q_label
    return f"{q_label}, {anchor}" if anchor else q_label


def build_ordered_waypoints(
    corridor_elements: list[str],
    origin: str,
    destination: str,
    city_municipality: str,
    province_or_region: str,
) -> list[NormalizedWaypoint]:
    """Expand abbreviations, pair consecutive bare streets into intersections,
    and anchor every waypoint in strict Origin-to-Destination travel order."""
    raw_items = [expand_ph_abbreviations(el) for el in corridor_elements if (el or "").strip()]
    norm_origin = expand_ph_abbreviations(origin)
    norm_dest = expand_ph_abbreviations(destination)

    if norm_origin and (not raw_items or raw_items[0].lower() != norm_origin.lower()):
        raw_items.insert(0, norm_origin)
    if norm_dest and (not raw_items or raw_items[-1].lower() != norm_dest.lower()):
        raw_items.append(norm_dest)

    paired_names: list[str] = []
    i = 0
    while i < len(raw_items):
        cur = raw_items[i]
        if _is_bare_street(cur):
            run: list[str] = [cur]
            j = i + 1
            while j < len(raw_items) and _is_bare_street(raw_items[j]):
                if raw_items[j].lower() != run[-1].lower():
                    run.append(raw_items[j])
                j += 1
            if len(run) >= 2:
                for k in range(len(run) - 1):
                    paired_names.append(f"{run[k]} & {run[k + 1]}")
            else:
                paired_names.append(run[0])
            i = j
        else:
            paired_names.append(cur)
            i += 1

    deduped: list[str] = []
    for name in paired_names:
        if not deduped or deduped[-1].lower() != name.lower():
            deduped.append(name)

    if len(deduped) < 2 and len({x.lower() for x in raw_items}) >= 2:
        deduped = []
        for name in raw_items:
            if not deduped or deduped[-1].lower() != name.lower():
                deduped.append(name)

    return [
        NormalizedWaypoint(
            stop_name=name,
            geocode_query=_anchor_query(name, city_municipality, province_or_region),
        )
        for name in deduped
    ]


# ---------------------------------------------------------------------------
# Stage 3: Bounded Geocoding, Outlier Removal, Road-Snapping & Persistence
# ---------------------------------------------------------------------------

def load_local_place_lookup(assets_dir: Path) -> dict[str, tuple[float, float]]:
    lookup: dict[str, tuple[float, float]] = {}
    for fname, n_key, la_key, lo_key in (
        ("places.json", "name", "latitude", "longitude"),
        ("route_stops.json", "stop_name", "latitude", "longitude"),
    ):
        fpath = assets_dir / fname
        if not fpath.exists():
            continue
        try:
            rows = json.loads(fpath.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        for row in rows:
            name = str(row.get(n_key) or "").strip()
            lat = row.get(la_key)
            lon = row.get(lo_key)
            if (
                name
                and isinstance(lat, (int, float))
                and isinstance(lon, (int, float))
                and in_ph_bbox(float(lat), float(lon))
            ):
                lookup.setdefault(name.lower(), (float(lat), float(lon)))
    return lookup


def geocode_arcgis_ph(
    session: requests.Session,
    query: str,
    timeout: int = 12,
) -> tuple[float, float] | None:
    resp = session.get(
        "https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates",
        params={
            "f": "json",
            "singleLine": query,
            "countryCode": "PHL",
            "searchExtent": f"{PH_MIN_LON},{PH_MIN_LAT},{PH_MAX_LON},{PH_MAX_LAT}",
            "maxLocations": 3,
        },
        timeout=timeout,
    )
    if resp.status_code != 200:
        return None
    data = resp.json()
    for cand in data.get("candidates", []):
        score = float(cand.get("score") or 0.0)
        loc = cand.get("location") or {}
        lat = loc.get("y")
        lon = loc.get("x")
        if (
            score >= 75.0
            and isinstance(lat, (int, float))
            and isinstance(lon, (int, float))
            and in_ph_bbox(float(lat), float(lon))
        ):
            return (float(lat), float(lon))
    return None


def geocode_photon_ph(
    session: requests.Session,
    query: str,
    timeout: int = 10,
) -> tuple[float, float] | None:
    resp = session.get(
        "https://photon.komoot.io/api",
        params={
            "q": query,
            "bbox": f"{PH_MIN_LON},{PH_MIN_LAT},{PH_MAX_LON},{PH_MAX_LAT}",
            "limit": 2,
        },
        headers={"User-Agent": "SakaySaan-LTFRB-Ingestion/1.0"},
        timeout=timeout,
    )
    if resp.status_code != 200:
        return None
    data = resp.json()
    for feat in data.get("features") or []:
        coords = (feat.get("geometry") or {}).get("coordinates") or []
        if len(coords) >= 2:
            lon, lat = float(coords[0]), float(coords[1])
            if in_ph_bbox(lat, lon):
                return (lat, lon)
    return None


def geocode_pelias_ph(
    session: requests.Session,
    query: str,
    ors_key: str,
    timeout: int = 10,
) -> tuple[float, float] | None:
    if not ors_key:
        return None
    resp = session.get(
        "https://api.heigit.org/pelias/v1/search",
        params={
            "api_key": ors_key,
            "text": query,
            "boundary.country": "PH",
            "boundary.rect.min_lon": PH_MIN_LON,
            "boundary.rect.min_lat": PH_MIN_LAT,
            "boundary.rect.max_lon": PH_MAX_LON,
            "boundary.rect.max_lat": PH_MAX_LAT,
            "size": 2,
        },
        timeout=timeout,
    )
    if resp.status_code != 200:
        return None
    data = resp.json()
    for feat in data.get("features") or []:
        coords = (feat.get("geometry") or {}).get("coordinates") or []
        if len(coords) >= 2:
            lon, lat = float(coords[0]), float(coords[1])
            if in_ph_bbox(lat, lon):
                return (lat, lon)
    return None


def geocode_nominatim_ph(
    session: requests.Session,
    query: str,
    timeout: int = 12,
) -> tuple[float, float] | None:
    resp = session.get(
        "https://nominatim.openstreetmap.org/search",
        params={
            "q": query,
            "format": "jsonv2",
            "countrycodes": "ph",
            "viewbox": f"{PH_MIN_LON},{PH_MAX_LAT},{PH_MAX_LON},{PH_MIN_LAT}",
            "bounded": 1,
            "limit": 3,
        },
        headers={"User-Agent": "SakaySaan-LTFRB-Ingestion/1.0"},
        timeout=timeout,
    )
    if resp.status_code != 200:
        return None
    rows = resp.json()
    if not isinstance(rows, list):
        return None
    for row in rows:
        try:
            lat = float(row["lat"])
            lon = float(row["lon"])
        except (KeyError, TypeError, ValueError):
            continue
        if in_ph_bbox(lat, lon):
            return (lat, lon)
    return None


_NOMINATIM_LOCK = threading.Lock()
_CACHE_LOCK = threading.Lock()
_PRINT_LOCK = threading.Lock()


def _geocode_single_query(
    sess: requests.Session,
    stop_name: str,
    query: str,
    ors_key: str = "",
    nominatim_delay_s: float = 1.05,
    use_nominatim: bool = True,
) -> tuple[tuple[float, float] | None, str]:
    try:
        coords = geocode_arcgis_ph(sess, query)
        if coords is not None:
            return coords, "arcgis"
    except Exception:
        pass

    simple_q = f"{stop_name}, Philippines" if "philippines" not in stop_name.lower() else stop_name
    if simple_q.lower() != query.lower():
        try:
            coords = geocode_arcgis_ph(sess, simple_q)
            if coords is not None:
                return coords, "arcgis_simple"
        except Exception:
            pass

    try:
        coords = geocode_photon_ph(sess, query)
        if coords is not None:
            return coords, "photon"
    except Exception:
        pass

    if ors_key:
        try:
            coords = geocode_pelias_ph(sess, query, ors_key)
            if coords is not None:
                return coords, "pelias"
        except Exception:
            pass

    if use_nominatim:
        with _NOMINATIM_LOCK:
            time.sleep(nominatim_delay_s)
            try:
                coords = geocode_nominatim_ph(sess, query)
                if coords is not None:
                    return coords, "nominatim"
            except Exception:
                pass
    return None, "miss"


def geocode_waypoints(
    waypoints: list[NormalizedWaypoint],
    local_lookup: dict[str, tuple[float, float]],
    cache: dict[str, list[float] | None],
    session: requests.Session | None = None,
    nominatim_delay_s: float = 1.05,
    ors_key: str = "",
    use_nominatim: bool = True,
    region_bbox: tuple[float, float, float, float] | None = None,
) -> list[NormalizedWaypoint]:
    sess = session or _make_session()
    for wp in waypoints:
        key_local = wp.stop_name.lower()
        key_cache = wp.geocode_query.lower()

        if key_local in local_lookup:
            lat, lon = local_lookup[key_local]
            in_reg = True
            if region_bbox is not None:
                min_lon, min_lat, max_lon, max_lat = region_bbox
                in_reg = (min_lat - 0.25 <= lat <= max_lat + 0.25) and (min_lon - 0.25 <= lon <= max_lon + 0.25)
            if in_reg:
                wp.latitude, wp.longitude = lat, lon
                wp.geocode_source = "local_lookup"
                continue

        with _CACHE_LOCK:
            in_cache = key_cache in cache
            cached = cache.get(key_cache)
        if in_cache:
            if cached and len(cached) == 2 and in_ph_bbox(cached[0], cached[1]):
                wp.latitude, wp.longitude = float(cached[0]), float(cached[1])
                wp.geocode_source = "cache"
            continue

        coords, src = _geocode_single_query(
            sess,
            wp.stop_name,
            wp.geocode_query,
            ors_key=ors_key,
            nominatim_delay_s=nominatim_delay_s,
            use_nominatim=use_nominatim,
        )

        with _CACHE_LOCK:
            if coords is not None and in_ph_bbox(coords[0], coords[1]):
                wp.latitude, wp.longitude = coords
                wp.geocode_source = src
                cache[key_cache] = [round(coords[0], 6), round(coords[1], 6)]
            else:
                cache[key_cache] = None
    return waypoints


def _resolve_region_bbox(province_or_region: str) -> tuple[float, float, float, float] | None:
    low = (province_or_region or "").strip().lower()
    if not low:
        return None
    for key, bbox in REGION_BBOXES.items():
        if key in low:
            return bbox
    return None


def _looks_inter_regional(
    province_or_region: str,
    origin: str,
    destination: str,
    official_length_km: float | None,
) -> bool:
    if official_length_km is not None and official_length_km > 80.0:
        return True
    prov_low = (province_or_region or "").lower()
    if any(tok in prov_low for tok in ("inter-regional", "interregional", "nationwide", "luzon", "visayas", "mindanao", "provincial")):
        return True
    combined = f"{origin} {destination}".lower()
    matched_regions = {key for key in REGION_BBOXES if key in combined}
    if len(matched_regions) >= 2:
        return True
    # Inter-regional if origin or destination names a region outside province_or_region
    prov_bbox = _resolve_region_bbox(province_or_region)
    if prov_bbox is not None:
        for key, bbox in REGION_BBOXES.items():
            if key in combined and bbox != prov_bbox:
                return True
    return False


def filter_waypoint_outliers(
    waypoints: list[NormalizedWaypoint],
    province_or_region: str = "",
    official_length_km: float | None = None,
    origin: str = "",
    destination: str = "",
    mode: str = "",
) -> tuple[list[NormalizedWaypoint], list[str]]:
    """Discard waypoints outside PH bbox, target region bbox (for local routes), or spatial spikes."""
    dropped: list[str] = []
    inter_regional = _looks_inter_regional(province_or_region, origin, destination, official_length_km) or mode == "bus"
    region_bbox = None if inter_regional else _resolve_region_bbox(province_or_region)
    in_bounds: list[NormalizedWaypoint] = []

    for wp in waypoints:
        if wp.latitude is None or wp.longitude is None:
            dropped.append(f"{wp.stop_name} (ungeocoded)")
            continue
        if not in_ph_bbox(wp.latitude, wp.longitude):
            dropped.append(f"{wp.stop_name} (outside PH bbox)")
            continue
        if region_bbox is not None:
            min_lon, min_lat, max_lon, max_lat = region_bbox
            pad = 0.25  # ~28 km tolerance for border terminals
            if not (
                min_lat - pad <= wp.latitude <= max_lat + pad
                and min_lon - pad <= wp.longitude <= max_lon + pad
            ):
                dropped.append(f"{wp.stop_name} (outside target region {province_or_region})")
                continue
        in_bounds.append(wp)

    if len(in_bounds) < 2:
        return in_bounds, dropped

    if len(in_bounds) == 2 and inter_regional:
        return in_bounds, dropped

    lats = sorted(w.latitude for w in in_bounds if w.latitude is not None)
    lons = sorted(w.longitude for w in in_bounds if w.longitude is not None)
    if len(lats) == 2:
        med_lat = (lats[0] + lats[1]) / 2.0
        med_lon = (lons[0] + lons[1]) / 2.0
    else:
        med_lat = lats[len(lats) // 2]
        med_lon = lons[len(lons) // 2]

    if inter_regional:
        max_radius_km = max(1200.0, (official_length_km or 500.0) * 1.6)
    else:
        max_radius_km = max(60.0, (official_length_km or 30.0) * 1.6)
    filtered: list[NormalizedWaypoint] = []
    for wp in in_bounds:
        assert wp.latitude is not None and wp.longitude is not None
        if hav_km(wp.latitude, wp.longitude, med_lat, med_lon) > max_radius_km:
            dropped.append(f"{wp.stop_name} (>{max_radius_km:.0f}km from route median)")
            continue
        filtered.append(wp)

    # Prune sharp intermediate zigzag spikes while keeping endpoints intact
    changed = True
    while changed and len(filtered) >= 3:
        changed = False
        worst_idx: int | None = None
        worst_excess = 0.0
        for i in range(1, len(filtered) - 1):
            a, c, b = filtered[i - 1], filtered[i], filtered[i + 1]
            assert a.latitude is not None and a.longitude is not None
            assert c.latitude is not None and c.longitude is not None
            assert b.latitude is not None and b.longitude is not None
            ab = hav_km(a.latitude, a.longitude, b.latitude, b.longitude)
            via = (
                hav_km(a.latitude, a.longitude, c.latitude, c.longitude)
                + hav_km(c.latitude, c.longitude, b.latitude, b.longitude)
            )
            excess = via - max(ab * 2.5 + 3.0, 8.0)
            if excess > worst_excess:
                worst_excess = excess
                worst_idx = i
        if worst_idx is not None:
            removed = filtered.pop(worst_idx)
            dropped.append(f"{removed.stop_name} (spatial detour spike)")
            changed = True

    return filtered, dropped


def decode_polyline6(encoded: str) -> list[list[float]]:
    """Decode Valhalla precision-6 polyline into ordered [lon, lat] coordinates."""
    coords: list[list[float]] = []
    index = 0
    lat = 0
    lon = 0
    length = len(encoded)
    while index < length:
        for is_lon in (False, True):
            shift = 0
            result = 0
            while index < length:
                b = ord(encoded[index]) - 63
                index += 1
                result |= (b & 0x1F) << shift
                shift += 5
                if b < 0x20:
                    break
            delta = ~(result >> 1) if (result & 1) else (result >> 1)
            if is_lon:
                lon += delta
            else:
                lat += delta
        coords.append([round(lon / 1e6, 6), round(lat / 1e6, 6)])
    return coords


def snap_to_roads_osrm(
    lonlat_coords: list[list[float]],
    osrm_url: str = DEFAULT_OSRM_URL,
    session: requests.Session | None = None,
    timeout: int = 25,
) -> list[list[float]]:
    """Snap ordered [lon, lat] waypoints onto roads via OSRM route API."""
    if len(lonlat_coords) < 2:
        return lonlat_coords
    sess = session or _make_session()
    chunk_size = 80
    stitched: list[list[float]] = []

    start = 0
    while start < len(lonlat_coords) - 1:
        end = min(len(lonlat_coords), start + chunk_size)
        chunk = lonlat_coords[start:end]
        coord_str = ";".join(f"{lon:.6f},{lat:.6f}" for lon, lat in chunk)
        url = f"{osrm_url.rstrip('/')}/route/v1/driving/{coord_str}"
        resp = sess.get(
            url,
            params={
                "overview": "full",
                "geometries": "geojson",
                "continue_straight": "true",
            },
            timeout=timeout,
        )
        resp.raise_for_status()
        payload = resp.json()
        routes = payload.get("routes") or []
        if not routes:
            raise RuntimeError(f"OSRM returned no route: {payload.get('code')}")
        geom = (routes[0].get("geometry") or {}).get("coordinates") or []
        if len(geom) < 2:
            raise RuntimeError("OSRM returned empty geometry")
        chunk_pts = [[float(c[0]), float(c[1])] for c in geom]
        if stitched and stitched[-1] == chunk_pts[0]:
            stitched.extend(chunk_pts[1:])
        else:
            stitched.extend(chunk_pts)
        if end == len(lonlat_coords):
            break
        start = end - 1
    return stitched


def snap_to_roads_valhalla(
    lonlat_coords: list[list[float]],
    mode: str = "jeepney",
    valhalla_url: str = DEFAULT_VALHALLA_URL,
    session: requests.Session | None = None,
    timeout: int = 25,
) -> list[list[float]]:
    """Snap ordered [lon, lat] waypoints onto roads via Valhalla route API."""
    if len(lonlat_coords) < 2:
        return lonlat_coords
    sess = session or _make_session()
    costing = "bus" if mode == "bus" else "auto"
    payload = {
        "locations": [{"lon": lon, "lat": lat} for lon, lat in lonlat_coords],
        "costing": costing,
        "directions_options": {"units": "kilometers"},
    }
    resp = sess.post(f"{valhalla_url.rstrip('/')}/route", json=payload, timeout=timeout)
    resp.raise_for_status()
    data = resp.json()
    legs = (data.get("trip") or {}).get("legs") or []
    if not legs:
        raise RuntimeError("Valhalla returned no trip legs")
    stitched: list[list[float]] = []
    for leg in legs:
        shape = leg.get("shape") or ""
        pts = decode_polyline6(shape)
        if stitched and pts and stitched[-1] == pts[0]:
            stitched.extend(pts[1:])
        else:
            stitched.extend(pts)
    return stitched


def snap_route_to_roads(
    lonlat_coords: list[list[float]],
    mode: str = "jeepney",
    router: str = "osrm",
    osrm_url: str = DEFAULT_OSRM_URL,
    valhalla_url: str = DEFAULT_VALHALLA_URL,
    session: requests.Session | None = None,
) -> tuple[list[list[float]], str]:
    if len(lonlat_coords) < 2:
        return lonlat_coords, "insufficient_waypoints"
    last_exc: Exception | None = None
    for attempt in range(2):
        if router == "valhalla":
            try:
                return snap_to_roads_valhalla(lonlat_coords, mode=mode, valhalla_url=valhalla_url, session=session), "valhalla"
            except Exception as exc:
                last_exc = exc
                try:
                    return snap_to_roads_osrm(lonlat_coords, osrm_url=osrm_url, session=session), "osrm_fallback"
                except Exception as exc2:
                    last_exc = exc2
        else:
            try:
                return snap_to_roads_osrm(lonlat_coords, osrm_url=osrm_url, session=session), "osrm"
            except Exception as exc:
                last_exc = exc
                try:
                    return snap_to_roads_valhalla(lonlat_coords, mode=mode, valhalla_url=valhalla_url, session=session), "valhalla_fallback"
                except Exception as exc2:
                    last_exc = exc2
        if attempt == 0:
            time.sleep(1.0)
    assert last_exc is not None
    raise last_exc


def evaluate_length_variance(
    snapped_lonlat: list[list[float]],
    official_length_km: float | None,
    threshold_pct: float = 15.0,
) -> tuple[float, float | None, bool]:
    """Compare snapped polyline length (km) against official PDF length."""
    snapped_km = round(polyline_length_km(snapped_lonlat), 3)
    if official_length_km is None or official_length_km <= 0:
        return snapped_km, None, False
    variance_pct = round(abs(snapped_km - official_length_km) / official_length_km * 100.0, 2)
    return snapped_km, variance_pct, variance_pct > threshold_pct


# ---------------------------------------------------------------------------
# Strict Transformation & Persistence into Existing SakaySaan Schema
# ---------------------------------------------------------------------------

def _unique_route_id(mc_number: str, route_code: str, route_name: str, used_ids: set[str]) -> str:
    base = slugify(f"ltfrb_{mc_number}_{route_code or route_name}")
    rid = f"route_{base}"
    idx = 2
    while rid in used_ids:
        rid = f"route_{base}_{idx}"
        idx += 1
    used_ids.add(rid)
    return rid


def transform_to_sakaysaan_schema(
    routes: list[ExtractedRoute],
    verified_date: str | None = None,
) -> dict[str, Any]:
    """Map ExtractedRoute records strictly to SakaySaan's existing JSON/DB schema."""
    today = verified_date or datetime.now(timezone.utc).strftime("%Y-%m-%d")

    places_by_norm: dict[str, dict[str, Any]] = {}
    used_place_ids: set[str] = set()
    used_route_ids: set[str] = set()

    routes_out: list[dict[str, Any]] = []
    stops_out: list[dict[str, Any]] = []
    geometries_out: dict[str, list[list[float]]] = {}
    review_report: list[dict[str, Any]] = []

    g_min_lat, g_max_lat = 90.0, -90.0
    g_min_lng, g_max_lng = 180.0, -180.0

    for er in routes:
        valid_wps = [
            w for w in er.waypoints
            if w.latitude is not None and w.longitude is not None and in_ph_bbox(w.latitude, w.longitude)
        ]
        if er.snap_failed:
            review_report.append({
                "mc_number": er.mc_number,
                "route_code": er.route_code,
                "route_name": er.route_name,
                "mode": map_ltfrb_mode(er.mode),
                "status": "snap_failed",
                "reasons": er.review_reasons,
                "source_pdf": er.source_pdf,
                "source_url": er.source_url,
            })
            continue
        if len(valid_wps) < 2 and len(er.snapped_lonlat) < 2:
            review_report.append({
                "mc_number": er.mc_number,
                "route_code": er.route_code,
                "route_name": er.route_name,
                "status": "skipped",
                "reasons": er.review_reasons + ["fewer than 2 valid geocoded waypoints"],
                "source_pdf": er.source_pdf,
            })
            continue

        mode = map_ltfrb_mode(er.mode)
        rid = _unique_route_id(er.mc_number, er.route_code, er.route_name, used_route_ids)

        # Convert snapped [lon, lat] -> SakaySaan route_geometries.json [lat, lng]
        if len(er.snapped_lonlat) >= 2:
            latlng_pts = [(float(pt[1]), float(pt[0])) for pt in er.snapped_lonlat if in_ph_bbox(float(pt[1]), float(pt[0]))]
        else:
            latlng_pts = [(float(w.latitude), float(w.longitude)) for w in valid_wps if w.latitude is not None and w.longitude is not None]

        if len(latlng_pts) < 2:
            continue

        tol = 15.0 if mode == "jeepney" else 22.0
        simplified_latlng = simplify_dp_latlng(latlng_pts, tol_meters=tol)
        geometries_out[rid] = simplified_latlng

        r_min_lat = round(min(p[0] for p in simplified_latlng), 6)
        r_max_lat = round(max(p[0] for p in simplified_latlng), 6)
        r_min_lng = round(min(p[1] for p in simplified_latlng), 6)
        r_max_lng = round(max(p[1] for p in simplified_latlng), 6)

        g_min_lat = min(g_min_lat, r_min_lat)
        g_max_lat = max(g_max_lat, r_max_lat)
        g_min_lng = min(g_min_lng, r_min_lng)
        g_max_lng = max(g_max_lng, r_max_lng)

        src_label = f"LTFRB {er.mc_number}".strip() if er.mc_number else "LTFRB Memorandum Circular"
        cat_label = f"{mode.replace('_', ' ').title()} Stop"

        for order_i, wp in enumerate(valid_wps, start=1):
            assert wp.latitude is not None and wp.longitude is not None
            norm_name = re.sub(r"\s+", " ", wp.stop_name).strip().lower()
            if norm_name not in places_by_norm:
                pid = f"place_{slugify(wp.stop_name)}"
                suffix_n = 2
                while pid in used_place_ids:
                    pid = f"place_{slugify(wp.stop_name)}_{suffix_n}"
                    suffix_n += 1
                used_place_ids.add(pid)
                places_by_norm[norm_name] = {
                    "id": pid,
                    "name": wp.stop_name,
                    "category": cat_label,
                    "latitude": round(wp.latitude, 6),
                    "longitude": round(wp.longitude, 6),
                    "source": src_label,
                    "last_verified": today,
                    "is_sample": False,
                }

            stops_out.append({
                "id": f"stop_{rid}_{order_i}",
                "route_id": rid,
                "stop_order": order_i,
                "stop_name": wp.stop_name,
                "latitude": round(wp.latitude, 6),
                "longitude": round(wp.longitude, 6),
                "source": src_label,
                "last_verified": today,
                "is_sample": False,
            })

        note_parts = [src_label]
        if er.snapped_length_km is not None:
            note_parts.append(f"snapped={er.snapped_length_km:.2f} km")
        if er.official_length_km is not None:
            note_parts.append(f"official={er.official_length_km:.2f} km")
        if er.variance_pct is not None:
            note_parts.append(f"variance={er.variance_pct:.1f}%")
        if er.flagged_for_review:
            note_parts.append("[REVIEW: >15% length variance]")

        route_record = {
            "id": rid,
            "mode": mode,
            "code": (er.route_code or slugify(er.route_name).upper())[:24],
            "name": er.route_name or f"{er.origin} - {er.destination}",
            "origin": er.origin or (valid_wps[0].stop_name if valid_wps else er.route_name),
            "destination": er.destination or (valid_wps[-1].stop_name if valid_wps else er.route_name),
            "min_lat": r_min_lat,
            "max_lat": r_max_lat,
            "min_lng": r_min_lng,
            "max_lng": r_max_lng,
            "notes": " | ".join(note_parts),
            "source": src_label,
            "last_verified": today,
            "is_sample": False,
        }
        routes_out.append(route_record)

        review_report.append({
            "route_id": rid,
            "mc_number": er.mc_number,
            "route_code": route_record["code"],
            "route_name": route_record["name"],
            "mode": mode,
            "official_length_km": er.official_length_km,
            "snapped_length_km": er.snapped_length_km,
            "variance_pct": er.variance_pct,
            "flagged_for_review": er.flagged_for_review,
            "reasons": er.review_reasons,
            "source_pdf": er.source_pdf,
            "source_url": er.source_url,
        })

    if not routes_out:
        g_min_lat, g_max_lat = PH_MIN_LAT, PH_MAX_LAT
        g_min_lng, g_max_lng = PH_MIN_LON, PH_MAX_LON
    else:
        g_min_lat = round(g_min_lat - 0.05, 4)
        g_max_lat = round(g_max_lat + 0.05, 4)
        g_min_lng = round(g_min_lng - 0.05, 4)
        g_max_lng = round(g_max_lng + 0.05, 4)

    meta = {
        "data_version": "1.0.0",
        "bounding_box": {
            "min_lat": g_min_lat,
            "max_lat": g_max_lat,
            "min_lng": g_min_lng,
            "max_lng": g_max_lng,
        },
        "source": "LTFRB Memorandum Circulars (2020-2026)",
        "last_verified": today,
        "is_sample": False,
    }

    return {
        "meta.json": meta,
        "places.json": sorted(places_by_norm.values(), key=lambda p: p["name"].lower()),
        "jeepney_routes.json": routes_out,
        "route_stops.json": stops_out,
        "route_geometries.json": geometries_out,
        "review_report.json": review_report,
    }


def save_staged_outputs(bundle: dict[str, Any], out_dir: Path) -> None:
    """Persist staged SakaySaan-schema JSON bundle + empty companion tables for Dart validation."""
    out_dir.mkdir(parents=True, exist_ok=True)
    for fname in ("meta.json", "places.json", "jeepney_routes.json", "route_stops.json", "review_report.json"):
        (out_dir / fname).write_text(
            json.dumps(bundle[fname], ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
    (out_dir / "route_geometries.json").write_text(
        json.dumps(bundle["route_geometries.json"], ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    for companion in (
        "tricycle_zones.json",
        "tricycle_zone_places.json",
        "fare_rules.json",
        "fixed_fares.json",
        "fare_history.json",
        "travel_time_rules.json",
    ):
        (out_dir / companion).write_text("[]", encoding="utf-8")


def _bump_patch_version(version: str) -> str:
    parts = version.strip().split(".")
    if len(parts) == 3 and all(p.isdigit() for p in parts):
        return f"{parts[0]}.{parts[1]}.{int(parts[2]) + 1}"
    return f"{version}.1"


def merge_into_assets(bundle: dict[str, Any], assets_dir: Path) -> None:
    """Upsert staged routes/stops/places/geometries into assets/data/ and bump meta.json."""
    for fname, id_key in (
        ("places.json", "id"),
        ("jeepney_routes.json", "id"),
        ("route_stops.json", "id"),
    ):
        target = assets_dir / fname
        existing = json.loads(target.read_text(encoding="utf-8")) if target.exists() else []
        by_id = {row[id_key]: row for row in existing}
        for row in bundle[fname]:
            by_id[row[id_key]] = row
        target.write_text(
            json.dumps(list(by_id.values()), ensure_ascii=False, indent=2),
            encoding="utf-8",
        )

    geom_path = assets_dir / "route_geometries.json"
    geoms = json.loads(geom_path.read_text(encoding="utf-8")) if geom_path.exists() else {}
    geoms.update(bundle["route_geometries.json"])
    geom_path.write_text(
        json.dumps(geoms, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )

    meta_path = assets_dir / "meta.json"
    if meta_path.exists():
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        meta["data_version"] = _bump_patch_version(str(meta.get("data_version", "1.0.0")))
        new_bb = bundle["meta.json"]["bounding_box"]
        old_bb = meta.get("bounding_box") or {}
        meta["bounding_box"] = {
            "min_lat": min(float(old_bb.get("min_lat", new_bb["min_lat"])), new_bb["min_lat"]),
            "max_lat": max(float(old_bb.get("max_lat", new_bb["max_lat"])), new_bb["max_lat"]),
            "min_lng": min(float(old_bb.get("min_lng", new_bb["min_lng"])), new_bb["min_lng"]),
            "max_lng": max(float(old_bb.get("max_lng", new_bb["max_lng"])), new_bb["max_lng"]),
        }
        meta["last_verified"] = bundle["meta.json"]["last_verified"]
        meta_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")


def export_gpx_files(bundle: dict[str, Any], gpx_dir: Path) -> list[Path]:
    """Export GPX 1.1 files compatible with tool/import_all_gpx_data.py."""
    gpx_dir.mkdir(parents=True, exist_ok=True)
    stops_by_route: dict[str, list[dict[str, Any]]] = {}
    for st in bundle["route_stops.json"]:
        stops_by_route.setdefault(st["route_id"], []).append(st)

    written: list[Path] = []
    for route in bundle["jeepney_routes.json"]:
        rid = route["id"]
        geom = bundle["route_geometries.json"].get(rid) or []
        if len(geom) < 2:
            continue
        desc = (
            f"mode={route['mode']}, ref={route['code']}, "
            f"from={route['origin']}, to={route['destination']}, "
            f"source={route['source']}"
        )
        lines = [
            '<?xml version="1.0" encoding="UTF-8"?>',
            '<gpx creator="SakaySaan LTFRB MC Ingest" version="1.1" xmlns="http://www.topografix.com/GPX/1/1">',
            "  <metadata>",
            f"    <name>{html.escape(route['name'])}</name>",
            f"    <desc>{html.escape(desc)}</desc>",
            "  </metadata>",
        ]
        for st in sorted(stops_by_route.get(rid, []), key=lambda s: s["stop_order"]):
            if st.get("latitude") is None or st.get("longitude") is None:
                continue
            lines.append(
                f'  <wpt lat="{st["latitude"]:.6f}" lon="{st["longitude"]:.6f}">'
                f"<name>{html.escape(st['stop_name'])}</name></wpt>"
            )
        lines.extend(["  <trk>", f"    <name>{html.escape(route['name'])}</name>", "    <trkseg>"])
        for lat, lng in geom:
            lines.append(f'      <trkpt lat="{lat:.6f}" lon="{lng:.6f}" />')
        lines.extend(["    </trkseg>", "  </trk>", "</gpx>"])

        out_file = gpx_dir / f"{slugify(rid)}.gpx"
        out_file.write_text("\n".join(lines), encoding="utf-8")
        # Sanity parse check
        ET.fromstring(out_file.read_text(encoding="utf-8"))
        written.append(out_file)
    return written


# ---------------------------------------------------------------------------
# End-to-End Orchestration & CLI
# ---------------------------------------------------------------------------

def _snap_cache_key(lonlat_in: list[list[float]], mode: str, router: str) -> str:
    pts = ";".join(f"{pt[0]:.5f},{pt[1]:.5f}" for pt in lonlat_in)
    return f"{router}:{mode}:{pts}"


def _extracted_year_out_of_range(mc_num: str, eff_date: str) -> bool:
    for text in (eff_date, mc_num):
        m = re.search(r"\b(19\d{2}|20\d{2})\b", text or "")
        if m:
            yr = int(m.group(1))
            if yr < MIN_YEAR or yr > MAX_YEAR:
                return True
    return False


def clean_and_normalize_extracted_routes(
    extracted_docs: list[tuple[Path, str, dict[str, Any]]],
    local_lookup: dict[str, tuple[float, float]] | None = None,
    geocode_cache: dict[str, list[float] | None] | None = None,
) -> tuple[list[ExtractedRoute], dict[str, Any]]:
    """Clean, normalize, validate waypoints, and deduplicate raw extracted routes BEFORE geocoding."""
    lookup = local_lookup or {}
    gcache = geocode_cache or {}

    raw_routes_total = 0
    dropped_out_of_year = 0
    dropped_placeholder = 0
    dropped_insufficient_waypoints = 0
    dropped_samples: list[dict[str, Any]] = []

    candidates: list[ExtractedRoute] = []

    for pdf_path, src_url, extracted in extracted_docs:
        mc_num = str(extracted.get("mc_number") or extract_mc_number(pdf_path.stem) or pdf_path.stem)
        eff_date = parse_date_iso(str(extracted.get("effective_date") or ""))
        routes_list = extracted.get("routes") or []
        if _extracted_year_out_of_range(mc_num, eff_date):
            dropped_out_of_year += len(routes_list)
            raw_routes_total += len(routes_list)
            continue

        for raw in routes_list:
            raw_routes_total += 1
            city = _fix_ph_ocr_glitches(str(raw.get("city_municipality") or "").strip())
            prov = _fix_ph_ocr_glitches(str(raw.get("province_or_region") or "").strip())
            origin = _clean_endpoint_label(str(raw.get("origin") or ""))
            dest = _clean_endpoint_label(str(raw.get("destination") or ""))

            if (
                not origin
                or not dest
                or PLACEHOLDER_ENDPOINT_RE.match(origin)
                or PLACEHOLDER_ENDPOINT_RE.match(dest)
            ):
                dropped_placeholder += 1
                if len(dropped_samples) < 15:
                    dropped_samples.append({
                        "reason": "placeholder_or_missing_endpoint",
                        "pdf": pdf_path.name,
                        "origin": origin,
                        "destination": dest,
                    })
                continue

            cleaned_elements: list[str] = []
            for el in raw.get("corridor_elements") or []:
                cleaned_elements.extend(clean_corridor_element(str(el)))

            official_km = raw.get("official_length_km")
            official_km_f = float(official_km) if isinstance(official_km, (int, float)) else None
            wps = build_ordered_waypoints(cleaned_elements, origin, dest, city, prov)

            distinct_stops = {w.stop_name.lower() for w in wps}
            if len(wps) < 2 or len(distinct_stops) < 2:
                dropped_insufficient_waypoints += 1
                if len(dropped_samples) < 15:
                    dropped_samples.append({
                        "reason": "insufficient_distinct_waypoints",
                        "pdf": pdf_path.name,
                        "origin": origin,
                        "destination": dest,
                        "waypoints": [w.stop_name for w in wps],
                    })
                continue

            raw_rname = str(raw.get("route_name") or f"{origin} - {dest}")
            candidates.append(
                ExtractedRoute(
                    mc_number=mc_num,
                    effective_date=eff_date,
                    route_code=str(raw.get("route_code") or "").strip(),
                    route_name=_clean_endpoint_label(raw_rname),
                    mode=map_ltfrb_mode(str(raw.get("mode") or "")),
                    origin=origin,
                    destination=dest,
                    city_municipality=city,
                    province_or_region=prov,
                    official_length_km=official_km_f,
                    corridor_elements=cleaned_elements,
                    source_pdf=str(pdf_path),
                    source_url=src_url,
                    waypoints=wps,
                )
            )

    best_by_key: dict[tuple[str, str, str, str, str], ExtractedRoute] = {}
    duplicates_collapsed = 0
    for er in candidates:
        o_slug = slugify(er.origin)
        d_slug = slugify(er.destination)
        loop_tag = slugify(er.route_code or er.route_name) if o_slug == d_slug else ""
        via_m = re.search(r"\bvia\s+(.+)$", er.route_name, re.IGNORECASE)
        via_tag = slugify(via_m.group(1)) if via_m else ""
        key = (er.mode, o_slug, d_slug, loop_tag, via_tag)
        prev = best_by_key.get(key)
        if prev is None:
            best_by_key[key] = er
            continue
        duplicates_collapsed += 1
        if len(dropped_samples) < 15:
            dropped_samples.append({
                "reason": "duplicate_mode_origin_dest",
                "pdf": Path(er.source_pdf).name,
                "mode": er.mode,
                "origin": er.origin,
                "destination": er.destination,
            })
        er_score = (
            len(er.waypoints),
            1 if er.official_length_km else 0,
            parse_year_from_text_or_date(er.effective_date, er.mc_number) or 0,
        )
        prev_score = (
            len(prev.waypoints),
            1 if prev.official_length_km else 0,
            parse_year_from_text_or_date(prev.effective_date, prev.mc_number) or 0,
        )
        if er_score > prev_score:
            best_by_key[key] = er

    cleaned_routes = list(best_by_key.values())
    by_mode: dict[str, int] = {}
    unique_queries: dict[str, str] = {}
    local_hits: set[str] = set()
    cache_hits: set[str] = set()

    for er in cleaned_routes:
        by_mode[er.mode] = by_mode.get(er.mode, 0) + 1
        for wp in er.waypoints:
            qlow = wp.geocode_query.lower()
            unique_queries.setdefault(qlow, wp.stop_name)
            if wp.stop_name.lower() in lookup:
                local_hits.add(qlow)
            elif qlow in gcache:
                cache_hits.add(qlow)

    needing_online = [q for q in unique_queries if q not in local_hits and q not in cache_hits]
    sample_cleaned = [
        {
            "mc_number": er.mc_number,
            "mode": er.mode,
            "route_code": er.route_code,
            "origin": er.origin,
            "destination": er.destination,
            "city_municipality": er.city_municipality,
            "province_or_region": er.province_or_region,
            "official_length_km": er.official_length_km,
            "waypoints": [w.stop_name for w in er.waypoints],
            "geocode_queries": [w.geocode_query for w in er.waypoints],
        }
        for er in cleaned_routes[:15]
    ]

    report = {
        "pdfs_loaded": len(extracted_docs),
        "raw_routes_total": raw_routes_total,
        "dropped_out_of_year": dropped_out_of_year,
        "dropped_placeholder": dropped_placeholder,
        "dropped_insufficient_waypoints": dropped_insufficient_waypoints,
        "duplicates_collapsed": duplicates_collapsed,
        "clean_routes_count": len(cleaned_routes),
        "clean_routes_by_mode": by_mode,
        "unique_waypoints_total": len(unique_queries),
        "local_lookup_hits": len(local_hits),
        "geocode_cache_hits": len(cache_hits),
        "waypoints_needing_online_geocode": len(needing_online),
        "sample_cleaned_routes": sample_cleaned,
        "sample_dropped_or_collapsed": dropped_samples,
    }
    return cleaned_routes, report


def deduplicate_extracted_routes(routes: list[ExtractedRoute]) -> list[ExtractedRoute]:
    best_by_key: dict[tuple[str, str, str, str], ExtractedRoute] = {}
    for er in routes:
        key = (
            map_ltfrb_mode(er.mode),
            slugify(er.origin),
            slugify(er.destination),
            slugify(er.route_code or er.route_name),
        )
        prev = best_by_key.get(key)
        if prev is None:
            best_by_key[key] = er
            continue
        er_score = (
            1 if er.snapped_lonlat else 0,
            1 if er.official_length_km else 0,
            len(er.waypoints),
            parse_year_from_text_or_date(er.effective_date, er.mc_number) or 0,
        )
        prev_score = (
            1 if prev.snapped_lonlat else 0,
            1 if prev.official_length_km else 0,
            len(prev.waypoints),
            parse_year_from_text_or_date(prev.effective_date, prev.mc_number) or 0,
        )
        if er_score > prev_score:
            best_by_key[key] = er
    return list(best_by_key.values())


def process_pdf_file(
    pdf_path: Path,
    *,
    api_key: str,
    model_name: str,
    local_lookup: dict[str, tuple[float, float]],
    geocode_cache: dict[str, list[float] | None],
    snap_cache: dict[str, list[list[float]]] | None = None,
    extracted_cache_dir: Path | None = None,
    router: str = "osrm",
    osrm_url: str = DEFAULT_OSRM_URL,
    valhalla_url: str = DEFAULT_VALHALLA_URL,
    force_vision: bool = False,
    batch_mode: bool = False,
    source_url: str = "",
    session: requests.Session | None = None,
) -> list[ExtractedRoute]:
    if filename_year_out_of_range(pdf_path):
        return []

    extracted: dict[str, Any] | None = None
    cache_path = (extracted_cache_dir / f"{pdf_path.stem}.json") if extracted_cache_dir else None
    if cache_path and cache_path.exists():
        try:
            loaded = json.loads(cache_path.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                extracted = loaded
        except (OSError, json.JSONDecodeError):
            extracted = None

    if extracted is None:
        extracted = extract_routes_with_gemini(
            pdf_path,
            api_key=api_key,
            model_name=model_name,
            force_vision=force_vision,
            batch_mode=batch_mode,
        )
        if cache_path:
            cache_path.parent.mkdir(parents=True, exist_ok=True)
            cache_path.write_text(json.dumps(extracted, ensure_ascii=False, indent=2), encoding="utf-8")

    mc_num = str(extracted.get("mc_number") or extract_mc_number(pdf_path.stem) or pdf_path.stem)
    eff_date = parse_date_iso(str(extracted.get("effective_date") or ""))
    if _extracted_year_out_of_range(mc_num, eff_date):
        return []

    out_routes: list[ExtractedRoute] = []
    sess = session or _make_session()

    for raw in extracted.get("routes") or []:
        city = str(raw.get("city_municipality") or "").strip()
        prov = str(raw.get("province_or_region") or "").strip()
        origin = expand_ph_abbreviations(str(raw.get("origin") or ""))
        dest = expand_ph_abbreviations(str(raw.get("destination") or ""))
        elements = [str(x) for x in (raw.get("corridor_elements") or []) if str(x).strip()]
        official_km = raw.get("official_length_km")
        official_km_f = float(official_km) if isinstance(official_km, (int, float)) else None

        waypoints = build_ordered_waypoints(elements, origin, dest, city, prov)
        geocode_waypoints(waypoints, local_lookup, geocode_cache, session=sess)
        filtered_wps, dropped = filter_waypoint_outliers(
            waypoints,
            province_or_region=prov,
            official_length_km=official_km_f,
            origin=origin,
            destination=dest,
        )

        er = ExtractedRoute(
            mc_number=mc_num,
            effective_date=eff_date,
            route_code=str(raw.get("route_code") or "").strip(),
            route_name=expand_ph_abbreviations(str(raw.get("route_name") or f"{origin} - {dest}")),
            mode=map_ltfrb_mode(str(raw.get("mode") or "")),
            origin=origin,
            destination=dest,
            city_municipality=city,
            province_or_region=prov,
            official_length_km=official_km_f,
            corridor_elements=elements,
            source_pdf=str(pdf_path),
            source_url=source_url,
            waypoints=filtered_wps,
            review_reasons=[f"dropped waypoint: {d}" for d in dropped],
        )

        if len(filtered_wps) >= 2:
            lonlat_in = [
                [w.longitude, w.latitude]
                for w in filtered_wps
                if w.longitude is not None and w.latitude is not None
            ]
            skey = _snap_cache_key(lonlat_in, er.mode, router)
            snapped: list[list[float]] | None = None
            if snap_cache is not None:
                with _CACHE_LOCK:
                    snapped = snap_cache.get(skey)
            if snapped is None:
                try:
                    snapped, _router_used = snap_route_to_roads(
                        lonlat_in,
                        mode=er.mode,
                        router=router,
                        osrm_url=osrm_url,
                        valhalla_url=valhalla_url,
                        session=sess,
                    )
                    if snap_cache is not None and len(snapped) >= 2:
                        with _CACHE_LOCK:
                            snap_cache[skey] = snapped
                except Exception as exc:
                    direct_km = polyline_length_km(lonlat_in)
                    er.review_reasons.append(f"road-snap failed ({exc})")
                    if direct_km > 10.0:
                        er.snap_failed = True
                        out_routes.append(er)
                        continue
                    snapped = lonlat_in

            er.snapped_lonlat = snapped
            snapped_km, var_pct, flagged = evaluate_length_variance(snapped, official_km_f)
            er.snapped_length_km = snapped_km
            er.variance_pct = var_pct
            er.flagged_for_review = flagged
            if flagged and var_pct is not None:
                er.review_reasons.append(
                    f"length variance {var_pct:.1f}% exceeds 15% "
                    f"(official={official_km_f} km, snapped={snapped_km} km)"
                )

        out_routes.append(er)
    return out_routes


def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="Ingest 2020-2026 LTFRB Memorandum Circular bus/jeepney routes into SakaySaan schema."
    )
    p.add_argument("--local-pdfs", type=Path, help="Local PDF file or directory of downloaded LTFRB circulars")
    p.add_argument("--manifest", type=Path, help="JSON manifest of PDFs/issuances to ingest")
    p.add_argument("--max-pages", type=int, default=10, help="Max pagination pages when crawling ltfrb.gov.ph")
    p.add_argument("--workers", type=int, default=3, help="Parallel worker count for local/batch ingestion")
    p.add_argument("--gemini-rpm", type=float, default=13.0, help="Per-model Gemini requests/min pacing cap")
    p.add_argument("--fallback-models", default="", help="Comma-separated fallback Gemini models (use 'none' to disable)")
    p.add_argument("--router", choices=("osrm", "valhalla"), default="osrm", help="Road-snapping router backend")
    p.add_argument("--osrm-url", default=DEFAULT_OSRM_URL, help="OSRM base URL")
    p.add_argument("--valhalla-url", default=DEFAULT_VALHALLA_URL, help="Valhalla base URL")
    p.add_argument("--model", default="", help="Gemini model name (defaults to .env.json GEMINI_MODEL or gemini-2.5-flash)")
    p.add_argument("--force-vision", action="store_true", help="Render every PDF page as PNG/JPEG for Gemini Vision")
    p.add_argument("--chunk-size", type=int, default=0, help="Pages per Gemini call (0 = auto: 2 for >=10p PDFs, 8 otherwise)")
    p.add_argument("--extract-only", action="store_true", help="Only extract PDFs into extracted cache and exit")
    p.add_argument("--normalize-only", action="store_true", help="Clean and normalize cached extracted routes without geocoding")
    p.add_argument("--out-dir", type=Path, default=Path("data/ltfrb_mc_staged"), help="Staged SakaySaan JSON output dir")
    p.add_argument("--cache-dir", type=Path, default=Path("data/ltfrb_mc_cache"), help="PDF & geocode cache dir")
    p.add_argument("--assets-dir", type=Path, default=Path("assets/data"), help="Existing SakaySaan assets/data dir")
    p.add_argument("--gpx-out", type=Path, help="Optional directory to emit GPX 1.1 files")
    p.add_argument("--merge-assets", action="store_true", help="Upsert staged outputs directly into --assets-dir")
    return p


def main(argv: list[str] | None = None) -> int:
    args = build_arg_parser().parse_args(argv)
    repo_root = Path.cwd()
    env = load_env_config(repo_root)
    api_key = env.get("GEMINI_API_KEY", "")
    model_name = args.model or env.get("GEMINI_MODEL") or DEFAULT_GEMINI_MODEL

    pdf_entries: list[tuple[Path, str]] = []
    sess = _make_session()

    if args.local_pdfs:
        target = args.local_pdfs
        files = [target] if target.is_file() else sorted(target.glob("*.pdf"))
        skipped_yr = [f for f in files if filename_year_out_of_range(f)]
        if skipped_yr:
            print(f"Skipping {len(skipped_yr)} pre-2020/post-2026 PDFs by filename year.")
        pdf_entries.extend((f, "") for f in files if not filename_year_out_of_range(f))
    elif args.manifest:
        manifest_rows = json.loads(args.manifest.read_text(encoding="utf-8"))
        for row in manifest_rows:
            if row.get("pdf_path"):
                pdf_entries.append((Path(row["pdf_path"]), str(row.get("url") or "")))
            elif row.get("pdf_url"):
                p = download_pdf(sess, str(row["pdf_url"]), args.cache_dir / "pdfs")
                pdf_entries.append((p, str(row["pdf_url"])))
    else:
        try:
            issuances = crawl_ltfrb_issuances(session=sess, max_pages=args.max_pages)
        except CloudflareChallengeError as exc:
            print(f"BLOCKED: {exc}")
            return 2
        for iss in issuances:
            for pdf_url in iss.pdf_urls:
                try:
                    p = download_pdf(sess, pdf_url, args.cache_dir / "pdfs")
                    pdf_entries.append((p, pdf_url))
                except CloudflareChallengeError as exc:
                    print(f"BLOCKED: {exc}")
                    return 2

    if not pdf_entries:
        print("No 2020-2026 route-bearing LTFRB PDFs found to process.")
        return 0

    if args.normalize_only:
        args.cache_dir.mkdir(parents=True, exist_ok=True)
        extracted_cache_dir = args.cache_dir / "extracted"
        cache_file = args.cache_dir / "geocode_cache.json"
        geocode_cache_ro: dict[str, list[float] | None] = (
            json.loads(cache_file.read_text(encoding="utf-8")) if cache_file.exists() else {}
        )
        local_lookup_ro = load_local_place_lookup(args.assets_dir)
        cached_docs: list[tuple[Path, str, dict[str, Any]]] = []
        for pdf_path, src_url in pdf_entries:
            cpath = extracted_cache_dir / f"{pdf_path.stem}.json"
            if cpath.exists():
                try:
                    loaded = json.loads(cpath.read_text(encoding="utf-8"))
                    if isinstance(loaded, dict):
                        cached_docs.append((pdf_path, src_url, loaded))
                except (OSError, json.JSONDecodeError):
                    pass
        cleaned_routes, norm_report = clean_and_normalize_extracted_routes(
            cached_docs,
            local_lookup=local_lookup_ro,
            geocode_cache=geocode_cache_ro,
        )
        serialized = [
            {
                "mc_number": er.mc_number,
                "effective_date": er.effective_date,
                "route_code": er.route_code,
                "route_name": er.route_name,
                "mode": er.mode,
                "origin": er.origin,
                "destination": er.destination,
                "city_municipality": er.city_municipality,
                "province_or_region": er.province_or_region,
                "official_length_km": er.official_length_km,
                "corridor_elements": er.corridor_elements,
                "source_pdf": er.source_pdf,
                "waypoints": [{"stop_name": w.stop_name, "geocode_query": w.geocode_query} for w in er.waypoints],
            }
            for er in cleaned_routes
        ]
        (args.cache_dir / "normalized_routes.json").write_text(
            json.dumps(serialized, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
        (args.cache_dir / "normalization_report.json").write_text(
            json.dumps(norm_report, ensure_ascii=False, indent=2),
            encoding="utf-8",
        )
        print(
            f"Normalize-only complete: {norm_report['pdfs_loaded']} PDFs | "
            f"{norm_report['raw_routes_total']} raw -> {norm_report['clean_routes_count']} cleaned routes "
            f"(by mode: {norm_report['clean_routes_by_mode']}); "
            f"dropped: year={norm_report['dropped_out_of_year']}, "
            f"placeholder={norm_report['dropped_placeholder']}, "
            f"1-pt={norm_report['dropped_insufficient_waypoints']}, "
            f"dups={norm_report['duplicates_collapsed']}; "
            f"unique_waypoints={norm_report['unique_waypoints_total']} "
            f"(local={norm_report['local_lookup_hits']}, cached={norm_report['geocode_cache_hits']}, "
            f"online_needed={norm_report['waypoints_needing_online_geocode']})",
            flush=True,
        )
        return 0

    if not api_key:
        print("ERROR: GEMINI_API_KEY is required (set env var or .env.json).")
        return 1

    args.cache_dir.mkdir(parents=True, exist_ok=True)
    cache_file = args.cache_dir / "geocode_cache.json"
    snap_cache_file = args.cache_dir / "snap_cache.json"
    extracted_cache_dir = args.cache_dir / "extracted"
    extracted_cache_dir.mkdir(parents=True, exist_ok=True)
    geocode_cache: dict[str, list[float] | None] = (
        json.loads(cache_file.read_text(encoding="utf-8"))
        if (not args.extract_only and cache_file.exists())
        else {}
    )
    snap_cache: dict[str, list[list[float]]] = (
        json.loads(snap_cache_file.read_text(encoding="utf-8"))
        if (not args.extract_only and snap_cache_file.exists())
        else {}
    )
    local_lookup = {} if args.extract_only else load_local_place_lookup(args.assets_dir)
    ors_key = env.get("ORS_API_KEY", "")
    if "paste_your_" in ors_key.lower():
        ors_key = ""

    raw_fb = args.fallback_models.strip()
    if raw_fb.lower() == "none":
        fallback_models: list[str] = []
    elif raw_fb:
        fallback_models = [m.strip() for m in raw_fb.split(",") if m.strip()]
    elif model_name == "gemini-3.5-flash-lite":
        fallback_models = ["gemini-3.5-flash"]
    else:
        fallback_models = []

    rate_limiter = _ModelRateLimiter(rpm=args.gemini_rpm)

    # Phase 1: Parallel PDF Extraction (with disk cache)
    total = len(pdf_entries)
    extracted_docs: list[tuple[Path, str, dict[str, Any]]] = []
    ext_done = 0
    ext_errors = 0

    def _extract_one(entry: tuple[Path, str]) -> tuple[Path, str, dict[str, Any] | None, str | None]:
        pdf_path, src_url = entry
        cpath = extracted_cache_dir / f"{pdf_path.stem}.json"
        if cpath.exists():
            try:
                loaded = json.loads(cpath.read_text(encoding="utf-8"))
                if isinstance(loaded, dict):
                    return pdf_path, src_url, loaded, None
            except (OSError, json.JSONDecodeError):
                pass
        try:
            data = extract_routes_with_gemini(
                pdf_path,
                api_key=api_key,
                model_name=model_name,
                force_vision=args.force_vision,
                batch_mode=True,
                fallback_models=fallback_models,
                rate_limiter=rate_limiter,
                chunk_size=args.chunk_size,
                chunk_cache_dir=args.cache_dir / "chunks",
            )
            cpath.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
            return pdf_path, src_url, data, None
        except Exception as exc:
            return pdf_path, src_url, None, str(exc)

    workers = max(1, args.workers)
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futs = [pool.submit(_extract_one, entry) for entry in pdf_entries]
        for fut in concurrent.futures.as_completed(futs):
            pdf_path, src_url, data, err = fut.result()
            ext_done += 1
            if err or data is None:
                ext_errors += 1
                with _PRINT_LOCK:
                    print(f"[Extract {ext_done}/{total}] ERR {pdf_path.name}: {err}", flush=True)
            else:
                extracted_docs.append((pdf_path, src_url, data))
                rcnt = len(data.get("routes") or [])
                if rcnt > 0 or ext_done % 25 == 0 or ext_done == total:
                    with _PRINT_LOCK:
                        print(f"[Extract {ext_done}/{total}] {pdf_path.name}: {rcnt} raw route(s)", flush=True)

    if args.extract_only:
        total_raw = sum(len(d.get("routes") or []) for _, _, d in extracted_docs)
        print(
            f"Extract-only complete: {len(extracted_docs)}/{total} PDFs cached ({ext_errors} errors, {total_raw} raw routes)",
            flush=True,
        )
        return 0 if ext_errors == 0 else 1

    # Phase 2: Clean, normalize & deduplicate extracted routes BEFORE geocoding
    drafts, norm_report = clean_and_normalize_extracted_routes(
        extracted_docs,
        local_lookup=local_lookup,
        geocode_cache=geocode_cache,
    )
    (args.cache_dir / "normalization_report.json").write_text(
        json.dumps(norm_report, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    pending_queries: dict[str, str] = {}
    for er in drafts:
        inter_reg = _looks_inter_regional(er.province_or_region, er.origin, er.destination, er.official_length_km) or er.mode == "bus"
        rbbox = None if inter_reg else _resolve_region_bbox(er.province_or_region)
        for wp in er.waypoints:
            in_local = False
            if wp.stop_name.lower() in local_lookup:
                ll_lat, ll_lon = local_lookup[wp.stop_name.lower()]
                if rbbox is None:
                    in_local = True
                else:
                    min_lon, min_lat, max_lon, max_lat = rbbox
                    in_local = (min_lat - 0.25 <= ll_lat <= max_lat + 0.25) and (min_lon - 0.25 <= ll_lon <= max_lon + 0.25)
            if not in_local and wp.geocode_query.lower() not in geocode_cache:
                pending_queries.setdefault(wp.geocode_query.lower(), wp.stop_name + "\t" + wp.geocode_query)

    print(
        f"Phase 1 complete ({ext_errors} extract errors): {norm_report['raw_routes_total']} raw -> "
        f"{len(drafts)} cleaned/deduped routes, "
        f"{len(pending_queries)} unique uncached waypoints to geocode...",
        flush=True,
    )

    if pending_queries:
        geo_done = 0
        geo_total = len(pending_queries)

        def _geo_one(item: tuple[str, str]) -> tuple[str, list[float] | None]:
            k_low, packed = item
            sname, gquery = packed.split("\t", 1)
            coords, _ = _geocode_single_query(
                _make_session(),
                sname,
                gquery,
                ors_key=ors_key,
                use_nominatim=True,
            )
            if coords is not None and in_ph_bbox(coords[0], coords[1]):
                return k_low, [round(coords[0], 6), round(coords[1], 6)]
            return k_low, None

        with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
            futs = [pool.submit(_geo_one, it) for it in pending_queries.items()]
            for fut in concurrent.futures.as_completed(futs):
                k_low, val = fut.result()
                geocode_cache[k_low] = val
                geo_done += 1
                if geo_done % 100 == 0 or geo_done == geo_total:
                    print(f"[Geocode {geo_done}/{geo_total}]", flush=True)
                    cache_file.write_text(json.dumps(geocode_cache, ensure_ascii=False, indent=2), encoding="utf-8")

        cache_file.write_text(json.dumps(geocode_cache, ensure_ascii=False, indent=2), encoding="utf-8")

    # Populate coordinates + filter outliers + deduplicate BEFORE road-snapping
    for er in drafts:
        inter_reg = _looks_inter_regional(er.province_or_region, er.origin, er.destination, er.official_length_km) or er.mode == "bus"
        rbbox = None if inter_reg else _resolve_region_bbox(er.province_or_region)
        geocode_waypoints(er.waypoints, local_lookup, geocode_cache, use_nominatim=False, region_bbox=rbbox)
        filtered_wps, dropped = filter_waypoint_outliers(
            er.waypoints,
            province_or_region=er.province_or_region,
            official_length_km=er.official_length_km,
            origin=er.origin,
            destination=er.destination,
            mode=er.mode,
        )
        er.waypoints = filtered_wps
        er.review_reasons = [f"dropped waypoint: {d}" for d in dropped]

    deduped_routes = deduplicate_extracted_routes(drafts)
    print(f"Deduplicated {len(drafts)} raw routes -> {len(deduped_routes)} unique routes. Snapping to roads...", flush=True)

    # Phase 3: Parallel Road-Snapping (OSRM/Valhalla with cache)
    to_snap = [er for er in deduped_routes if len(er.waypoints) >= 2]
    snap_done = 0

    def _snap_one(er: ExtractedRoute) -> None:
        lonlat_in = [
            [w.longitude, w.latitude]
            for w in er.waypoints
            if w.longitude is not None and w.latitude is not None
        ]
        skey = _snap_cache_key(lonlat_in, er.mode, args.router)
        with _CACHE_LOCK:
            snapped = snap_cache.get(skey)
        if snapped is None:
            try:
                snapped, _ = snap_route_to_roads(
                    lonlat_in,
                    mode=er.mode,
                    router=args.router,
                    osrm_url=args.osrm_url,
                    valhalla_url=args.valhalla_url,
                    session=_make_session(),
                )
                if len(snapped) >= 2:
                    with _CACHE_LOCK:
                        snap_cache[skey] = snapped
            except Exception as exc:
                direct_km = polyline_length_km(lonlat_in)
                er.review_reasons.append(f"road-snap failed ({exc})")
                if direct_km > 10.0:
                    er.snap_failed = True
                    return
                snapped = lonlat_in
        er.snapped_lonlat = snapped
        snapped_km, var_pct, flagged = evaluate_length_variance(snapped, er.official_length_km)
        er.snapped_length_km = snapped_km
        er.variance_pct = var_pct
        er.flagged_for_review = flagged
        if flagged and var_pct is not None:
            er.review_reasons.append(
                f"length variance {var_pct:.1f}% exceeds 15% "
                f"(official={er.official_length_km} km, snapped={snapped_km} km)"
            )

    with concurrent.futures.ThreadPoolExecutor(max_workers=10) as pool:
        futs = [pool.submit(_snap_one, er) for er in to_snap]
        for fut in concurrent.futures.as_completed(futs):
            fut.result()
            snap_done += 1
            if snap_done % 50 == 0 or snap_done == len(to_snap):
                print(f"[Snap {snap_done}/{len(to_snap)}]", flush=True)
                with _CACHE_LOCK:
                    snap_cache_file.write_text(json.dumps(snap_cache, ensure_ascii=False), encoding="utf-8")

    snap_cache_file.write_text(json.dumps(snap_cache, ensure_ascii=False), encoding="utf-8")

    bundle = transform_to_sakaysaan_schema(deduped_routes)
    save_staged_outputs(bundle, args.out_dir)

    if args.gpx_out:
        export_gpx_files(bundle, args.gpx_out)
    if args.merge_assets:
        merge_into_assets(bundle, args.assets_dir)

    flagged_cnt = sum(1 for r in bundle["review_report.json"] if r.get("flagged_for_review"))
    snap_fail_cnt = sum(1 for r in bundle["review_report.json"] if r.get("status") == "snap_failed")
    print(
        f"Ingested {len(bundle['jeepney_routes.json'])} routes, "
        f"{len(bundle['route_stops.json'])} stops, "
        f"{len(bundle['places.json'])} places "
        f"({flagged_cnt} flagged >15% length variance, {snap_fail_cnt} snap_failed) -> {args.out_dir}",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
