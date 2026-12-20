"""P1 - Build a metric humanoid test rig (技术验证骨架, NOT the princess art).

Why this exists: the pipeline can only be called "verified" once a *humanoid*
skeleton actually carries a full VMD dance and exports to USDZ with animation.
No licence-clean princess PMX could be obtained without bypassing a login, so
this tool builds a neutral, clearly-labelled rig whose bones use the MMD
standard names the CC0 dance animates. It proves the *technical*链路; the art
still has to come from a licensed model (see docs/progress.md).

Deliberately NOT a character: simple capsule boxes, no textures, no face.

Usage:
    blender --background --factory-startup --python tools/mmd_import/build_template_rig.py -- \
        --blend assets/intermediate/samples/humanoid_template.blend \
        --report assets/intermediate/reports/template_rig.json
"""

from __future__ import annotations

import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common import mmd_env  # noqa: E402
from common.reports import Report, parse_cli  # noqa: E402

# name, parent, head, tail  (metres, Z-up, character faces +Y, 左 = +X side)
BONES = [
    ("グルーブ", None, (0, 0, 0.00), (0, 0, 0.12)),
    ("センター", "グルーブ", (0, 0, 0.90), (0, 0, 1.00)),
    ("下半身", "センター", (0, 0, 0.90), (0, 0, 0.80)),
    ("上半身", "センター", (0, 0, 1.00), (0, 0, 1.20)),
    ("上半身2", "上半身", (0, 0, 1.20), (0, 0, 1.35)),
    ("首", "上半身2", (0, 0, 1.35), (0, 0, 1.43)),
    ("頭", "首", (0, 0, 1.43), (0, 0, 1.62)),
    ("両目", "頭", (0, 0.07, 1.50), (0, 0.14, 1.50)),
]

# arms: (side sign, side label)
ARM_LIMBS = {
    "肩": ((0.03, 0, 1.335), (0.16, 0, 1.325)),
    "腕": ((0.16, 0, 1.325), (0.42, 0, 1.28)),
    "ひじ": ((0.42, 0, 1.28), (0.65, 0, 1.24)),
    "手首": ((0.65, 0, 1.24), (0.73, 0, 1.23)),
}

FINGER_CHAINS = {
    "親指０": ((0.73, 0.02, 1.225), (0.755, 0.045, 1.222)),
    "親指１": ((0.755, 0.045, 1.222), (0.775, 0.065, 1.220)),
    "親指２": ((0.775, 0.065, 1.220), (0.790, 0.080, 1.218)),
    "人指１": ((0.735, 0.005, 1.232), (0.775, 0.008, 1.230)),
    "人指２": ((0.775, 0.008, 1.230), (0.805, 0.010, 1.228)),
    "人指３": ((0.805, 0.010, 1.228), (0.828, 0.012, 1.226)),
    "中指１": ((0.735, -0.010, 1.232), (0.778, -0.012, 1.230)),
    "中指２": ((0.778, -0.012, 1.230), (0.810, -0.014, 1.228)),
    "中指３": ((0.810, -0.014, 1.228), (0.835, -0.016, 1.226)),
    "薬指１": ((0.734, -0.025, 1.232), (0.772, -0.028, 1.230)),
    "薬指２": ((0.772, -0.028, 1.230), (0.800, -0.030, 1.228)),
    "薬指３": ((0.800, -0.030, 1.228), (0.822, -0.032, 1.226)),
    "小指１": ((0.732, -0.040, 1.232), (0.763, -0.043, 1.230)),
    "小指２": ((0.763, -0.043, 1.230), (0.786, -0.045, 1.228)),
    "小指３": ((0.786, -0.045, 1.228), (0.804, -0.047, 1.226)),
}
FINGER_PARENTS = {
    "親指１": "親指０", "親指２": "親指１",
    "人指２": "人指１", "人指３": "人指２",
    "中指２": "中指１", "中指３": "中指２",
    "薬指２": "薬指１", "薬指３": "薬指２",
    "小指２": "小指１", "小指３": "小指２",
}

LEG_LIMBS = {
    "足": ((0.09, 0, 0.88), (0.09, 0, 0.48)),
    "ひざ": ((0.09, 0, 0.48), (0.09, 0, 0.10)),
    "足首": ((0.09, 0, 0.10), (0.09, 0.13, 0.05)),
}


def mirrored(point, side):
    return (point[0] * side, point[1], point[2])


def build_bone_specs():
    specs = list(BONES)
    for side, prefix in ((1, "左"), (-1, "右")):
        specs.append((f"{prefix}肩", "上半身2", mirrored(ARM_LIMBS["肩"][0], side),
                      mirrored(ARM_LIMBS["肩"][1], side)))
        specs.append((f"{prefix}腕", f"{prefix}肩", mirrored(ARM_LIMBS["腕"][0], side),
                      mirrored(ARM_LIMBS["腕"][1], side)))
        specs.append((f"{prefix}ひじ", f"{prefix}腕", mirrored(ARM_LIMBS["ひじ"][0], side),
                      mirrored(ARM_LIMBS["ひじ"][1], side)))
        specs.append((f"{prefix}手首", f"{prefix}ひじ", mirrored(ARM_LIMBS["手首"][0], side),
                      mirrored(ARM_LIMBS["手首"][1], side)))
        for finger, (head, tail) in FINGER_CHAINS.items():
            parent = FINGER_PARENTS.get(finger)
            parent_name = f"{prefix}手首" if parent is None else f"{prefix}{parent}"
            specs.append((f"{prefix}{finger}", parent_name, mirrored(head, side),
                          mirrored(tail, side)))
        specs.append((f"{prefix}足", "下半身", mirrored(LEG_LIMBS["足"][0], side),
                      mirrored(LEG_LIMBS["足"][1], side)))
        specs.append((f"{prefix}ひざ", f"{prefix}足", mirrored(LEG_LIMBS["ひざ"][0], side),
                      mirrored(LEG_LIMBS["ひざ"][1], side)))
        specs.append((f"{prefix}足首", f"{prefix}ひざ", mirrored(LEG_LIMBS["足首"][0], side),
                      mirrored(LEG_LIMBS["足首"][1], side)))
        specs.append((f"{prefix}足ＩＫ", "グルーブ", mirrored((0.09, 0.13, 0.05), side),
                      mirrored((0.09, 0.13, 0.12), side)))
    return specs


