import json
import threading
from pathlib import Path

import pytest

from citygen.editor.missions import check_mission, mission_rating, place_candidates
from citygen.editor.server import make_server
from test_editor import call

ANCHORS = [{"id": "a1", "type": "harbour", "name": "Pier", "position": [0, 0]},
           {"id": "a2", "type": "police", "name": "HQ", "position": [0, 0]}]
CTX = {"crews": {"velvet": {"id": "velvet", "home": ["garage"]}}, "missions": {"wrong_number", "velvet_1"}, "kind": "generic",
       "started": {"velvet_1"}, "anchors": ANCHORS, "vehicles": ["sedan", "van"], "side_ids": set()}


def mission(**over):
    m = {"id": "velvet_2", "crew": "velvet", "title": "T", "giver": "boss", "requires": {"done": ["velvet_1"]},
         "objectives": [{"type": "get_car", "class": "van", "place": {"road": {"min": 100, "max": 200}}, "text": "Get it"},
                        {"type": "deliver", "place": {"type": ["harbour"], "fallback": ["road"]}, "min_condition": 0.5, "text": "Bring it"}],
         "fail_if": ["busted"], "reward": {"money": 500, "respect": {"velvet": 5}}}
    m.update(over)
    return m


def test_a_good_mission_has_no_errors():
    res = check_mission(mission(), CTX)
    assert res["errors"] == [] and res["places"][1]["anchors"] == ["a1"]


@pytest.mark.parametrize("edit, fragment", [
    (lambda m: m.update(giver="boss", crew=""), "needs a crew"),
    (lambda m: m.update(giver="mayor"), "giver"),
    (lambda m: m["requires"]["done"].append("ghost"), "unknown mission"),
    (lambda m: m.update(requires={"done": ["velvet_2"]}), "itself"),
    (lambda m: m.update(objectives=[]), "no objectives"),
    (lambda m: m["objectives"][0].update(type="fly"), "unknown objective type"),
    (lambda m: m["objectives"][0].update(text=""), "needs text"),
    (lambda m: m["objectives"][0].pop("place"), "needs a place"),
    (lambda m: m["objectives"][0].update(place={"road": {"min": 300, "max": 100}}), "no larger"),
    (lambda m: m["objectives"][0].update(place={"anchor": "a1"}), "map-specific"),
    (lambda m: m["objectives"][0].update(place={"crew_home": "ghost"}), "unknown crew"),
    (lambda m: m["objectives"][0].update(place={"road": {}, "type": ["x"]}), "exactly one"),
    (lambda m: m["objectives"][0].update(**{"class": "tank"}), "vehicle"),
    (lambda m: m["objectives"][0].update(time="soon"), "time"),
    (lambda m: m["objectives"][1].update(min_condition=3), "0 to 1"),
    (lambda m: m.update(fail_if=["boredom"]), "fail_if"),
    (lambda m: m["reward"]["respect"].update(ghost=1), "unknown crew"),
])
def test_bad_missions_are_refused(edit, fragment):
    m = mission()
    edit(m)
    errors = check_mission(m, CTX)["errors"]
    assert any(fragment in e for e in errors), errors


def test_places_know_the_city():
    assert place_candidates({"type": ["harbour"]}, CTX)["ok"]
    assert not place_candidates({"type": ["hospital"]}, CTX)["ok"]
    assert place_candidates({"type": ["hospital", "road"]}, CTX)["ok"]
    assert place_candidates({"crew_home": "velvet"}, CTX)["ok"]
    assert not place_candidates({"anchor": "zz"}, CTX)["ok"]


def test_warnings():
    m = mission(id="lonely")
    m["objectives"][0]["radius"] = 5
    m["objectives"][1]["place"] = {"type": ["hospital"]}
    w = check_mission(m, CTX, editing=True)["warnings"]
    assert any("no conversation starts" in x for x in w)
    assert any("'radius' is not used" in x for x in w)
    assert any("no hospital" in x for x in w)


@pytest.fixture
def served(built, tmp_path):
    out, _ = built
    root = tmp_path / "missions"
    (root / "streets" / "missions").mkdir(parents=True)
    (root / "streets" / "dialogue").mkdir()
    (root / "streets" / "pack.json").write_text(json.dumps({
        "id": "streets", "title": "Streets", "kind": "generic", "side_jobs": [],
        "crews": [{"id": "velvet", "name": "V", "boss": "Rosa", "color": "#ff2d55", "home": ["garage"]}]}))
    (root / "streets" / "missions" / "velvet_1.json").write_text(json.dumps(mission(id="velvet_1", requires={})))
    server = make_server(out, "127.0.0.1", 0, root)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield root, f"http://127.0.0.1:{server.server_address[1]}"
    server.shutdown()
    server.server_close()


