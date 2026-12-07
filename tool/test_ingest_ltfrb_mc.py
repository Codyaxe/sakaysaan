from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from xml.etree import ElementTree as ET

import fitz
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))

import ingest_ltfrb_mc as mod


class FakeResponse:
    def __init__(
        self,
        *,
        status_code: int = 200,
        json_data: Any = None,
        text: str = "",
        headers: dict[str, str] | None = None,
    ) -> None:
        self.status_code = status_code
        self._json_data = json_data
        self.text = text
        self.headers = headers or {}
        self.content = text.encode("utf-8")

    def json(self) -> Any:
        if self._json_data is None:
            raise ValueError("No JSON payload")
        return self._json_data

    def raise_for_status(self) -> None:
        if self.status_code >= 400:
            raise RuntimeError(f"HTTP {self.status_code}")


class FakeSession:
    def __init__(self, handler: Any) -> None:
        self.handler = handler
        self.calls: list[tuple[str, str, dict[str, Any]]] = []

    def get(self, url: str, **kwargs: Any) -> FakeResponse:
        self.calls.append(("GET", url, kwargs))
        return self.handler("GET", url, kwargs)

    def post(self, url: str, **kwargs: Any) -> FakeResponse:
        self.calls.append(("POST", url, kwargs))
        return self.handler("POST", url, kwargs)


# ---------------------------------------------------------------------------
# 1. Crawl & Filter Tests (2020-2026 Cutoff, Keywords, HTML Termination, CF)
# ---------------------------------------------------------------------------

def test_wp_rest_api_filters_dates_and_keywords() -> None:
    posts = [
        {
            "date": "2024-03-10T09:00:00",
            "slug": "mc-2024-011-opening-of-puj-route",
            "title": {"rendered": "MC 2024-011: Opening of MPUJ Route Cubao - Antipolo"},
            "link": "https://ltfrb.gov.ph/mc-2024-011/",
            "content": {"rendered": '<a href="https://ltfrb.gov.ph/wp-content/uploads/2024/mc-2024-011.pdf">PDF</a>'},
            "excerpt": {"rendered": ""},
        },
        {
            "date": "2024-02-01T09:00:00",
            "slug": "public-advisory-holiday-schedule",
            "title": {"rendered": "Public Advisory on Office Operations"},
            "link": "https://ltfrb.gov.ph/public-advisory/",
            "content": {"rendered": '<a href="https://ltfrb.gov.ph/wp-content/uploads/2024/advisory.pdf">PDF</a>'},
            "excerpt": {"rendered": ""},
        },
        {
            "date": "2020-01-15T09:00:00",
            "slug": "mc-2019-066-repost",
            "title": {"rendered": "MC 2019-066: Route Rationalization Amendment"},
            "link": "https://ltfrb.gov.ph/mc-2019-066/",
            "content": {"rendered": '<a href="https://ltfrb.gov.ph/wp-content/uploads/2019/mc-2019-066.pdf">PDF</a>'},
            "excerpt": {"rendered": ""},
        },
    ]
    media = [
        {
            "date": "2023-08-05T10:00:00",
            "slug": "lptrp-batangas-pub",
            "title": {"rendered": "LPTRP Batangas PUB Annex"},
            "caption": {"rendered": ""},
            "source_url": "https://ltfrb.gov.ph/wp-content/uploads/2023/lptrp-pub.pdf",
            "link": "https://ltfrb.gov.ph/wp-content/uploads/2023/lptrp-pub.pdf",
        },
        {
            "date": "2023-08-01T10:00:00",
            "slug": "fare-matrix-2023",
            "title": {"rendered": "2023 Fare Matrix"},
            "caption": {"rendered": ""},
            "source_url": "https://ltfrb.gov.ph/wp-content/uploads/2023/fare-matrix.pdf",
            "link": "https://ltfrb.gov.ph/wp-content/uploads/2023/fare-matrix.pdf",
        },
    ]

    def handler(_method: str, url: str, kwargs: dict[str, Any]) -> FakeResponse:
        params = kwargs.get("params") or {}
        assert params.get("after") == mod.DATE_AFTER
        if "/wp/v2/posts" in url:
            return FakeResponse(json_data=posts, headers={"X-WP-TotalPages": "1"})
        if "/wp/v2/media" in url:
            assert params.get("mime_type") == "application/pdf"
            return FakeResponse(json_data=media, headers={"X-WP-TotalPages": "1"})
        raise AssertionError(f"Unexpected URL {url}")

    sess = FakeSession(handler)
    results = mod.crawl_wp_rest_api(sess)  # type: ignore[arg-type]
    pdfs = [u for r in results for u in r.pdf_urls]
    assert pdfs == [
        "https://ltfrb.gov.ph/wp-content/uploads/2024/mc-2024-011.pdf",
        "https://ltfrb.gov.ph/wp-content/uploads/2023/lptrp-pub.pdf",
    ]


