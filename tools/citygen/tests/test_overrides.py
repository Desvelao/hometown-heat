import json

import pytest

from citygen import overrides, pipeline
from citygen.cli import main
from citygen.package import read_package


def _base():
    return {"name": "T", "spawn": {"position": [0, 1, 0], "heading_deg": 0},
            "roads": [{"id": "w1", "kind": "street", "width": 8, "points": [[-100, 0], [100, 0]]}],
            "buildings": [{"id": "w2", "kind": "residential", "height": 10, "footprint": [[10, 10], [20, 10], [20, 20], [10, 20]]},
                          {"id": "w3", "kind": "residential", "height": 10, "footprint": [[-20, 10], [-10, 10], [-10, 20], [-20, 20]]}],
            "areas": [], "anchors": [{"id": "n1", "type": "police", "name": "P", "position": [5, 5]}], "ramps": [],
            "props": [{"type": "tree", "position": [15, 15]}, {"type": "lamp", "position": [-50, 5]}]}


def test_feature_edits():
    ov = overrides.empty()
    ov["features"] = {"w2": {"height": 40, "kind": "office"}, "w3": {"delete": True},
                      "n1": {"name": "Precinct", "position": [6, 7]}, "w1": {"kind": "avenue", "width": 12}}
    city = overrides.apply(_base(), ov)
    assert [b["id"] for b in city["buildings"]] == ["w2"]
    assert city["buildings"][0]["height"] == 40 and city["buildings"][0]["kind"] == "office"
    assert city["anchors"][0]["name"] == "Precinct" and city["anchors"][0]["position"] == [6, 7]
    assert city["roads"][0]["width"] == 12
    assert _base()["buildings"][0]["height"] == 10, "the base is never modified"


def test_pois_ramps_spawn_name():
    ov = overrides.empty()
    ov.update(name="New", spawn={"position": [3, 1, 4], "heading_deg": 90},
              pois=[{"id": "p1", "type": "my_hideout", "name": "Hideout", "position": [1, 2]}],
              ramps=[{"id": "r1", "position": [0, 0], "heading_deg": 0, "length": 10, "width": 6, "height": 2}])
    city = overrides.apply(_base(), ov)
    assert city["name"] == "New" and city["spawn"]["heading_deg"] == 90
    assert city["anchors"][-1]["type"] == "my_hideout", "custom POI types are allowed"
    assert city["ramps"][0]["id"] == "r1"


def test_blocks_remove_and_clip():
    ov = overrides.empty()
    ov["blocks"] = [[[0, -5], [30, -5], [30, 30], [0, 30]]]
    city = overrides.apply(_base(), ov)
    assert [b["id"] for b in city["buildings"]] == ["w3"]
    assert city["anchors"] == []
    assert [p["type"] for p in city["props"]] == ["lamp"], "props inside the block go too"
    xs = sorted(x for r in city["roads"] for x, _ in r["points"])
    assert len(city["roads"]) == 2 and 0.0 in xs and 30.0 in xs, "the road is cut where the block is"


def test_validation():
    bad = {"features": {"w1": {"kind": "castle", "height": -1}}, "pois": [{"id": "p1", "type": "Bad Type", "position": [1]}],
           "ramps": [{"id": "r1", "position": [0, 0]}], "blocks": [[[0, 0], [1, 1]]], "spawn": {"position": [1, 2]}}
    errors = overrides.validate(bad)
    assert len(errors) == 7, errors
    with pytest.raises(ValueError):
        overrides.save("/nonexistent/ov.json", bad)


def test_cli_poi_and_spawn(built, capsys):
    out, _ = built
    root = ["--root", str(out.parent)]
    assert main(root + ["poi", "add", "mini", "--type", "safehouse", "--name", "Home", "--at", "12,-30"]) == 0
    assert main(root + ["poi", "move", "mini", "n40", "--at", "25,65"]) == 0
    assert main(root + ["poi", "remove", "mini", "w44"]) == 0
    assert main(root + ["spawn", "mini", "--at", "0,10", "--heading", "180"]) == 0
    assert main(root + ["poi", "list", "mini"]) == 0
    listing = capsys.readouterr().out
    assert "p1" in listing and "Home" in listing and "w44" not in listing
    assert main(root + ["export", "mini"]) == 0
    city, _ = read_package(out)
    anchors = {a["id"]: a for a in city["anchors"]}
    assert anchors["p1"]["type"] == "safehouse" and anchors["n40"]["position"] == [25.0, 65.0]
    assert "w44" not in anchors
    assert city["spawn"] == {"position": [0.0, 1.0, 10.0], "heading_deg": 180.0}
    saved = json.loads((out / "overrides.json").read_text())
    assert set(saved) == {"features", "pois", "spawn"}, "empty sections are not written"


def test_rebuild_keeps_edits(built, osm_file):
    out, _ = built
    assert main(["--root", str(out.parent), "poi", "add", "mini", "--type", "police", "--name", "X", "--at", "0,0"]) == 0
    from conftest import BBOX
    pipeline.build(out, "mini", bbox=BBOX, osm_file=osm_file)
    city, _ = read_package(out)
    assert any(a["id"] == "p1" for a in city["anchors"])


