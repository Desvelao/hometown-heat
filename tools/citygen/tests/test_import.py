"""`citygen import`: Catastro buildings and Overture places on top of OpenStreetMap (no network)."""
import json
import zipfile

import pytest
from pyproj import Transformer
from shapely.geometry import LineString, Polygon

from citygen import cli, overrides, pipeline
from citygen.steps import catastro, places

from conftest import BBOX, PROJ, mini_osm

UTM = Transformer.from_crs(4326, 25831, always_xy=True)  # the fixture city is in Barcelona: UTM zone 31
ATOM = b'<feed xmlns="http://www.w3.org/2005/Atom"><entry><link href="https://x.test/14/14007-BAENA/A.14007.zip"/></entry></feed>'


def _ring(x0, z0, x1, z1) -> str:
    values = []
    for x, z in [(x0, z0), (x1, z0), (x1, z1), (x0, z1), (x0, z0)]:
        lat, lon = PROJ.to_latlon(x, z)
        values += ["%.3f %.3f" % UTM.transform(lon, lat)]
    return " ".join(values)


def _gml(members: list[str]) -> str:
    body = "".join(f"<gml:featureMember>{m}</gml:featureMember>" for m in members)
    return ('<?xml version="1.0" encoding="ISO-8859-1"?><gml:FeatureCollection xmlns:gml="http://www.opengis.net/gml/3.2" '
            f'xmlns:bu="urn:test">{body}</gml:FeatureCollection>')


def _building(ref, use):
    return f"<bu:Building><bu:localId>{ref}</bu:localId><bu:currentUse>{use}</bu:currentUse></bu:Building>"


def _part(ref, n, floors, rect):
    return (f"<bu:BuildingPart><bu:localId>{ref}_part{n}</bu:localId><bu:Surface srsName='urn:ogc:def:crs:EPSG::25831'>"
            f"<gml:exterior><gml:LinearRing><gml:posList>{_ring(*rect)}</gml:posList></gml:LinearRing></gml:exterior>"
            f"</bu:Surface><bu:numberOfFloorsAboveGround>{floors}</bu:numberOfFloorsAboveGround></bu:BuildingPart>")


def _write_catastro(out, buildings, parts):
    folder = catastro.cache_dir(out)
    folder.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(folder / "14007.zip", "w") as z:
        z.writestr("A.14007.building.gml", _gml(buildings))
        z.writestr("A.14007.buildingpart.gml", _gml(parts))


def _build(tmp_path, osm_file):
    return pipeline.build(tmp_path / "cities" / "mini", "mini", name="Mini", bbox=BBOX, osm_file=osm_file)


def _base(tmp_path):
    return pipeline.load_base(tmp_path / "cities" / "mini")


def test_zip_url():
    assert catastro.zip_url(ATOM, "14007") == "https://x.test/14/14007-BAENA/A.14007.zip"
    with pytest.raises(LookupError):
        catastro.zip_url(ATOM, "14999")


def test_without_imports_nothing_changes(tmp_path, osm_file):
    _build(tmp_path, osm_file)
    base = _base(tmp_path)
    assert base["attribution"] == "© OpenStreetMap contributors"
    assert all(not b["id"].startswith("c") for b in base["buildings"])


def test_catastro_replaces_covered_buildings(tmp_path, osm_file):
    out = tmp_path / "cities" / "mini"
    _write_catastro(out, [_building("AAA", "4_2_retail")], [
        _part("AAA", 1, 3, (10, 10, 25, 40)), _part("AAA", 2, 3, (25, 10, 40, 40)),  # one 3-floor block over OSM w10
        _part("AAA", 3, 0, (50, 10, 60, 20)),    # a pool: left out
        _part("AAA", 4, 2, (-8, -90, 30, -70)),  # across the street at x = 0: cut in two
    ])
    _build(tmp_path, osm_file)
    base = _base(tmp_path)
    ids = {b["id"] for b in base["buildings"]}
    assert "w10" not in ids and {"w11", "w12"} <= ids   # only the covered OSM building goes
    ours = [b for b in base["buildings"] if b["id"].startswith("c")]
    assert sorted(b["height"] for b in ours) == [7.4, 7.4, 10.6]
    assert {b["kind"] for b in ours} == {"commercial"}
    block = next(b for b in ours if b["height"] == 10.6)
    assert Polygon(block["footprint"]).area == pytest.approx(900, rel=0.01)   # the two parts merged
    street = LineString([(0, -100), (0, 100)]).buffer(3.9)
    assert not any(Polygon(b["footprint"]).intersects(street) for b in ours)
    assert base["attribution"].endswith(catastro.CREDIT)