def test_route_bearing_keyword_filter_precision() -> None:
    assert mod.is_route_bearing_issuance("Opening of MPUJ Route")
    assert mod.is_route_bearing_issuance("LPTRP Implementation")
    assert mod.is_route_bearing_issuance("PUJ, PUB, UVE, P2P, NAU Guidelines")
    assert mod.is_route_bearing_issuance("Route Rationalization Plan")
    assert not mod.is_route_bearing_issuance("Public Advisory on Office Hours")
    assert not mod.is_route_bearing_issuance("Fare Matrix for Public Utility")


def test_html_archive_stops_immediately_before_2020() -> None:
    page1_html = """
    <html><body>
      <article>
        <h2>MC 2022-045 Opening of P2P Bus Route</h2>
        <time datetime="2022-06-15">June 15, 2022</time>
        <a href="/wp-content/uploads/2022/mc-2022-045.pdf">Download</a>
      </article>
      <a class="next page-numbers" href="https://ltfrb.gov.ph/memorandum-circulars/page/2/">Next</a>
    </body></html>
    """
    page2_html = """
    <html><body>
      <article>
        <h2>MC 2020-010 UVE Route Guidelines</h2>
        <time datetime="2020-02-10">February 10, 2020</time>
        <a href="/wp-content/uploads/2020/mc-2020-010.pdf">Download</a>
      </article>
      <article>
        <h2>MC 2019-066 Route Rationalization</h2>
        <time datetime="2019-12-20">December 20, 2019</time>
        <a href="/wp-content/uploads/2019/mc-2019-066.pdf">Download</a>
      </article>
      <a class="next page-numbers" href="https://ltfrb.gov.ph/memorandum-circulars/page/3/">Next</a>
    </body></html>
    """
    requested_urls: list[str] = []

    def handler(_method: str, url: str, _kwargs: dict[str, Any]) -> FakeResponse:
        requested_urls.append(url)
        if url.endswith("/memorandum-circulars/"):
            return FakeResponse(text=page1_html)
        if url.endswith("/page/2/"):
            return FakeResponse(text=page2_html)
        raise AssertionError(f"Pagination did not terminate before 2020! Requested: {url}")

    sess = FakeSession(handler)
    records = mod.crawl_html_archives(sess, urls=("https://ltfrb.gov.ph/memorandum-circulars/",))  # type: ignore[arg-type]
    assert len(requested_urls) == 2
    assert [u for r in records for u in r.pdf_urls] == [
        "https://ltfrb.gov.ph/wp-content/uploads/2022/mc-2022-045.pdf",
        "https://ltfrb.gov.ph/wp-content/uploads/2020/mc-2020-010.pdf",
    ]


def test_cloudflare_challenge_detection_raises() -> None:
    def handler(_method: str, _url: str, _kwargs: dict[str, Any]) -> FakeResponse:
        return FakeResponse(
            status_code=403,
            headers={"Cf-Mitigated": "challenge"},
            text="<html><title>Just a moment...</title></html>",
        )

    sess = FakeSession(handler)
    with pytest.raises(mod.CloudflareChallengeError):
        mod.crawl_wp_rest_api(sess)  # type: ignore[arg-type]


# ---------------------------------------------------------------------------
# 2. Abbreviation Expansion & Intersection Pairing Tests
# ---------------------------------------------------------------------------

def test_expand_ph_abbreviations() -> None:
    assert mod.expand_ph_abbreviations("Aurora Blvd. Cor. Katipunan Ave.") == "Aurora Blvd. & Katipunan Ave."
    assert mod.expand_ph_abbreviations("Brgy. Bagong Pag-asa") == "Barangay Bagong Pag-asa"
    assert mod.expand_ph_abbreviations("Pob. Mkt. H-way") == "Poblacion Public Market Highway"


