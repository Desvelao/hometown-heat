"""The drivable road network of a city, for traffic: junction nodes and the road pieces (edges) between them.

Built from the final roads (after overrides), so deleted roads and blocked areas drop out of traffic too.
Roads are noded where they cross or touch, with dangling ends snapped onto a road within SNAP metres
(simplified OSM geometry can leave a T-junction a few centimetres short). One-way roads keep their direction.
Bridges are another level: a road passing under one does not join it; they meet other roads where either ends.

    {"nodes": [[x, z], ...],
     "edges": [{"a": 0, "b": 1, "kind": "street", "width": 8.0, "oneway": false, "points": [[x, z], ...]}]}
"""
from __future__ import annotations

from shapely.geometry import LineString, Point
from shapely.ops import nearest_points, substring, unary_union
from shapely.strtree import STRtree

DRIVABLE = {"highway", "avenue", "street", "alley"}
SNAP = 1.0
MIN_EDGE = 0.5
NODE_GRID = 0.1


def _snap_ends(lines: list[LineString], bridge: list[bool]) -> list[LineString]:
    tree = STRtree(lines)
    out = []
    for i, line in enumerate(lines):
        coords = list(line.coords)
        for end in (0, -1):
            p = Point(coords[end])
            best, best_d = None, SNAP
            for j in tree.query(p.buffer(SNAP)):
                if j == i:
                    continue
                if bridge[j] and not bridge[i]:  # the road below only meets a bridge at the bridge's own ends
                    ends = (Point(lines[j].coords[0]), Point(lines[j].coords[-1]))
                    if min(p.distance(e) for e in ends) > SNAP:
                        continue
                d = lines[j].distance(p)
                if 0.001 < d < best_d:
                    best, best_d = j, d
            if best is not None:
                q = nearest_points(lines[best], p)[0]
                coords[end] = (q.x, q.y)
        out.append(LineString(coords))
    return out


def _split_at(line: LineString, points: list[Point]) -> list[LineString]:
    """`line` cut where any of `points` lies on it (not at its ends)."""
    at = sorted({round(line.project(p), 3) for p in points if line.distance(p) < NODE_GRID / 2})
    cuts = [0.0, *[d for d in at if MIN_EDGE < d < line.length - MIN_EDGE], line.length]
    return [substring(line, a, b) for a, b in zip(cuts, cuts[1:])]


def _noded(lines: list[LineString]) -> list[LineString]:
    if not lines:
        return []
    noded = unary_union(lines)
    return [noded] if noded.geom_type == "LineString" else [g for g in getattr(noded, "geoms", []) if g.geom_type == "LineString"]


SIGNAL_SNAP = 15.0  # metres from a traffic signal point to the junction it controls


def build(roads: list[dict], signals: list | None = None) -> dict:
    """`signals`: [[x, z], ...] traffic signal points; junctions (3+ roads) near one get traffic lights."""
    src = [r for r in roads if r.get("kind") in DRIVABLE and len(r.get("points", [])) >= 2]
    if not src:
        return {"nodes": [], "edges": [], "signals": []}
    bridge = [bool(r.get("bridge")) for r in src]
    lines = _snap_ends([LineString(r["points"]) for r in src], bridge)
    pieces = []  # (piece, the roads of its level)
    for level in (False, True):
        own = [i for i in range(len(src)) if bridge[i] == level]
        other_ends = [Point(lines[i].coords[end]) for i in range(len(src)) if bridge[i] != level for end in (0, -1)]
        tree = STRtree([lines[i] for i in own])
        for piece in _noded([lines[i] for i in own]):
            pieces += [(part, own, tree) for part in _split_at(piece, other_ends)]

    nodes: list[list[float]] = []
    index: dict[tuple[int, int], int] = {}

    def node(x: float, z: float) -> int:
        key = (round(x / NODE_GRID), round(z / NODE_GRID))
        if key not in index:
            index[key] = len(nodes)
            nodes.append([round(x, 2), round(z, 2)])
        return index[key]

    edges = []
    for piece, own, tree in pieces:
        if piece.length < MIN_EDGE:
            continue
        mid = piece.interpolate(0.5, normalized=True)
        j = min((own[k] for k in tree.query(mid.buffer(0.5))), key=lambda k: lines[k].distance(mid), default=None)
        if j is None:
            continue
        r = src[j]
        coords = list(piece.coords)
        oneway = bool(r.get("oneway"))
        if oneway:
            # Keep the source road's direction (noding may have flipped the piece).
            src_line = lines[j]
            if src_line.project(Point(coords[0])) > src_line.project(Point(coords[-1])):
                coords.reverse()
        a, b = node(*coords[0]), node(*coords[-1])
        if a == b:
            continue
        edges.append({"a": a, "b": b, "kind": r["kind"], "width": r["width"], "oneway": oneway,
                      "points": [[round(x, 2), round(z, 2)] for x, z in coords]})
    degree: dict[int, int] = {}
    for e in edges:
        degree[e["a"]] = degree.get(e["a"], 0) + 1
        degree[e["b"]] = degree.get(e["b"], 0) + 1
    lit = set()
    for sx, sz in signals or []:
        best, best_d = None, SIGNAL_SNAP
        for n, d in degree.items():
            if d < 3:
                continue
            dist = ((nodes[n][0] - sx) ** 2 + (nodes[n][1] - sz) ** 2) ** 0.5
            if dist < best_d:
                best, best_d = n, dist
        if best is not None:
            lit.add(best)
    return {"nodes": nodes, "edges": edges, "signals": sorted(lit)}


