"""Stage 6: land areas: parks, water and plazas, clipped to the bounds."""
from __future__ import annotations

from shapely.geometry import Polygon

from citygen import osm
from citygen.steps.project import to_xz


def area_kind(tags: dict) -> str | None:
    if tags.get("leisure") in ("park", "garden", "playground", "pitch") or \
            tags.get("landuse") in ("grass", "recreation_ground", "village_green", "meadow"):
        return "park"
    if tags.get("natural") == "water" or tags.get("waterway") == "riverbank" or \
            tags.get("landuse") in ("reservoir", "basin"):
        return "water"
    if tags.get("place") == "square" or (tags.get("highway") == "pedestrian" and tags.get("area") == "yes"):
        return "plaza"
    return None


def run(ctx: dict) -> None:
    out = []
    for el in ctx["osm"]["elements"]:
        tags = el.get("tags", {})
        k = area_kind(tags)
        if k is None or "building" in tags or el["type"] not in ("way", "relation"):
            continue
        rings = [osm.way_coords(el)] if el["type"] == "way" else osm.assemble_rings(el.get("members", []))
        for ring in rings:
            if len(ring) < 4 or ring[0] != ring[-1]:
                continue
            poly = Polygon(to_xz(ctx, ring))
            if not poly.is_valid:
                poly = poly.buffer(0)
            clipped = poly.intersection(ctx["bounds_box"])
            parts = [clipped] if clipped.geom_type == "Polygon" else list(getattr(clipped, "geoms", []))
            for i, part in enumerate(p for p in parts if p.geom_type == "Polygon" and p.area > 20.0):
                coords = list(part.simplify(0.3).exterior.coords)[:-1]
                if len(coords) < 3:
                    continue
                a = {"id": osm.element_id(el) + (f".{i}" if i else ""), "kind": k,
                     "polygon": [[round(x, 2), round(z, 2)] for x, z in coords]}
                if tags.get("name"):
                    a["name"] = tags["name"]
                out.append(a)
    ctx["base"]["areas"] = out