def test_build_ordered_waypoints_pairs_consecutive_streets_and_anchors() -> None:
    wps = mod.build_ordered_waypoints(
        corridor_elements=[
            "Cubao Terminal",
            "Aurora Blvd.",
            "Katipunan Ave.",
            "Marcos H-way",
            "Masinag Public Mkt.",
        ],
        origin="Cubao Terminal",
        destination="Masinag Public Mkt.",
        city_municipality="Quezon City",
        province_or_region="Metro Manila",
    )
    assert [w.stop_name for w in wps] == [
        "Cubao Terminal",
        "Aurora Blvd. & Katipunan Ave.",
        "Katipunan Ave. & Marcos Highway",
        "Masinag Public Market",
    ]
    assert all(w.geocode_query.endswith(", Quezon City, Metro Manila, Philippines") for w in wps)


# ---------------------------------------------------------------------------
# 3. PDF Inspection, Boilerplate Stripping & Vision Gemini Extraction Tests
# ---------------------------------------------------------------------------

def test_pdf_inspection_selectable_and_scanned_pages(tmp_path: Path) -> None:
    # Build 2-page PDF: page 1 has selectable text + WHEREAS preamble; page 2 is a rasterized scan
    pdf_path = tmp_path / "mc_2024_sample.pdf"
    doc = fitz.open()
    p1 = doc.new_page()
    p1.insert_text(
        (50, 50),
        "MEMORANDUM CIRCULAR NO. 2024-011\n"
        "WHEREAS, the Board aims to improve commuter mobility;\n"
        "NOW, THEREFORE, the following routes are hereby opened:\n"
        "ANNEX A: Route R-101 Cubao Terminal via Aurora Blvd., Katipunan Ave. to Masinag\n"
        "Length: 12.5 km\n"
        "APPROVED AND SIGNED:\nChairman John Doe",
    )

    # Create a tiny PNG raster for page 2 (scanned annex)
    pix_src = fitz.open()
    sp = pix_src.new_page(width=400, height=300)
    sp.insert_text((40, 100), "SCANNED ANNEX B")
    png_bytes = sp.get_pixmap(dpi=120).tobytes("png")
    pix_src.close()

    p2 = doc.new_page()
    p2.insert_image(fitz.Rect(20, 20, 380, 280), stream=png_bytes)
    doc.save(str(pdf_path))
    doc.close()

    pages = mod.inspect_pdf_pages(pdf_path)
    assert len(pages) == 2
    assert pages[0].needs_vision is False
    assert "WHEREAS" not in pages[0].cleaned_text
    assert "Chairman John Doe" not in pages[0].cleaned_text
    assert "ANNEX A" in pages[0].cleaned_text

    assert pages[1].needs_vision is True
    assert pages[1].image_bytes is not None and pages[1].image_bytes.startswith(b"\x89PNG")

    captured: dict[str, Any] = {}

    class FakeModels:
        def generate_content(self, *, model: str, contents: list[Any], config: Any) -> Any:
            captured["model"] = model
            captured["contents"] = contents
            captured["config"] = config
            return SimpleNamespace(
                text=json.dumps({
                    "mc_number": "MC 2024-011",
                    "effective_date": "2024-03-10",
                    "routes": [
                        {
                            "route_code": "R-101",
                            "route_name": "Cubao - Masinag",
                            "mode": "jeepney",
                            "origin": "Cubao Terminal",
                            "destination": "Masinag Public Market",
                            "city_municipality": "Quezon City",
                            "province_or_region": "Metro Manila",
                            "official_length_km": 12.5,
                            "corridor_elements": ["Cubao Terminal", "Aurora Blvd.", "Katipunan Ave.", "Masinag Public Market"],
                        }
                    ],
                })
            )

    fake_client = SimpleNamespace(models=FakeModels())
    extracted = mod.extract_routes_with_gemini(
        pdf_path,
        api_key="test-key",
        model_name="gemini-2.5-flash",
        client_factory=lambda _k: fake_client,
    )
    assert captured["config"].temperature == 0.0
    assert any(hasattr(part, "inline_data") for part in captured["contents"])
    assert extracted["mc_number"] == "MC 2024-011"
    assert len(extracted["routes"]) == 1


# ---------------------------------------------------------------------------
# 4. Outlier Filtering, Road-Snapping (OSRM/Valhalla) & Variance Tests
# ---------------------------------------------------------------------------

