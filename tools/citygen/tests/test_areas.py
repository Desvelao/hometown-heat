import json
import threading
import time

import pytest

from citygen import osm, pipeline
from citygen.package import read_package, validate_chunk, validate_city
from citygen.steps.area import check_bbox
from conftest import BBOX, mini_osm
from test_editor import call
from test_workspace import serve

AREA = {"id": "newtown", "name": "New Town", "bbox": list(BBOX)}


@pytest.fixture
def started(built, monkeypatch):
    """The editor on the `mini` city; the network is replaced by the test fixture."""
    out, _ = built
    calls = []
    monkeypatch.setattr(osm, "download", lambda bbox, rounds=2: calls.append(bbox) or mini_osm())
    monkeypatch.setattr(osm, "search", lambda q, limit=5: [{"name": f"{q}, Spain", "bbox": [41.39, 2.15, 41.40, 2.16]}])
    server, url = serve(out)
    yield out, url, calls
    server.shutdown()
    server.server_close()


def wait_for_job(url, timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        job = json.loads(call(url, "GET", "/api/areas/job")[1])
        if job["state"] in ("done", "error"):
            return job
        time.sleep(0.05)
    raise AssertionError("the job never finished")


def test_check_bbox():
    assert check_bbox(BBOX) is None
    assert check_bbox([41.0, 2.0, 41.2, 2.2]) is None
    assert "too large" in check_bbox([41.0, 2.0, 41.3, 2.1])
    assert "too large" in check_bbox([41.0, 2.0, 41.1, 2.3])
    for bad in ([41.4, 2.1, 41.3, 2.2], [41.0, 2.2, 41.1, 2.1], [95, 0, 96, 1], ["a", 1, 2, 3], None, [1, 2, 3]):
        assert check_bbox(bad), bad


def test_search_returns_places_with_boxes(started):
    _, url, _ = started
    status, body = call(url, "POST", "/api/areas/search", {"q": "Gràcia"})
    assert status == 200 and json.loads(body)["places"] == [{"name": "Gràcia, Spain", "bbox": [41.39, 2.15, 41.4, 2.16]}]
    assert call(url, "POST", "/api/areas/search", {"q": "  "})[0] == 422


def test_search_failure_is_reported_not_raised(started, monkeypatch):
    _, url, _ = started
    monkeypatch.setattr(osm, "search", lambda q, limit=5: (_ for _ in ()).throw(OSError("offline")))
    status, body = call(url, "POST", "/api/areas/search", {"q": "x"})
    assert status == 422 and "offline" in json.loads(body)["errors"][0]


def test_build_makes_a_valid_city_and_it_can_be_opened(started):
    out, url, downloads = started
    assert json.loads(call(url, "GET", "/api/areas/job")[1])["state"] == "idle"
    status, body = call(url, "POST", "/api/areas/build", AREA)
    assert status == 200 and json.loads(body)["id"] == "newtown"
    job = wait_for_job(url)
    assert job["state"] == "done" and job["id"] == "newtown" and job["counts"]
    assert downloads == [tuple(BBOX)]
    city = out.parent / "newtown"
    data, chunks = read_package(city)
    assert data["name"] == "New Town" and "OpenStreetMap" in data["attribution"]
    assert validate_city(data) == [] and all(validate_chunk(c) == [] for c in chunks.values())
    assert (city / "source" / "base.json").exists()
    cities = {c["id"]: c for c in json.loads(call(url, "GET", "/api/modules")[1])["cities"]}
    assert cities["newtown"]["editable"] and cities["newtown"]["name"] == "New Town"
    assert call(url, "POST", "/api/cities/open", {"id": "newtown"})[0] == 200
    assert json.loads(call(url, "GET", "/api/city")[1])["id"] == "newtown"


@pytest.mark.parametrize("edit, fragment", [
    ({"id": "Bad Id"}, "id:"), ({"id": "_x"}, "id:"), ({"id": "../x"}, "id:"), ({"id": "mini"}, "already exists"),
    ({"name": " "}, "name:"), ({"bbox": [41.4, 2.1, 41.3, 2.2]}, "bad bbox"), ({"bbox": [41.0, 2.0, 41.5, 2.1]}, "too large"),
    ({"bbox": None}, "south, west"),
])
def test_bad_requests_are_refused_and_start_nothing(started, edit, fragment):
    out, url, downloads = started
    status, body = call(url, "POST", "/api/areas/build", {**AREA, **edit})
    assert status == 422 and any(fragment in e for e in json.loads(body)["errors"])
    assert downloads == [] and json.loads(call(url, "GET", "/api/areas/job")[1])["state"] == "idle"
    assert sorted(p.name for p in out.parent.iterdir()) == ["mini"]


def test_an_existing_city_is_never_touched(started):
    out, url, _ = started
    before = (out / "city.json").read_text()
    assert call(url, "POST", "/api/areas/build", {**AREA, "id": "mini"})[0] == 422
    assert (out / "city.json").read_text() == before


def test_a_failed_download_leaves_no_folder(started, monkeypatch):
    out, url, _ = started
    monkeypatch.setattr(osm, "download", lambda bbox, rounds=2: (_ for _ in ()).throw(OSError("every Overpass server failed")))
    assert call(url, "POST", "/api/areas/build", AREA)[0] == 200
    job = wait_for_job(url)
    assert job["state"] == "error" and "Overpass" in job["error"]
    assert not (out.parent / "newtown").exists()
    # and the editor is free for the next try
    monkeypatch.setattr(osm, "download", lambda bbox, rounds=2: mini_osm())
    assert call(url, "POST", "/api/areas/build", AREA)[0] == 200 and wait_for_job(url)["state"] == "done"


def test_only_one_job_at_a_time(started, monkeypatch):
    out, url, _ = started
    gate = threading.Event()
    monkeypatch.setattr(osm, "download", lambda bbox, rounds=2: gate.wait(10) and mini_osm())
    assert call(url, "POST", "/api/areas/build", AREA)[0] == 200
    time.sleep(0.2)
    job = json.loads(call(url, "GET", "/api/areas/job")[1])
    assert job["state"] == "running" and "download" in job["stage"]
    status, body = call(url, "POST", "/api/areas/build", {**AREA, "id": "other"})
    assert status == 422 and "already building newtown" in json.loads(body)["errors"][0]
    gate.set()
    assert wait_for_job(url)["state"] == "done"
    assert not (out.parent / "other").exists()


def test_a_blank_area_downloads_nothing_and_is_empty(started):
    out, url, downloads = started
    assert call(url, "POST", "/api/areas/build", {**AREA, "blank": True})[0] == 200
    job = wait_for_job(url)
    assert job["state"] == "done" and downloads == [], "no request to OpenStreetMap"
    data, chunks = read_package(out.parent / "newtown")
    assert data["attribution"] == "Hand-made map" and validate_city(data) == []
    assert call(url, "POST", "/api/cities/open", {"id": "newtown"})[0] == 200
    state = json.loads(call(url, "GET", "/api/city")[1])
    assert state["blank"] is True and state["city"]["roads"] == [] and state["city"]["buildings"] == []
    # only an explicit true counts: a truthy string does not skip the download
    assert call(url, "POST", "/api/areas/build", {**AREA, "id": "second", "blank": "yes"})[0] == 200
    wait_for_job(url)
    assert len(downloads) == 1


def test_every_pipeline_stage_has_its_place_and_label():
    from citygen.editor import areas
    names = [n for n, _ in pipeline.BASE_STAGES] + ["export"]
    assert list(areas.STAGES) == names
    assert all(n in areas.LABELS for n in names), "each stage says what it is doing"
