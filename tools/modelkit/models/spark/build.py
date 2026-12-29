"""Character "spark": a long ponytail tied high (body and animations in models/_person.py)."""

import _person
from _person import ACCENT, HAIR


def extras(m, p):
    z, r = p["head_z"], p["head_radius"]
    m.ellipsoid((0, r * 0.95, z + r * 0.75), (0.085, 0.085, 0.085), ACCENT, "head", segments=8, rings=4)
    m.capsule((0, r * 1.15, z + r * 0.7), (0, r * 1.75, z - r * 0.9), 0.12, 0.05, HAIR, "head", segments=8)


def build(p, mesh, rig):
    _person.build(mesh, rig, extras)
