"""Stage 4: roads. OSM highway types map to game road kinds; widths come from
`width` or `lanes`, else a default per kind. Tunnels, areas, steps and parking aisles are left out."""
from __future__ import annotations

import re

from shapely.geometry import LineString

from citygen import osm
from citygen.steps.project import to_xz

KIND = {
    "motorway": "highway", "trunk": "highway", "motorway_link": "highway", "trunk_link": "highway",
    "primary": "avenue", "secondary": "avenue", "primary_link": "avenue", "secondary_link": "avenue",
    "tertiary": "street", "tertiary_link": "street", "residential": "street", "unclassified": "street",
    "service": "alley", "living_street": "alley", "track": "alley",
    "pedestrian": "path", "footway": "path", "cycleway": "path", "path": "path",
}
DEFAULT_WIDTH = {"highway": 16.0, "avenue": 12.0, "street": 8.0, "alley": 4.5, "path": 3.0}
MIN_WIDTH = {"highway": 10.0, "avenue": 7.0, "street": 5.0, "alley": 3.0, "path": 2.0}
LANE_WIDTH = 3.2
SKIP_SERVICE = {"parking_aisle", "drive-through", "emergency_access"}


def _number(value) -> float | None:
    m = re.match(r"\s*([0-9]+(?:\.[0-9]+)?)", str(value or ""))
    return float(m.group(1)) if m else None


def classify(tags: dict) -> str | None:
    """The game road kind for a way's tags, or None when it is not a drivable/walkable road for the game."""
    kind = KIND.get(tags.get("highway", ""))
    if kind is None:
        return None
    if tags.get("area") == "yes" or tags.get("tunnel") in ("yes", "building_passage", "culvert"):
        return None
    if tags.get("highway") == "service" and tags.get("service") in SKIP_SERVICE:
        return None
    return kind


def width(kind: str, tags: dict) -> float:
    w = _number(tags.get("width"))
    if w is None:
        lanes = _number(tags.get("lanes"))
        if lanes and kind != "path":
            w = lanes * LANE_WIDTH + 1.0
    if w is None:
        w = DEFAULT_WIDTH[kind]
    return round(max(w, MIN_WIDTH[kind]), 1)


def run(ctx: dict) -> None:
    roads = []
    for el in ctx["osm"]["elements"]:
        if el.get("type") != "way":
            continue
        tags = el.get("tags", {})
        kind = classify(tags)
        if kind is None:
            continue
        pts = to_xz(ctx, osm.way_coords(el))
        if len(pts) < 2:
            continue
        oneway = tags.get("oneway") in ("yes", "1", "true", "-1") or tags.get("junction") == "roundabout"
        if tags.get("oneway") == "-1":
            pts.reverse()  # drawn against the traffic: store it in the driving direction
        line = LineString(pts).simplify(0.3).intersection(ctx["bounds_box"])
        parts = [line] if line.geom_type == "LineString" else list(getattr(line, "geoms", []))
        for i, part in enumerate(p for p in parts if p.geom_type == "LineString" and p.length > 1.0):
            road = {"id": osm.element_id(el) + (f".{i}" if i else ""), "kind": kind, "width": width(kind, tags),
                    "points": [[round(x, 2), round(z, 2)] for x, z in part.coords]}
            if tags.get("name"):
                road["name"] = tags["name"]
            if oneway:
                road["oneway"] = True
            if tags.get("bridge") in ("yes", "viaduct"):
                road["bridge"] = True
            roads.append(road)
    ctx["base"]["roads"] = roads