def test_state_save_and_move_side_job(served):
    root, url = served
    state = json.loads(call(url, "GET", "/api/missions")[1])
    pack = state["packs"][0]
    assert pack["key"] == "generic:streets" and [m["id"] for m in pack["missions"]] == ["velvet_1"]
    assert "velvet_1" in pack["problems"] and "anchors" in state["city"]
    new = mission()
    status, body = call(url, "PUT", "/api/missions", {"pack": pack["key"], "mission": new})
    assert status == 200, body
    assert json.loads((root / "streets" / "missions" / "velvet_2.json").read_text()) == new
    side = mission(giver="phone", crew="", requires={}, repeat=True)
    assert call(url, "PUT", "/api/missions", {"pack": pack["key"], "mission": side})[0] == 200
    manifest = json.loads((root / "streets" / "pack.json").read_text())
    assert [j["id"] for j in manifest["side_jobs"]] == ["velvet_2"] and manifest["crews"]
    assert not (root / "streets" / "missions" / "velvet_2.json").exists()
    back = mission()
    assert call(url, "PUT", "/api/missions", {"pack": pack["key"], "mission": back})[0] == 200
    assert json.loads((root / "streets" / "pack.json").read_text())["side_jobs"] == []
    assert (root / "streets" / "missions" / "velvet_2.json").exists()


def test_refusals_leave_files_alone(served):
    root, url = served
    before = (root / "streets" / "missions" / "velvet_1.json").read_text()
    bad = mission(id="velvet_1", objectives=[])
    status, body = call(url, "PUT", "/api/missions", {"pack": "generic:streets", "mission": bad})
    assert status == 422 and "no objectives" in json.loads(body)["errors"]
    assert (root / "streets" / "missions" / "velvet_1.json").read_text() == before
    assert call(url, "PUT", "/api/missions", {"pack": "generic:../x", "mission": mission()})[0] == 422
    status, body = call(url, "POST", "/api/missions/check", {"pack": "generic:streets", "mission": mission(id="zz")})
    assert status == 200 and any("no conversation" in w for w in json.loads(body)["warnings"])
    assert not (root / "streets" / "missions" / "zz.json").exists()


def test_pack_manifest_and_new_pack(served):
    root, url = served
    manifest = json.loads(call(url, "GET", "/api/missions")[1])["packs"][0]["manifest"]
    manifest["title"] = "Mean Streets"
    manifest["crews"].append({"id": "neon", "name": "Neon", "boss": "Vex", "color": "#00ffcc", "home": ["market"]})
    assert call(url, "PUT", "/api/pack", {"pack": "generic:streets", "manifest": manifest})[0] == 200
    saved = json.loads((root / "streets" / "pack.json").read_text())
    assert saved["title"] == "Mean Streets" and len(saved["crews"]) == 2 and saved["kind"] == "generic" and "side_jobs" in saved
    manifest["crews"][1]["color"] = "red"
    status, body = call(url, "PUT", "/api/pack", {"pack": "generic:streets", "manifest": manifest})
    assert status == 422 and "color" in json.loads(body)["errors"][0]
    status, body = call(url, "POST", "/api/pack/new", {"kind": "city", "id": "tour2", "title": "Tour 2"})
    assert status == 200 and json.loads(body)["key"] == "city:tour2"
    assert call(url, "POST", "/api/pack/new", {"kind": "city", "id": "tour2"})[0] == 422
    assert call(url, "POST", "/api/pack/new", {"kind": "generic", "id": "../x"})[0] == 422


def test_a_hand_made_city_without_a_base_still_has_anchors(tmp_path):
    from citygen.editor.missions import Missions
    city = tmp_path / "hand"
    city.mkdir()
    (city / "city.json").write_text(json.dumps({"id": "hand", "anchors": [{"id": "s", "type": "police", "position": [1, 2]}]}))
    (city / "graph.json").write_text(json.dumps({"edges": [1]}))
    info = Missions(city).city()
    assert [a["id"] for a in info["anchors"]] == ["s"] and info["anchors"][0]["position"] is None
    assert info["has_roads"] and info["bbox"] is None


def _setup_refs(root):
    """velvet_2 needs velvet_1; the boss conversation starts both and one choice checks velvet_1."""
    (root / "streets" / "missions" / "velvet_2.json").write_text(json.dumps(mission()))
    (root / "streets" / "dialogue").mkdir(exist_ok=True)
    start = lambda mid, **cond: {"text": "ok", "if": cond, "do": [{"start_mission": mid}]}
    (root / "streets" / "dialogue" / "velvet_boss.json").write_text(json.dumps({"id": "velvet_boss", "nodes": {"start": {
        "lines": [{"text": "hi"}], "choices": [start("velvet_1"), start("velvet_2", done=["velvet_1"])]}}}))