def test_outlier_filtering_discards_out_of_bbox_and_spikes() -> None:
    wps = [
        mod.NormalizedWaypoint("Cubao Terminal", "Cubao", latitude=14.6215, longitude=121.0531),
        mod.NormalizedWaypoint("Tokyo Glitch", "Tokyo", latitude=35.6762, longitude=139.6503),
        mod.NormalizedWaypoint("Cebu Outlier", "Cebu", latitude=10.3157, longitude=123.8854),
        mod.NormalizedWaypoint("Aurora & Katipunan", "Aurora", latitude=14.6305, longitude=121.0742),
        mod.NormalizedWaypoint("Masinag Market", "Masinag", latitude=14.6231, longitude=121.1194),
    ]
    kept, dropped = mod.filter_waypoint_outliers(wps, province_or_region="Metro Manila", official_length_km=10.0)
    assert [w.stop_name for w in kept] == [
        "Cubao Terminal",
        "Aurora & Katipunan",
        "Masinag Market",
    ]
    assert len(dropped) == 2


def _encode_polyline6(latlng_pts: list[tuple[float, float]]) -> str:
    out: list[str] = []
    prev_lat = 0
    prev_lng = 0
    for lat, lng in latlng_pts:
        ilat = round(lat * 1e6)
        ilng = round(lng * 1e6)
        for val in (ilat - prev_lat, ilng - prev_lng):
            v = ~(val << 1) if val < 0 else (val << 1)
            while v >= 0x20:
                out.append(chr((0x20 | (v & 0x1F)) + 63))
                v >>= 5
            out.append(chr(v + 63))
        prev_lat, prev_lng = ilat, ilng
    return "".join(out)


def test_osrm_and_valhalla_snapping_and_variance_flagging() -> None:
    lonlat = [[121.0531, 14.6215], [121.0742, 14.6305], [121.1194, 14.6231]]

    def osrm_handler(_method: str, _url: str, _kwargs: dict[str, Any]) -> FakeResponse:
        return FakeResponse(
            json_data={
                "code": "Ok",
                "routes": [{"geometry": {"coordinates": lonlat}}],
            }
        )

    snapped_osrm = mod.snap_to_roads_osrm(lonlat, session=FakeSession(osrm_handler))  # type: ignore[arg-type]
    assert snapped_osrm == lonlat

    encoded_shape = _encode_polyline6([(14.6215, 121.0531), (14.6231, 121.1194)])

    def valhalla_handler(_method: str, _url: str, _kwargs: dict[str, Any]) -> FakeResponse:
        return FakeResponse(json_data={"trip": {"legs": [{"shape": encoded_shape}]}})

    snapped_val = mod.snap_to_roads_valhalla(lonlat, mode="bus", session=FakeSession(valhalla_handler))  # type: ignore[arg-type]
    assert snapped_val == [[121.0531, 14.6215], [121.1194, 14.6231]]
    assert all(mod.in_ph_bbox(pt[1], pt[0]) for pt in snapped_val)

    snapped_km, var_ok, flagged_ok = mod.evaluate_length_variance(lonlat, official_length_km=7.4)
    assert flagged_ok is False and var_ok is not None and var_ok <= 15.0

    _, var_high, flagged_high = mod.evaluate_length_variance(lonlat, official_length_km=2.0)
    assert flagged_high is True and var_high is not None and var_high > 15.0


# ---------------------------------------------------------------------------
# 5. End-to-End Schema Persistence, GPX Export & Dart DataValidator Check
# ---------------------------------------------------------------------------

