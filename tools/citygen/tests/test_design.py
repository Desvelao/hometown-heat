"""Designing a city: roads, buildings and areas you draw or reshape (overrides.json), and the props that follow them."""
import json

import pytest

from citygen import overrides, pipeline
from citygen.package import read_package, validate_chunk, validate_city

BOUNDS = {"min": [-125, -111], "max": [125, 111]}


def base():
    return {"name": "T", "bounds": BOUNDS, "spawn": {"position": [0, 1, 0], "heading_deg": 0},
            "roads": [{"id": "w1", "kind": "street", "width": 8, "points": [[-100, 0], [100, 0]]}],
            "buildings": [{"id": "w2", "kind": "residential", "height": 10, "footprint": [[10, 10], [20, 10], [20, 20], [10, 20]]}],
            "areas": [{"id": "w3", "kind": "park", "polygon": [[-50, 30], [-30, 30], [-30, 50], [-50, 50]]}],
            "anchors": [], "ramps": [], "props": []}


def ov(**kw):
    return {**overrides.empty(), **kw}


ROAD = {"id": "rd1", "kind": "street", "width": 8, "points": [[-60, -60], [-60, 60]]}
BUILDING = {"id": "bl1", "kind": "office", "height": 20, "footprint": [[40, 40], [60, 40], [60, 60], [40, 60]]}
AREA = {"id": "ar1", "kind": "plaza", "polygon": [[60, -50], [90, -50], [90, -20], [60, -20]]}


# --- the format -------------------------------------------------------------------------------------

def test_a_valid_design_has_no_errors():
    assert overrides.validate(ov(roads=[ROAD], buildings=[BUILDING], areas=[AREA],
                                 features={"w1": {"points": [[0, 0], [5, 5]], "oneway": True, "bridge": False}})) == []


@pytest.mark.parametrize("bad, fragment", [
    ({"roads": [{**ROAD, "kind": "motorway"}]}, "unknown kind"),
    ({"roads": [{**ROAD, "points": [[0, 0]]}]}, "at least 2"),
    ({"roads": [{**ROAD, "width": 0}]}, "width must be > 0"),
    ({"roads": [{**ROAD, "oneway": "yes"}]}, "true or false"),
    ({"roads": [{**ROAD, "id": ""}]}, "unique id"),
    ({"roads": [ROAD, ROAD]}, "unique id"),
    ({"roads": [ROAD], "buildings": [{**BUILDING, "id": "rd1"}]}, "unique id"),
    ({"buildings": [{**BUILDING, "footprint": [[0, 0], [1, 1]]}]}, "at least 3"),
    ({"buildings": [{**BUILDING, "height": -3}]}, "height must be > 0"),
    ({"areas": [{**AREA, "kind": "lava"}]}, "unknown kind"),
    ({"areas": [{**AREA, "polygon": "x"}]}, "at least 3"),
    ({"roads": [{**ROAD, "name": 7}]}, "name must be text"),
    ({"roads": ["nope"]}, "must be an object"),
    ({"features": {"w1": {"points": [[0, 0]]}}}, "points needs at least 2"),
    ({"features": {"w2": {"footprint": [[0, 0], [1, 1], ["a", 2]]}}}, "footprint needs at least 3"),
    ({"features": {"w1": {"oneway": 1}}}, "oneway is true or false"),
])
def test_bad_designs_are_refused(bad, fragment):
    errors = overrides.validate(ov(**bad))
    assert any(fragment in e for e in errors), errors


def test_next_id_knows_everything_you_drew():
    o = ov(pois=[{"id": "p1"}], roads=[{"id": "rd1"}, {"id": "rd2"}], buildings=[{"id": "bl1"}], areas=[])
    assert overrides.next_id(o, "rd") == "rd3" and overrides.next_id(o, "bl") == "bl2" and overrides.next_id(o, "ar") == "ar1"


# --- apply ------------------------------------------------------------------------------------------

