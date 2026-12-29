"""Reading OSM extract files (.osm.pbf, .osm, .osm.bz2) such as Geofabrik's, cut to a bounding box, into
the same element list Overpass returns (ways with "geometry", relations with member geometries), so every
later stage works the same. Uses pyosmium (two passes: collect way geometries, then relation members)."""
from __future__ import annotations

from pathlib import Path

import osmium

KEEP_NODE_TAGS = ("amenity", "shop", "natural", "highway", "harbour", "leisure")


def _in(bbox, lat, lon) -> bool:
    s, w, n, e = bbox
    return s <= lat <= n and w <= lon <= e


class _Ways(osmium.SimpleHandler):
    def __init__(self, bbox):
        super().__init__()
        self.bbox = bbox
        self.nodes: list[dict] = []
        self.ways: list[dict] = []
        self.geom: dict[int, list] = {}

    def node(self, n):
        if not n.location.valid() or not _in(self.bbox, n.location.lat, n.location.lon):
            return
        tags = {t.k: t.v for t in n.tags}
        if any(k in tags for k in KEEP_NODE_TAGS):
            self.nodes.append({"type": "node", "id": n.id, "lat": n.location.lat, "lon": n.location.lon, "tags": tags})

    def way(self, w):
        pts = []
        for nd in w.nodes:
            if nd.location.valid():
                pts.append({"lat": nd.location.lat, "lon": nd.location.lon})
        if not pts or not any(_in(self.bbox, p["lat"], p["lon"]) for p in pts):
            return
        self.geom[w.id] = pts
        tags = {t.k: t.v for t in w.tags}
        if tags:
            self.ways.append({"type": "way", "id": w.id, "tags": tags, "nodes": [nd.ref for nd in w.nodes], "geometry": pts})


class _Relations(osmium.SimpleHandler):
    def __init__(self, geom: dict):
        super().__init__()
        self.geom = geom
        self.relations: list[dict] = []

    def relation(self, r):
        tags = {t.k: t.v for t in r.tags}
        if tags.get("type") != "multipolygon":
            return
        members = [{"type": "way", "ref": m.ref, "role": m.role, "geometry": self.geom[m.ref]}
                   for m in r.members if m.type == "w" and m.ref in self.geom]
        if members:
            self.relations.append({"type": "relation", "id": r.id, "tags": tags, "members": members})


def load(path: Path, bbox: tuple[float, float, float, float]) -> dict:
    ways = _Ways(bbox)
    ways.apply_file(str(path), locations=True)
    rels = _Relations(ways.geom)
    rels.apply_file(str(path))
    return {"elements": ways.nodes + ways.ways + rels.relations}