def test_schema_persistence_gpx_and_dart_validator(tmp_path: Path) -> None:
    er_ok = mod.ExtractedRoute(
        mc_number="MC 2024-011",
        effective_date="2024-03-10",
        route_code="R-101",
        route_name="Cubao - Masinag",
        mode="PUB",
        origin="Cubao Terminal",
        destination="Masinag Public Market",
        city_municipality="Quezon City",
        province_or_region="Metro Manila",
        official_length_km=7.4,
        corridor_elements=["Cubao Terminal", "Aurora Blvd.", "Katipunan Ave.", "Masinag Public Market"],
        waypoints=[
            mod.NormalizedWaypoint("Cubao Terminal", "Cubao Terminal, Quezon City, Metro Manila, Philippines", 14.6215, 121.0531),
            mod.NormalizedWaypoint("Aurora Blvd. & Katipunan Ave.", "Aurora Blvd. & Katipunan Ave., Quezon City, Metro Manila, Philippines", 14.6305, 121.0742),
            mod.NormalizedWaypoint("Masinag Public Market", "Masinag Public Market, Antipolo, Rizal, Philippines", 14.6231, 121.1194),
        ],
        snapped_lonlat=[[121.0531, 14.6215], [121.0742, 14.6305], [121.1194, 14.6231]],
    )
    snapped_km, var_pct, flagged = mod.evaluate_length_variance(er_ok.snapped_lonlat, er_ok.official_length_km)
    er_ok.snapped_length_km = snapped_km
    er_ok.variance_pct = var_pct
    er_ok.flagged_for_review = flagged

    er_flagged = mod.ExtractedRoute(
        mc_number="MC 2024-012",
        effective_date="2024-03-12",
        route_code="R-102",
        route_name="Fairview - Quiapo",
        mode="MPUJ",
        origin="SM Fairview",
        destination="Quiapo",
        city_municipality="Quezon City",
        province_or_region="Metro Manila",
        official_length_km=2.0,
        corridor_elements=["SM Fairview", "Quiapo"],
        waypoints=[
            mod.NormalizedWaypoint("SM Fairview", "SM Fairview, Quezon City, Metro Manila, Philippines", 14.7341, 121.0579),
            mod.NormalizedWaypoint("Quiapo", "Quiapo, Manila, Metro Manila, Philippines", 14.5988, 120.9838),
        ],
        snapped_lonlat=[[121.0579, 14.7341], [120.9838, 14.5988]],
    )
    skm2, vp2, fl2 = mod.evaluate_length_variance(er_flagged.snapped_lonlat, er_flagged.official_length_km)
    er_flagged.snapped_length_km = skm2
    er_flagged.variance_pct = vp2
    er_flagged.flagged_for_review = fl2

    bundle = mod.transform_to_sakaysaan_schema([er_ok, er_flagged], verified_date="2026-12-07")
    staged_dir = tmp_path / "staged"
    mod.save_staged_outputs(bundle, staged_dir)

    routes = json.loads((staged_dir / "jeepney_routes.json").read_text(encoding="utf-8"))
    stops = json.loads((staged_dir / "route_stops.json").read_text(encoding="utf-8"))
    places = json.loads((staged_dir / "places.json").read_text(encoding="utf-8"))
    geoms = json.loads((staged_dir / "route_geometries.json").read_text(encoding="utf-8"))
    report = json.loads((staged_dir / "review_report.json").read_text(encoding="utf-8"))

    assert len(routes) == 2
    assert routes[0]["mode"] == "bus"
    assert routes[1]["mode"] == "jeepney"
    assert "[REVIEW: >15% length variance]" not in routes[0]["notes"]
    assert "[REVIEW: >15% length variance]" in routes[1]["notes"]
    assert report[0]["flagged_for_review"] is False
    assert report[1]["flagged_for_review"] is True

    # Strict schema key checks: zero extra/invented fields
    for r in routes:
        assert tuple(r.keys()) == mod.JEEPNEY_ROUTE_KEYS
    for s in stops:
        assert tuple(s.keys()) == mod.ROUTE_STOP_KEYS
    for p in places:
        assert tuple(p.keys()) == mod.PLACE_KEYS

    # Geometry order must be [lat, lng] (lat ~14.x, lng ~121.x)
    for rid, pts in geoms.items():
        assert len(pts) >= 2
        for lat, lng in pts:
            assert 4.5 <= lat <= 21.2
            assert 116.9 <= lng <= 126.6

    # GPX export sanity
    gpx_files = mod.export_gpx_files(bundle, tmp_path / "gpx")
    assert len(gpx_files) == 2
    for gf in gpx_files:
        tree = ET.parse(gf)
        assert tree.getroot().tag.endswith("gpx")

    # Run SakaySaan's real Dart DataValidator in --release mode against staged_dir
    dart_exe = shutil.which("dart")
    assert dart_exe is not None, "dart executable must be on PATH"
    repo_root = Path(__file__).resolve().parent.parent
    proc = subprocess.run(
        [dart_exe, "run", "tool/validate_data.dart", "--dir", str(staged_dir), "--release"],
        cwd=str(repo_root),
        capture_output=True,
        text=True,
        check=False,
    )
    assert proc.returncode == 0, f"DataValidator failed:\n{proc.stdout}\n{proc.stderr}"


