"""Low-poly shapes joined into one mesh: each part has a colour slot and a bone.

The slot is stored in vertex colour red as (slot + 0.5) / SLOTS, so one surface can carry several
tintable colours: a shader reads floor(COLOR.r * 8).
"""

import math

import bmesh
import bpy
from mathutils import Vector

SLOTS = 8


class Mesh:
    def __init__(self):
        self.verts = []
        self.faces = []
        self.slots = []  # per vertex
        self.bones = []  # per vertex, None for a static mesh

    def _add(self, verts, faces, slot, bone):
        if not 0 <= slot < SLOTS:
            raise ValueError(f"slot {slot} out of 0..{SLOTS - 1}")
        base = len(self.verts)
        self.verts.extend(verts)
        self.faces.extend([base + i for i in f] for f in faces)
        self.slots.extend([slot] * len(verts))
        self.bones.extend([bone] * len(verts))

    def _rings(self, rings, first, last, segments, slot, bone):
        """Closed shell from a pole, rings of (centre, u, v, rx, ry) and another pole."""
        verts = [first]
        for centre, u, v, rx, ry in rings:
            for i in range(segments):
                a = 2 * math.pi * i / segments
                verts.append(centre + u * (math.cos(a) * rx) + v * (math.sin(a) * ry))
        verts.append(last)
        end = len(verts) - 1
        faces = []
        for i in range(segments):
            j = (i + 1) % segments
            faces.append([0, 1 + j, 1 + i])
            for r in range(len(rings) - 1):
                a, b = 1 + r * segments, 1 + (r + 1) * segments
                faces.append([a + i, a + j, b + j, b + i])
            top = 1 + (len(rings) - 1) * segments
            faces.append([end, top + i, top + j])
        self._add(verts, faces, slot, bone)

    def ellipsoid(self, centre, radii, slot, bone=None, segments=10, rings=6):
        c = Vector(centre)
        rx, ry, rz = radii
        u, v = Vector((1, 0, 0)), Vector((0, 1, 0))
        loops = []
        for r in range(1, rings):
            a = -math.pi / 2 + math.pi * r / rings
            loops.append((c + Vector((0, 0, math.sin(a) * rz)), u, v, math.cos(a) * rx, math.cos(a) * ry))
        self._rings(loops, c - Vector((0, 0, rz)), c + Vector((0, 0, rz)), segments, slot, bone)

    def capsule(self, start, end, r_start, r_end, slot, bone=None, segments=8):
        """A rounded, tapered limb from `start` to `end`; the caps reach past both points."""
        a, b = Vector(start), Vector(end)
        axis = (b - a).normalized()
        side = Vector((1, 0, 0)) if abs(axis.x) < 0.9 else Vector((0, 1, 0))
        u = (side - axis * side.dot(axis)).normalized()
        v = axis.cross(u)
        k = math.cos(math.pi / 4)
        loops = [
            (a - axis * (r_start * k), u, v, r_start * k, r_start * k),
            (a, u, v, r_start, r_start),
            (b, u, v, r_end, r_end),
            (b + axis * (r_end * k), u, v, r_end * k, r_end * k),
        ]
        self._rings(loops, a - axis * r_start, b + axis * r_end, segments, slot, bone)

    def box(self, centre, size, slot, bone=None):
        c, h = Vector(centre), Vector(size) / 2
        verts = [c + Vector((x * h.x, y * h.y, z * h.z)) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
        faces = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
        self._add(verts, faces, slot, bone)

    def prism(self, profile, slot, bone=None):
        """A side profile extruded sideways: [(y, z, half_width), ...] around the outline, in order. Different
        half widths taper it (a car cabin narrowing towards the roof)."""
        n = len(profile)
        verts = [Vector((side * w, y, z)) for side in (-1, 1) for y, z, w in profile]
        faces = [list(range(n)), [n + i for i in reversed(range(n))]]
        for i in range(n):
            j = (i + 1) % n
            faces.append([i, n + i, n + j, j])
        self._add(verts, faces, slot, bone)

    def cylinder(self, centre, radius, length, slot, bone=None, segments=10, axis="x"):
        """A closed cylinder lying along `axis` (a wheel: "x")."""
        c = Vector(centre)
        a, u, v = {"x": ((1, 0, 0), (0, 1, 0), (0, 0, 1)), "y": ((0, 1, 0), (0, 0, 1), (1, 0, 0)),
                   "z": ((0, 0, 1), (1, 0, 0), (0, 1, 0))}[axis]
        a, u, v = Vector(a) * (length / 2), Vector(u), Vector(v)
        ring = [u * (math.cos(t) * radius) + v * (math.sin(t) * radius)
                for t in (2 * math.pi * i / segments for i in range(segments))]
        verts = [c - a + p for p in ring] + [c + a + p for p in ring]
        faces = [list(reversed(range(segments))), [segments + i for i in range(segments)]]
        for i in range(segments):
            j = (i + 1) % segments
            faces.append([i, j, segments + j, segments + i])
        self._add(verts, faces, slot, bone)

    def finish(self, name, armature=None, smooth=True):
        """The Blender object: outward faces, slot colours, weights. With `smooth` off the faces are flat and
        the export also stores each vertex's smoothed normal in vertex colour G, B, A (as n * 0.5 + 0.5),
        for an outline that pushes along it without splitting at hard edges."""
        data = bpy.data.meshes.new(name)
        data.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        bm = bmesh.new()
        bm.from_mesh(data)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(data)
        bm.free()
        data.polygons.foreach_set("use_smooth", [smooth] * len(data.polygons))
        colors = data.color_attributes.new("slot", "FLOAT_COLOR", "POINT")
        for i, slot in enumerate(self.slots):
            colors.data[i].color = ((slot + 0.5) / SLOTS, 0.0, 0.0, 1.0)
        data.materials.append(bpy.data.materials.new(name))
        obj = bpy.data.objects.new(name, data)
        obj["outline_normals"] = not smooth
        bpy.context.collection.objects.link(obj)
        if armature is not None:
            for bone in sorted({b for b in self.bones if b is not None}):
                if bone not in armature.data.bones:
                    raise ValueError(f"no bone {bone!r}")
                group = obj.vertex_groups.new(name=bone)
                group.add([i for i, b in enumerate(self.bones) if b == bone], 1.0, "REPLACE")
            obj.parent = armature
            obj.modifiers.new("armature", "ARMATURE").object = armature
        return obj
