"""Automatic traffic lights: where a city's junctions should get them, by the shape of its roads (graph.auto_signals).

The points go to overrides.json `signals.auto` (the CLI `citygen signals` and the editor's Auto traffic lights button),
so each light can be looked at and switched off; running it again replaces only the automatic ones.
"""
from __future__ import annotations

import copy

from citygen import graph, overrides

DEFAULTS = {"min_degree": 3, "min_width": 8.0, "spacing": 80.0, "max_count": None}


def suggest(base: dict, ov: dict, **params) -> list[list[float]]:
    """The [x, z] points for new lights, given the base city and the overrides (their own automatic lights are ignored,
    so the answer does not depend on the last run)."""
    opts = {**DEFAULTS, **{k: v for k, v in params.items() if v is not None or k == "max_count"}}
    ov = copy.deepcopy(ov)
    ov["signals"] = {**ov.get("signals", {}), "auto": []}
    city = overrides.apply(base, ov)
    g = graph.build(city.get("roads", []), city.get("signals", []))
    return graph.signal_points(g, graph.auto_signals(g, **opts))