def test_drawn_features_are_added_after_everything_else():
    city, warnings = overrides.apply_with_warnings(base(), ov(roads=[ROAD], buildings=[BUILDING], areas=[AREA]))
    assert warnings == []
    assert [r["id"] for r in city["roads"]] == ["w1", "rd1"] and city["buildings"][-1]["id"] == "bl1" and city["areas"][-1]["id"] == "ar1"
    assert city["buildings"][-1]["footprint"] == BUILDING["footprint"] and city["roads"][-1]["width"] == 8
    assert overrides.apply(base(), ov(roads=[ROAD])) == overrides.apply_with_warnings(base(), ov(roads=[ROAD]))[0]
    assert len(base()["roads"]) == 1, "the base is never modified"


def test_a_blocked_area_never_removes_what_you_drew():
    block = [[-70, -70], [70, -70], [70, 70], [-70, 70]]
    city = overrides.apply(base(), ov(blocks=[block], roads=[ROAD], buildings=[BUILDING]))
    assert [b["id"] for b in city["buildings"]] == ["bl1"], "the generated building inside the block is gone, yours stays"
    assert city["roads"][-1]["id"] == "rd1" and city["roads"][-1]["points"] == ROAD["points"], "your road is whole, not cut"
    assert all(abs(x) >= 70 for r in city["roads"][:-1] for x, _ in r["points"] if abs(r["points"][0][1]) < 1), "Gran Via is cut inside the block"


def test_drawn_geometry_is_clipped_and_tiny_or_outside_things_are_dropped_with_a_warning():
    long_road = {**ROAD, "id": "rd2", "points": [[100, 40], [300, 40]]}
    outside = {**ROAD, "id": "rd3", "points": [[200, 0], [300, 0]]}
    shed = {**BUILDING, "id": "bl2", "footprint": [[0, 0], [2, 0], [2, 2], [0, 2]]}
    away = {**BUILDING, "id": "bl3", "footprint": [[400, 400], [420, 400], [420, 420], [400, 420]]}
    city, warnings = overrides.apply_with_warnings(base(), ov(roads=[long_road, outside], buildings=[shed, away, BUILDING]))
    assert [r["id"] for r in city["roads"]] == ["w1", "rd2"] and max(x for x, _ in city["roads"][-1]["points"]) == 125
    assert [b["id"] for b in city["buildings"]] == ["w2", "bl1"]
    assert len(warnings) == 3 and any("road rd3" in w for w in warnings) and any("building bl2" in w for w in warnings)


def test_reshaping_a_generated_feature():
    city = overrides.apply(base(), ov(features={"w1": {"points": [[0, 0], [50, 50]], "oneway": True, "bridge": True},
                                                  "w2": {"footprint": [[0, 0], [30, 0], [30, 30], [0, 30]]},
                                                  "w3": {"polygon": [[0, 0], [10, 0], [10, 10]], "kind": "water"}}))
    assert city["roads"][0]["points"] == [[0, 0], [50, 50]] and city["roads"][0]["oneway"] and city["roads"][0]["bridge"]
    assert city["buildings"][0]["footprint"][2] == [30, 30] and city["areas"][0]["kind"] == "water"
    again = overrides.apply(city, ov(features={"w1": {"oneway": False, "bridge": False}}))
    assert "oneway" not in again["roads"][0] and "bridge" not in again["roads"][0], "false removes the flag"


def test_a_reshaped_road_that_leaves_and_re_enters_the_city_comes_out_in_pieces():
    city, warnings = overrides.apply_with_warnings(base(), ov(features={"w1": {"points": [[0, 0], [200, 0], [200, 50], [0, 50]]}}))
    assert [r["id"] for r in city["roads"]] == ["w1", "w1~1"] and warnings == []
    assert overrides.apply_with_warnings(base(), ov(features={"w2": {"footprint": [[400, 400], [420, 400], [420, 420]]}}))[1]


def test_a_self_crossing_building_is_repaired_not_refused():
    bowtie = {**BUILDING, "footprint": [[0, 0], [20, 20], [20, 0], [0, 20]]}
    city, warnings = overrides.apply_with_warnings(base(), ov(buildings=[bowtie]))
    assert warnings == [] and len(city["buildings"]) == 2 and len(city["buildings"][-1]["footprint"]) >= 3


# --- exported cities --------------------------------------------------------------------------------