def test_delete_is_refused_while_the_pack_would_break(served):
    root, url = served
    _setup_refs(root)
    status, body = call(url, "POST", "/api/missions/uses", {"pack": "generic:streets", "id": "velvet_1"})
    uses = json.loads(body)
    assert status == 200 and any("velvet_2 requires" in b for b in uses["blocking"]) and any("velvet_boss starts" in b for b in uses["blocking"])
    status, body = call(url, "DELETE", "/api/missions", {"pack": "generic:streets", "id": "velvet_1"})
    assert status == 422 and "cannot delete velvet_1" in json.loads(body)["errors"][0]
    assert (root / "streets" / "missions" / "velvet_1.json").exists() and not (root / "streets" / ".trash").exists()


def test_delete_a_mission_keeps_a_copy_in_the_trash(served):
    root, url = served
    _setup_refs(root)
    # nothing needs velvet_2 except the conversation that starts it: take that choice away first
    conv = json.loads((root / "streets" / "dialogue" / "velvet_boss.json").read_text())
    conv["nodes"]["start"]["choices"].pop()
    (root / "streets" / "dialogue" / "velvet_boss.json").write_text(json.dumps(conv))
    uses = json.loads(call(url, "POST", "/api/missions/uses", {"pack": "generic:streets", "id": "velvet_2"})[1])
    assert uses["blocking"] == [] and uses["soft"] == []
    assert call(url, "DELETE", "/api/missions", {"pack": "generic:streets", "id": "velvet_2"})[0] == 200
    assert not (root / "streets" / "missions" / "velvet_2.json").exists()
    kept = list((root / "streets" / ".trash").glob("*-mission-velvet_2.json.bak"))
    assert len(kept) == 1 and json.loads(kept[0].read_text())["id"] == "velvet_2"
    assert call(url, "DELETE", "/api/missions", {"pack": "generic:streets", "id": "velvet_2"})[0] == 422  # gone already
    assert call(url, "DELETE", "/api/missions", {"pack": "generic:nope", "id": "velvet_1"})[0] == 422


def test_delete_a_side_job_edits_pack_json(served):
    root, url = served
    side = mission(id="job1", giver="phone", crew="", requires={}, repeat=True)
    assert call(url, "PUT", "/api/missions", {"pack": "generic:streets", "mission": side})[0] == 200
    assert call(url, "DELETE", "/api/missions", {"pack": "generic:streets", "id": "job1"})[0] == 200
    manifest = json.loads((root / "streets" / "pack.json").read_text())
    assert manifest["side_jobs"] == [] and manifest["crews"]
    assert list((root / "streets" / ".trash").glob("*-mission-job1.json.bak"))


def test_soft_uses_are_reported_not_blocking(served):
    root, url = served
    _setup_refs(root)
    conv = json.loads((root / "streets" / "dialogue" / "velvet_boss.json").read_text())
    conv["nodes"]["start"]["choices"] = [{"text": "x", "if": {"not_done": ["velvet_1"]}, "do": [{"end": True}]}]
    (root / "streets" / "dialogue" / "velvet_boss.json").write_text(json.dumps(conv))
    (root / "streets" / "missions" / "velvet_2.json").unlink()
    uses = json.loads(call(url, "POST", "/api/missions/uses", {"pack": "generic:streets", "id": "velvet_1"})[1])
    assert uses["blocking"] == [] and any("checks whether it is done" in s for s in uses["soft"])


def test_delete_a_whole_pack_zips_it_first(served):
    import zipfile
    root, url = served
    _setup_refs(root)
    (root / "streets" / "lang").mkdir()
    (root / "streets" / "lang" / "es.json").write_text("{}")
    key = "generic:streets"
    info = json.loads(call(url, "POST", "/api/pack/uses", {"pack": key})[1])
    assert info["summary"] == {"folder": "streets", "missions": 2, "conversations": 1, "languages": ["es"]}
    assert any("last generic pack" in s for s in info["soft"])
    # the folder name must be typed, and nothing happens without it
    for bad in (None, "", "Streets", "generic:streets"):
        status, body = call(url, "DELETE", "/api/pack", {"pack": key, "confirm": bad})
        assert status == 422 and "folder name" in json.loads(body)["errors"][0]
    assert (root / "streets" / "pack.json").exists() and not (root / ".trash").exists()
    status, body = call(url, "DELETE", "/api/pack", {"pack": key, "confirm": "streets"})
    assert status == 200, body
    assert not (root / "streets").exists()
    backups = list((root / ".trash").glob("*-pack-streets.zip"))
    assert len(backups) == 1
    with zipfile.ZipFile(backups[0]) as z:
        assert z.testzip() is None
        assert {"streets/pack.json", "streets/missions/velvet_1.json", "streets/dialogue/velvet_boss.json", "streets/lang/es.json"} <= set(z.namelist())
        z.extractall(root)  # restoring is just unzipping next to the other packs
    assert json.loads((root / "streets" / "pack.json").read_text())["id"] == "streets"
    packs = json.loads(call(url, "GET", "/api/missions")[1])["packs"]
    assert [p["key"] for p in packs] == ["generic:streets"]  # the hidden .trash folder is never listed as a pack