def test_load_env_config_utf8_bom(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    monkeypatch.delenv("GEMINI_MODEL", raising=False)
    env_file = tmp_path / ".env.json"
    env_file.write_bytes(
        b"\xef\xbb\xbf" + json.dumps({"GEMINI_API_KEY": "bom-key", "GEMINI_MODEL": "gemini-3.5-flash-lite"}).encode("utf-8")
    )
    cfg = mod.load_env_config(tmp_path)
    assert cfg["GEMINI_API_KEY"] == "bom-key"
    assert cfg["GEMINI_MODEL"] == "gemini-3.5-flash-lite"


def test_filename_year_out_of_range() -> None:
    assert mod.filename_year_out_of_range(Path("2019-049.pdf")) is True
    assert mod.filename_year_out_of_range(Path("MC-2018-024.pdf")) is True
    assert mod.filename_year_out_of_range(Path("MC-2020-001.pdf")) is False
    assert mod.filename_year_out_of_range(Path("MC-NO-2026-022.pdf")) is False
    assert mod.filename_year_out_of_range(Path("MC-045-1.pdf")) is False


def test_clean_corridor_element() -> None:
    assert mod.clean_corridor_element("Legarda St. -") == ["Legarda St."]
    assert mod.clean_corridor_element("u-turn at UPD Magsaysay Portal") == ["UPD Magsaysay Portal"]
    assert mod.clean_corridor_element("Take Magallanes Flyover to SLEX") == ["Magallanes Flyover", "SLEX"]
    assert mod.clean_corridor_element("Padada along Digos Diversion Nat'l Rd.") == ["Padada", "Digos Diversion National Rd."]
    assert mod.clean_corridor_element("Ikot") == []
    assert mod.clean_corridor_element("Vice Versa") == []
    assert mod.clean_corridor_element("PabahayniErap") == ["Pabahay ni Erap"]
    assert mod.clean_corridor_element("U-turn @ World Trade Center") == ["World Trade Center"]


def test_clean_and_normalize_extracted_routes() -> None:
    docs = [
        (
            Path("MC-2022-001.pdf"),
            "",
            {
                "mc_number": "MC 2022-001",
                "effective_date": "2022-01-10",
                "routes": [
                    {
                        "route_code": "T01",
                        "route_name": "Terminal A - Terminal A",
                        "mode": "jeepney",
                        "origin": "Terminal A",
                        "destination": "Terminal A",
                        "city_municipality": "Quezon City",
                        "province_or_region": "Metro Manila",
                        "corridor_elements": ["Terminal A"],
                    },
                    {
                        "route_code": "T02",
                        "route_name": "San Miguel - Ikot",
                        "mode": "jeepney",
                        "origin": "San Miguel",
                        "destination": "San Miguel",
                        "city_municipality": "Manila",
                        "province_or_region": "NCR",
                        "corridor_elements": ["San Miguel", "Ikot"],
                    },
                    {
                        "route_code": "T03",
                        "route_name": "Alabang - Baclaran",
                        "mode": "PUJ",
                        "origin": "Alabang",
                        "destination": "Baclaran",
                        "city_municipality": "Muntinlupa / Pasay",
                        "province_or_region": "Metro Manila",
                        "official_length_km": 18.0,
                        "corridor_elements": ["Alabang -", "Alabang-Zapote Rd.", "Baclaran"],
                    },
                    {
                        "route_code": "T03-DUP",
                        "route_name": "Alabang - Baclaran",
                        "mode": "jeepney",
                        "origin": "Alabang",
                        "destination": "Baclaran",
                        "city_municipality": "Muntinlupa",
                        "province_or_region": "Metro Manila",
                        "corridor_elements": ["Alabang", "Baclaran"],
                    },
                    {
                        "route_code": "VAL-LOOP",
                        "route_name": "Valencia Loop",
                        "mode": "jeepney",
                        "origin": "Valencia Public Mkt.",
                        "destination": "Valencia Public Mkt.",
                        "city_municipality": "Valencia",
                        "province_or_region": "Negros Oriental",
                        "corridor_elements": ["Valencia Public Mkt. -", "Smith St.", "Legarda St.", "Valencia Public Mkt."],
                    },
                ],
            },
        )
    ]
    cleaned, report = mod.clean_and_normalize_extracted_routes(docs)
    assert report["raw_routes_total"] == 5
    assert report["dropped_placeholder"] == 1
    assert report["dropped_insufficient_waypoints"] == 1
    assert report["duplicates_collapsed"] == 1
    assert report["clean_routes_count"] == 2
    assert cleaned[0].origin == "Alabang"
    assert len(cleaned[0].waypoints) == 3
    assert cleaned[1].origin == "Valencia Public Market"
    assert len(cleaned[1].waypoints) >= 3
