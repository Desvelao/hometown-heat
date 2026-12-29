import json
import threading
import urllib.error
import urllib.request

import pytest

from citygen.editor.server import make_server
from citygen.package import read_package


@pytest.fixture
def editor(built):
    out, _ = built
    server = make_server(out, "127.0.0.1", 0)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    yield out, f"http://127.0.0.1:{server.server_address[1]}"
    server.shutdown()
    server.server_close()


def call(base, method, path, body=None):
    req = urllib.request.Request(base + path, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def test_page_and_static(editor):
    _, url = editor
    status, body = call(url, "GET", "/")
    assert status == 200 and b"citygen" in body
    assert call(url, "GET", "/static/app.js")[0] == 200
    assert call(url, "GET", "/static/vendor/leaflet/leaflet.js")[0] == 200
    assert call(url, "GET", "/static/../server.py")[0] == 404


def test_edit_and_export(editor):
    out, url = editor
    status, body = call(url, "GET", "/api/city")
    state = json.loads(body)
    assert status == 200 and state["id"] == "mini"
    assert 41.39 < state["city"]["anchors"][0]["position"][0] < 41.41, "the page gets lat/lon"
    ov = state["overrides"]
    pos = state["city"]["spawn"]["position"]
    ov["pois"].append({"id": "p1", "type": "hideout", "name": "Den", "position": pos})
    ov["features"]["w10"] = {"height": 50}

    status, body = call(url, "POST", "/api/preview", ov)
    preview = json.loads(body)["city"]
    assert any(a["id"] == "p1" for a in preview["anchors"])
    assert next(b for b in preview["buildings"] if b["id"] == "w10")["height"] == 50
    assert not (out / "overrides.json").exists(), "preview saves nothing"

    status, body = call(url, "POST", "/api/export", ov)
    assert status == 200 and json.loads(body)["counts"]["anchors"] == 4
    saved = json.loads((out / "overrides.json").read_text())
    assert saved["pois"][0]["type"] == "hideout"
    assert isinstance(saved["pois"][0]["position"][0], float) and abs(saved["pois"][0]["position"][0]) < 300, "saved in metres"
    city, chunks = read_package(out)
    p1 = next(a for a in city["anchors"] if a["id"] == "p1")
    sp = city["spawn"]["position"]
    assert abs(p1["position"][0] - sp[0]) < 0.05 and abs(p1["position"][1] - sp[2]) < 0.05, "lat/lon round trip"


def test_bad_edits_are_refused(editor):
    out, url = editor
    _, body = call(url, "GET", "/api/city")
    ov = json.loads(body)["overrides"]
    ov["features"]["w10"] = {"height": -3}
    status, body = call(url, "PUT", "/api/overrides", ov)
    assert status == 422 and b"height" in body
    assert not (out / "overrides.json").exists()
    assert call(url, "POST", "/api/preview", ["not", "an", "object"])[0] == 400


def test_road_scale_round_trip(editor):
    out, url = editor
    ov = json.loads(call(url, "GET", "/api/city")[1])
    before = {r["id"]: r["width"] for r in ov["city"]["roads"]}
    ov = ov["overrides"]
    ov["road_scale"] = 1.5
    preview = json.loads(call(url, "POST", "/api/preview", ov)[1])["city"]
    for r in preview["roads"]:
        assert r["width"] == round(before[r["id"]] * 1.5, 1)
    assert call(url, "PUT", "/api/overrides", ov)[0] == 200
    assert json.loads((out / "overrides.json").read_text())["road_scale"] == 1.5
    ov["road_scale"] = 3
    assert call(url, "POST", "/api/preview", ov)[0] == 422


def test_modules_are_listed_and_served(editor):
    out, url = editor
    status, body = call(url, "GET", "/api/modules")
    listing = json.loads(body)
    assert status == 200 and [(m["name"], m["title"]) for m in listing["modules"]] == [
        ("map", "Map"), ("missions", "Missions"), ("conversations", "Conversations"), ("story", "Story"),
        ("translations", "Translations"), ("areas", "Cities")]
    assert {m["name"] for m in listing["modules"] if not m["needs_city"]} == {"areas"}
    assert listing["city"] == out.name and [c["id"] for c in listing["cities"]] == [out.name]
    assert call(url, "GET", "/static/shell.js")[0] == 200
    assert b'data-module="map"' in call(url, "GET", "/")[1]


def test_modules_get_their_own_routes_and_cannot_clash():
    from citygen.editor.server import Module, make_handler

    class A(Module):
        name = "a"

        def routes(self):
            return {("GET", "/api/a/ping"): lambda _b: {"pong": True}}

    class B(A):
        name = "b"

    make_handler([A()])
    with pytest.raises(ValueError, match="taken"):
        make_handler([A(), B()])


def test_designing_through_the_editor_round_trips_lat_lon(editor):
    out, url = editor
    state = json.loads(call(url, "GET", "/api/city")[1])
    (s, w), (n, e) = state["bbox"]
    lat, lon = (s + n) / 2, (w + e) / 2
    road = {"id": "rd1", "kind": "street", "width": 8, "points": [[lat, lon], [lat + 0.0003, lon + 0.0003]]}
    building = {"id": "bl1", "kind": "office", "height": 20,
                "footprint": [[lat, lon + 0.0004], [lat, lon + 0.0006], [lat + 0.0002, lon + 0.0006], [lat + 0.0002, lon + 0.0004]]}
    ov = {**state["overrides"], "roads": [road], "buildings": [building],
          "features": {"w10": {"footprint": [[lat - 0.0002, lon - 0.0002], [lat - 0.0002, lon - 0.0004], [lat - 0.0004, lon - 0.0004]]}}}
    status, body = call(url, "POST", "/api/preview", ov)
    preview = json.loads(body)
    assert status == 200 and preview["warnings"] == []
    drawn = next(r for r in preview["city"]["roads"] if r["id"] == "rd1")
    assert all(abs(a - b) < 2e-6 for p, q in zip(drawn["points"], road["points"]) for a, b in zip(p, q)), "lat/lon survives the metres round trip"
    assert any(b["id"] == "bl1" and b["height"] == 20 for b in preview["city"]["buildings"])
    assert call(url, "PUT", "/api/overrides", ov)[0] == 200
    saved = json.loads((out / "overrides.json").read_text())
    assert saved["roads"][0]["points"][0] != road["points"][0] and all(abs(v) < 500 for p in saved["roads"][0]["points"] for v in p), "stored in metres"
    assert "footprint" in saved["features"]["w10"] and all(abs(v) < 500 for p in saved["features"]["w10"]["footprint"] for v in p)
    status, body = call(url, "POST", "/api/export", ov)
    assert status == 200 and json.loads(body)["ok"]
    again = json.loads(call(url, "GET", "/api/city")[1])
    assert [r["id"] for r in again["overrides"]["roads"]] == ["rd1"] and any(b["id"] == "bl1" for b in again["city"]["buildings"])


def test_designing_warns_about_what_was_dropped_and_refuses_nonsense(editor):
    _, url = editor
    state = json.loads(call(url, "GET", "/api/city")[1])
    (s, w), (n, e) = state["bbox"]
    away = {"id": "rd1", "kind": "street", "width": 8, "points": [[n + 0.01, w], [n + 0.02, w]]}
    status, body = call(url, "POST", "/api/preview", {**state["overrides"], "roads": [away]})
    assert status == 200 and any("road rd1" in x for x in json.loads(body)["warnings"])
    for bad in ({"roads": [{"id": "rd1", "kind": "street", "width": 8, "points": [[1]]}]},
                {"roads": [{"id": "rd1", "kind": "motorway", "width": 8, "points": [[s, w], [n, e]]}]},
                {"features": {"w10": {"footprint": [[s, w]]}}}):
        status, body = call(url, "POST", "/api/preview", {**state["overrides"], **bad})
        assert status in (400, 422) and not json.loads(body)["ok"]


def test_auto_signals_route(editor):
    out, url = editor
    state = json.loads(call(url, "GET", "/api/city")[1])
    assert state["city"]["signals"] == [] and state["overrides"]["signals"]["auto"] == []
    status, body = call(url, "POST", "/api/signals/auto", {"overrides": state["overrides"], "params": {"min_width": 3, "spacing": 20}})
    data = json.loads(body)
    assert status == 200 and data["ok"]
    for lat, lon in data["points"]:
        assert 41.39 < lat < 41.41, "the page gets lat/lon"
    ov = state["overrides"]
    ov["signals"] = {"auto": data["points"]}
    status, body = call(url, "POST", "/api/export", ov)
    assert status == 200
    saved = json.loads((out / "overrides.json").read_text())
    assert data["points"], "the mini city has junctions to light"
    assert len(saved["signals"]["auto"]) == len(data["points"]) and abs(saved["signals"]["auto"][0][0]) < 300, "saved in metres"
    assert len(json.loads((out / "graph.json").read_text())["signals"]) == len(data["points"])


def test_requests_from_other_pages_are_refused(editor):
    base = editor[1]

    def post(headers):
        req = urllib.request.Request(base + "/api/export", method="POST", data=b"{}", headers=headers)
        try:
            with urllib.request.urlopen(req) as r:
                return r.status
        except urllib.error.HTTPError as e:
            return e.code

    assert post({"Content-Type": "text/plain"}) == 403, "a simple cross-origin post"
    assert post({"Content-Type": "application/json", "Origin": "http://evil.example"}) == 403
    assert post({"Content-Type": "application/json", "Host": "evil.example:8765"}) == 403, "DNS rebinding"
    assert post({"Content-Type": "application/json", "Origin": base}) != 403, "the editor's own page"
