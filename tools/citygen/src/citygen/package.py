"""The city package format, version 1 (documented in cities/format.md, read by core/city/city_package.gd).

A package is a folder:
    city.json           manifest: id, name, bounds, chunk list, spawn, place anchors, attribution
    chunks/<id>.json    roads, buildings, ramps and areas of one chunk

Coordinates are metres in a local projection: [x, z], x east, z south (Godot's -z is north), y up.
Headings are degrees, 0 = facing north (-z), positive turns left (counter-clockwise seen from above).
"""
from __future__ import annotations

import json
import re
from pathlib import Path

FORMAT = 1
ROAD_KINDS = {"highway", "avenue", "street", "alley", "path"}
BUILDING_KINDS = {"residential", "commercial", "office", "industrial", "civic"}
AREA_KINDS = {"park", "water", "plaza"}
PROP_TYPES = {"tree", "lamp", "awning", "lantern", "crossing"}
RAIL_KINDS = {"rail", "tram"}
CITY_ID_RE = re.compile(r"^[a-z0-9][a-z0-9_-]*$")  # a city package folder name
# Anchor types missions know about; any other lowercase identifier is allowed for your own points of interest.
ANCHOR_TYPES = {"police", "hospital", "fuel", "shop", "market", "harbour", "garage", "respray", "payphone", "safehouse", "dealer",
                "toyshop", "fire_station", "bar", "butcher", "farm"}
TYPE_RE = re.compile(r"^[a-z][a-z0-9_]*$")


def _is_point(p) -> bool:
    return isinstance(p, (list, tuple)) and len(p) == 2 and all(isinstance(v, (int, float)) for v in p)


def validate_city(city: dict) -> list[str]:
    errors = []
    if city.get("format") != FORMAT:
        errors.append(f"format must be {FORMAT}")
    for key in ("id", "name"):
        if not isinstance(city.get(key), str) or not city[key]:
            errors.append(f"{key} must be a non-empty string")
    b = city.get("bounds", {})
    bounds_ok = _is_point(b.get("min")) and _is_point(b.get("max")) and b["min"][0] < b["max"][0] and b["min"][1] < b["max"][1]
    if not bounds_ok:
        errors.append("bounds needs min [x, z] < max [x, z]")
    if not isinstance(city.get("chunks"), list) or not city["chunks"]:
        errors.append("chunks must be a non-empty list")
    else:
        for c in city["chunks"]:
            if not isinstance(c, dict) or not c.get("id") or not c.get("file"):
                errors.append(f"chunk entry needs id and file: {c!r}")
    spawn = city.get("spawn", {})
    pos = spawn.get("position")
    if not (isinstance(pos, list) and len(pos) == 3):
        errors.append("spawn.position must be [x, y, z]")
    elif bounds_ok:
        if not (b["min"][0] <= pos[0] <= b["max"][0] and b["min"][1] <= pos[2] <= b["max"][1]):
            errors.append("spawn.position is outside the bounds")
    for a in city.get("anchors", []):
        if not TYPE_RE.match(str(a.get("type", ""))) or not _is_point(a.get("position")):
            errors.append(f"bad anchor {a!r}")
    return errors


def validate_chunk(chunk: dict) -> list[str]:
    errors = []
    for r in chunk.get("roads", []):
        if r.get("kind") not in ROAD_KINDS:
            errors.append(f"road kind {r.get('kind')!r} unknown")
        pts = r.get("points", [])
        if len(pts) < 2 or not all(_is_point(p) for p in pts):
            errors.append("road needs at least 2 [x, z] points")
        if not isinstance(r.get("width"), (int, float)) or r["width"] <= 0:
            errors.append("road width must be > 0")
    for bld in chunk.get("buildings", []):
        if bld.get("kind") not in BUILDING_KINDS:
            errors.append(f"building kind {bld.get('kind')!r} unknown")
        fp = bld.get("footprint", [])
        if len(fp) < 3 or not all(_is_point(p) for p in fp):
            errors.append("building footprint needs at least 3 [x, z] points")
        if not isinstance(bld.get("height"), (int, float)) or bld["height"] <= 0:
            errors.append("building height must be > 0")
    for ramp in chunk.get("ramps", []):
        if not _is_point(ramp.get("position")) or any(ramp.get(k, 0) <= 0 for k in ("length", "width", "height")):
            errors.append(f"bad ramp {ramp!r}")
    for rail in chunk.get("rails", []):
        if rail.get("kind") not in RAIL_KINDS or len(rail.get("points", [])) < 2:
            errors.append(f"bad rail {rail.get('id')!r}")
    for prop in chunk.get("props", []):
        if prop.get("type") not in PROP_TYPES or not _is_point(prop.get("position")):
            errors.append(f"bad prop {prop!r}")
    for area in chunk.get("areas", []):
        if area.get("kind") not in AREA_KINDS or len(area.get("polygon", [])) < 3:
            errors.append(f"bad area {area.get('kind')!r}")
    return errors


