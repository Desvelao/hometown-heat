"""Character "skater": a baseball cap, its peak to the front (body and animations in models/_person.py)."""

import _person
from _person import ACCENT, HAIR


def extras(m, p):
    z, r = p["head_z"], p["head_radius"]
    m.ellipsoid((0, 0.01, z + r * 0.5), (r * 1.07, r * 1.05, r * 0.72), ACCENT, "head", segments=10, rings=6)
    m.box((0, -r * 1.15, z + r * 0.55), (r * 1.2, r * 0.8, 0.045), ACCENT, "head")
    m.ellipsoid((0, r * 0.45, z + r * 0.05), (r * 0.95, r * 0.7, r * 0.55), HAIR, "head", segments=8, rings=5)


def build(p, mesh, rig):
    _person.build(mesh, rig, extras, hair=False)
