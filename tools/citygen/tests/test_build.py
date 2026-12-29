import json

from shapely.geometry import LineString, Point, Polygon, box

from citygen import pipeline
from citygen.package import read_package, validate_chunk, validate_city
from citygen.steps import write


def _all(chunks, layer):
    return [f for c in chunks.values() for f in c[layer]]


def test_build_from_file(built):
    out, result = built
    city, chunks = read_package(out)
    assert validate_city(city) == []
    assert all(validate_chunk(c) == [] for c in chunks.values())
    assert city["name"] == "Mini" and city["attribution"] == "© OpenStreetMap contributors"
    assert abs(city["source"]["origin"][0] - 41.4) < 1e-9
    assert (out / "source" / "base.json").exists()

    roads = {r["id"]: r for r in _all(chunks, "roads")}
    ids = {i.split(".")[0] for i in roads}
    assert {"w1", "w2", "w3", "w7"} <= ids, "avenue, street, path and the clipped street"
    assert not {"w4", "w5", "w6"} & ids, "parking aisle, tunnel and steps are left out"
    assert any(r["kind"] == "avenue" and r["width"] == 13.8 and r.get("name") == "Gran Via" for r in roads.values())
    b = box(*city["bounds"]["min"], *city["bounds"]["max"]).buffer(0.01)
    assert all(b.contains(Point(p)) for r in roads.values() for p in r["points"]), "roads are clipped to the bounds"

    blds = {x["id"]: x for x in _all(chunks, "buildings")}
    assert blds["w10"]["height"] == 17.0 and blds["w10"]["kind"] == "residential"
    assert blds["w11"]["kind"] == "commercial"
    assert blds["w12"]["height"] == 25.0
    assert blds["r20"]["kind"] == "office", "multipolygon rings are joined"
    assert "w13" not in blds, "tiny sheds are dropped"
    assert Polygon(blds["r20"]["footprint"]).area > 800

    assert [a["kind"] for a in _all(chunks, "areas")] == ["park"]
    anchors = {a["id"]: a for a in city["anchors"]}
    assert anchors["n40"]["type"] == "police" and anchors["n40"]["name"] == "Mossos"
    assert anchors["w44"]["type"] == "hospital"
    assert "n43" not in anchors, "outside the bbox"
    assert sum(a["type"] == "shop" for a in anchors.values()) == 1, "shops closer than 60 m are thinned"

    sp = city["spawn"]["position"]
    assert any(LineString(r["points"]).distance(Point(sp[0], sp[2])) < 0.5 for r in roads.values()), "spawn on a road"
    assert result["counts"]["buildings"] == 4


def test_export_is_repeatable(built):
    out, _ = built
    first = (out / "city.json").read_text()
    pipeline.export(out)
    assert (out / "city.json").read_text() == first


def test_download_is_cached(tmp_path, monkeypatch):
    from citygen import osm
    from conftest import BBOX, mini_osm
    calls = []
    monkeypatch.setattr(osm, "download", lambda bbox: calls.append(bbox) or mini_osm())
    out = tmp_path / "c"
    pipeline.build(out, "c", bbox=BBOX)
    pipeline.build(out, "c", bbox=BBOX)
    assert len(calls) == 1, "second build reads source/osm.json"
    pipeline.build(out, "c", bbox=BBOX, refresh=True)
    assert len(calls) == 2


def test_chunks_split_long_roads():
    city = {"bounds": {"min": [0, 0], "max": [600, 300]},
            "roads": [{"id": "w1", "kind": "street", "width": 8, "points": [[10, 100], [590, 100]]}],
            "buildings": [{"id": "w2", "kind": "office", "height": 9, "footprint": [[250, 10], [270, 10], [270, 30], [250, 30]]}],
            "areas": [], "ramps": []}
    chunks, bounds = write.split(city)
    with_roads = sorted(cid for cid, c in chunks.items() if c["roads"])
    assert with_roads == ["0_0", "1_0", "2_0"]
    assert all(r["id"] == "w1" for cid in with_roads for r in chunks[cid]["roads"]), "parts keep the feature id"
    assert [b["id"] for b in chunks["1_0"]["buildings"]] == ["w2"], "a building goes to the chunk of its centroid"
    assert bounds["2_0"]["max"] == [600, 256.0]
