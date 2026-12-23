"""Which material still owns geometry above the head? Used to chase the leftover crown."""

from __future__ import annotations

import json
import os
import sys

import bpy

argv = sys.argv
argv = argv[argv.index("--") + 1:] if "--" in argv else []
args = {}
for i, token in enumerate(argv):
    if token.startswith("--") and i + 1 < len(argv):
        args[token[2:]] = argv[i + 1]

bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args["blend"]))

z_min = float(args.get("z", "1.40"))
buckets = {}
for obj in [o for o in bpy.data.objects if o.type == "MESH"]:
    mesh = obj.data
    matrix = obj.matrix_world
    for poly in mesh.polygons:
        zs = [(matrix @ mesh.vertices[i].co).z for i in poly.vertices]
        peak = max(zs)
        if peak < z_min:
            continue
        name = obj.material_slots[poly.material_index].material.name if obj.material_slots else "?"
        entry = buckets.setdefault(name, {"faces": 0, "peak": 0.0})
        entry["faces"] += 1
        entry["peak"] = round(max(entry["peak"], peak), 4)

print(json.dumps({"z_min": z_min, "above": buckets}, ensure_ascii=False, indent=2))
