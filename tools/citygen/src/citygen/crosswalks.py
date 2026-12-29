"""Automatic zebra crossings: where a city's junctions should get them, by the shape of its roads.

The props go to overrides.json `crossings.auto` (the CLI `citygen crosswalks` and the editor's Auto crosswalks button),
so each one can be looked at and deleted like any prop; running it again replaces only the automatic ones.
"""
from __future__ import annotations

import copy
import math

from shapely.geometry import Point

from citygen import graph, overrides

DEFAULTS = {"min_degree": 3, "min_width": 8.0, "spacing": 6.0, "max_count": None}
SETBACK = 3.0  # metres between the junction box (half the widest road) and the stripes


def _arm(node: list[float], edge: dict, at_a: bool) -> tuple[float, float] | None:
    """Unit direction from the junction node along `edge`, or None for a stub too short to hold a crossing."""
    pts = edge["points"] if at_a else edge["points"][::-1]
    for x, z in pts[1:]:
        d = math.hypot(x - node[0], z - node[1])
        if d >= 1.0:
            return (x - node[0]) / d, (z - node[1]) / d
    return None


def suggest(base: dict, ov: dict, **params) -> list[dict]:
    """The crossing props for the city, given the base and the overrides (their own automatic crossings are ignored,
    so the answer does not depend on the last run). A junction qualifies with `min_degree` roads, two not alleys, and
    traffic lights or a road `min_width` wide; each arm that is long enough gets one `spacing` metres from any other."""
    opts = {**DEFAULTS, **{k: v for k, v in params.items() if v is not None or k == "max_count"}}
    ov = copy.deepcopy(ov)
    ov["crossings"] = {"auto": []}
    city = overrides.apply(base, ov)
    g = graph.build(city.get("roads", []), city.get("signals", []))
    bounds = overrides._bounds_box(city)
    taken = [tuple(p["position"]) for p in list(city.get("props", [])) + list(ov.get("props", [])) if p.get("type") == "crossing"]
    lit = set(g.get("signals", []))
    out: list[dict] = []
    for n, edges in sorted(graph._incident(g).items()):
        roads = [e for e in edges if e.get("kind") != "alley"]
        if len(edges) < opts["min_degree"] or len(roads) < 2:
            continue
        widest = max(float(e.get("width", 0.0)) for e in roads)
        if n not in lit and widest < opts["min_width"]:
            continue
        node = g["nodes"][n]
        setback = widest / 2.0 + SETBACK
        for e in roads:
            d = _arm(node, e, e["a"] == n)
            length = sum(math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(e["points"], e["points"][1:]))
            if d is None or length < setback + 3.0:
                continue
            x, z = node[0] + d[0] * setback, node[1] + d[1] * setback
            if bounds is not None and not bounds.contains(Point(x, z)):
                continue
            if any((x - a) ** 2 + (z - b) ** 2 < opts["spacing"] ** 2 for a, b in taken):
                continue
            taken.append((x, z))
            out.append({"type": "crossing", "position": [round(x, 2), round(z, 2)],
                        "heading_deg": round(math.degrees(math.atan2(-d[0], -d[1])), 1), "width": round(float(e["width"]), 1)})
            if opts["max_count"] is not None and len(out) >= opts["max_count"]:
                return out
    return out