def test_road_scale():
    base = _base()
    ov = overrides.empty()
    ov["road_scale"] = 1.5
    w = base["roads"][0]["width"]
    assert overrides.apply(base, ov)["roads"][0]["width"] == round(w * 1.5, 1)
    ov["features"] = {"w1": {"width": 12}}
    assert overrides.apply(base, ov)["roads"][0]["width"] == 12, "a road's own width wins"
    assert base["roads"][0]["width"] == w, "the base is never modified"
    assert overrides.validate({"road_scale": 1.5}) == []
    assert len(overrides.validate({"road_scale": 0})) == 1 and len(overrides.validate({"road_scale": 3})) == 1
    assert len(overrides.validate({"road_scale": "x"})) == 1


def test_road_scale_saved_only_when_not_default(tmp_path):
    path = tmp_path / "ov.json"
    overrides.save(path, {**overrides.empty(), "road_scale": 1.0})
    assert "road_scale" not in overrides.load(path)
    overrides.save(path, {**overrides.empty(), "road_scale": 0.8})
    assert overrides.load(path)["road_scale"] == 0.8


def test_signals_add_remove_and_auto():
    from citygen import overrides
    base = {"name": "t", "bounds": {"min": [-100, -100], "max": [100, 100]}, "roads": [], "buildings": [], "areas": [],
            "anchors": [], "ramps": [], "props": [], "spawn": {"position": [0, 1, 0]}, "signals": [[0.0, 0.0], [90.0, 0.0]]}
    ov = overrides.empty()
    ov["signals"] = {"add": [[10.0, 10.0]], "remove": [[91.0, 1.0]], "auto": [[20.0, 20.0]]}
    assert overrides.validate(ov) == []
    city = overrides.apply(base, ov)
    assert city["signals"] == [[0.0, 0.0], [10.0, 10.0], [20.0, 20.0]], "the OSM light near a remove point is gone"
    assert base["signals"] == [[0.0, 0.0], [90.0, 0.0]], "the base is not modified"
    ov["signals"] = {"add": [[1]], "nope": []}
    assert len(overrides.validate(ov)) >= 1


def test_empty_signals_are_not_saved(tmp_path):
    from citygen import overrides
    ov = overrides.empty()
    overrides.save(tmp_path / "o.json", ov)
    assert "signals" not in json.loads((tmp_path / "o.json").read_text())
    ov["signals"]["auto"] = [[1.0, 2.0]]
    overrides.save(tmp_path / "o.json", ov)
    assert json.loads((tmp_path / "o.json").read_text())["signals"] == {"auto": [[1.0, 2.0]]}


def test_export_keeps_safehouse_price_and_slots(built):
    out, _ = built
    root = ["--root", str(out.parent)]
    assert main(root + ["poi", "add", "mini", "--type", "safehouse", "--name", "Home", "--at", "12,-30",
                        "--price", "2500", "--slots", "3"]) == 0
    assert main(root + ["export", "mini"]) == 0
    city, _ = read_package(out)
    home = next(a for a in city["anchors"] if a["id"] == "p1")
    assert (home["price"], home["slots"]) == (2500, 3)


def test_a_failed_export_leaves_the_package_as_it_was(built):
    out, _ = built
    before = {p.name: p.read_bytes() for p in (out / "chunks").iterdir()}
    stale = out / "chunks" / "99_99.json"
    stale.write_text("{}")
    root = ["--root", str(out.parent)]
    assert main(root + ["spawn", "mini", "--at", "99999,99999"]) == 0
    assert main(root + ["export", "mini"]) != 0, "a spawn outside the bounds fails the export"
    assert {p.name: p.read_bytes() for p in (out / "chunks").iterdir() if p != stale} == before
    read_package(out)
    assert main(root + ["spawn", "mini", "--at", "0,0"]) == 0
    assert main(root + ["export", "mini"]) == 0
    assert not stale.exists(), "a good export clears chunks no longer listed"


def test_poi_commands_refuse_what_is_not_a_point_of_interest(built, capsys):
    out, _ = built
    root = ["--root", str(out.parent)]
    city, _ = read_package(out)
    road = json.loads((out / "source" / "base.json").read_text())["roads"][0]["id"]
    for command in (["poi", "remove", "mini", road], ["poi", "move", "mini", "n999999", "--at", "1,1"]):
        assert main(root + command) != 0
    assert not (out / "overrides.json").exists(), "nothing was written"


def test_another_area_over_edits_is_refused(built, osm_file):
    from conftest import BBOX
    out, _ = built
    assert main(["--root", str(out.parent), "poi", "add", "mini", "--type", "police", "--name", "X", "--at", "0,0"]) == 0
    moved = (BBOX[0] + 0.001, BBOX[1], BBOX[2] + 0.001, BBOX[3])
    before = (out / "source" / "base.json").read_text()
    with pytest.raises(ValueError, match="overrides.json"):
        pipeline.build(out, "mini", bbox=moved, osm_file=osm_file)
    assert (out / "source" / "base.json").read_text() == before
    pipeline.build(out, "mini", bbox=moved, osm_file=osm_file, force=True)
    assert json.loads((out / "source" / "base.json").read_text())["source"]["bbox"] == list(moved)
