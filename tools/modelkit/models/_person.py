"""The people of the Comic 3D pack: a comic chibi with a big head, rigged, with idle, walk, run and down
animations, plus the ride (seated) and stand poses of the two-wheelers. The city's people and every character
(data/characters.json) are this body and these animations; a character adds its own hair and clothes.

Built facing -y (its left side is +x). Colour slots are read by core/art/character.gdshader in this order.
Proportions are people/params.json for everyone: hands, seats and weapons depend on them.
"""

import json
from pathlib import Path

SKIN, SHIRT, TROUSERS, HAIR, SHOES, ACCENT = range(6)
SIDES = (("l", 1), ("r", -1))


def build(mesh, rig, extras=None, hair=True, girth=1.0):
    """`extras(m, p)` adds a character's shapes (bones: head, torso, ...); `hair` off drops the usual hair;
    `girth` widens the torso."""
    p = json.loads((Path(__file__).parent / "people" / "params.json").read_text())
    hip, knee, leg_x = p["hip_z"], p["knee_z"], p["leg_x"]
    sx, sz, hx, hz = p["shoulder_x"], p["shoulder_z"], p["hand_x"], p["hand_z"]
    head_z, r = p["head_z"], p["head_radius"]
    elbow = ((sx + hx) / 2, 0, (sz + hz) / 2)
    neck = head_z - r * 0.8

    bones = [("root", (0, 0, hip), (0, 0, hip + 0.1), None),
             ("torso", (0, 0, hip + 0.1), (0, 0, neck), "root"),
             ("head", (0, 0, neck), (0, 0, head_z + r), "torso")]
    for s, side in SIDES:
        bones += [
            (f"arm_{s}", (side * sx, 0, sz), (side * elbow[0], 0, elbow[2]), "torso"),
            (f"forearm_{s}", (side * elbow[0], 0, elbow[2]), (side * hx, 0, hz), f"arm_{s}"),
            (f"leg_{s}", (side * leg_x, 0, hip), (side * leg_x, 0, knee), "root"),
            (f"shin_{s}", (side * leg_x, 0, knee), (side * leg_x, 0, 0.1), f"leg_{s}"),
        ]
    skeleton = rig.armature(bones)

    m = mesh.Mesh()
    t = p["torso_radius"] * girth
    m.ellipsoid((0, 0, hip + 0.02), (t * 0.92, t * 0.76, 0.15), TROUSERS, "root", segments=8, rings=5)
    m.capsule((0, 0, hip + 0.17), (0, 0, sz - 0.06), t * 0.9, t, SHIRT, "torso", segments=10)
    m.ellipsoid((0, 0, head_z), (r, r * 0.95, r), SKIN, "head", segments=10, rings=7)
    # Hair sits high and back, so the face shows from the high camera and gives the facing away.
    if hair:
        m.ellipsoid((0, r * 0.3, head_z + r * 0.25), (r * 1.03, r * 0.86, r * 0.86), HAIR, "head", segments=10, rings=6)
    m.ellipsoid((0, -r * 0.97, head_z - r * 0.18), (0.055, 0.075, 0.05), SKIN, "head", segments=6, rings=4)
    for side in (-1, 1):
        m.box((side * r * 0.34, -r * 0.93, head_z + r * 0.06), (0.06, 0.04, 0.085), SHOES, "head")

    for s, side in SIDES:
        x = side * leg_x
        m.capsule((x, 0, hip - 0.04), (x, 0, knee), 0.11, 0.095, TROUSERS, f"leg_{s}", segments=7)
        m.capsule((x, 0, knee), (x, 0, 0.14), 0.095, 0.085, TROUSERS, f"shin_{s}", segments=7)
        m.ellipsoid((x, -0.06, 0.075), (0.11, 0.17, 0.075), SHOES, f"shin_{s}", segments=8, rings=4)
        shoulder = (side * sx, 0, sz)
        joint = (side * elbow[0], 0, elbow[2])
        wrist = (side * (hx - 0.01), 0, hz + 0.05)
        m.capsule(shoulder, joint, 0.115, 0.095, SHIRT, f"arm_{s}", segments=7)
        m.capsule(joint, wrist, 0.075, 0.065, SKIN, f"forearm_{s}", segments=7)
        m.ellipsoid((side * hx, 0, hz), (0.085, 0.085, 0.09), SKIN, f"forearm_{s}", segments=6, rings=4)
    if extras:
        extras(m, p)
    m.finish("chibi", skeleton)

    _idle(rig, skeleton)
    _gait(rig, skeleton, "walk", frames=12, leg=34, knee=45, arm=30, elbow=20, lean=4, bounce=0.035)
    _gait(rig, skeleton, "run", frames=10, leg=52, knee=85, arm=55, elbow=80, lean=15, bounce=0.07)
    _down(rig, skeleton, hip)
    _mounted(rig, skeleton, "ride", lean=16, arm=58, elbow=18, thigh=80, knee=75, spread=12)
    _mounted(rig, skeleton, "stand", lean=6, arm=48, elbow=28, thigh=8, knee=8, spread=0)


