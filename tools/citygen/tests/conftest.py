"""Shared fixtures: a small hand-made Overpass JSON (no network in tests)."""
import json
import socket
import urllib.request
from urllib.parse import urlsplit

import pytest

from citygen.geo import LocalProjection

LOOPBACK = ("127.0.0.1", "localhost", "::1")


@pytest.fixture(autouse=True)
def no_network(monkeypatch):
    """Tests never reach the internet (Overpass, Nominatim, Geofabrik, the Catastro, Overture): only the servers
    they start on this machine."""
    real_open, real_connect = urllib.request.urlopen, socket.socket.connect

    def urlopen(req, *args, **kwargs):
        url = req if isinstance(req, str) else req.full_url
        if urlsplit(url).hostname not in LOOPBACK:
            raise AssertionError(f"a test reached for the network: {url}")
        return real_open(req, *args, **kwargs)

    def connect(sock, address):
        if isinstance(address, tuple) and address[0] not in LOOPBACK:
            raise AssertionError(f"a test reached for the network: {address}")
        return real_connect(sock, address)

    monkeypatch.setattr(urllib.request, "urlopen", urlopen)
    monkeypatch.setattr(socket.socket, "connect", connect)


BBOX = (41.3990, 2.1500, 41.4010, 2.1530)   # about 250 x 222 m
PROJ = LocalProjection.for_bbox(BBOX)


def g(*pts):
    """Overpass `out geom` geometry from metre coordinates (x east, z south) around the bbox centre."""
    out = []
    for x, z in pts:
        lat, lon = PROJ.to_latlon(x, z)
        out.append({"lat": lat, "lon": lon})
    return out


def rect(x0, z0, x1, z1):
    return g((x0, z0), (x1, z0), (x1, z1), (x0, z1), (x0, z0))


def way(i, tags, geometry):
    return {"type": "way", "id": i, "tags": tags, "geometry": geometry}


def node(i, tags, x, z):
    lat, lon = PROJ.to_latlon(x, z)
    return {"type": "node", "id": i, "lat": lat, "lon": lon, "tags": tags}


def mini_osm() -> dict:
    return {"elements": [
        way(1, {"highway": "primary", "lanes": "4", "name": "Gran Via"}, g((-110, 0), (110, 0))),
        way(2, {"highway": "residential"}, g((0, -100), (0, 100))),
        way(3, {"highway": "footway"}, g((-50, 50), (-50, 90))),
        way(4, {"highway": "service", "service": "parking_aisle"}, g((30, 30), (60, 30))),
        way(5, {"highway": "residential", "tunnel": "yes"}, g((-80, -80), (80, -80))),
        way(6, {"highway": "steps"}, g((70, 70), (80, 80))),
        way(7, {"highway": "residential"}, g((60, -60), (400, -60))),          # leaves the bbox: clipped
        way(10, {"building": "apartments", "building:levels": "5"}, rect(10, 10, 40, 40)),
        way(11, {"building": "yes", "shop": "supermarket"}, rect(-40, 10, -10, 40)),
        way(12, {"building": "yes", "height": "25 m"}, rect(10, -40, 40, -10)),
        way(13, {"building": "shed"}, rect(80, 80, 82, 82)),                    # 4 m²: dropped
        {"type": "relation", "id": 20, "tags": {"type": "multipolygon", "building": "office"}, "members": [
            {"type": "way", "role": "outer", "geometry": g((-40, -40), (-10, -40), (-10, -10))},
            {"type": "way", "role": "outer", "geometry": g((-10, -10), (-40, -10), (-40, -40))},
        ]},
        way(30, {"leisure": "park", "name": "Plaça"}, rect(50, 50, 100, 90)),
        node(40, {"amenity": "police", "name": "Mossos"}, 20, 60),
        node(41, {"shop": "bakery", "name": "Forn"}, -20, 60),
        node(42, {"shop": "florist"}, -10, 65),                                  # 11 m from the bakery: thinned
        node(43, {"amenity": "police"}, 900, 0),                                 # outside the bbox
        way(44, {"amenity": "hospital", "name": "CAP"}, rect(-100, -90, -70, -60)),
        node(50, {"natural": "tree"}, -60, -30),
        node(51, {"amenity": "cafe", "name": "Real Cafe Name"}, 25, 42),          # 2 m south of building w10
        node(52, {"natural": "tree"}, 25, 25),                                    # inside building w10: dropped
    ]}


@pytest.fixture
def osm_file(tmp_path):
    path = tmp_path / "mini.json"
    path.write_text(json.dumps(mini_osm()))
    return path


@pytest.fixture
def built(tmp_path, osm_file):
    """A city package built from the fixture: (out_dir, result)."""
    from citygen import pipeline
    out = tmp_path / "cities" / "mini"
    result = pipeline.build(out, "mini", name="Mini", bbox=BBOX, osm_file=osm_file)
    return out, result