def export_with(out, **kw):
    overrides.save(out / "overrides.json", ov(**kw))
    result = pipeline.export(out)
    city, chunks = read_package(out)
    graph = json.loads((out / "graph.json").read_text())
    return result, city, chunks, graph


def of(chunks, key):
    return [x for c in chunks.values() for x in c.get(key, [])]


def valid(city, chunks):
    return validate_city(city) == [] and all(validate_chunk(c) == [] for c in chunks.values())


def test_a_drawn_street_joins_the_network_and_has_lamps(built):
    out, _ = built
    before = json.loads((out / "graph.json").read_text())
    _, city, chunks, graph = export_with(out, roads=[{"id": "rd1", "kind": "street", "width": 8, "points": [[-60, -60], [-60, 60]]}])
    assert valid(city, chunks) and any(r["id"].startswith("rd1") for r in of(chunks, "roads"))
    assert any(abs(x + 60) < 0.2 and abs(z) < 0.2 for x, z in graph["nodes"]), "a junction where it crosses Gran Via"
    assert len(graph["edges"]) >= len(before["edges"]) + 3
    lamps = [p["position"] for p in of(chunks, "props") if p["type"] == "lamp" and -70 < p["position"][0] < -50 and 20 < abs(p["position"][1]) < 55]
    assert lamps, "lamps along the new street"


def test_a_one_way_drawn_road_keeps_its_direction_in_the_graph(built):
    out, _ = built
    _, _, _, graph = export_with(out, roads=[{"id": "rd1", "kind": "street", "width": 6, "oneway": True, "points": [[-60, 60], [-60, 100]]}])
    edge = next(e for e in graph["edges"] if e["oneway"] and e["points"][0][1] > 55)
    assert edge["points"][0][1] < edge["points"][-1][1], "driven from z=60 towards z=100"


def test_nothing_stands_inside_a_building_you_drew(built):
    out, _ = built
    _, city, chunks, _ = export_with(out)  # the fixture's tree at (-60, -30)
    assert any(p["type"] == "tree" and p["position"] == [-60.0, -30.0] for p in of(chunks, "props"))
    _, city, chunks, _ = export_with(out, buildings=[{"id": "bl1", "kind": "office", "height": 20,
                                                      "footprint": [[-66, -36], [-54, -36], [-54, -24], [-66, -24]]}])
    assert valid(city, chunks) and not any(p["position"] == [-60.0, -30.0] for p in of(chunks, "props"))
    assert any(b["height"] == 20 for b in of(chunks, "buildings"))


def test_a_drawn_park_gets_trees_the_same_every_time(built):
    out, _ = built
    park = {"id": "ar1", "kind": "park", "polygon": [[-100, 60], [-70, 60], [-70, 95], [-100, 95]]}
    _, city, chunks, _ = export_with(out, areas=[park])
    trees = sorted(tuple(p["position"]) for p in of(chunks, "props") if p["type"] == "tree" and -100 < p["position"][0] < -70 and 60 < p["position"][1] < 95)
    assert len(trees) >= 4 and valid(city, chunks)
    _, _, chunks2, _ = export_with(out, areas=[park])
    assert trees == sorted(tuple(p["position"]) for p in of(chunks2, "props") if p["type"] == "tree" and -100 < p["position"][0] < -70 and 60 < p["position"][1] < 95)
    _, _, chunks3, _ = export_with(out, areas=[{**park, "kind": "plaza"}])
    assert not [p for p in of(chunks3, "props") if p["type"] == "tree" and -100 < p["position"][0] < -70 and 60 < p["position"][1] < 95]


def lamps_near(chunks, x, z, dx=7, dz=None):
    return [p for p in of(chunks, "props") if p["type"] == "lamp" and abs(p["position"][0] - x) < dx and (dz is None or abs(p["position"][1] - z) < dz)]


def test_a_deleted_road_leaves_no_lamps_behind(built):
    out, _ = built
    _, _, chunks, _ = export_with(out)
    assert lamps_near(chunks, 0, 0, dx=110, dz=9), "Gran Via has lamps"
    _, city, chunks, _ = export_with(out, features={"w1": {"delete": True}})
    assert not lamps_near(chunks, 0, 0, dx=110, dz=9) and valid(city, chunks)


