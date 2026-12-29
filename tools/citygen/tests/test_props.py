import math

from shapely.geometry import Point, Polygon

from citygen.package import read_package
from citygen.steps import props


def _props(chunks):
    return [p for c in chunks.values() for p in c.get("props", [])]


def test_props_in_the_package(built):
    out, result = built
    city, chunks = read_package(out)
    all_props = _props(chunks)
    by_type = {t: [p for p in all_props if p["type"] == t] for t in ("tree", "lamp", "awning")}
    assert result["counts"]["props"] == len(all_props)
    blds = [Polygon(b["footprint"]) for c in chunks.values() for b in c["buildings"]]

    trees = by_type["tree"]
    assert any(abs(t["position"][0] + 60) < 0.1 and abs(t["position"][1] + 30) < 0.1 for t in trees), "OSM tree kept"
    assert not any(b.contains(Point(t["position"])) for t in trees for b in blds), "no tree inside a building"
    park = Polygon([[50, 50], [100, 50], [100, 90], [50, 90]])
    in_park = [t for t in trees if park.contains(Point(t["position"]))]
    assert len(in_park) >= int(park.area / props.PARK_AREA_PER_TREE) // 2, "parks get scattered trees"
    for i, a in enumerate(in_park):
        for b in in_park[i + 1:]:
            assert math.dist(a["position"], b["position"]) >= props.TREE_SPACING - 0.01

    lamps = by_type["lamp"]
    assert lamps, "lamps along the streets"
    assert not any(b.contains(Point(l["position"])) for l in lamps for b in blds)

    (awning,) = by_type["awning"]
    assert awning["label"] == "CAFE", "category word, never the real name"
    assert abs(awning["position"][1] - 40.0) < 0.2 and 10 <= awning["position"][0] <= 40, "snapped to the south wall"
    assert abs(abs(awning["heading_deg"]) - 180.0) < 1.0, "faces out of the building (south)"


def test_labels():
    assert props.label({"shop": "bakery"}) == "BAKERY"
    assert props.label({"shop": "something_new"}) == "SHOP"
    assert props.label({"amenity": "bar"}) == "BAR"
    assert props.label({"amenity": "bench"}) == ""


def test_builds_are_reproducible(built, osm_file):
    from citygen import pipeline
    from conftest import BBOX
    out, _ = built
    first = (out / "chunks").glob("*.json")
    before = {p.name: p.read_text() for p in first}
    pipeline.build(out, "mini", name="Mini", bbox=BBOX, osm_file=osm_file)
    after = {p.name: p.read_text() for p in (out / "chunks").glob("*.json")}
    assert before == after
