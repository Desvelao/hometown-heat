"""Character "punk": a tall mohawk on a shaved head (body and animations in models/_person.py)."""

import _person
from _person import ACCENT


def extras(m, p):
    z, r = p["head_z"], p["head_radius"]
    # A crest from the forehead to the neck, highest in the middle.
    m.prism([(-r * 0.8, z + r * 0.55, 0.05), (-r * 0.55, z + r * 1.2, 0.035), (0, z + r * 1.22, 0.035),
             (r * 0.75, z + r * 1.05, 0.035), (r * 1.2, z + r * 0.2, 0.05), (r * 0.7, z + r * 0.3, 0.06),
             (0, z + r * 0.8, 0.06)], ACCENT, "head")
    for side in (-1, 1):
        m.ellipsoid((side * p["shoulder_x"], 0, p["shoulder_z"] + 0.07), (0.11, 0.11, 0.07), ACCENT, "torso",
                    segments=8, rings=4)


def build(p, mesh, rig):
    _person.build(mesh, rig, extras, hair=False)
