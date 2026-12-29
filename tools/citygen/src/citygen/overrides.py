"""Hand edits on top of a generated city, kept in cities/<id>/overrides.json.

The editor and the CLI only ever change this file; `export` applies it to source/base.json. Rebuilding from
OSM therefore never loses edits. Positions are metres [x, z] like the package (the editor converts).

{
  "name": "Gràcia",                                         rename the city
  "aerial": true,                                            shapes were traced on the PNOA aerial photo (credited)
  "spawn": {"position": [x, y, z], "heading_deg": 0},       move the start
  "features": {"<id>": {"delete": true}                      any road, building, area or anchor
               "<id>": {"kind": "office", "height": 30, "width": 10, "name": "...",
                        "type": "police", "position": [x, z],
                        "points": [[x, z], ...],               a road's new shape (>= 2 points)
                        "footprint": [[x, z], ...],            a building's new outline (>= 3)
                        "polygon": [[x, z], ...],              an area's new outline (>= 3)
                        "oneway": true, "bridge": false}},     road flags  (keys that fit the feature)
  "road_scale": 1.0,                                         every road's width x this (0.5-2); a road with its own
                                                            "width" edit keeps that width
  "pois": [{"id": "p1", "type": "safehouse", "name": "Home", "position": [x, z], "price": 3000, "slots": 2}],   new points of interest
  "props": [{"id": "pr1", "type": "tree", "position": [x, z], "size": 1.0}],               street props you added
  "prop_edits": {"lamp@117.56,356.67": {"delete": true},    a generated prop, named by type and original position
                 "tree@24.23,146.29": {"position": [x, z]}},
  "ramps": [{"id": "r1", "position": [x, z], "heading_deg": 0, "length": 14, "width": 8, "height": 2.2}],
  "roads": [{"id": "rd1", "kind": "street", "width": 8, "points": [[x, z], ...], "name": "...", "oneway": true}],
  "buildings": [{"id": "bl1", "kind": "office", "height": 20, "footprint": [[x, z], ...]}],      drawn by you
  "areas": [{"id": "ar1", "kind": "park", "polygon": [[x, z], ...]}],
  "blocks": [[[x, z], ...]]                                  polygons: everything inside is removed
}

Order in `apply`: generated features are edited or deleted, blocks cut what is left, then what you drew (roads, buildings,
areas) is added, so a blocked area never removes it. Drawn and reshaped geometry is clipped to the city bounds like the
generated one; what ends up outside or too small is dropped with a warning (`apply_with_warnings`).
"""
from __future__ import annotations

import copy
import json
import re
from pathlib import Path

from shapely.geometry import LineString, Point, Polygon, box

from citygen.package import AREA_KINDS, BUILDING_KINDS, PROP_TYPES, ROAD_KINDS
from citygen.steps.buildings import MIN_AREA
from citygen.steps.props import LABELS

TYPE_RE = re.compile(r"^[a-z][a-z0-9_]*$")
COLOR_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
LAYERS = ("roads", "buildings", "areas", "anchors")
GEOMETRY_KEYS = {"points": 2, "footprint": 3, "polygon": 3}   # key -> fewest points
ADDED = {"roads": ("points", "width"), "buildings": ("footprint", "height"), "areas": ("polygon", None)}
KINDS = {"roads": ROAD_KINDS, "buildings": BUILDING_KINDS, "areas": AREA_KINDS}
AERIAL_CREDIT = "PNOA CC BY 4.0 scne.es"
MIN_AREA_SIZE = 1.0   # m²: an area or a piece of one below this is dropped (like land.py)


SIGNAL_REMOVE = 15.0  # metres: a "remove" point switches off the OSM lights this close to it


def empty() -> dict:
    return {"features": {}, "pois": [], "props": [], "prop_edits": {}, "ramps": [], "blocks": [], "roads": [], "buildings": [], "areas": [],
            "signals": {"add": [], "remove": [], "auto": []}, "crossings": {"auto": []}}


