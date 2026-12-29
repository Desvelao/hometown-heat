"""A hopping two-part creature: the smallest model that uses a rig, colour slots and animations.

Contract: build(params, mesh, rig) fills the empty scene. Build facing -y, standing on z = 0.
"""

BODY, EYE = 0, 1


def build(p, mesh, rig):
    r = p["radius"]
    bones = rig.armature([
        ("root", (0, 0, 0), (0, 0, r), None),
        ("head", (0, 0, r * 2), (0, 0, r * 3), "root"),
    ])
    m = mesh.Mesh()
    m.ellipsoid((0, 0, r), (r, r, r), BODY, "root")
    m.ellipsoid((0, 0, r * 2.5), (r * 0.7, r * 0.7, r * 0.7), BODY, "head")
    for x in (-0.3, 0.3):
        m.ellipsoid((x * r, -r * 0.65, r * 2.65), (r * 0.15,) * 3, EYE, "head", segments=6, rings=4)
    m.finish("example", bones)
    rig.animate(bones, "idle", 48, {"head": {0: {}, 24: {"rot": (8, 0, 0)}, 48: {}}})
    rig.animate(bones, "hop", 16, {"root": {0: {}, 8: {"loc": (0, 0, r)}, 16: {}}})
