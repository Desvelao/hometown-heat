"""Skeletons and animations. Poses are written in model axes (x right, y back, z up; front is -y), not
in each bone's local frame."""

import math

import bpy
from mathutils import Euler, Quaternion, Vector

FPS = 24


def armature(bones, name="rig"):
    """bones: [(name, head, tail, parent or None)], parents before children."""
    data = bpy.data.armatures.new(name)
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    for bone_name, head, tail, parent in bones:
        bone = data.edit_bones.new(bone_name)
        bone.head, bone.tail = head, tail
        if parent:
            bone.parent = data.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return obj


def animate(obj, name, frames, poses):
    """One animation of `frames` frames at FPS.

    poses: {bone: {frame: {"rot": (x, y, z) in degrees, "loc": (x, y, z) in metres}}}. Every bone gets keys
    (rest pose where none is given), so no animation inherits another's pose.
    """
    unknown = set(poses) - set(obj.data.bones.keys())
    if unknown:
        raise ValueError(f"{name}: no bones {sorted(unknown)}")
    bpy.context.scene.render.fps = FPS
    obj.animation_data_create()
    action = bpy.data.actions.new(name)
    obj.animation_data.action = action
    for bone in obj.pose.bones:
        bone.rotation_mode = "QUATERNION"
        rest = bone.bone.matrix_local.to_3x3()
        keys = dict(poses.get(bone.name, {}))
        if not keys:
            keys = {0: {}, frames: {}}
        previous = Quaternion()
        for frame in sorted(keys):
            pose = keys[frame]
            turn = Euler([math.radians(a) for a in pose.get("rot", (0, 0, 0))], "XYZ").to_matrix()
            q = (rest.inverted() @ turn @ rest).to_quaternion()
            q.make_compatible(previous)
            previous = q
            bone.rotation_quaternion = q
            bone.location = rest.inverted() @ Vector(pose.get("loc", (0, 0, 0)))
            bone.keyframe_insert("rotation_quaternion", frame=frame)
            bone.keyframe_insert("location", frame=frame)
    obj.animation_data.action = None
    track = obj.animation_data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 0, action)
    strip.name = name
    track.mute = True
    for bone in obj.pose.bones:
        bone.rotation_quaternion = Quaternion()
        bone.location = Vector()
