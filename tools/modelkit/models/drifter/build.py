"""Character "drifter": a wide-brimmed hat and a long coat (body and animations in models/_person.py)."""

import _person
from _person import ACCENT, HAIR, SHIRT


def extras(m, p):
    z, r = p["head_z"], p["head_radius"]
    m.cylinder((0, 0.02, z + r * 0.62), r * 1.6, 0.045, ACCENT, "head", segments=12, axis="z")
    m.cylinder((0, 0.02, z + r * 0.9), r * 0.85, r * 0.6, ACCENT, "head", segments=10, axis="z")
    m.cylinder((0, 0.02, z + r * 0.72), r * 0.88, 0.05, HAIR, "head", segments=10, axis="z")
    # The coat's tails, down to the knees at the back.
    t = p["torso_radius"]
    m.prism([(t * 0.55, p["hip_z"] + 0.2, t * 0.9), (t * 1.15, p["knee_z"], t * 1.05),
             (t * 0.85, p["knee_z"], t * 1.05), (t * 0.3, p["hip_z"] + 0.2, t * 0.9)], SHIRT, "torso")


def build(p, mesh, rig):
    _person.build(mesh, rig, extras)
