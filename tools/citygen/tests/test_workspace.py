import json
import shutil
import threading

import pytest

from citygen.editor.server import make_server
from test_editor import call


@pytest.fixture
def two_cities(built, tmp_path):
    """cities/mini (generated, with source) and cities/hand (hand-made: no source/base.json), no missions folder."""
    out, _ = built
    hand = out.parent / "hand"
    hand.mkdir()
    shutil.copy(out / "city.json", hand / "city.json")
    shutil.copy(out / "graph.json", hand / "graph.json")
    data = json.loads((hand / "city.json").read_text())
    data.update(id="hand", name="Hand made", anchors=[{"id": "only", "type": "police", "name": "HQ", "position": [0, 0]}])
    (hand / "city.json").write_text(json.dumps(data))
    (out.parent / "_downloads").mkdir()  # not a city
    return out


def serve(out, **kw):
    server = make_server(out, "127.0.0.1", 0, **kw)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, f"http://127.0.0.1:{server.server_address[1]}"


@pytest.fixture
def started(two_cities):
    server, url = serve(two_cities)
    yield two_cities, url
    server.shutdown()
    server.server_close()


def test_lists_cities_and_which_can_be_edited(started):
    out, url = started
    cities = {c["id"]: c for c in json.loads(call(url, "GET", "/api/modules")[1])["cities"]}
    assert sorted(cities) == ["hand", "mini"]  # _downloads is not a city
    assert cities["mini"]["editable"] and not cities["hand"]["editable"]
    assert cities["mini"]["name"] == "Mini" and all(isinstance(n, int) for n in cities["mini"]["size_m"])


def test_opening_a_city_switches_every_module(started):
    out, url = started
    assert json.loads(call(url, "GET", "/api/city")[1])["id"] == "mini"
    anchors = lambda: [a["id"] for a in json.loads(call(url, "GET", "/api/missions")[1])["city"]["anchors"]]
    assert "only" not in anchors()
    status, body = call(url, "POST", "/api/cities/open", {"id": "hand"})
    assert status == 200 and json.loads(body) == {"ok": True, "city": "hand"}
    assert json.loads(call(url, "GET", "/api/modules")[1])["city"] == "hand"
    assert anchors() == ["only"]  # Missions follows the open city
    assert call(url, "POST", "/api/cities/open", {"id": "mini"})[0] == 200
    assert "only" not in anchors() and json.loads(call(url, "GET", "/api/city")[1])["id"] == "mini"


def test_a_city_pack_follows_the_open_city(started):
    out, url = started
    made = call(url, "POST", "/api/pack/new", {"kind": "city", "id": "tour", "title": "Tour"})
    assert made[0] == 200 and (out / "missions" / "tour" / "pack.json").exists()
    packs = lambda: [p["key"] for p in json.loads(call(url, "GET", "/api/dialogue")[1])["packs"]]
    assert packs() == ["city:tour"]
    call(url, "POST", "/api/cities/open", {"id": "hand"})
    assert packs() == []  # the other city has no pack of its own


def test_a_hand_made_city_is_not_a_crash_on_the_map(started):
    _, url = started
    call(url, "POST", "/api/cities/open", {"id": "hand"})
    status, body = call(url, "GET", "/api/city")
    assert status == 409 and "no OSM source" in json.loads(body)["errors"][0]
    assert call(url, "POST", "/api/preview", {})[0] == 409 and call(url, "POST", "/api/export", {})[0] == 409
    assert call(url, "GET", "/api/missions")[0] == 200  # the other tabs still work on it


def test_bad_opens_are_refused(started):
    _, url = started
    for bad in ("nope", "../x", "_downloads", "", None):
        assert call(url, "POST", "/api/cities/open", {"id": bad})[0] == 422
    assert json.loads(call(url, "GET", "/api/modules")[1])["city"] == "mini"


def test_starting_with_no_city(two_cities):
    server, url = serve(None, root=two_cities.parent)
    try:
        listing = json.loads(call(url, "GET", "/api/modules")[1])
        assert listing["city"] is None and len(listing["cities"]) == 2
        status, body = call(url, "GET", "/api/city")
        assert status == 409 and "no city is open" in json.loads(body)["errors"][0]
        assert call(url, "GET", "/api/missions")[0] == 200  # generic packs only; nothing to judge them against
        assert call(url, "POST", "/api/cities/open", {"id": "mini"})[0] == 200
        assert call(url, "GET", "/api/city")[0] == 200
    finally:
        server.shutdown()
        server.server_close()
    with pytest.raises(ValueError):
        make_server(None)