def write_package(out_dir: Path, city: dict, chunks: dict[str, dict], road_graph: dict | None = None) -> list[Path]:
    """Validates and writes city.json, chunks/<id>.json and (if given) graph.json, the traffic road network.
    Raises ValueError listing every problem."""
    from citygen import graph as graph_mod
    city = {**city, "format": FORMAT}
    if road_graph is not None:
        city["graph"] = "graph.json"
    errors = validate_city(city)
    listed = {c["id"] for c in city.get("chunks", []) if isinstance(c, dict)}
    if listed != set(chunks):
        errors.append(f"chunk list {sorted(listed)} does not match chunk data {sorted(chunks)}")
    for cid, chunk in chunks.items():
        errors += [f"chunk {cid}: {e}" for e in validate_chunk(chunk)]
    if road_graph is not None:
        errors += [f"graph: {e}" for e in graph_mod.validate(road_graph)]
    if errors:
        raise ValueError("invalid city package:\n  " + "\n  ".join(errors))
    out_dir = Path(out_dir)
    (out_dir / "chunks").mkdir(parents=True, exist_ok=True)
    # Only now that the data is good: a failed export must leave the package as it was.
    keep = {out_dir / entry["file"] for entry in city["chunks"]}
    for stale in (out_dir / "chunks").glob("*.json"):
        if stale not in keep:
            stale.unlink()
    written = []
    for entry in city["chunks"]:
        path = out_dir / entry["file"]
        path.write_text(json.dumps(chunks[entry["id"]], indent=1) + "\n", encoding="utf-8")
        written.append(path)
    if road_graph is not None:
        path = out_dir / "graph.json"
        path.write_text(json.dumps(road_graph, separators=(",", ":")) + "\n", encoding="utf-8")
        written.append(path)
    manifest = out_dir / "city.json"
    manifest.write_text(json.dumps(city, indent=2) + "\n", encoding="utf-8")
    return [manifest, *written]


def read_package(out_dir: Path) -> tuple[dict, dict[str, dict]]:
    out_dir = Path(out_dir)
    city = json.loads((out_dir / "city.json").read_text(encoding="utf-8"))
    chunks = {c["id"]: json.loads((out_dir / c["file"]).read_text(encoding="utf-8")) for c in city.get("chunks", [])}
    return city, chunks


def validate_package(out_dir: Path) -> list[str]:
    """Everything `citygen validate` checks of a written package: the manifest, every chunk and graph file it names
    (a missing or broken one is a problem like any other) and the city's own missions."""
    out_dir = Path(out_dir)

    from citygen import graph as graph_mod  # graph imports nothing of ours; kept local as in write_package

    def read(name: str) -> tuple[dict | None, str]:
        try:
            data = json.loads((out_dir / name).read_text(encoding="utf-8"))
        except (OSError, ValueError) as e:
            return None, f"{name}: {'missing' if isinstance(e, FileNotFoundError) else e}"
        return (data, "") if isinstance(data, dict) else (None, f"{name}: not a JSON object")

    city, problem = read("city.json")
    if city is None:
        return [problem]
    errors = validate_city(city)
    for entry in city.get("chunks", []):
        if not isinstance(entry, dict) or not entry.get("id") or not entry.get("file"):
            continue  # validate_city has said so
        chunk, problem = read(entry["file"])
        errors += [problem] if chunk is None else [f"chunk {entry['id']}: {e}" for e in validate_chunk(chunk)]
    if city.get("graph"):
        road_graph, problem = read(city["graph"])
        errors += [problem] if road_graph is None else [f"graph: {e}" for e in graph_mod.validate(road_graph)]
    return errors + validate_missions(out_dir)


def validate_missions(out_dir: Path) -> list[str]:
    """Checks the shape of a city's own mission packs (cities/<id>/missions/<pack>/): pack.json, and every
    missions/*.json and dialogue/*.json, parse and carry an id. The game checks the rest when it loads them."""
    errors = []
    root = Path(out_dir) / "missions"
    if not root.is_dir():
        return errors
    for pack in sorted(p for p in root.iterdir() if p.is_dir()):
        try:
            manifest = json.loads((pack / "pack.json").read_text(encoding="utf-8"))
            if not isinstance(manifest, dict) or not manifest.get("id"):
                errors.append(f"missions/{pack.name}/pack.json: needs an id")
        except (OSError, ValueError) as e:
            errors.append(f"missions/{pack.name}/pack.json: {e}")
        for sub in ("missions", "dialogue"):
            for f in sorted((pack / sub).glob("*.json")) if (pack / sub).is_dir() else []:
                try:
                    item = json.loads(f.read_text(encoding="utf-8"))
                    if not isinstance(item, dict) or not item.get("id"):
                        errors.append(f"missions/{pack.name}/{sub}/{f.name}: needs an id")
                except ValueError as e:
                    errors.append(f"missions/{pack.name}/{sub}/{f.name}: {e}")
    return errors
