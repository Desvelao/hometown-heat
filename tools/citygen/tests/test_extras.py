import json

from shapely.geometry import Point

from citygen import graph, osm, testtown
from citygen.package import read_package
from citygen.steps import write

XML = """<?xml version="1.0" encoding="UTF-8"?>
<osm version="0.6" generator="test">
  <node id="1" lat="41.3995" lon="2.1505"/>
  <node id="2" lat="41.3995" lon="2.1525"/>
  <node id="3" lat="41.4005" lon="2.1525"/>
  <node id="4" lat="41.4005" lon="2.1505"/>
  <node id="5" lat="41.4000" lon="2.1515"><tag k="highway" v="traffic_signals"/></node>
  <node id="6" lat="41.4000" lon="2.1510"><tag k="shop" v="bakery"/></node>
  <node id="7" lat="41.5000" lon="2.5000"><tag k="shop" v="far_away"/></node>
  <way id="10"><nd ref="1"/><nd ref="2"/><tag k="highway" v="residential"/><tag k="bridge" v="yes"/></way>
  <way id="11"><nd ref="2"/><nd ref="3"/><tag k="railway" v="tram"/></way>
  <way id="12"><nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/><tag k="building" v="yes"/></way>
</osm>
"""


def test_extract_file_reads_like_overpass(tmp_path):
    path = tmp_path / "area.osm"
    path.write_text(XML)
    data = osm.load_file(path, (41.399, 2.150, 41.401, 2.153))
    by_id = {(e["type"], e["id"]): e for e in data["elements"]}
    assert by_id[("way", 10)]["tags"]["bridge"] == "yes"
    assert len(by_id[("way", 12)]["geometry"]) == 5, "ways carry their geometry"
    assert ("node", 5) in by_id and ("node", 6) in by_id
    assert ("node", 7) not in by_id, "cut to the bbox"


def test_build_from_extract(tmp_path):
    path = tmp_path / "area.osm"
    path.write_text(XML)
    from citygen import pipeline
    out = tmp_path / "x"
    pipeline.build(out, "x", bbox=(41.399, 2.150, 41.401, 2.153), osm_file=path)
    city, chunks = read_package(out)
    roads = [r for c in chunks.values() for r in c["roads"]]
    rails = [r for c in chunks.values() for r in c["rails"]]
    assert roads and roads[0].get("bridge") is True, "bridges are marked"
    assert rails and rails[0]["kind"] == "tram"
    assert all("density" in c and "industrial" in c for c in city["chunks"])


def test_signals_mark_junctions():
    roads = [{"kind": "street", "width": 8, "points": [[-50, 0], [50, 0]]},
             {"kind": "street", "width": 8, "points": [[0, -50], [0, 50]]}]
    g = graph.build(roads, [[3.0, 2.0]])
    assert [g["nodes"][n] for n in g["signals"]] == [[0.0, 0.0]], "the junction near the signal"
    assert graph.build(roads, [[40.0, 0.0]])["signals"] == [], "a signal away from any junction is ignored"
    assert graph.validate(g) == []


def test_testtown_lights_crossings_and_density(tmp_path):
    out = tmp_path / "town"
    testtown.generate(out)
    g = json.loads((out / "graph.json").read_text())
    assert len(g["signals"]) == len(testtown.signals()), "every avenue junction has lights"
    city, chunks = read_package(out)
    crossings = [p for c in chunks.values() for p in c["props"] if p["type"] == "crossing"]
    assert len(crossings) > 20
    assert 0.05 <= city["chunks"][0]["density"] <= 1.0


def test_density():
    dense = {"buildings": [{"kind": "office", "footprint": [[0, 0], [256, 0], [256, 256], [0, 256]]}]}
    empty = {"buildings": []}
    assert write.density(dense)["density"] == 1.0
    assert write.density(empty)["density"] == 0.05
    assert write.density({"buildings": [{"kind": "industrial", "footprint": [[0, 0], [10, 0], [10, 10], [0, 10]]}]})["industrial"] == 1.0


def test_lanterns_need_shops(built):
    from citygen.steps import props
    road = {"kind": "path", "width": 5, "name": "Carrer Gran", "points": [[-100, 0], [100, 0]]}
    ctx = {"osm": {"elements": []}, "bounds_box": Point(0, 0).buffer(500),
           "base": {"roads": [road], "buildings": [], "areas": []}}
    assert not any(p["type"] == "lantern" for p in props.generate(ctx)), "no shops, no lanterns"
    from conftest import PROJ
    lat, lon = PROJ.to_latlon(0, 5)
    ctx["osm"]["elements"] = [{"type": "node", "id": 1, "lat": lat, "lon": lon, "tags": {"shop": "bakery"}}]
    ctx["proj"] = PROJ
    lanterns = [p for p in props.generate(ctx) if p["type"] == "lantern"]
    assert lanterns and all(abs(p["position"][0]) <= 30 for p in lanterns), "lanterns near the shop"
    ctx["base"]["roads"] = [{**road, "name": ""}]
    assert not any(p["type"] == "lantern" for p in props.generate(ctx)), "unnamed paths are sidewalks: none"
