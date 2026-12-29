"""Character "boss": bald, bearded, in dark glasses, with a gold chain (body and animations in models/_person.py)."""

import _person
from _person import ACCENT, HAIR


def extras(m, p):
    z, r = p["head_z"], p["head_radius"]
    m.ellipsoid((0, -r * 0.62, z - r * 0.62), (r * 0.72, r * 0.5, r * 0.45), HAIR, "head", segments=8, rings=5)
    m.box((0, -r * 0.97, z + r * 0.08), (r * 1.25, 0.05, 0.085), HAIR, "head")
    t = p["torso_radius"] * 1.12
    top = p["shoulder_z"] - 0.02
    for x, drop in ((-0.14, 0.0), (-0.08, 0.08), (0, 0.13), (0.08, 0.08), (0.14, 0.0)):
        m.ellipsoid((x, -t * 0.98, top - drop), (0.05, 0.035, 0.05), ACCENT, "torso", segments=6, rings=4)


def build(p, mesh, rig):
    _person.build(mesh, rig, extras, hair=False, girth=1.12)
