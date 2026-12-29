"""Testtown: a small hand-designed city for driving.

It is written with the same writer as real cities, so the game reads one format whatever made it.
Layout (500 x 500 m): a grid of streets every 100 m with two avenues through the centre, a highway along
the north edge, two alleys, a park, ramps on the central avenue and on the highway, and box buildings.
"""
from __future__ import annotations

import random
from pathlib import Path

from shapely.geometry import box

from citygen import graph
from citygen.package import write_package
from citygen.steps import props

HALF = 250.0
GRID = [-200.0, -100.0, 0.0, 100.0, 200.0]
ROWS = [-100.0, 0.0, 100.0, 200.0]       # east-west streets (z); the highway runs along z = -200
WIDTH = {"avenue": 14.0, "street": 10.0, "highway": 24.0, "alley": 5.0}
SIDEWALK = 4.0
PARK_BLOCK = (-200.0, 100.0)              # (x0, z0) of the block left as a park
L_BLOCK = (100.0, -100.0)                 # block with one L-shaped building


def _road(kind: str, a: tuple[float, float], b: tuple[float, float]) -> dict:
    return {"kind": kind, "width": WIDTH[kind], "points": [list(a), list(b)]}


def roads() -> list[dict]:
    out = [_road("highway", (-HALF + 10, -200.0), (HALF - 10, -200.0))]
    for x in GRID:
        out.append(_road("avenue" if x == 0 else "street", (x, -200.0), (x, 200.0)))
    for z in ROWS:
        out.append(_road("avenue" if z == 0 else "street", (-200.0, z), (200.0, z)))
    out.append(_road("alley", (50.0, 0.0), (50.0, 100.0)))
    out.append(_road("alley", (-100.0, 150.0), (0.0, 150.0)))
    return out


def _half_width(x_or_z: float, vertical: bool) -> float:
    if vertical:
        return WIDTH["avenue" if x_or_z == 0 else "street"] / 2
    if x_or_z == -200.0:
        return WIDTH["highway"] / 2
    return WIDTH["avenue" if x_or_z == 0 else "street"] / 2


def _rect(x0: float, z0: float, x1: float, z1: float) -> list[list[float]]:
    return [[x0, z0], [x1, z0], [x1, z1], [x0, z1]]


def buildings(rng: random.Random) -> list[dict]:
    out = []
    kinds = ["residential", "commercial", "office", "industrial"]
    zs = [-200.0, *ROWS]
    for i in range(len(GRID) - 1):
        for j in range(len(zs) - 1):
            bx0, bx1, bz0, bz1 = GRID[i], GRID[i + 1], zs[j], zs[j + 1]
            if (bx0, bz0) == PARK_BLOCK:
                continue
            x0 = bx0 + _half_width(bx0, True) + SIDEWALK
            x1 = bx1 - _half_width(bx1, True) - SIDEWALK
            z0 = bz0 + _half_width(bz0, False) + SIDEWALK
            z1 = bz1 - _half_width(bz1, False) - SIDEWALK
            if (bx0, bz0) == L_BLOCK:
                out.append({"kind": "civic", "height": 14.0,
                            "footprint": [[x0, z0], [x1, z0], [x1, z0 + 30], [x0 + 30, z0 + 30], [x0 + 30, z1], [x0, z1]]})
                continue
            gap = 8.0  # between the four lots; wide enough for the alleys through block centres
            mx, mz = (x0 + x1) / 2, (z0 + z1) / 2
            for lx0, lx1 in ((x0, mx - gap / 2), (mx + gap / 2, x1)):
                for lz0, lz1 in ((z0, mz - gap / 2), (mz + gap / 2, z1)):
                    kind = kinds[(i + j) % len(kinds)] if rng.random() < 0.7 else rng.choice(kinds)
                    height = {"residential": 9, "commercial": 12, "office": 30, "industrial": 8}[kind] * rng.uniform(0.6, 1.6)
                    out.append({"kind": kind, "height": round(height, 1), "footprint": _rect(lx0, lz0, lx1, lz1)})
    return out