def load(path: Path) -> dict:
    ov = empty()
    if Path(path).exists():
        ov.update(json.loads(Path(path).read_text(encoding="utf-8")))
    return ov


def save(path: Path, ov: dict) -> None:
    errors = validate(ov)
    if errors:
        raise ValueError("invalid overrides:\n  " + "\n  ".join(errors))
    clean = {k: v for k, v in ov.items() if v not in ({}, [], None, "") and not (k == "road_scale" and v == 1)}
    if "signals" in clean:
        lights = {k: v for k, v in clean["signals"].items() if v}
        if lights:
            clean["signals"] = lights
        else:
            del clean["signals"]
    if "crossings" in clean and not clean["crossings"].get("auto"):
        del clean["crossings"]
    Path(path).write_text(json.dumps(clean, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def _point(p, n=2) -> bool:
    return isinstance(p, (list, tuple)) and len(p) == n and all(isinstance(v, (int, float)) for v in p)


def _points(pts, fewest: int) -> bool:
    return isinstance(pts, list) and len(pts) >= fewest and all(_point(p) for p in pts)


def _prop_fields(what: str, p: dict) -> list[str]:
    e = []
    for k in ("heading_deg", "size", "width"):
        if k in p and (isinstance(p[k], bool) or not isinstance(p[k], (int, float)) or (k != "heading_deg" and p[k] <= 0)):
            e.append(f"{what}: {k} must be a number" + ("" if k == "heading_deg" else " above 0"))
    if "color" in p and not COLOR_RE.match(str(p["color"])):
        e.append(f"{what}: color like #ff2d55")
    if "label" in p and p["label"] not in LABELS.values():  # category words only: never a business's name
        e.append(f"{what}: label must be one of the category words")
    return e


def validate(ov: dict) -> list[str]:
    e = []
    if "name" in ov and (not isinstance(ov["name"], str) or not ov["name"].strip()):
        e.append("name must be a non-empty string")
    if "aerial" in ov and not isinstance(ov["aerial"], bool):
        e.append("aerial is true or false")
    if "spawn" in ov and not _point(ov["spawn"].get("position"), 3):
        e.append("spawn.position must be [x, y, z]")
    for fid, f in ov.get("features", {}).items():
        if not isinstance(f, dict):
            e.append(f"feature {fid}: must be an object")
            continue
        if "kind" in f and f["kind"] not in ROAD_KINDS | BUILDING_KINDS | AREA_KINDS:
            e.append(f"feature {fid}: unknown kind {f['kind']!r}")
        for k in ("height", "width"):
            if k in f and (not isinstance(f[k], (int, float)) or f[k] <= 0):
                e.append(f"feature {fid}: {k} must be > 0")
        if "type" in f and not TYPE_RE.match(str(f["type"])):
            e.append(f"feature {fid}: type must be lowercase letters, digits and _")
        if "position" in f and not _point(f["position"]):
            e.append(f"feature {fid}: position must be [x, z]")
        for k, fewest in GEOMETRY_KEYS.items():
            if k in f and not _points(f[k], fewest):
                e.append(f"feature {fid}: {k} needs at least {fewest} [x, z] points")
        for k in ("oneway", "bridge"):
            if k in f and not isinstance(f[k], bool):
                e.append(f"feature {fid}: {k} is true or false")
    if "road_scale" in ov:
        rs = ov["road_scale"]
        if isinstance(rs, bool) or not isinstance(rs, (int, float)) or not 0.5 <= rs <= 2.0:
            e.append("road_scale must be a number from 0.5 to 2")
    sig = ov.get("signals", {})
    if not isinstance(sig, dict) or set(sig) - {"add", "remove", "auto"}:
        e.append("signals is an object with add, remove and auto lists of [x, z] points")
    else:
        for key, pts in sig.items():
            if not isinstance(pts, list) or not all(_point(p) for p in pts):
                e.append(f"signals.{key} must be a list of [x, z] points")
    cw = ov.get("crossings", {})
    if not isinstance(cw, dict) or set(cw) - {"auto"} or not isinstance(cw.get("auto", []), list):
        e.append("crossings is an object with an auto list of crossing props")
    else:
        for i, p in enumerate(cw.get("auto", [])):
            if not isinstance(p, dict) or p.get("type") != "crossing" or not _point(p.get("position")):
                e.append(f"crossings.auto[{i}]: needs type crossing and a position [x, z]")
            else:
                e += _prop_fields(f"crossings.auto[{i}]", p)
    ids = set()
    for p in ov.get("pois", []):
        if not p.get("id") or p["id"] in ids:
            e.append(f"poi {p.get('id')!r}: needs a unique id")
        ids.add(p.get("id"))
        if not TYPE_RE.match(str(p.get("type", ""))):
            e.append(f"poi {p.get('id')}: type must be lowercase letters, digits and _")
        if not _point(p.get("position")):
            e.append(f"poi {p.get('id')}: position must be [x, z]")
        for key in ("price", "slots"):
            if key in p and (isinstance(p[key], bool) or not isinstance(p[key], int) or p[key] < 0):
                e.append(f"poi {p.get('id')}: {key} must be a whole number, 0 or more")
    for p in ov.get("props", []):
        if not p.get("id") or p["id"] in ids:
            e.append(f"prop {p.get('id')!r}: needs a unique id")
        ids.add(p.get("id"))
        if p.get("type") not in PROP_TYPES:
            e.append(f"prop {p.get('id')}: unknown type {p.get('type')!r}")
        if not _point(p.get("position")):
            e.append(f"prop {p.get('id')}: position must be [x, z]")
        e += _prop_fields(f"prop {p.get('id')}", p)
    for key, edit in ov.get("prop_edits", {}).items():
        if not isinstance(edit, dict) or key.split("@")[0] not in PROP_TYPES:
            e.append(f"prop edit {key}: an object for a <type>@x,z prop")
            continue
        if "position" in edit and not _point(edit["position"]):
            e.append(f"prop edit {key}: position must be [x, z]")
        e += _prop_fields(f"prop edit {key}", edit)
    for r in ov.get("ramps", []):
        if not _point(r.get("position")) or any(not isinstance(r.get(k), (int, float)) or r[k] <= 0 for k in ("length", "width", "height")):
            e.append(f"ramp {r.get('id')!r}: needs position, length, width and height")
    for layer, (geom, size) in ADDED.items():
        for item in ov.get(layer, []):
            what = f"{layer[:-1]} {item.get('id')!r}" if isinstance(item, dict) else f"{layer[:-1]} {item!r}"
            if not isinstance(item, dict):
                e.append(f"{what}: must be an object")
                continue
            if not item.get("id") or item["id"] in ids:
                e.append(f"{what}: needs a unique id")
            ids.add(item.get("id"))
            if item.get("kind") not in KINDS[layer]:
                e.append(f"{what}: unknown kind {item.get('kind')!r}")
            if not _points(item.get(geom), GEOMETRY_KEYS[geom]):
                e.append(f"{what}: {geom} needs at least {GEOMETRY_KEYS[geom]} [x, z] points")
            if size and (isinstance(item.get(size), bool) or not isinstance(item.get(size), (int, float)) or item[size] <= 0):
                e.append(f"{what}: {size} must be > 0")
            for k in ("oneway", "bridge"):
                if k in item and not isinstance(item[k], bool):
                    e.append(f"{what}: {k} is true or false")
            if "name" in item and not isinstance(item["name"], str):
                e.append(f"{what}: name must be text")
    for i, b in enumerate(ov.get("blocks", [])):
        if not isinstance(b, list) or len(b) < 3 or not all(_point(p) for p in b):
            e.append(f"block {i}: needs at least 3 [x, z] points")
    return e


def _geometry(layer: str, f: dict):
    if layer == "roads":
        return LineString(f["points"])
    if layer == "buildings":
        return Polygon(f["footprint"])
    if layer == "areas":
        return Polygon(f["polygon"])
    return Point(f["position"])


def _rounded(coords) -> list[list[float]]:
    return [[round(x, 2), round(z, 2)] for x, z in coords]


def _bounds_box(city: dict):
    b = city.get("bounds")
    if not b:
        return None
    (x0, z0), (x1, z1) = b["min"], b["max"]
    return box(x0, z0, x1, z1)


def _line_parts(points, bounds) -> list[list[list[float]]]:
    """A road's pieces inside the bounds (longer than 1 m), like the base roads step."""
    line = LineString(points)
    if bounds is not None:
        line = line.intersection(bounds)
    parts = [line] if line.geom_type == "LineString" else list(getattr(line, "geoms", []))
    return [_rounded(p.coords) for p in parts if p.geom_type == "LineString" and p.length > 1.0]


def _polygon_parts(ring, bounds) -> list[list[list[float]]]:
    """An area's pieces inside the bounds (over 1 m²), like the base land step."""
    poly = Polygon(ring)
    if not poly.is_valid:
        poly = poly.buffer(0)
    if bounds is not None:
        poly = poly.intersection(bounds)
    parts = [poly] if poly.geom_type == "Polygon" else list(getattr(poly, "geoms", []))
    return [_rounded(list(p.exterior.coords)[:-1]) for p in parts if p.geom_type == "Polygon" and p.area > MIN_AREA_SIZE]


def _building_outline(ring, bounds) -> list[list[float]] | None:
    """A building's outline, repaired if it crosses itself; None if too small or its centre is outside (as in the base step)."""
    poly = Polygon(ring)
    if not poly.is_valid:
        poly = poly.buffer(0)
    if poly.geom_type != "Polygon" or poly.area < MIN_AREA:
        return None
    if bounds is not None and not bounds.contains(poly.centroid):
        return None
    return _rounded(ring if Polygon(ring).is_valid else list(poly.exterior.coords)[:-1])


def _reshaped(layer: str, f: dict, bounds, warnings: list[str]) -> list[dict]:
    """The feature after a geometry edit, clipped to the bounds: a road or area may come out in pieces (ids `x~1`...)."""
    what = f"{layer[:-1]} {f['id']}"
    if layer == "roads":
        parts = _line_parts(f["points"], bounds)
        key = "points"
    elif layer == "areas":
        parts = _polygon_parts(f["polygon"], bounds)
        key = "polygon"
    else:
        outline = _building_outline(f["footprint"], bounds)
        parts, key = ([outline] if outline else []), "footprint"
    if not parts:
        warnings.append(f"{what}: nothing of it is left inside the city (or it is too small), so it was dropped")
    return [{**f, "id": f["id"] if i == 0 else f"{f['id']}~{i}", key: part} for i, part in enumerate(parts)]


def apply_with_warnings(base: dict, ov: dict) -> tuple[dict, list[str]]:
    """base.json + overrides -> (the city the package is written from, warnings). `base` is not modified."""
    warnings: list[str] = []
    city = copy.deepcopy(base)
    bounds = _bounds_box(city)
    if ov.get("name"):
        city["name"] = ov["name"]
    if ov.get("aerial"):
        city["attribution"] = " · ".join(filter(None, [city.get("attribution"), AERIAL_CREDIT]))
    if ov.get("spawn"):
        city["spawn"] = copy.deepcopy(ov["spawn"])
    city["anchors"] = city.get("anchors", []) + [copy.deepcopy(p) for p in ov.get("pois", [])]
    city["ramps"] = city.get("ramps", []) + [copy.deepcopy(r) for r in ov.get("ramps", [])]

    sig = ov.get("signals", {})
    if sig:
        gone = [Point(p) for p in sig.get("remove", [])]
        kept = [p for p in city.get("signals", []) if not any(Point(p).distance(g) <= SIGNAL_REMOVE for g in gone)]
        city["signals"] = kept + [list(p) for p in sig.get("add", []) + sig.get("auto", [])]

    features = ov.get("features", {})
    scale = float(ov.get("road_scale", 1.0))
    for layer in LAYERS:
        kept = []
        for f in city.get(layer, []):
            edit = features.get(f.get("id"), {})
            if edit.get("delete"):
                continue
            for key in ("kind", "height", "width", "name", "type", "position", *GEOMETRY_KEYS):
                if key in edit:
                    f[key] = copy.deepcopy(edit[key])
            for flag in ("oneway", "bridge"):
                if layer == "roads" and flag in edit:
                    if edit[flag]:
                        f[flag] = True
                    else:
                        f.pop(flag, None)
            if layer == "roads" and scale != 1.0 and "width" not in edit:
                f["width"] = round(f["width"] * scale, 1)
            if layer in ADDED and any(k in edit for k in GEOMETRY_KEYS):
                kept.extend(_reshaped(layer, f, bounds, warnings))
            else:
                kept.append(f)
        city[layer] = kept

    blocks = [Polygon(b).buffer(0) for b in ov.get("blocks", [])]
    for block in blocks:
        for layer in ("buildings", "anchors"):
            city[layer] = [f for f in city[layer] if not block.contains(_geometry(layer, f).centroid)]
        city["ramps"] = [r for r in city["ramps"] if not block.contains(Point(r["position"]))]
        city["props"] = [p for p in city.get("props", []) if not block.contains(Point(p["position"]))]
        rails = []
        for r in city.get("rails", []):
            rest = LineString(r["points"]).difference(block)
            parts = [rest] if rest.geom_type == "LineString" else list(getattr(rest, "geoms", []))
            for part in (p for p in parts if p.geom_type == "LineString" and p.length > 1.0):
                rails.append({**r, "points": [[round(x, 2), round(z, 2)] for x, z in part.coords]})
        city["rails"] = rails
        roads = []
        for r in city["roads"]:
            rest = LineString(r["points"]).difference(block)
            parts = [rest] if rest.geom_type == "LineString" else list(getattr(rest, "geoms", []))
            for i, part in enumerate(p for p in parts if p.geom_type == "LineString" and p.length > 1.0):
                roads.append({**r, "id": r["id"] if i == 0 else f"{r['id']}~{i}",
                              "points": [[round(x, 2), round(z, 2)] for x, z in part.coords]})
        city["roads"] = roads
        areas = []
        for a in city["areas"]:
            rest = Polygon(a["polygon"]).buffer(0).difference(block)
            parts = [rest] if rest.geom_type == "Polygon" else list(getattr(rest, "geoms", []))
            for i, part in enumerate(p for p in parts if p.geom_type == "Polygon" and p.area > 1.0):
                areas.append({**a, "id": a["id"] if i == 0 else f"{a['id']}~{i}",
                              "polygon": [[round(x, 2), round(z, 2)] for x, z in list(part.exterior.coords)[:-1]]})
        city["areas"] = areas

    # what you drew comes last, so a blocked area never removes it
    for layer in ADDED:
        for item in ov.get(layer, []):
            city.setdefault(layer, []).extend(_reshaped(layer, copy.deepcopy(item), bounds, warnings))
    return city, warnings


def apply(base: dict, ov: dict) -> dict:
    """`apply_with_warnings` without the warnings."""
    return apply_with_warnings(base, ov)[0]


def next_id(ov: dict, prefix: str) -> str:
    """An id not used by any point of interest, prop, ramp or drawn road, building or area."""
    used = {x.get("id") for key in ("pois", "props", "ramps", "roads", "buildings", "areas") for x in ov.get(key, [])}
    n = 1
    while f"{prefix}{n}" in used:
        n += 1
    return f"{prefix}{n}"
