"""Stage 7: gameplay data. Place anchors (police, hospital, fuel, shops, ...) from OSM tags, and the
spawn point on the street nearest the centre. (Traffic and pedestrian graphs come with the traffic phase.)"""
from __future__ import annotations

import math

from shapely.geometry import LineString, Point
from shapely.ops import nearest_points

from citygen import osm
from citygen.steps.project import to_xz

SHOP_SPACING = 60.0  # metres between kept shop anchors, so a shopping street does not become 200 anchors


def anchor_type(tags: dict) -> str | None:
    amenity = tags.get("amenity")
    if amenity == "police":
        return "police"
    if amenity in ("hospital", "clinic"):
        return "hospital"
    if amenity == "fuel":
        return "fuel"
    if amenity == "marketplace":
        return "market"
    if amenity == "telephone":
        return "payphone"
    if tags.get("shop") == "car_repair":
        return "garage"
    if tags.get("leisure") == "marina" or "harbour" in tags or tags.get("man_made") == "pier" or tags.get("landuse") == "port":
        return "harbour"
    if tags.get("shop") == "toys":
        return "toyshop"
    if tags.get("shop"):
        return "shop"
    return None


def _position(el: dict) -> tuple[float, float] | None:
    if el["type"] == "node":
        return el["lat"], el["lon"]
    coords = osm.way_coords(el) if el["type"] == "way" else [c for m in el.get("members", []) for c in osm.way_coords(m)]
    if not coords:
        return None
    return sum(c[0] for c in coords) / len(coords), sum(c[1] for c in coords) / len(coords)


def anchors(ctx: dict) -> list[dict]:
    out, shops = [], []
    for el in ctx["osm"]["elements"]:
        tags = el.get("tags", {})
        t = anchor_type(tags)
        if t == "garage" and str(el["id"]).startswith("ov"):
            t = "shop"  # imported repair shops are signs only: every garage anchor is a respray shop in the game
        if t is None or (t == "shop" and el["type"] != "node"):  # toy shops may be ways, and are never thinned
            continue
        ll = _position(el)
        if ll is None:
            continue
        x, z = to_xz(ctx, [ll])[0]
        if not ctx["bounds_box"].contains(Point(x, z)):
            continue
        if t == "shop":
            if any(math.dist((x, z), s) < SHOP_SPACING for s in shops):
                continue
            shops.append((x, z))
        out.append({"id": osm.element_id(el), "type": t, "name": tags.get("name", t.capitalize()),
                    "position": [round(x, 2), round(z, 2)]})
    return out


def spawn(ctx: dict) -> dict:
    centre = ctx["bounds_box"].centroid
    best, best_d = None, math.inf
    for r in ctx["base"].get("roads", []):
        if r["kind"] not in ("street", "avenue"):
            continue
        line = LineString(r["points"])
        d = line.distance(centre)
        if d < best_d:
            best, best_d = line, d
    if best is None:
        return {"position": [round(centre.x, 2), 1.0, round(centre.y, 2)], "heading_deg": 0.0}
    p = nearest_points(best, centre)[0]
    s = best.project(p)
    a, b = best.interpolate(max(s - 1.0, 0.0)), best.interpolate(min(s + 1.0, best.length))
    # heading 0 faces -z; positive turns left (towards -x)
    heading = math.degrees(math.atan2(-(b.x - a.x), -(b.y - a.y))) if a.distance(b) > 0 else 0.0
    return {"position": [round(p.x, 2), 1.0, round(p.y, 2)], "heading_deg": round(heading, 1)}


def run(ctx: dict) -> None:
    ctx["base"]["anchors"] = anchors(ctx)
    ctx["base"]["spawn"] = spawn(ctx)
