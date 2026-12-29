"""Stage 6b: street props for the comic look, all rule-based so every city gets them:

    tree    OSM natural=tree nodes, plus seeded scatter in parks (never inside a building)
    lamp    every LAMP_SPACING metres along streets and avenues, alternating sides, clear of junctions
    awning  each shop/cafe/bar node, snapped to the nearest building wall and facing the street; its sign
            shows a category word (BAKERY, BAR...), never the business's real name
    lantern along pedestrian streets and living streets with shops nearby
    crossing zebra stripes at OSM crossings and traffic signals, across the road

It also keeps the traffic signal points (base "signals") for the road graph: traffic lights stand there.

`regenerate` re-derives the lamps and park trees for the city *after* the user's edits (overrides.json), so a street
you drew has lamps, a park you drew has trees, a moved or deleted road leaves none behind and nothing stands inside a
building you drew.

The game draws each kind as one MultiMesh per chunk (core/city/prop_builder.gd).
"""
from __future__ import annotations

import math
import random
import zlib

from shapely.geometry import LineString, Point, Polygon, box
from shapely.strtree import STRtree

from citygen import osm
from citygen.steps.project import to_xz

PARK_AREA_PER_TREE = 120.0  # m²
TREE_SPACING = 3.0
LAMP_SPACING = 35.0
JUNCTION_CLEARANCE = 10.0
AWNING_SNAP = 15.0
AWNING_COLORS = ["#ff2d55", "#2ec4b6", "#ffd400", "#8f5cff", "#1e90ff", "#ff7a3d"]
LANTERN_SPACING = 30.0
LANTERN_SHOPS = 30.0  # metres: a lantern street needs a shop this close
LANTERN_COLORS = ["#ff2d55", "#ffd400", "#ff7a3d"]
CROSSING_SNAP = 8.0
DRIVABLE = ("highway", "avenue", "street", "alley")

LABELS = {
    "bakery": "BAKERY", "pastry": "BAKERY", "butcher": "BUTCHER", "greengrocer": "FRUIT", "supermarket": "MARKET",
    "convenience": "24H SHOP", "clothes": "FASHION", "shoes": "SHOES", "hairdresser": "HAIR", "beauty": "BEAUTY",
    "florist": "FLOWERS", "books": "BOOKS", "optician": "OPTICS", "pharmacy": "PHARMACY", "chemist": "PHARMACY",
    "jewelry": "JEWELS", "electronics": "ELECTRO", "mobile_phone": "PHONES", "hardware": "TOOLS", "car_repair": "GARAGE",
    "bicycle": "BIKES", "wine": "WINE", "alcohol": "LIQUOR", "tobacco": "TOBACCO", "kiosk": "KIOSK", "laundry": "LAUNDRY",
    "dry_cleaning": "LAUNDRY", "pet": "PETS", "toys": "TOYS", "gift": "GIFTS", "furniture": "FURNITURE",
    "cafe": "CAFE", "bar": "BAR", "pub": "BAR", "restaurant": "FOOD", "fast_food": "FAST FOOD", "ice_cream": "ICE CREAM",
}


def label(tags: dict) -> str:
    key = tags.get("shop") or tags.get("amenity") or ""
    return LABELS.get(key, "SHOP" if tags.get("shop") else "")


def _trees(ctx: dict, buildings: STRtree, footprints: list, rng: random.Random) -> list[dict]:
    out = []
    taken: list[tuple[float, float]] = []

    def free(x: float, z: float) -> bool:
        p = Point(x, z)
        if any(footprints[i].contains(p) for i in buildings.query(p)):
            return False
        return all((x - a) ** 2 + (z - b) ** 2 >= TREE_SPACING ** 2 for a, b in taken[-400:])

    for el in ctx["osm"]["elements"]:
        if el.get("type") == "node" and el.get("tags", {}).get("natural") == "tree":
            x, z = to_xz(ctx, [(el["lat"], el["lon"])])[0]
            if ctx["bounds_box"].contains(Point(x, z)) and free(x, z):
                taken.append((x, z))
                out.append({"type": "tree", "position": [round(x, 2), round(z, 2)], "size": round(rng.uniform(0.8, 1.2), 2)})
    for area in ctx["base"].get("areas", []):
        if area["kind"] != "park":
            continue
        out += _scatter_park(Polygon(area["polygon"]), rng, free, taken)
    return out