def _place(i, category, x, z, confidence=0.9, **extra):
    lat, lon = PROJ.to_latlon(x, z)
    return places.reduce({"id": f"p-{i}", "position": (lat, lon), "confidence": confidence,
                          "names": {"primary": "Secret Brand"}, "taxonomy": {"primary": category, "hierarchy": ["shopping"]},
                          **extra})


def test_places_become_nameless_shops(tmp_path, osm_file):
    out = tmp_path / "cities" / "mini"
    found = [_place(1, "pharmacy", 35, 8), _place(2, "pharmacy", 36, 8),       # the same one twice
             _place(3, "bakery", -18, 61),                                      # OpenStreetMap has it
             _place(4, "gas_station", -80, 60), _place(5, "shoe_store", 80, -20, confidence=0.2),
             _place(6, "hospital", 80, 40, confidence=1.0, taxonomy={"primary": "hospital", "hierarchy": ["health_care"]}), _place(7, "clothing_store", 80, -80, operating_status="permanently_closed"),
             _place(8, "automotive_repair", -90, 90)]
    assert "Secret" not in json.dumps(found)
    places.cache_path(out).parent.mkdir(parents=True)
    places.cache_path(out).write_text(json.dumps(found))
    assert [n["tags"] for n in places.nodes(found, mini_osm()["elements"])] == [{"shop": "pharmacy"}, {"amenity": "fuel"}, {"shop": "car_repair"}]
    _build(tmp_path, osm_file)
    base = _base(tmp_path)
    added = {a["type"]: a["name"] for a in base["anchors"] if a["id"].startswith("nov")}  # no "garage"
    assert added == {"shop": "Shop", "fuel": "Fuel"}
    assert "PHARMACY" in [p["label"] for p in base["props"] if p["type"] == "awning"]
    assert base["attribution"].endswith(places.CREDIT)


def test_import_command_rebuilds_and_keeps_overrides(tmp_path, osm_file, monkeypatch):
    out = tmp_path / "cities" / "mini"
    _build(tmp_path, osm_file)
    assert (out / "source" / "osm.json").exists(), "a build from a file caches what it read, as a download does"
    overrides.save(out / "overrides.json", {**overrides.empty(), "pois": [{"id": "p1", "type": "safehouse", "name": "Home", "position": [5, 5]}]})
    monkeypatch.setattr(places, "download", lambda o, bbox: places.cache_path(o).write_text("[]") and [])
    assert cli.main(["--root", str(tmp_path / "cities"), "import", "mini", "places"]) == 0
    city = json.loads((out / "city.json").read_text())
    assert city["name"] == "Mini" and any(a["id"] == "p1" for a in city["anchors"])
    assert places.CREDIT in city["attribution"]
    assert cli.main(["--root", str(tmp_path / "cities"), "import", "mini", "places", "--remove"]) == 0
    assert places.CREDIT not in json.loads((out / "city.json").read_text())["attribution"]


def test_aerial_tracing_is_credited(tmp_path, osm_file):
    out = tmp_path / "cities" / "mini"
    _build(tmp_path, osm_file)
    overrides.save(out / "overrides.json", {**overrides.empty(), "aerial": True})
    pipeline.export(out)
    assert json.loads((out / "city.json").read_text())["attribution"].endswith(overrides.AERIAL_CREDIT)
    assert overrides.validate({"aerial": "yes"})