def _mounted(rig, skeleton, name, lean, arm, elbow, thigh, knee, spread):
    """Holding a handlebar: a still pose with a little engine shake. Negative x swings a limb forward."""
    poses = {"torso": {0: {"rot": (lean, 0, 0)}, 12: {"rot": (lean + 1.5, 0, 0)}, 24: {"rot": (lean, 0, 0)}},
             "head": {0: {"rot": (-lean * 0.7, 0, 0)}}}
    for s, side in SIDES:
        # +side on y brings the hands in from the rest spread.
        poses[f"arm_{s}"] = {0: {"rot": (-arm, side * 12, 0)}}
        poses[f"forearm_{s}"] = {0: {"rot": (-elbow, 0, 0)}}
        poses[f"leg_{s}"] = {0: {"rot": (-thigh, -side * spread, 0)}}
        poses[f"shin_{s}"] = {0: {"rot": (knee, 0, 0)}}
    rig.animate(skeleton, name, 24, poses)


def _idle(rig, skeleton):
    breathe = {0: {}, 24: {"rot": (2.5, 0, 0)}, 48: {}}
    poses = {"torso": breathe, "head": {0: {}, 24: {"rot": (-4, 0, 0)}, 48: {}}}
    for s, side in SIDES:
        poses[f"arm_{s}"] = {0: {}, 24: {"rot": (0, -side * 4, 0)}, 48: {}}
    rig.animate(skeleton, "idle", 48, poses)


def _gait(rig, skeleton, name, frames, leg, knee, arm, elbow, lean, bounce):
    """One cycle of two steps, keyed at its quarters. Negative x swings a hanging limb forward."""
    q = [round(frames * i / 4) for i in range(5)]
    poses = {
        # The body is highest as one leg passes the other.
        "root": {q[0]: {}, q[1]: {"loc": (0, 0, bounce)}, q[2]: {}, q[3]: {"loc": (0, 0, bounce)}, q[4]: {}},
        "torso": {q[0]: {"rot": (lean, 0, 5)}, q[2]: {"rot": (lean, 0, -5)}, q[4]: {"rot": (lean, 0, 5)}},
        "head": {q[0]: {"rot": (-lean / 2, 0, -5)}, q[2]: {"rot": (-lean / 2, 0, 5)}, q[4]: {"rot": (-lean / 2, 0, -5)}},
    }
    for s, side in SIDES:
        swing = [-leg, 0, leg, 0] if side > 0 else [leg, 0, -leg, 0]  # left leg forward first
        bend = [5, 10, 15, knee] if side > 0 else [15, knee, 5, 10]  # the knee folds while the leg comes forward
        poses[f"leg_{s}"] = {q[i]: {"rot": (swing[i % 4], 0, 0)} for i in range(5)}
        poses[f"shin_{s}"] = {q[i]: {"rot": (bend[i % 4], 0, 0)} for i in range(5)}
        counter = [arm, 0, -arm, 0] if side > 0 else [-arm, 0, arm, 0]  # arms oppose the legs
        poses[f"arm_{s}"] = {q[i]: {"rot": (counter[i % 4], 0, 0)} for i in range(5)}
        poses[f"forearm_{s}"] = {q[i]: {"rot": (-elbow, 0, 0)} for i in range(5)}
    rig.animate(skeleton, name, frames, poses)


def _down(rig, skeleton, hip):
    """Thrown onto its back, limbs every which way; plays once and stays."""
    drop = 0.34 - hip
    poses = {"root": {0: {}, 4: {"rot": (-50, 0, 0), "loc": (0, 0, drop * 0.35)},
                      8: {"rot": (-90, 0, 0), "loc": (0, 0, drop)}},
             "head": {0: {}, 4: {"rot": (20, 0, 0)}, 8: {}}}
    # Uneven on purpose: a spread symmetric pose reads from above as someone standing with open arms.
    for s, side, arm, splay, bend in (("l", 1, 135, 24, 0), ("r", -1, 35, 6, 70)):
        poses[f"arm_{s}"] = {0: {}, 4: {"rot": (-50, -side * 45, 0)}, 8: {"rot": (0, -side * arm, 0)}}
        poses[f"leg_{s}"] = {0: {}, 4: {"rot": (-35, 0, 0)}, 8: {"rot": (0, -side * splay, 0)}}
        poses[f"shin_{s}"] = {0: {}, 8: {"rot": (0, side * bend, 0)}}
    poses["forearm_r"] = {0: {}, 8: {"rot": (0, -55, 0)}}
    poses["head"][8] = {"rot": (0, 0, 25)}
    rig.animate(skeleton, "down", 8, poses)