def _scatter_park(poly: Polygon, rng: random.Random, free, taken: list) -> list[dict]:
    """Trees on the grass of one park: about one per PARK_AREA_PER_TREE m², clear of buildings and of each other."""
    out = []
    wanted = int(poly.area / PARK_AREA_PER_TREE)
    x0, z0, x1, z1 = poly.bounds
    for _ in range(wanted * 4):
        if wanted <= 0:
            break
        x, z = rng.uniform(x0, x1), rng.uniform(z0, z1)
        if poly.buffer(-1.5).contains(Point(x, z)) and free(x, z):
            taken.append((x, z))
            out.append({"type": "tree", "position": [round(x, 2), round(z, 2)], "size": round(rng.uniform(0.8, 1.3), 2)})
            wanted -= 1
    return out


def _lamps(ctx: dict, buildings: STRtree, footprints: list) -> list[dict]:
    roads = [r for r in ctx["base"].get("roads", []) if r["kind"] in ("street", "avenue")]
    ends = [Point(p) for r in ctx["base"].get("roads", []) for p in (r["points"][0], r["points"][-1])]
    end_tree = STRtree(ends) if ends else None
    out = []
    for r in roads:
        line = LineString(r["points"])
        offset = r["width"] / 2.0 + 1.0
        side = 1
        s = LAMP_SPACING / 2.0
        while s < line.length:
            a, b = line.interpolate(max(s - 0.5, 0.0)), line.interpolate(min(s + 0.5, line.length))
            dx, dz = b.x - a.x, b.y - a.y
            n = math.hypot(dx, dz) or 1.0
            nx, nz = -dz / n * side, dx / n * side  # perpendicular, alternating sides
            p = Point(a.x + dx / 2 + nx * offset, a.y + dz / 2 + nz * offset)
            near_junction = end_tree is not None and any(ends[i].distance(p) < JUNCTION_CLEARANCE for i in end_tree.query(p.buffer(JUNCTION_CLEARANCE)))
            in_building = any(footprints[i].contains(p) for i in buildings.query(p))
            if not near_junction and not in_building and ctx["bounds_box"].contains(p):
                # The lamp's arm reaches over the road: heading points from the lamp to the road.
                heading = math.degrees(math.atan2(nx, nz))
                out.append({"type": "lamp", "position": [round(p.x, 2), round(p.y, 2)], "heading_deg": round(heading, 1)})
            side = -side
            s += LAMP_SPACING
    return out


def _awnings(ctx: dict, buildings: STRtree, footprints: list) -> list[dict]:
    out = []
    for el in ctx["osm"]["elements"]:
        tags = el.get("tags", {})
        if el.get("type") != "node" or not label(tags):
            continue
        x, z = to_xz(ctx, [(el["lat"], el["lon"])])[0]
        p = Point(x, z)
        if not ctx["bounds_box"].contains(p):
            continue
        best, best_d = None, AWNING_SNAP
        for i in buildings.query(p.buffer(AWNING_SNAP)):
            ring = footprints[i].exterior
            d = ring.distance(p)
            if d < best_d:
                best, best_d = i, d
        if best is None:
            continue
        poly = footprints[best]
        ring = poly.exterior
        s = ring.project(p)
        q = ring.interpolate(s)
        a, b = ring.interpolate(max(s - 0.5, 0.0)), ring.interpolate(min(s + 0.5, ring.length))
        dx, dz = b.x - a.x, b.y - a.y
        n = math.hypot(dx, dz) or 1.0
        nx, nz = -dz / n, dx / n
        if poly.contains(Point(q.x + nx * 0.5, q.y + nz * 0.5)):
            nx, nz = -nx, -nz  # point out of the building
        h = zlib.crc32(osm.element_id(el).encode())
        out.append({"type": "awning", "position": [round(q.x + nx * 0.05, 2), round(q.y + nz * 0.05, 2)],
                    "heading_deg": round(math.degrees(math.atan2(-nx, -nz)), 1),
                    "width": round(3.0 + (h % 3), 1), "label": label(tags), "color": AWNING_COLORS[h % len(AWNING_COLORS)]})
    return out


