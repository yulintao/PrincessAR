"""Build a low-poly preview LOD for the princess.

Why: the full asset is 83k triangles over 772 joints; on the iOS Simulator RealityKit
takes >120 s to decode it, so the preview stage shows an empty floor for minutes.
The preview stage does not need skinning or the dance clip -- it needs a shape you
can recognise and rotate. So: import the USDZ, drop armatures/animations, decimate
every mesh, shrink textures, save a .blend, and let export_usd.py package it.

Usage:
    blender --background --factory-startup --python tools/usd_export/make_preview_lod.py -- \
        --usdz ios/PrincessAR/Resources/PrincessAnastasia.usdz \
        --blend assets/intermediate/preview_lod.blend \
        --report assets/intermediate/reports/preview_lod.json \
        --ratio 0.10 --texture 512
"""

from __future__ import annotations

import json
import os
import sys

import bpy

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    args = {"ratio": 0.10, "texture": 512}
    for i, token in enumerate(argv):
        if token.startswith("--") and i + 1 < len(argv):
            args[token[2:]] = argv[i + 1]
    args["ratio"] = float(args["ratio"])
    args["texture"] = int(args["texture"])
    return args


def main():
    args = parse_args()
    usdz = os.path.abspath(args["usdz"])
    blend_out = os.path.abspath(args["blend"])
    report_path = os.path.abspath(args["report"])
    for path in (blend_out, report_path):
        os.makedirs(os.path.dirname(path), exist_ok=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=usdz)

    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    armatures = [o for o in bpy.data.objects if o.type == "ARMATURE"]

    tri_before = 0
    for obj in meshes:
        mesh = obj.data
        tri_before += sum(len(p.vertices) - 2 for p in mesh.polygons)

    # Skinning is useless without a rig, and an Armature modifier blocks nothing here
    # but keeps the dependency alive; drop the modifiers first, then the rigs.
    for obj in meshes:
        for mod in list(obj.modifiers):
            obj.modifiers.remove(mod)
        # Un-parent while keeping the transform so the model stays in place.
        if obj.parent is not None and obj.parent.type == "ARMATURE":
            world = obj.matrix_world.copy()
            obj.parent = None
            obj.matrix_world = world

    for obj in armatures:
        bpy.data.objects.remove(obj, do_unlink=True)
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)

    # Decimate: apply through an override because modifier_apply needs an active object.
    for obj in meshes:
        mod = obj.modifiers.new(name="PreviewDecimate", type="DECIMATE")
        mod.ratio = args["ratio"]
        with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
            try:
                bpy.ops.object.modifier_apply(modifier=mod.name)
            except RuntimeError as exc:  # e.g. multi-user mesh
                print(f"decimate skipped for {obj.name}: {exc}")
                obj.modifiers.remove(mod)

    for image in bpy.data.images:
        if image.size[0] > args["texture"] or image.size[1] > args["texture"]:
            image.scale(args["texture"], args["texture"])

    tri_after = 0
    for obj in meshes:
        tri_after += sum(len(p.vertices) - 2 for p in obj.data.polygons)

    bpy.ops.wm.save_as_mainfile(filepath=blend_out)

    report = {
        "status": "passed",
        "source": os.path.basename(usdz),
        "blend": os.path.relpath(blend_out, PROJECT_ROOT).replace("\\", "/"),
        "decimate_ratio": args["ratio"],
        "texture_max": args["texture"],
        "mesh_objects": len(meshes),
        "triangles_before": tri_before,
        "triangles_after": tri_after,
        "triangles_removed_ratio": round(1 - tri_after / tri_before, 4) if tri_before else 0,
    }
    with open(report_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, ensure_ascii=False, indent=2)
    print(json.dumps(report, ensure_ascii=False))


main()
