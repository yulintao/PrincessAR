"""Read out where the eyes actually are, plus the rig that has to carry them.

The full asset is what the iPhone loads, and it still wears the ice crown and its
eyes read as empty sockets (the PMX textures never shipped). To fix both we have
to work on the skinned asset, which means knowing: which material slots hold the
crown / eye cards, where those slots sit in world space, and which bone owns the
head so a new eyeball can be weighted to it.

Usage:
    blender --background --factory-startup --python tools/usd_export/probe_eyes.py -- \
        --usdz ios/PrincessAR/Resources/PrincessAnastasia.usdz \
        --report assets/intermediate/reports/eyes_probe.json
"""

from __future__ import annotations

import json
import os
import sys

import bpy
from mathutils import Vector

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

EYE_PATTERNS = ["白目", "目", "目光", "星目", "睫眉"]
ORNAMENT_PATTERNS = ["冰冠", "头饰", "裙饰1", "裙饰3"]


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    args = {"usdz": "", "report": ""}
    for i, token in enumerate(argv):
        if token.startswith("--") and i + 1 < len(argv):
            args[token[2:]] = argv[i + 1]
    return args


def slot_bounds(obj, material_index, depsgraph):
    """World-space bounds of the faces using one material slot."""
    mesh = obj.data
    bm_verts = set()
    for poly in mesh.polygons:
        if poly.material_index == material_index:
            bm_verts.update(poly.vertices)
    if not bm_verts:
        return None
    matrix = obj.matrix_world
    points = [matrix @ mesh.vertices[i].co for i in bm_verts]
    lo = Vector((min(p.x for p in points), min(p.y for p in points), min(p.z for p in points)))
    hi = Vector((max(p.x for p in points), max(p.y for p in points), max(p.z for p in points)))
    centre = (lo + hi) / 2.0
    faces = sum(1 for poly in mesh.polygons if poly.material_index == material_index)
    return {
        "min": [round(v, 4) for v in lo],
        "max": [round(v, 4) for v in hi],
        "centre": [round(v, 4) for v in centre],
        "size": [round(hi[i] - lo[i], 4) for i in range(3)],
        "faces": faces,
    }


def main():
    args = parse_args()
    usdz = os.path.abspath(args["usdz"])
    report_path = os.path.abspath(args["report"])
    os.makedirs(os.path.dirname(report_path), exist_ok=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=usdz)
    depsgraph = bpy.context.evaluated_depsgraph_get()

    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    armatures = [o for o in bpy.data.objects if o.type == "ARMATURE"]

    out = {
        "source": os.path.basename(usdz),
        "mesh_objects": [],
        "armatures": [],
        "slots": {},
    }
    for obj in meshes:
        entry = {
            "name": obj.name,
            "vertices": len(obj.data.vertices),
            "polygons": len(obj.data.polygons),
            "slots": len(obj.material_slots),
            "modifiers": [m.type for m in obj.modifiers],
            "vertex_groups": len(obj.vertex_groups),
            "parent": obj.parent.name if obj.parent else None,
        }
        out["mesh_objects"].append(entry)
        lo = Vector((1e9, 1e9, 1e9))
        hi = Vector((-1e9, -1e9, -1e9))
        for v in obj.data.vertices:
            p = obj.matrix_world @ v.co
            lo = Vector((min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)))
            hi = Vector((max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)))
        entry["world_bounds"] = {
            "min": [round(v, 4) for v in lo],
            "max": [round(v, 4) for v in hi],
        }
        for index, slot in enumerate(obj.material_slots):
            name = slot.material.name if slot.material else f"<empty:{index}>"
            bounds = slot_bounds(obj, index, depsgraph)
            tags = []
            for pat in EYE_PATTERNS:
                if pat in name:
                    tags.append(f"eye:{pat}")
            for pat in ORNAMENT_PATTERNS:
                if pat in name:
                    tags.append(f"ornament:{pat}")
            out["slots"].setdefault(name, {
                "index": index,
                "object": obj.name,
                "tags": tags,
                "bounds": bounds,
            })

    for arm in armatures:
        bones = []
        for bone in arm.data.bones:
            head = arm.matrix_world @ bone.head_local
            bones.append({
                "name": bone.name,
                "head": [round(v, 4) for v in head],
                "children": len(bone.children),
                "parent": bone.parent.name if bone.parent else None,
            })
        out["armatures"].append({
            "name": arm.name,
            "bones": len(bones),
            "actions": [a.name for a in bpy.data.actions],
            # The head bone is whichever bone's head sits highest in the middle of the
            # face column: report the top 12 by height so a human can pick.
            "top_bones": sorted(bones, key=lambda b: -b["head"][2])[:12],
        })

    with open(report_path, "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=2)
    print(json.dumps({k: (v if k != "slots" else len(v)) for k, v in out.items()}, ensure_ascii=False))


main()
