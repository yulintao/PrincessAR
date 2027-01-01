"""
map_deform_bones.py — 搞清"哪根骨真的带动网格"

PrincessAR 的 MMD 资产是双骨架结构：标准骨（足_L / ひざ_L / 腰 …）负责命名与层级，
真正挂权重的却是 D 骨（足D_L / ひざD_L …）。旋转标准骨，网格一动不动；
旋转 D 骨，腿部顶点位移 45 mm。Unity Humanoid 重定向默认按标准骨名找骨，
如果不先把这层关系桥接起来，任何动作动到 iOS 上都是"骨架在动、人物不动"。

这个脚本输出 Unity Humanoid 15 骨 + 手指的对照表：
  标准骨名 / 是否存在 / 自身权重顶点数 / 对应 D 骨 / D 骨权重顶点数 / 两骨 head 距离 / D 骨是否被约束或驱动

用法：
  blender -b --factory-startup --python map_deform_bones.py -- <in.blend> [out.json]
"""

import json
import sys
import traceback

import bpy

HUMANOID = [
    ("Hips", ["腰", "下半身", "センター"]),
    ("Spine", ["上半身", "上半身2", " Spine"]),
    ("Chest", ["上半身2", "上半身3", "胸"]),
    ("Neck", ["首"]),
    ("Head", ["頭"]),
    ("LeftShoulder", ["肩_L"]),
    ("RightShoulder", ["肩_R"]),
    ("LeftUpperArm", ["腕_L"]),
    ("RightUpperArm", ["腕_R"]),
    ("LeftLowerArm", ["ひじ_L"]),
    ("RightLowerArm", ["ひじ_R"]),
    ("LeftHand", ["手首_L"]),
    ("RightHand", ["手首_R"]),
    ("LeftUpperLeg", ["足_L"]),
    ("RightUpperLeg", ["足_R"]),
    ("LeftLowerLeg", ["ひざ_L"]),
    ("RightLowerLeg", ["ひざ_R"]),
    ("LeftFoot", ["足首_L"]),
    ("RightFoot", ["足首_R"]),
    ("LeftToes", ["つま先_L"]),
    ("RightToes", ["つま先_R"]),
]


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not a:
        raise SystemExit("usage: map_deform_bones.py -- <in.blend> [out.json]")
    return a[0], (a[1] if len(a) > 1 else None)


def d_candidates(name):
    """MMD 变形骨常见命名：足_L -> 足D_L；也兼容 D足_L、足_L_D。"""
    out = []
    if "_" in name:
        base, side = name.rsplit("_", 1)
        out += [f"{base}D_{side}", f"D{base}_{side}", f"{name}_D", f"{base}_{side}D"]
    out += [f"{name}D", f"D{name}"]
    return out


def main():
    src, out = args()
    bpy.ops.wm.open_mainfile(filepath=src)

    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    arm = max(arms, key=lambda o: len(o.data.bones))
    body = max([o for o in bpy.data.objects if o.type == "MESH"], key=lambda o: len(o.data.polygons))

    grp = {g.index: g.name for g in body.vertex_groups}
    weight_count = {}
    for v in body.data.vertices:
        for g in v.groups:
            n = grp.get(g.group)
            if n and g.weight > 1e-4:
                weight_count[n] = weight_count.get(n, 0) + 1

    bones = {b.name: b for b in arm.data.bones}
    rows = []
    for label, names in HUMANOID:
        found = next((n for n in names if n in bones), None)
        row = {"humanoid": label, "bone": found, "self_weighted_verts": weight_count.get(found, 0) if found else 0}

        dname = None
        if found:
            for cand in d_candidates(found):
                if cand in bones and weight_count.get(cand, 0) > 0:
                    dname = cand
                    break
        row["deform_bone"] = dname
        row["deform_weighted_verts"] = weight_count.get(dname, 0) if dname else 0

        if found and dname:
            b1, b2 = bones[found], bones[dname]
            row["head_gap_cm"] = round((b1.head_local - b2.head_local).length * 100, 2)
            row["is_parent"] = (b2.parent.name == found) if b2.parent else False
            pb = arm.pose.bones[dname]
            row["deform_constraints"] = [c.type for c in pb.constraints]
            row["deform_has_driver"] = bool(pb.id_data.animation_data and
                                            pb.id_data.animation_data.drivers.find(f'pose.bones["{dname}"].rotation_euler'))
        rows.append(row)

    ready = [r for r in rows if r["self_weighted_verts"] > 0]
    bridged = [r for r in rows if r["self_weighted_verts"] == 0 and r["deform_weighted_verts"] > 0]

    report = {
        "source": src,
        "armature": arm.name,
        "bones": len(arm.data.bones),
        "vertex_groups": len(body.vertex_groups),
        "humanoid_total": len(rows),
        "humanoid_directly_weighted": len(ready),
        "humanoid_needs_deform_bridge": len(bridged),
        "rows": rows,
    }
    text = json.dumps(report, ensure_ascii=False, indent=2)
    print(text)
    if out:
        with open(out, "w", encoding="utf-8") as f:
            f.write(text)
        print("JSON ->", out)


try:
    main()
except SystemExit:
    raise
except Exception:
    traceback.print_exc()
    sys.exit(1)