def ramps() -> list[dict]:
    return [
        # On the central avenue, facing north: a car leaving the spawn hits it after the first junction.
        {"position": [0.0, -50.0], "heading_deg": 0.0, "length": 14.0, "width": 8.0, "height": 2.2},
        # On the highway, facing west.
        {"position": [120.0, -200.0], "heading_deg": 90.0, "length": 18.0, "width": 10.0, "height": 3.0},
    ]


def signals() -> list[list[float]]:
    """Traffic lights where the two avenues cross the streets."""
    pts = [[0.0, z] for z in ROWS if z != 0.0] + [[x, 0.0] for x in GRID]
    return [list(p) for p in pts]


def crossings() -> list[dict]:
    """Zebra crossings on every arm of the signal junctions, just outside the junction box."""
    out = []
    for x, z in signals():
        for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            vertical = dx == 0  # the arm runs north-south
            width = _half_width(x, True) * 2 if vertical else _half_width(z, False) * 2
            cross = _half_width(z, False) if vertical else _half_width(x, True)
            px, pz = x + dx * (cross + 3.0), z + dz * (cross + 3.0)
            if abs(px) > 200 or abs(pz) > 200:
                continue
            out.append({"type": "crossing", "position": [px, pz], "heading_deg": 0.0 if vertical else 90.0, "width": width})
    return out


def build_context(out: Path) -> dict:
    rng = random.Random(7)
    px, pz = PARK_BLOCK
    chunk = {
        "roads": roads(),
        "buildings": buildings(rng),
        "ramps": ramps(),
        "areas": [{"kind": "park", "polygon": _rect(px + 5, pz + 5, px + 95, pz + 95)}],
    }
    # Same rules as real cities: lamps along the streets, trees in the park (no OSM data, so no shops).
    chunk["props"] = props.generate({"osm": {"elements": []}, "base": chunk, "bounds_box": box(-HALF, -HALF, HALF, HALF)})
    chunk["props"] += crossings()
    city = {
        "id": "testtown",
        "name": "Testtown",
        "attribution": "Hand-made test map (no map data)",
        "bounds": {"min": [-HALF, -HALF], "max": [HALF, HALF]},
        "chunk_size": 512,
        "spawn": {"position": [0.0, 1.0, 40.0], "heading_deg": 0.0},
        "anchors": [
            {"id": "station", "type": "police", "name": "Central Precinct", "position": [150.0, -60.0]},
            {"id": "clinic", "type": "hospital", "name": "General Hospital", "position": [-150.0, -60.0]},
            {"id": "fuel1", "type": "fuel", "name": "Fuel", "position": [60.0, 60.0]},
            {"id": "respray1", "type": "respray", "name": "Respray", "position": [-60.0, 160.0]},
            {"id": "phone1", "type": "payphone", "name": "Payphone", "position": [8.0, 8.0]},
            {"id": "home1", "type": "safehouse", "name": "Home", "position": [-15.0, 40.0]},
            {"id": "home2", "type": "safehouse", "name": "Penthouse", "position": [100.0, 160.0], "price": 3000, "slots": 2},
            {"id": "dealer1", "type": "dealer", "name": "Car dealer", "position": [-100.0, 60.0]},
        ],
    }
    return {
        "out": Path(out),
        "city": city,
        "chunks": {"0_0": chunk},
        "chunk_bounds": {"0_0": {"min": [-256.0, -256.0], "max": [256.0, 256.0]}},
    }


def generate(out: Path) -> list[Path]:
    ctx = build_context(out)
    city = dict(ctx["city"])
    from citygen.steps.write import density
    city["chunks"] = [{"id": cid, "file": f"chunks/{cid}.json", "bounds": ctx["chunk_bounds"][cid],
                       **density(ctx["chunks"][cid], 512.0)} for cid in sorted(ctx["chunks"])]
    return write_package(ctx["out"], city, ctx["chunks"], graph.build(ctx["chunks"]["0_0"]["roads"], signals()))
