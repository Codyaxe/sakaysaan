"""Unit & API tests for tool/route_editor.py."""

from __future__ import annotations

import json
from pathlib import Path
import threading
import urllib.request

import pytest

from route_editor import DatasetStore, ThreadingHTTPServer, make_handler


def _seed_temp_dataset(tmp_path: Path) -> Path:
    data_dir = tmp_path / "data"
    data_dir.mkdir(parents=True, exist_ok=True)
    (data_dir / "meta.json").write_text(
        json.dumps(
            {
                "data_version": "1.1.3",
                "bounding_box": {
                    "min_lat": 14.0,
                    "max_lat": 15.0,
                    "min_lng": 120.9,
                    "max_lng": 122.0,
                },
                "source": "OpenStreetMap",
                "last_verified": "2026-12-07",
                "is_sample": False,
            }
        ),
        encoding="utf-8",
    )
    (data_dir / "places.json").write_text(
        json.dumps(
            [
                {
                    "id": "place_mauban_quezon",
                    "name": "Mauban, Quezon",
                    "category": "Bus Stop",
                    "latitude": 14.288243,
                    "longitude": 121.822231,
                    "source": "LTFRB MC 2021-023",
                    "last_verified": "2026-12-07",
                    "is_sample": False,
                },
                {
                    "id": "place_lucena",
                    "name": "Lucena City",
                    "category": "Bus Stop",
                    "latitude": 13.9373,
                    "longitude": 121.6174,
                    "source": "OpenStreetMap",
                    "last_verified": "2026-12-07",
                    "is_sample": False,
                },
            ]
        ),
        encoding="utf-8",
    )
    (data_dir / "jeepney_routes.json").write_text(
        json.dumps(
            [
                {
                    "id": "route_bus_test",
                    "mode": "bus",
                    "code": "LU-MAU",
                    "name": "Lucena to Mauban",
                    "origin": "Lucena City",
                    "destination": "Mauban, Quezon",
                    "min_lat": 13.9373,
                    "max_lat": 14.288243,
                    "min_lng": 121.6174,
                    "max_lng": 121.822231,
                    "notes": None,
                    "source": "LTFRB MC 2021-023",
                    "last_verified": "2026-12-07",
                    "is_sample": False,
                }
            ]
        ),
        encoding="utf-8",
    )
    (data_dir / "route_stops.json").write_text(
        json.dumps(
            [
                {
                    "id": "stop_route_bus_test_1",
                    "route_id": "route_bus_test",
                    "stop_order": 1,
                    "stop_name": "Lucena City",
                    "latitude": 13.9373,
                    "longitude": 121.6174,
                    "source": "LTFRB MC 2021-023",
                    "last_verified": "2026-12-07",
                    "is_sample": False,
                },
                {
                    "id": "stop_route_bus_test_2",
                    "route_id": "route_bus_test",
                    "stop_order": 2,
                    "stop_name": "Mauban, Quezon",
                    "latitude": 14.288243,
                    "longitude": 121.822231,
                    "source": "LTFRB MC 2021-023",
                    "last_verified": "2026-12-07",
                    "is_sample": False,
                },
            ]
        ),
        encoding="utf-8",
    )
    (data_dir / "route_geometries.json").write_text(
        json.dumps({"route_bus_test": [[13.9373, 121.6174], [14.288243, 121.822231]]}),
        encoding="utf-8",
    )
    return data_dir


def test_fix_place_propagates_to_route_stops_and_updates_bbox(tmp_path: Path) -> None:
    data_dir = _seed_temp_dataset(tmp_path)
    store = DatasetStore(data_dir)

    res = store.save_place(
        {
            "place": {
                "id": "place_mauban_quezon",
                "name": "Mauban, Quezon",
                "category": "Bus Stop",
                "latitude": 14.1912,
                "longitude": 121.7308,
                "source": "OpenStreetMap",
                "is_sample": False,
            },
            "propagate_to_stops": True,
            "resnap_affected_routes": False,
        }
    )

    assert res["updated_stops"] == 1
    assert res["affected_route_ids"] == ["route_bus_test"]

    detail = store.get_route_detail("route_bus_test")
    assert detail is not None
    assert detail["stops"][1]["latitude"] == pytest.approx(14.1912)
    assert detail["stops"][1]["longitude"] == pytest.approx(121.7308)

    reloaded = DatasetStore(data_dir)
    place = reloaded.get_place_detail("place_mauban_quezon")
    assert place is not None
    assert place["place"]["latitude"] == pytest.approx(14.1912)


def test_save_route_reorders_stops_recomputes_bbox_and_bumps_version(tmp_path: Path) -> None:
    data_dir = _seed_temp_dataset(tmp_path)
    store = DatasetStore(data_dir)

    saved = store.save_route(
        {
            "route": {
                "id": "route_bus_test",
                "mode": "bus",
                "code": "LU-MAU",
                "name": "Lucena to Mauban Proper",
                "origin": "Lucena City",
                "destination": "Mauban, Quezon",
                "source": "OpenStreetMap",
            },
            "stops": [
                {
                    "id": "stop_route_bus_test_2",
                    "stop_name": "Mauban, Quezon",
                    "latitude": 14.1912,
                    "longitude": 121.7308,
                },
                {
                    "id": "stop_route_bus_test_1",
                    "stop_name": "Lucena City",
                    "latitude": 13.9373,
                    "longitude": 121.6174,
                },
            ],
            "segments": [[[14.1912, 121.7308], [13.9373, 121.6174]]],
            "sync_places": True,
        }
    )

    assert saved["route"]["name"] == "Lucena to Mauban Proper"
    assert [s["stop_order"] for s in saved["stops"]] == [1, 2]
    assert saved["route"]["max_lat"] == pytest.approx(14.1912)
    assert saved["synced_places"] == 1

    bumped = store.bump_version()
    assert bumped["old_version"] == "1.1.3"
    assert bumped["data_version"] == "1.1.4"


def test_http_server_serves_ui_and_json_endpoints(tmp_path: Path) -> None:
    data_dir = _seed_temp_dataset(tmp_path)
    store = DatasetStore(data_dir)
    server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(store))
    port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=5) as resp:
            html = resp.read().decode("utf-8")
            assert "SakaySaan Route & Waypoint Editor" in html
        with urllib.request.urlopen(
            f"http://127.0.0.1:{port}/api/places?q=mauban&source=__LTFRB__", timeout=5
        ) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
            assert payload["total"] == 1
            assert payload["places"][0]["id"] == "place_mauban_quezon"
        with urllib.request.urlopen(
            f"http://127.0.0.1:{port}/api/places?source=__OSM__", timeout=5
        ) as resp:
            osm_payload = json.loads(resp.read().decode("utf-8"))
            assert osm_payload["total"] == 1
            assert osm_payload["places"][0]["id"] == "place_lucena"
        with urllib.request.urlopen(
            f"http://127.0.0.1:{port}/api/sources", timeout=5
        ) as resp:
            sources_payload = json.loads(resp.read().decode("utf-8"))
            assert len(sources_payload["groups"]) == 2
    finally:
        server.shutdown()
        server.server_close()