def make_box(name, head, tail, thickness):
    """A stretched box along the bone, so every bone has deformable geometry."""
    import mathutils

    a = mathutils.Vector(head)
    b = mathutils.Vector(tail)
    axis = b - a
    length = max(axis.length, 0.02)
    perp = mathutils.Vector((0, 0, 1)) if abs(axis.normalized().z) < 0.9 else mathutils.Vector((0, 1, 0))
    side = axis.normalized().cross(perp).normalized()
    perp = side.cross(axis.normalized()).normalized()
    half = thickness / 2.0

    corners = []
    for t, u, v in ((0, -1, -1), (0, 1, -1), (0, 1, 1), (0, -1, 1),
                    (1, -1, -1), (1, 1, -1), (1, 1, 1), (1, -1, 1)):
        corners.append(tuple(a + axis * t + perp * (u * half) + side * (v * half)))
    verts = corners
    faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
             (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]

    import bpy

    mesh = bpy.data.meshes.new(f"{name}_mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(f"{name}_geo", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def run(args):
    import bpy

    report = Report("template_rig", inputs={"blend": os.path.abspath(args.blend)})
    scene = mmd_env.reset_scene()
    scene.render.fps = 30

    arm_data = bpy.data.armatures.new("PrincessAR_TemplateArmature")
    arm_obj = bpy.data.objects.new("PrincessAR_TemplateArmature", arm_data)
    bpy.context.collection.objects.link(arm_obj)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="EDIT")

    specs = build_bone_specs()
    created = {}
    for name, parent, head, tail in specs:
        bone = arm_data.edit_bones.new(name)
        bone.head = head
        bone.tail = tail
        if parent and parent in created:
            bone.parent = created[parent]
            bone.use_connect = False
        created[name] = bone
    bpy.ops.object.mode_set(mode="OBJECT")

    bones = [b.name for b in arm_data.bones]
    report.metric("bone_count", len(bones))
    report.metric("bones", bones)
    report.check("skeleton_built", len(bones) >= 40, {"count": len(bones)}, severity="error")

    # ---- deformable geometry, one box per bone, weight 1.0 ------------------
    geo_objects = []
    for name in bones:
        if name.endswith("ＩＫ") or name == "グルーブ":
            continue  # helper bones stay weightless
        bone = arm_data.bones[name]
        obj = make_box(name, tuple(bone.head_local), tuple(bone.tail_local), 0.045)
        group = obj.vertex_groups.new(name=name)
        group.add(range(len(obj.data.vertices)), 1.0, "REPLACE")
        modifier = obj.modifiers.new(name="Armature", type="ARMATURE")
        modifier.object = arm_obj
        obj.parent = arm_obj
        geo_objects.append(obj)

    meshes = [o for o in geo_objects]
    verts = sum(len(o.data.vertices) for o in meshes)
    tris = sum(len(p.vertices) - 2 for o in meshes for p in o.data.polygons)
    report.metric("mesh_object_count", len(meshes))
    report.metric("vertex_count", verts)
    report.metric("triangle_count", tris)
    report.check("geometry_present", len(meshes) > 0 and verts > 0,
                 {"meshes": len(meshes), "vertices": verts}, severity="error")

    bbox = mmd_env.world_bbox(meshes)
    report.metric("bbox_m", bbox)
    height = bbox["size"][2] if bbox else 0.0
    report.metric("height_m", height)
    report.check("real_world_scale_plausible", 1.2 <= height <= 2.0,
                 {"height_m": height}, severity="error")

    hits = [b for b in mmd_env.MMD_HUMANOID_BONES if b in bones]
    report.metric("mmd_humanoid_bone_hits", hits)
    report.check("mmd_humanoid_skeleton", len(hits) >= 12,
                 {"hits": len(hits), "of": len(mmd_env.MMD_HUMANOID_BONES)}, severity="error")
    report.note("This rig is a technical validation skeleton, not princess art; "
                "it carries no textures and is never shipped.")

    os.makedirs(os.path.dirname(os.path.abspath(args.blend)), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.blend))
    report.check("blend_saved", os.path.isfile(args.blend), args.blend, severity="error")
    report.artifact("blend", os.path.abspath(args.blend))

    data = report.finish(args.report)
    print(f"[template_rig] status={data['status']} bones={len(bones)} height={height:.3f}m")


if __name__ == "__main__":
    parser, script_args = parse_cli()
    parser.add_argument("--blend", required=True)
    parser.add_argument("--report", required=True)
    run(parser.parse_args(script_args))