def test_delete_pack_refusals_and_a_maps_own_pack(served):
    root, url = served
    for key in ("generic:nope", "generic:../x", "streets", "city:streets"):
        assert call(url, "DELETE", "/api/pack", {"pack": key, "confirm": "streets"})[0] == 422
        assert call(url, "POST", "/api/pack/uses", {"pack": key})[0] == 422
    assert (root / "streets" / "pack.json").exists()
    made = json.loads(call(url, "POST", "/api/pack/new", {"kind": "city", "id": "tour2", "title": "T"})[1])["key"]
    packs = {p["key"]: p for p in json.loads(call(url, "GET", "/api/missions")[1])["packs"]}
    manifest = packs[made]["manifest"] | {"primary": True}
    assert call(url, "PUT", "/api/pack", {"pack": made, "manifest": manifest})[0] == 200
    info = json.loads(call(url, "POST", "/api/pack/uses", {"pack": made})[1])
    assert any("default story" in s for s in info["soft"]) and not any("last generic" in s for s in info["soft"])
    assert call(url, "DELETE", "/api/pack", {"pack": made, "confirm": "tour2"})[0] == 200
    assert made not in {p["key"] for p in json.loads(call(url, "GET", "/api/missions")[1])["packs"]}


def one(objective, **over):
    return mission(objectives=[{"text": "Do it", **objective}], fail_if=[], **over)


ROAD = {"road": {"min": 100, "max": 200}}


@pytest.mark.parametrize("objective, fragment", [
    ({"type": "passenger", "place": ROAD}, "destination"),
    ({"type": "collect"}, "needs a place"),
    ({"type": "stunt", "unit": "miles"}, "unit is one of"),
    ({"type": "multi_drop", "place": ROAD, "min_condition": 2}, "0 to 1"),
    ({"type": "goto", "place": ROAD, "optional": True}, "optional"),
    ({"type": "all_of"}, "needs objectives"),
    ({"type": "any_of", "objectives": [{"type": "race"}]}, "cannot be inside"),
    ({"type": "any_of", "objectives": [{"type": "wait"}]}, "objective 1.1: needs a place"),
])
def test_bad_new_objectives_are_refused(objective, fragment):
    errors = check_mission(one(objective), CTX)["errors"]
    assert any(fragment in e for e in errors), errors


def test_new_objectives_and_options():
    m = one({"type": "any_of", "objectives": [{"type": "wait", "place": ROAD, "seconds": 5},
                                              {"type": "escort", "place": ROAD, "to": ROAD}]},
            time_limit=90, bonus={"money": 100, "time": 60})
    assert check_mission(m, CTX)["errors"] == []
    assert any("wanted cannot" in e for e in check_mission(one({"type": "survive"}) | {"fail_if": ["wanted"]}, CTX)["errors"])


def test_the_streets_pack_passes():
    pack = Path(__file__).resolve().parents[3] / "missions" / "streets"
    manifest = json.loads((pack / "pack.json").read_text())
    ctx = {**CTX, "crews": {c["id"]: c for c in manifest["crews"]}, "missions": set()}
    for job in manifest["side_jobs"] + manifest["job_templates"]:
        if job["id"].startswith("side_") and "reward" in job:
            assert check_mission({**job, "title": job["title"]}, ctx)["errors"] == [], job["id"]


def test_mission_rating_follows_the_game_s_content_rules():
    assert check_mission(mission(), CTX)["rating"] == "ok"
    assert mission_rating({"objectives": [{"type": "wreck"}]}) == "mild"
    assert mission_rating({"objectives": [{"type": "goto"}, {"type": "all_of", "objectives": [{"type": "hit"}]}]}) == "all"
    assert mission_rating({"objectives": [{"type": "deliver", "explosive": True}]}) == "all"
    assert mission_rating({"rating": "mild", "objectives": [{"type": "goto"}]}) == "mild"
    res = check_mission(mission(rating="adult"), CTX)
    assert any("rating" in e for e in res["errors"])
