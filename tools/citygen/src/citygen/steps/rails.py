"""Stage 6c: railways and tram lines (above ground), clipped to the bounds. Drawn as track beds; trams run
along streets, so their tracks are drawn on the road."""
from __future__ import annotations

from shapely.geometry import LineString

from citygen import osm
from citygen.steps.project import to_xz

KINDS = {"rail": "rail", "light_rail": "rail", "narrow_gauge": "rail", "tram": "tram"}


def run(ctx: dict) -> None:
    out = []
    for el in ctx["osm"]["elements"]:
        tags = el.get("tags", {})
        kind = KINDS.get(tags.get("railway", ""))
        if el.get("type") != "way" or kind is None or tags.get("tunnel") in ("yes", "building_passage"):
            continue
        pts = to_xz(ctx, osm.way_coords(el))
        if len(pts) < 2:
            continue
        line = LineString(pts).simplify(0.3).intersection(ctx["bounds_box"])
        parts = [line] if line.geom_type == "LineString" else list(getattr(line, "geoms", []))
        for i, part in enumerate(p for p in parts if p.geom_type == "LineString" and p.length > 2.0):
            out.append({"id": osm.element_id(el) + (f".{i}" if i else ""), "kind": kind,
                        "points": [[round(x, 2), round(z, 2)] for x, z in part.coords]})
    ctx["base"]["rails"] = out
