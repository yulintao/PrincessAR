"""按材质子集统计几何范围，用来抓"头顶那对黑色尖角"到底是哪个子集。

用法：
  blender -b assets/intermediate/preview_posed.blend --python tools/usd_export/inspect_subsets.py
"""

import bpy
import json
import sys

obj = None
for candidate in bpy.data.objects:
    if candidate.type == 'MESH' and len(candidate.data.polygons) > 1000:
        obj = candidate
        break

if obj is None:
    print("SUBSETS: no mesh")
    sys.exit(0)

mesh = obj.data
mats = [m.name if m else "<none>" for m in obj.data.materials]
rows = {}

for poly in mesh.polygons:
    idx = poly.material_index
    row = rows.setdefault(idx, {
        "material": mats[idx] if idx < len(mats) else "<none>",
        "faces": 0,
        "z_min": 1e9, "z_max": -1e9,
        "x_min": 1e9, "x_max": -1e9,
        "y_min": 1e9, "y_max": -1e9,
    })
    row["faces"] += 1
    for vi in poly.vertices:
        co = mesh.vertices[vi].co
        row["z_min"] = min(row["z_min"], co.z)
        row["z_max"] = max(row["z_max"], co.z)
        row["x_min"] = min(row["x_min"], co.x)
        row["x_max"] = max(row["x_max"], co.x)
        row["y_min"] = min(row["y_min"], co.y)
        row["y_max"] = max(row["y_max"], co.y)

ordered = [dict(index=i, **rows[i]) for i in sorted(rows)]
print("SUBSETS: " + json.dumps(ordered, ensure_ascii=False))

# 头顶:只关心 z 很高的子集,方便一眼看出谁是那对尖角。
head = [r for r in ordered if r["z_max"] > 1.55]
print("HEAD: " + json.dumps([{k: (round(v, 3) if isinstance(v, float) else v)
                              for k, v in r.items()} for r in head],
                            ensure_ascii=False))