def test_uses_of_a_city_summarise_what_goes_with_it(started):
    out, url = started
    (out / "overrides.json").write_text(json.dumps({"pois": [{"id": "p1"}, {"id": "p2"}], "ramps": [], "blocks": [[1]], "features": {"w1": {}}, "spawn": {"position": [0, 1, 0]}}))
    call(url, "POST", "/api/pack/new", {"kind": "city", "id": "tour", "title": "Tour"})
    status, body = call(url, "POST", "/api/cities/uses", {"id": "mini"})
    info = json.loads(body)
    assert status == 200 and info["summary"]["id"] == "mini" and info["summary"]["packs"] == ["tour"]
    assert info["summary"]["edits"] == {"pois": 2, "ramps": 0, "blocks": 1, "features": 1, "spawn": True}
    assert any("open now" in s for s in info["soft"]) and not any("last city" in s for s in info["soft"])
    other = json.loads(call(url, "POST", "/api/cities/uses", {"id": "hand"})[1])
    assert other["soft"] == [] and other["summary"]["edits"]["pois"] == 0 and other["summary"]["name"] == "Hand made"
    for bad in ("nope", "../x", "_downloads", "", None):
        assert call(url, "POST", "/api/cities/uses", {"id": bad})[0] == 422


def test_delete_needs_the_typed_id_and_changes_nothing_without_it(started):
    out, url = started
    for bad in (None, "", "MINI", "Mini", "mini "):
        status, body = call(url, "DELETE", "/api/cities", {"id": "mini", "confirm": bad})
        assert status == 422 and "confirm with its id" in json.loads(body)["errors"][0]
    assert (out / "city.json").exists() and not (out.parent / ".trash").exists()
    for bad in ("nope", "../x", "_downloads", "", None):
        assert call(url, "DELETE", "/api/cities", {"id": bad, "confirm": bad})[0] == 422


def test_delete_a_city_zips_it_first_and_it_can_be_restored(started):
    import zipfile
    out, url = started
    root = out.parent
    (root / "hand" / "overrides.json").write_text(json.dumps({"pois": [{"id": "p1"}]}))
    status, body = call(url, "DELETE", "/api/cities", {"id": "hand", "confirm": "hand"})
    res = json.loads(body)
    assert status == 200 and res["was_open"] is False and res["backup"].startswith(".trash/")
    assert not (root / "hand").exists() and (out / "city.json").exists()  # the open city is untouched
    backups = list((root / ".trash").glob("*-city-hand.zip"))
    assert len(backups) == 1
    with zipfile.ZipFile(backups[0]) as z:
        assert z.testzip() is None and {"hand/city.json", "hand/graph.json", "hand/overrides.json"} <= set(z.namelist())
    ids = [c["id"] for c in json.loads(call(url, "GET", "/api/modules")[1])["cities"]]
    assert ids == ["mini"]  # neither the city nor the hidden .trash folder is listed
    zipfile.ZipFile(backups[0]).extractall(root)  # restoring is unzipping next to the other cities
    assert [c["id"] for c in json.loads(call(url, "GET", "/api/modules")[1])["cities"]] == ["hand", "mini"]
    assert json.loads((root / "hand" / "overrides.json").read_text())["pois"][0]["id"] == "p1"


def test_deleting_the_open_city_leaves_no_city_open(started):
    out, url = started
    status, body = call(url, "DELETE", "/api/cities", {"id": "mini", "confirm": "mini"})
    assert status == 200 and json.loads(body)["was_open"] is True
    listing = json.loads(call(url, "GET", "/api/modules")[1])
    assert listing["city"] is None and [c["id"] for c in listing["cities"]] == ["hand"]
    assert call(url, "GET", "/api/city")[0] == 409
    assert call(url, "POST", "/api/cities/open", {"id": "hand"})[0] == 200


def test_the_last_city_is_flagged(started):
    _, url = started
    assert call(url, "DELETE", "/api/cities", {"id": "hand", "confirm": "hand"})[0] == 200
    info = json.loads(call(url, "POST", "/api/cities/uses", {"id": "mini"})[1])
    assert any("last city" in s for s in info["soft"])


def test_a_city_being_built_cannot_be_deleted(two_cities):
    from citygen.editor.workspace import Workspace
    ws = Workspace(two_cities.parent, None, None)
    ws.building.add("hand")
    res = ws.delete({"id": "hand", "confirm": "hand"})
    assert res["ok"] is False and "being built" in res["errors"][0] and (two_cities.parent / "hand" / "city.json").exists()
    ws.building.discard("hand")
    assert ws.delete({"id": "hand", "confirm": "hand"})["ok"] is True
