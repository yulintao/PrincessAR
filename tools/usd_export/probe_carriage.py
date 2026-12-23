"""List the carriage's node names, so decoration can key off the existing contract."""

from __future__ import annotations

import json
import os
import sys

import bpy
from mathutils import Vector

argv = sys.argv
argv = argv[argv.index("--") + 1:] if "--" in argv else []
args = {}
for i, token in enumerate(argv):
    if token.startswith("--") and i + 1 < len(argv):
        args[token[2:]] = argv[i + 1]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=os.path.abspath(args["usdz"]))

rows = []
for obj in bpy.data.objects:
    if obj.type != "MESH":
        continue
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for v in obj.data.vertices:
        p = obj.matrix_world @ v.co
        lo = Vector((min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)))
        hi = Vector((max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)))
    rows.append({
        "name": obj.name,
        "parent": obj.parent.name if obj.parent else None,
        "mats": [s.material.name if s.material else None for s in obj.material_slots],
        "min": [round(v, 3) for v in lo],
        "max": [round(v, 3) for v in hi],
        "tris": sum(len(p.vertices) - 2 for p in obj.data.polygons),
    })

out = {"source": os.path.basename(args["usdz"]), "meshes": rows}
print(json.dumps(out, ensure_ascii=False, indent=1))