def _shop_points(ctx: dict) -> list[Point]:
    pts = []
    for el in ctx["osm"]["elements"]:
        if el.get("type") == "node" and label(el.get("tags", {})):
            pts.append(Point(to_xz(ctx, [(el["lat"], el["lon"])])[0]))
    return pts


def _lanterns(ctx: dict, buildings: STRtree, footprints: list) -> list[dict]:
    shops = _shop_points(ctx)
    shop_tree = STRtree(shops) if shops else None
    out = []
    for r in ctx["base"].get("roads", []):
        # Named pedestrian streets and living streets; unnamed paths are mostly mapped sidewalks.
        if r["kind"] not in ("path", "alley") or r["width"] < 3.0 or not r.get("name"):
            continue
        line = LineString(r["points"])
        s = LANTERN_SPACING / 2.0
        n = 0
        while s < line.length:
            p = line.interpolate(s)
            near_shop = shop_tree is not None and len(shop_tree.query(p.buffer(LANTERN_SHOPS))) > 0
            if near_shop and not any(footprints[i].contains(p) for i in buildings.query(p)) and ctx["bounds_box"].contains(p):
                a, b = line.interpolate(max(s - 0.5, 0.0)), line.interpolate(min(s + 0.5, line.length))
                heading = math.degrees(math.atan2(-(b.x - a.x), -(b.y - a.y)))
                out.append({"type": "lantern", "position": [round(p.x, 2), round(p.y, 2)], "heading_deg": round(heading, 1),
                            "width": round(r["width"], 1), "color": LANTERN_COLORS[n % len(LANTERN_COLORS)]})
                n += 1
            s += LANTERN_SPACING
    return out


def _crossings(ctx: dict) -> tuple[list[dict], list[list[float]]]:
    """Zebra crossings at OSM crossing and signal nodes (snapped onto the road), and the signal points."""
    roads = [r for r in ctx["base"].get("roads", []) if r["kind"] in DRIVABLE]
    lines = [LineString(r["points"]) for r in roads]
    tree = STRtree(lines) if lines else None
    out, signals = [], []
    for el in ctx["osm"]["elements"]:
        hw = el.get("tags", {}).get("highway")
        if el.get("type") != "node" or hw not in ("crossing", "traffic_signals") or tree is None:
            continue
        p = Point(to_xz(ctx, [(el["lat"], el["lon"])])[0])
        if not ctx["bounds_box"].contains(p):
            continue
        if hw == "traffic_signals":
            signals.append([round(p.x, 2), round(p.y, 2)])
        cand = [i for i in tree.query(p.buffer(CROSSING_SNAP))]
        if not cand:
            continue
        i = min(cand, key=lambda k: lines[k].distance(p))
        line = lines[i]
        s = line.project(p)
        q = line.interpolate(s)
        a, b = line.interpolate(max(s - 0.5, 0.0)), line.interpolate(min(s + 0.5, line.length))
        heading = math.degrees(math.atan2(-(b.x - a.x), -(b.y - a.y)))
        out.append({"type": "crossing", "position": [round(q.x, 2), round(q.y, 2)], "heading_deg": round(heading, 1),
                    "width": roads[i]["width"]})
    return out, signals


def generate(ctx: dict, seed: int = 7) -> list[dict]:
    footprints = [Polygon(b["footprint"]) for b in ctx["base"].get("buildings", [])]
    tree = STRtree(footprints)
    rng = random.Random(seed)
    crossings, signals = _crossings(ctx)
    ctx["base"]["signals"] = signals
    return (_trees(ctx, tree, footprints, rng) + _lamps(ctx, tree, footprints) + _awnings(ctx, tree, footprints)
            + _lanterns(ctx, tree, footprints) + crossings)


def _base_id(feature_id) -> str:
    return str(feature_id).split("~")[0]  # a feature cut into pieces keeps its id plus ~n


