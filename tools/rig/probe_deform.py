"""
probe_deform.py — 数值验证"骨骼到底有没有带动网格"

渲染帧容易被长裙、披帛挡住，看不出腿动没动。这个脚本直接比顶点位置：
  1. 记录绑定后的 evaluated mesh（含 Armature 形变）顶点；
  2. 给某根骨加旋转，再取一次；
  3. 按区域（腿 / 裙摆 / 头 / 手臂）分别统计平均位移。

用法：
  blender -b --factory-startup --python probe_deform.py -- <in.blend> [bone euler_x_deg ...]
  例：... -- model.blend 足_L -42 ひざ_L 55
"""

import json
import math
import sys
import traceback

import bpy


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not a:
        raise SystemExit("usage: probe_deform.py -- <in.blend> [bone deg ...]")
    src = a[0]
    pairs = []
    rest = a[1:]
    for i in range(0, len(rest) - 1, 2):
        try:
            pairs.append((rest[i], float(rest[i + 1])))
        except ValueError:
            pass
    return src, pairs


def eval_positions(obj):
    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    deps.update()
    ev = obj.evaluated_get(deps)
    mesh = ev.to_mesh()
    mw = obj.matrix_world
    pts = [mw @ v.co for v in mesh.vertices]
    ev.to_mesh_clear()
    return pts


def main():
    src, pairs = args()
    bpy.ops.wm.open_mainfile(filepath=src)

    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    arm = max(arms, key=lambda o: len(o.data.bones))
    body = max([o for o in bpy.data.objects if o.type == "MESH"], key=lambda o: len(o.data.polygons))

    print("pose_position =", arm.data.pose_position)
    print("armature =", arm.name, "bones =", len(arm.data.bones))

    # 权重分区（用顶点组名字判，和加裙摆骨时一致）
    leg_keys = ("足", "ひざ", "つま先", "太もも", "leg", "foot", "toe", "knee", "thigh")
    arm_keys = ("腕", "ひじ", "手首", "arm", "hand", "elbow")
    head_keys = ("頭", "首", "髪", "head", "hair", "neck")
    grp = {g.index: g.name for g in body.vertex_groups}

    zones = {"leg": [], "skirt": [], "arm": [], "head": [], "other": []}
    for v in body.data.vertices:
        names = [(grp[g.group], g.weight) for g in v.groups if g.group in grp]
        total = sum(w for _, w in names) or 1.0
        best = max(names, key=lambda x: x[1])[0] if names else ""
        if any(k in best.lower() or k in best for k in leg_keys):
            zones["leg"].append(v.index)
        elif best.startswith("Skirt"):
            zones["skirt"].append(v.index)
        elif any(k in best.lower() or k in best for k in arm_keys):
            zones["arm"].append(v.index)
        elif any(k in best.lower() or k in best for k in head_keys):
            zones["head"].append(v.index)
        else:
            zones["other"].append(v.index)

    base = eval_positions(body)

    for name, deg in pairs:
        if name not in arm.pose.bones:
            print(f"!! bone not found: {name}")
            continue
        pb = arm.pose.bones[name]
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (math.radians(deg), 0.0, 0.0)
    bpy.context.view_layer.update()

    now = eval_positions(body)

    # 同时记录骨骼层的位置，区分"骨没动"和"骨动了但网格没跟上"
    pose_bone_probe = {}
    for name, deg in pairs:
        if name in arm.pose.bones:
            pb = arm.pose.bones[name]
            pose_bone_probe[name] = {
                "head_world": [round(x, 5) for x in (arm.matrix_world @ pb.head)],
                "tail_world": [round(x, 5) for x in (arm.matrix_world @ pb.tail)],
                "has_constraints": len(pb.constraints),
                "lock_rot": [pb.lock_rotation[0], pb.lock_rotation[1], pb.lock_rotation[2]],
                "influence": round(pb.custom_shape_translation.length, 6) if pb.custom_shape else None,
            }

    report = {"source": src, "pose_position": arm.data.pose_position,
              "applied": pairs, "moved_vertices": 0, "zones": {}}
    moved = 0
    for li, p in enumerate(now):
        if (p - base[li]).length > 1e-5:
            moved += 1
    report["moved_vertices"] = moved
    report["pose_bones"] = pose_bone_probe
    mods = [{"type": m.type, "object": getattr(m, "object", None).name if getattr(m, "object", None) else None,
             "use_vertex_groups": getattr(m, "use_vertex_groups", None)} for m in body.modifiers]
    report["body_modifiers"] = mods

    for zname, idxs in zones.items():
        if not idxs:
            report["zones"][zname] = {"count": 0}
            continue
        d = [(now[i] - base[i]).length for i in idxs]
        d_sorted = sorted(d)
        report["zones"][zname] = {
            "count": len(idxs),
            "mean_mm": round(sum(d) / len(d) * 1000, 3),
            "p95_mm": round(d_sorted[int(len(d) * 0.95)] * 1000, 3),
            "max_mm": round(d_sorted[-1] * 1000, 3),
        }

    print(json.dumps(report, ensure_ascii=False, indent=2))


try:
    main()
except SystemExit:
    raise
except Exception:
    traceback.print_exc()
    sys.exit(1)