def _incident(graph: dict) -> dict[int, list[dict]]:
    out: dict[int, list[dict]] = {}
    for e in graph.get("edges", []):
        out.setdefault(e["a"], []).append(e)
        out.setdefault(e["b"], []).append(e)
    return out


def auto_signals(graph: dict, min_degree: int = 3, min_width: float = 8.0, spacing: float = 80.0,
                 max_count: int | None = None) -> list[int]:
    """Junction nodes that should get traffic lights, by the shape of the roads (pure, deterministic).

    A candidate has at least `min_degree` roads, two or more of them not alleys, and is either 4-way or more, or
    meets an avenue, or a road `min_width` metres wide or more. The busiest come first (wide roads and many roads
    score higher); a candidate within `spacing` metres of a light already chosen, or already in `graph["signals"]`,
    is skipped. Returns the new nodes only, best first."""
    nodes = graph.get("nodes", [])
    scored: list[tuple[float, int]] = []
    for n, edges in _incident(graph).items():
        roads = [e for e in edges if e.get("kind") != "alley"]
        if len(edges) < min_degree or len(roads) < 2:
            continue
        widest = max(float(e.get("width", 0.0)) for e in roads)
        avenue = any(e.get("kind") in ("avenue", "highway") for e in roads)
        if not (len(edges) >= 4 or avenue or widest >= min_width):
            continue
        scored.append((widest + 3.0 * len(edges) + (6.0 if avenue else 0.0), n))
    scored.sort(key=lambda t: (-t[0], t[1]))
    taken = [nodes[n] for n in graph.get("signals", [])]
    chosen: list[int] = []
    for _, n in scored:
        if max_count is not None and len(chosen) >= max_count:
            break
        x, z = nodes[n]
        if any((x - a) ** 2 + (z - b) ** 2 < spacing ** 2 for a, b in taken):
            continue
        taken.append(nodes[n])
        chosen.append(n)
    return chosen


def signal_points(graph: dict, nodes: list[int]) -> list[list[float]]:
    """The [x, z] of junction nodes: what overrides.json stores (build() snaps it back onto the same node)."""
    return [list(graph["nodes"][n]) for n in nodes]


def validate(graph: dict) -> list[str]:
    errors = []
    n = len(graph.get("nodes", []))
    for s in graph.get("signals", []):
        if not 0 <= s < n:
            errors.append(f"signal {s}: no such node")
    for i, e in enumerate(graph.get("edges", [])):
        if not (0 <= e.get("a", -1) < n and 0 <= e.get("b", -1) < n) or e["a"] == e["b"]:
            errors.append(f"edge {i}: bad node indices")
        if len(e.get("points", [])) < 2:
            errors.append(f"edge {i}: needs at least 2 points")
    return errors