def test_a_moved_road_takes_its_lamps_with_it(built):
    out, _ = built
    _, _, chunks, _ = export_with(out)
    old = [p for p in lamps_near(chunks, 0, 0, dx=7) if abs(p["position"][1]) > 12]
    assert old, "the residential street at x=0 has lamps"
    _, city, chunks, _ = export_with(out, features={"w2": {"points": [[50, -100], [50, 100]]}})
    assert not [p for p in lamps_near(chunks, 0, 0, dx=7) if abs(p["position"][1]) > 12]
    assert [p for p in lamps_near(chunks, 50, 0, dx=7) if abs(p["position"][1]) > 12] and valid(city, chunks)


def test_cities_without_design_edits_export_exactly_as_before(built):
    out, _ = built
    _, _, plain, _ = export_with(out)
    _, _, with_poi, _ = export_with(out, pois=[{"id": "p1", "type": "safehouse", "name": "Home", "position": [5, 5]}],
                                    features={"w2": {"height": 33}})
    assert of(plain, "props") == of(with_poi, "props"), "attribute edits and POIs leave every prop alone"


def test_warnings_reach_the_export_log(built):
    out, _ = built
    result, _, _, _ = export_with(out, roads=[{"id": "rd9", "kind": "street", "width": 8, "points": [[500, 500], [600, 600]]}])
    assert any("road rd9" in line for line in result["log"])


# --- a blank city ------------------------------------------------------------------------------------

def test_a_blank_city_is_valid_empty_and_needs_no_network(tmp_path, monkeypatch):
    from citygen import osm
    from conftest import BBOX
    monkeypatch.setattr(osm, "download", lambda *a, **k: pytest.fail("a blank city downloads nothing"))
    out = tmp_path / "cities" / "blank"
    result = pipeline.build(out, "blank", name="Blank", bbox=BBOX, blank=True)
    city, chunks = read_package(out)
    assert valid(city, chunks) and city["attribution"] == "Hand-made map" and city["name"] == "Blank"
    assert result["counts"]["roads"] == 0 and result["counts"]["buildings"] == 0 and result["counts"]["lanes"] == 0
    assert json.loads((out / "graph.json").read_text())["edges"] == []
    x0, z0 = city["bounds"]["min"]
    x1, z1 = city["bounds"]["max"]
    sx, _, sz = city["spawn"]["position"]
    assert x0 <= sx <= x1 and z0 <= sz <= z1 and abs(sx) < 1 and abs(sz) < 1, "the spawn point is the middle of the area"
    assert not (out / "source" / "osm.json").exists() and (out / "source" / "base.json").exists()


def test_a_blank_city_can_be_designed_and_driven(tmp_path):
    from conftest import BBOX
    out = tmp_path / "cities" / "blank"
    pipeline.build(out, "blank", name="Blank", bbox=BBOX, blank=True)
    _, city, chunks, graph = export_with(out, roads=[
        {"id": "rd1", "kind": "street", "width": 8, "points": [[-100, 0], [100, 0]]},
        {"id": "rd2", "kind": "street", "width": 8, "points": [[0, -90], [0, 90]]}],
        buildings=[{"id": "bl1", "kind": "residential", "height": 12, "footprint": [[15, 15], [35, 15], [35, 35], [15, 35]]}],
        areas=[{"id": "ar1", "kind": "park", "polygon": [[-90, 20], [-40, 20], [-40, 70], [-90, 70]]}])
    assert valid(city, chunks) and len(graph["edges"]) == 4 and len(graph["nodes"]) == 5, "a crossroads: 4 arms, 5 nodes"
    props = of(chunks, "props")
    assert any(p["type"] == "lamp" for p in props) and any(p["type"] == "tree" for p in props)
    assert not any(p["type"] == "lamp" and 15 < p["position"][0] < 35 and 15 < p["position"][1] < 35 for p in props)


def test_blank_through_the_cli(tmp_path, capsys):
    from citygen.cli import main
    assert main(["--root", str(tmp_path), "build", "--bbox", "41.399,2.150,41.401,2.153", "--id", "empty", "--blank"]) == 0
    assert (tmp_path / "empty" / "city.json").exists() and main(["validate", str(tmp_path / "empty")]) == 0
