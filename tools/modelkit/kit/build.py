"""blender ... --python kit/build.py -- <model>: runs models/<model>/build.py, checks the budgets and
exports the .glb. Nothing is written over the old .glb when a check fails."""

import importlib.util
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from kit import common, mesh, rig  # noqa: E402


def stats():
    """Measured in the rest pose, before the model is turned to its forward axis (z up)."""
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    armatures = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
    points, triangles, surfaces, unweighted = [], 0, 0, 0
    for obj in meshes:
        obj.data.calc_loop_triangles()
        triangles += len(obj.data.loop_triangles)
        surfaces += max(1, len(obj.data.materials))
        points += [obj.matrix_world @ v.co for v in obj.data.vertices]
        if armatures:
            unweighted += sum(1 for v in obj.data.vertices if not v.groups)
    if not points:
        raise SystemExit("the model has no mesh")
    lo = [min(p[i] for p in points) for i in range(3)]
    hi = [max(p[i] for p in points) for i in range(3)]
    animations = {}
    for obj in armatures:
        if obj.animation_data:
            for track in obj.animation_data.nla_tracks:
                strip = track.strips[0]
                animations[track.name] = round((strip.action_frame_end - strip.action_frame_start) / rig.FPS, 3)
    return {
        "triangles": triangles,
        "surfaces": surfaces,
        "size": {"width": round(hi[0] - lo[0], 3), "depth": round(hi[1] - lo[1], 3), "height": round(hi[2] - lo[2], 3)},
        "floor": round(lo[2], 3),
        "bones": sum(len(o.data.bones) for o in armatures),
        "unweighted_vertices": unweighted,
        "animations": animations,
    }


def problems(report, budgets):
    out = []
    for key, field in (("max_triangles", "triangles"), ("max_bones", "bones"), ("max_surfaces", "surfaces")):
        if key in budgets and report[field] > budgets[key]:
            out.append(f"{field} {report[field]} > {budgets[key]}")
    if "height" in budgets:
        low, high = budgets["height"]
        if not low <= report["size"]["height"] <= high:
            out.append(f"height {report['size']['height']} m outside {low}..{high}")
    for side in ("width", "depth"):
        if side in budgets and not budgets[side][0] <= report["size"][side] <= budgets[side][1]:
            out.append(f"{side} {report['size'][side]} m outside {budgets[side][0]}..{budgets[side][1]}")
    if "floor_tolerance" in budgets and abs(report["floor"]) > budgets["floor_tolerance"]:
        out.append(f"lowest point at z={report['floor']}, should be on the ground")
    for name in budgets.get("animations", []):
        if name not in report["animations"]:
            out.append(f"missing animation {name!r}")
    if report["unweighted_vertices"]:
        out.append(f"{report['unweighted_vertices']} vertices without a bone")
    return out


def turn_to(forward):
    """Models are built facing -y (glTF +Z); turn the data so they face `forward` after export."""
    angles = {"+Z": 0.0, "-Z": math.pi, "+X": math.pi / 2, "-X": -math.pi / 2}
    if forward not in angles:
        raise SystemExit(f"forward must be one of {sorted(angles)}")
    for obj in bpy.context.scene.objects:
        if obj.type in ("MESH", "ARMATURE"):
            obj.data.transform(Matrix.Rotation(angles[forward], 4, "Z"))


def bake_outline_normals():
    """After the turn, so they are in glTF axes (y up), as the positions will be."""
    for obj in bpy.context.scene.objects:
        if obj.type == "MESH" and obj.get("outline_normals"):
            normals = obj.data.vertex_normals
            colors = obj.data.color_attributes["slot"]
            for i, item in enumerate(colors.data):
                n = normals[i].vector
                item.color = (item.color[0], n.x * 0.5 + 0.5, n.z * 0.5 + 0.5, -n.y * 0.5 + 0.5)


def main():
    name = sys.argv[sys.argv.index("--") + 1]
    model = common.load_model(name)
    folder = common.model_dir(name)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = rig.FPS
    sys.path.insert(0, str(folder.parent))  # code that several models share: models/_<name>.py
    spec = importlib.util.spec_from_file_location("model_build", folder / "build.py")
    script = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(script)
    script.build(common.load_json(folder / "params.json"), mesh, rig)

    report = stats()
    failed = problems(report, model["budgets"])
    review = common.REVIEW / name
    review.mkdir(parents=True, exist_ok=True)
    (common.REVIEW / ".gdignore").touch()  # keeps a Godot project from importing the renders
    (review / "report.json").write_text(json.dumps({**report, "problems": failed}, indent=2) + "\n")
    print("report:", json.dumps(report))
    if failed:
        raise SystemExit("budget check failed:\n  " + "\n  ".join(failed))

    turn_to(model["forward"])
    bake_outline_normals()
    out = common.output_path(name, model)
    out.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(out),
        export_format="GLB",
        export_yup=True,
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_vertex_color="ACTIVE",
    )
    print("exported:", out)


if __name__ == "__main__":
    main()
