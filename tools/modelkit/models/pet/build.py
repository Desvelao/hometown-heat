"""The lost pet of the street events: a chunky comic dog, rigged, with idle (tail wag), trot and run.

Built facing -y (its left side is +x), standing on z = 0. The colour slots line up with
core/art/character.gdshader's uniforms (skin, shirt, trousers, hair, shoes): the game sets fur on `skin`, the
collar on `shirt`, the ear and back patch on `hair` and the nose, eyes and paws on `shoes`. From the game's high
camera it reads by the red collar between head and body, the floppy ears and the raised tail.
"""

FUR, COLLAR, _UNUSED, PATCH, DARK = range(5)
LEGS = (("fl", 1, -1), ("fr", -1, -1), ("bl", 1, 1), ("br", -1, 1))  # name, x side, y side (front is -y)


def build(p, mesh, rig):
    bz, (brx, bry, brz) = p["body_z"], p["body_radii"]
    hy, hz, hr = p["head_y"], p["head_z"], p["head_radius"]
    lx, ly, top, lr = p["leg_x"], p["leg_y"], p["leg_top"], p["leg_radius"]
    neck = (0, hy + hr * 0.6, hz - hr * 0.5)
    tail = (0, bry * 0.92, bz + brz * 0.5)

    bones = [("root", (0, 0, bz), (0, 0, bz + 0.1), None),
             ("head", neck, (0, hy - hr, hz + hr), "root"),
             ("tail", tail, (0, tail[1] + 0.13, tail[2] + 0.16), "root")]
    for name, sx, sy in LEGS:
        bones.append((f"leg_{name}", (sx * lx, sy * ly, top), (sx * lx, sy * ly, 0.04), "root"))
    skeleton = rig.armature(bones)

    m = mesh.Mesh()
    # Body, with a lighter saddle patch on the back so the top view is not one blob.
    m.ellipsoid((0, 0, bz), (brx, bry, brz), FUR, "root", segments=10, rings=6)
    m.ellipsoid((0, 0.04, bz + brz * 0.78), (brx * 0.7, bry * 0.55, brz * 0.32), PATCH, "root", segments=8, rings=4)
    # Collar: a band where head meets body, the colour that reads from above.
    m.ellipsoid((0, hy + hr * 0.95, hz - hr * 0.45), (hr * 0.82, hr * 0.42, hr * 0.62), COLLAR, "head", segments=8, rings=4)
    # Head, snout pointing forward and a dark nose: the front shows at real size.
    m.ellipsoid((0, hy, hz), (hr, hr * 0.95, hr * 0.92), FUR, "head", segments=10, rings=6)
    m.ellipsoid((0, hy - hr * 1.0, hz - hr * 0.3), (hr * 0.52, hr * 0.62, hr * 0.45), PATCH, "head", segments=8, rings=4)
    m.ellipsoid((0, hy - hr * 1.55, hz - hr * 0.15), (hr * 0.22, hr * 0.16, hr * 0.17), DARK, "head", segments=6, rings=4)
    for side in (-1, 1):
        m.ellipsoid((side * hr * 0.42, hy - hr * 0.72, hz + hr * 0.38), (hr * 0.14, hr * 0.1, hr * 0.16), DARK, "head",
                    segments=6, rings=4)
        # Floppy ears hanging down the sides of the head.
        m.ellipsoid((side * hr * 0.95, hy + hr * 0.1, hz + hr * 0.05), (hr * 0.22, hr * 0.42, hr * 0.7), PATCH, "head",
                    segments=6, rings=4)
    # Legs with dark paws.
    for name, sx, sy in LEGS:
        x, y = sx * lx, sy * ly
        m.capsule((x, y, top), (x, y, 0.08), lr, lr * 0.9, FUR, f"leg_{name}", segments=6)
        m.ellipsoid((x, y - 0.02, 0.035), (lr * 1.05, lr * 1.35, 0.035), DARK, f"leg_{name}", segments=6, rings=3)
    # Tail up and a little back, wagging from its root.
    m.capsule(tail, (0, tail[1] + 0.12, tail[2] + 0.15), 0.04, 0.026, FUR, "tail", segments=6)
    m.finish("pet", skeleton)

    _idle(rig, skeleton)
    _trot(rig, skeleton)
    _run(rig, skeleton)


def _idle(rig, skeleton):
    """Standing, tail wagging fast, head looking about."""
    wag = {f: {"rot": (0, 0, 30 if (f // 6) % 2 == 0 else -30)} for f in range(0, 49, 6)}
    rig.animate(skeleton, "idle", 48, {
        "tail": wag,
        "head": {0: {}, 16: {"rot": (0, 0, 12)}, 32: {"rot": (-6, 0, -10)}, 48: {}},
        "root": {0: {}, 24: {"loc": (0, 0, 0.008)}, 48: {}},
    })


def _trot(rig, skeleton, frames=12, swing=28, bounce=0.025):
    """Diagonal pairs move together (front left with back right). Negative x swings a leg forward."""
    q = [round(frames * i / 4) for i in range(5)]
    poses = {"root": {q[0]: {}, q[1]: {"loc": (0, 0, bounce)}, q[2]: {}, q[3]: {"loc": (0, 0, bounce)}, q[4]: {}},
             "head": {q[0]: {"rot": (-4, 0, 0)}, q[2]: {"rot": (4, 0, 0)}, q[4]: {"rot": (-4, 0, 0)}},
             "tail": {q[0]: {"rot": (0, 0, 15)}, q[2]: {"rot": (0, 0, -15)}, q[4]: {"rot": (0, 0, 15)}}}
    for name, sx, sy in LEGS:
        first = (sx > 0) == (sy < 0)  # front left and back right lead
        cycle = [-swing, 0, swing, 0] if first else [swing, 0, -swing, 0]
        poses[f"leg_{name}"] = {q[i]: {"rot": (cycle[i % 4], 0, 0)} for i in range(5)}
    rig.animate(skeleton, "trot", frames, poses)


def _run(rig, skeleton, frames=8, swing=45):
    """A gallop: front legs together, then the back ones; the body rocks and the tail streams out behind."""
    q = [round(frames * i / 4) for i in range(5)]
    poses = {"root": {q[0]: {"rot": (6, 0, 0)}, q[1]: {"loc": (0, 0, 0.06)}, q[2]: {"rot": (-6, 0, 0)},
                      q[3]: {"loc": (0, 0, 0.06)}, q[4]: {"rot": (6, 0, 0)}},
             "head": {q[0]: {"rot": (-6, 0, 0)}, q[2]: {"rot": (6, 0, 0)}, q[4]: {"rot": (-6, 0, 0)}},
             "tail": {q[0]: {"rot": (-35, 0, 0)}, q[2]: {"rot": (-45, 0, 0)}, q[4]: {"rot": (-35, 0, 0)}}}
    for name, sx, sy in LEGS:
        front = sy < 0
        cycle = [-swing, 0, swing, 0] if front else [swing, 0, -swing, 0]
        poses[f"leg_{name}"] = {q[i]: {"rot": (cycle[i % 4], 0, 0)} for i in range(5)}
    rig.animate(skeleton, "run", frames, poses)
