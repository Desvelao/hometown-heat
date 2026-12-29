"""blender ... --python kit/render.py -- <model>: renders the exported .glb (so the export is what gets
reviewed) into frames, and a manifest that kit/sheets.py lays out."""

import json
import math
import shutil
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from kit import common  # noqa: E402

FORWARD = {"+Z": (0, -1, 0), "-Z": (0, 1, 0), "+X": (1, 0, 0), "-X": (-1, 0, 0)}  # glTF axis -> Blender
YAWS = {"front": 0, "three_quarter": 45, "side": 90, "back": 180}


def linear(hex_color):
    def channel(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    return [channel(int(hex_color[i : i + 2], 16) / 255) for i in (1, 3, 5)] + [1.0]


def paint(meshes, slots):
    """Replace the slot index in the vertex colours by the preview colour, and light them."""
    if not slots:
        return
    mat = bpy.data.materials.new("preview")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputMaterial")
    diffuse = nodes.new("ShaderNodeBsdfDiffuse")
    attribute = nodes.new("ShaderNodeAttribute")
    for obj in meshes:
        colors = obj.data.color_attributes[0]
        attribute.attribute_name = colors.name
        for item in colors.data:
            slot = min(int(item.color[0] * 8), len(slots) - 1)
            item.color = linear(slots[slot]["preview"])
        obj.data.materials.clear()
        obj.data.materials.append(mat)
    links.new(attribute.outputs["Color"], diffuse.inputs["Color"])
    links.new(diffuse.outputs["BSDF"], out.inputs["Surface"])


def setup_scene():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 16
    scene.cycles.use_denoising = False
    scene.cycles.seed = 0
    scene.view_settings.view_transform = "Standard"
    scene.render.image_settings.file_format = "PNG"
    world = bpy.data.worlds.new("sky")
    world.use_nodes = True
    background = world.node_tree.nodes["Background"]
    background.inputs["Color"].default_value = (0.55, 0.55, 0.55, 1.0)
    background.inputs["Strength"].default_value = 0.8
    scene.world = world
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 2.5
    sun.rotation_euler = (math.radians(40), math.radians(-25), 0)
    scene.collection.objects.link(sun)
    bpy.ops.mesh.primitive_plane_add(size=600)
    floor = bpy.context.object
    mat = bpy.data.materials.new("floor")
    mat.use_nodes = True
    mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = linear("#c8bfa8")
    floor.data.materials.append(mat)
    floor.location.z = -0.002
    camera = bpy.data.objects.new("camera", bpy.data.cameras.new("camera"))
    scene.collection.objects.link(camera)
    scene.camera = camera
    return camera


def bounds(meshes):
    """World bounds of the posed meshes."""
    deps = bpy.context.evaluated_depsgraph_get()
    points = []
    for obj in meshes:
        ev = obj.evaluated_get(deps)
        data = ev.to_mesh()
        points += [ev.matrix_world @ v.co for v in data.vertices]
        ev.to_mesh_clear()
    lo = Vector([min(p[i] for p in points) for i in range(3)])
    hi = Vector([max(p[i] for p in points) for i in range(3)])
    return lo, hi


def aim(camera, centre, direction, distance):
    camera.location = centre + direction.normalized() * distance
    camera.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()


def view_direction(forward, view):
    if view == "top":
        return Vector((0, 0, 1)) + forward * -0.001
    d = Matrix.Rotation(math.radians(YAWS[view]), 3, "Z") @ forward
    return d + Vector((0, 0, 0.18))


def shot(path, size, border=None):
    render = bpy.context.scene.render
    render.resolution_x, render.resolution_y = size
    render.use_border = render.use_crop_to_border = border is not None
    if border:
        render.border_min_x, render.border_max_x, render.border_min_y, render.border_max_y = border
    render.filepath = str(path)
    bpy.ops.render.render(write_still=True)


def pose(rig_obj, action):
    data = rig_obj.animation_data
    for track in data.nla_tracks:
        track.mute = True
    data.action = action
    if action and action.slots:
        data.action_slot = action.slots[0]


def main():
    name = sys.argv[sys.argv.index("--") + 1]
    model = common.load_model(name)
    review = model["review"]
    out = common.REVIEW / name
    frames = out / "frames"
    shutil.rmtree(frames, ignore_errors=True)
    frames.mkdir(parents=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(common.output_path(name, model)))
    rigs = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
    # The importer adds a helper mesh (bone shapes): only keep meshes that belong to the model.
    shapes = {b.custom_shape for r in rigs for b in r.pose.bones if b.custom_shape}
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH" and o not in shapes]
    for shape in shapes:
        shape.hide_render = True
    actions = {a.name.split("|")[-1]: a for a in bpy.data.actions}
    paint(meshes, model["slots"])
    camera = setup_scene()
    forward = Vector(FORWARD[model["forward"]])
    for r in rigs:
        if r.animation_data:
            pose(r, None)
        for b in r.pose.bones:
            b.matrix_basis.identity()
    bpy.context.view_layer.update()
    lo, hi = bounds(meshes)
    centre, size = (lo + hi) / 2, max(hi - lo)
    sheets = {}

    camera.data.type = "ORTHO"
    camera.data.ortho_scale = size * 1.35
    views = review.get("turntable", ["front", "three_quarter", "side", "back", "top"])
    row = []
    for view in views:
        aim(camera, centre, view_direction(forward, view), size * 6)
        path = frames / f"turn_{view}.png"
        shot(path, (360, 360))
        row.append({"file": path.name, "label": view})
    sheets["turntable"] = [row]

    count = review.get("frames", 6)
    rows = []
    for anim, action in sorted(actions.items()):
        if not rigs:
            break
        pose(rigs[0], action)
        first, last = action.frame_range
        # Loops end where they start, so the last frame is left out of the samples.
        samples = [round(first + (last - first) * i / count) for i in range(count)]
        samples[-1] = round(last) if anim in review.get("once", []) else samples[-1]
        boxes = []
        for f in samples:
            bpy.context.scene.frame_set(f)
            boxes.append(bounds(meshes))
        a_lo = Vector([min(b[0][i] for b in boxes) for i in range(3)])
        a_hi = Vector([max(b[1][i] for b in boxes) for i in range(3)])
        camera.data.ortho_scale = max(a_hi - a_lo) * 1.35
        for view in review.get("animation_views", ["side", "three_quarter"]):
            row = []
            for i, f in enumerate(samples):
                bpy.context.scene.frame_set(f)
                aim(camera, (a_lo + a_hi) / 2, view_direction(forward, view), size * 6)
                path = frames / f"anim_{anim}_{view}_{i}.png"
                shot(path, (240, 240))
                row.append({"file": path.name, "label": f"{anim} {view} f{f}"})
            rows.append(row)
    if rows:
        sheets["animations"] = rows

    target = review.get("target_camera")
    if target:
        if rigs and rigs[0].animation_data:
            pose(rigs[0], actions.get(target.get("animation", "")))
            bpy.context.scene.frame_set(0)
        width, height = target.get("resolution", [1920, 1080])
        crop = target.get("crop", 96)
        camera.data.type = "PERSP"
        camera.data.sensor_fit = "VERTICAL"
        camera.data.angle_y = math.radians(target["fov_deg"])
        pitch = math.radians(target["pitch_deg"])
        border = (0.5 - crop / 2 / width, 0.5 + crop / 2 / width, 0.5 - crop / 2 / height, 0.5 + crop / 2 / height)
        row = []
        for view, yaw in YAWS.items():
            # The camera circles the model, which shows it walking towards, across and away from the viewer.
            back = Matrix.Rotation(math.radians(yaw), 3, "Z") @ forward
            direction = back * math.cos(pitch) + Vector((0, 0, math.sin(pitch)))
            aim(camera, centre, direction, target["distance"])
            path = frames / f"target_{view}.png"
            shot(path, (width, height), border)
            row.append({"file": path.name, "label": view})
        zoom = target.get("zoom", 4)
        sheets["target"] = [row, [{**c, "zoom": zoom, "label": f"{c['label']} x{zoom}"} for c in row]]

    (frames / "manifest.json").write_text(json.dumps(sheets, indent=2) + "\n")


if __name__ == "__main__":
    main()