def regenerate(city: dict, base: dict, ov: dict) -> None:
    """Brings the props of `city` (base + overrides, changed in place) in line with the user's edits. Nothing happens when
    the overrides touch no road, building or park. Lamps are re-derived for the whole city (deterministic, so untouched
    streets get the same lamps); trees only change in parks that are new, reshaped or deleted."""
    features = ov.get("features", {})
    ids = {layer: {f["id"] for f in base.get(layer, []) if "id" in f} for layer in ("roads", "buildings", "areas")}

    def edited(layer: str, *keys: str) -> set[str]:
        return {i for i, e in features.items() if i in ids[layer] and any(k in e for k in keys)}

    drawn = {layer: {i["id"] for i in ov.get(layer, [])} for layer in ("roads", "buildings", "areas")}
    road_edits = edited("roads", "delete", "points", "kind", "width")
    building_edits = edited("buildings", "delete", "footprint")
    park_edits = edited("areas", "delete", "polygon", "kind")
    lamps_dirty = bool(drawn["roads"] or drawn["buildings"] or road_edits or building_edits or ov.get("road_scale", 1) != 1)
    if not (lamps_dirty or drawn["areas"] or park_edits):
        return
    (x0, z0), (x1, z1) = city["bounds"]["min"], city["bounds"]["max"]
    bounds = box(x0, z0, x1, z1)
    props = list(city.get("props", []))

    # trees of parks that changed or went away
    old_parks = [Polygon(a["polygon"]).buffer(0) for a in base.get("areas", []) if a["id"] in park_edits and a["kind"] == "park"]
    props = [p for p in props if not (p["type"] == "tree" and any(o.contains(Point(p["position"])) for o in old_parks))]

    # nothing stands inside a building or on a road you drew or reshaped
    fresh_b = drawn["buildings"] | {i for i in building_edits if "footprint" in features[i]}
    fresh_r = drawn["roads"] | {i for i in road_edits if any(k in features[i] for k in ("points", "width", "kind"))}
    covered = [Polygon(b["footprint"]).buffer(0) for b in city.get("buildings", []) if _base_id(b["id"]) in fresh_b]
    covered += [LineString(r["points"]).buffer(r["width"] / 2.0) for r in city.get("roads", []) if _base_id(r["id"]) in fresh_r]
    props = [p for p in props if not any(c.contains(Point(p["position"])) for c in covered)]

    footprints = [Polygon(b["footprint"]).buffer(0) for b in city.get("buildings", [])]
    tree = STRtree(footprints)
    if lamps_dirty:
        props = [p for p in props if p["type"] != "lamp"] + _lamps({"base": city, "bounds_box": bounds}, tree, footprints)

    taken = [tuple(p["position"]) for p in props if p["type"] == "tree"]

    def free(x: float, z: float) -> bool:
        pt = Point(x, z)
        if any(footprints[i].contains(pt) for i in tree.query(pt)):
            return False
        return all((x - a) ** 2 + (z - b) ** 2 >= TREE_SPACING ** 2 for a, b in taken[-400:])

    fresh_parks = drawn["areas"] | {i for i in park_edits if "delete" not in features[i]}
    for area in city.get("areas", []):
        if area["kind"] == "park" and _base_id(area["id"]) in fresh_parks:
            rng = random.Random(zlib.crc32(_base_id(area["id"]).encode()))  # same park, same trees, run after run
            props += _scatter_park(Polygon(area["polygon"]).buffer(0), rng, free, taken)
    city["props"] = props


PROP_FIELDS = ("position", "heading_deg", "size", "width", "color", "label")  # what a hand edit may change


def prop_key(p: dict) -> str:
    """What names a generated prop in overrides.json: its type and where it was generated."""
    return f"{p['type']}@{p['position'][0]:.2f},{p['position'][1]:.2f}"


def apply_edits(city: dict, ov: dict) -> list[str]:
    """Your prop edits, after `regenerate` (lamps move with their roads): `prop_edits` changes or deletes generated
    props, `props` adds new ones. Every prop of `city` gets an `id` for the editor. Returns warnings."""
    edits = dict(ov.get("prop_edits", {}))
    out = []
    for p in list(city.get("props", [])) + [dict(c) for c in ov.get("crossings", {}).get("auto", [])]:
        key = prop_key(p)
        edit = edits.pop(key, {})
        if not edit.get("delete"):
            out.append({**p, **{k: edit[k] for k in PROP_FIELDS if k in edit}, "id": key})
    city["props"] = out + [dict(p) for p in ov.get("props", [])]
    return [f"prop edit {key}: no such prop any more" for key in edits]


def run(ctx: dict) -> None:
    ctx["base"]["props"] = generate(ctx)
