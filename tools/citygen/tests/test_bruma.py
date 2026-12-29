"""Port Bruma, the invented city the game ships."""
import json
from collections import defaultdict

from shapely.geometry import Point, Polygon

from citygen import bruma
from citygen.package import ANCHOR_TYPES, validate_package


def test_generated_package(tmp_path):
    out = tmp_path / "bruma"
    bruma.generate(out)
    assert validate_package(out) == []
    city = json.loads((out / "city.json").read_text(encoding="utf-8"))
    assert {a["type"] for a in city["anchors"]} == ANCHOR_TYPES, "one of every kind of place"
    assert len({a["id"] for a in city["anchors"]}) == len(city["anchors"])

    buildings = [Polygon(b["footprint"]) for c in city["chunks"]
                 for b in json.loads((out / c["file"]).read_text(encoding="utf-8"))["buildings"]]
    for a in city["anchors"]:
        assert not any(b.buffer(0.5).contains(Point(a["position"])) for b in buildings), f"{a['id']} is in a wall"

    graph = json.loads((out / "graph.json").read_text(encoding="utf-8"))
    near = defaultdict(set)
    for e in graph["edges"]:
        near[e["a"]].add(e["b"])
        near[e["b"]].add(e["a"])
    seen, todo = set(), [next(iter(near))]
    while todo:
        n = todo.pop()
        if n not in seen:
            seen.add(n)
            todo.extend(near[n])
    assert len(seen) == len(near), "every road can be driven to from every other"
    assert graph["signals"]
