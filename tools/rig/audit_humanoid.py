"""
audit_humanoid.py — 骨架合格性审计（Blender 5.x 无界面运行）

目的：在把公主交给 Unity 之前，先回答一个会决定后面一切的问题——
      这副骨架能不能映射成 Unity 的 Humanoid？
      不能的话，后面所有动作重定向（Mixamo / Rokoko / 自有 VMD）全部无效，
      只能在原骨架上手 K 每一根骨骼。

用法：
  blender -b --factory-startup --python audit_humanoid.py -- <模型.blend|.fbx|.glb> <输出.json>

判据来源：Unity Mecanim Humanoid 的必需骨骼（15 根）+ 可选胸口/手指/眼睛。
骨骼名兼容三种常见命名：MMD 日文名（センター/上半身/左腕…）、英文（Hips/Spine/LeftUpperArm…）、
中英混写（如 UpperArm_L）。
"""

import json
import os
import re
import sys
import traceback

import bpy

# ---------------------------------------------------------------- 参数

def args_after_dashes():
    if "--" in sys.argv:
        return sys.argv[sys.argv.index("--") + 1:]
    return []

# ---------------------------------------------------------------- 名称归一化

def norm(name):
    n = name.lower()
    for ch in ("_", ".", "-", " ", "|", ":"):
        n = n.replace(ch, "")
    return n

def side_of(name):
    """返回 'Left' / 'Right' / ''。"""
    if "左" in name:
        return "Left"
    if "右" in name:
        return "Right"
    toks = [t for t in re.split(r"[^A-Za-z]+", name.lower()) if t]
    if any(t in ("l", "left", "lf") for t in toks):
        return "Left"
    if any(t in ("r", "right", "rt") for t in toks):
        return "Right"
    return ""

# ---------------------------------------------------------------- Humanoid 表

# (Unity 骨骼名, 需要哪一侧 or None, 候选关键词)
HUMANOID_TABLE = [
    ("Hips",       None,   ["hips", "pelvis", "センター", "center", "root", "下半身", "腰"]),
    ("Spine",      None,   ["spine", "上半身"]),
    ("Chest",      None,   ["chest", "上半身2", "upperchest"]),
    ("Neck",       None,   ["neck", "首"]),
    ("Head",       None,   ["head", "頭"]),
    ("Shoulder",   "Left", ["shoulder", "肩", "clavicle"]),
    ("UpperArm",   "Left", ["upperarm", "arm", "腕"]),
    ("LowerArm",   "Left", ["lowerarm", "forearm", "elbow", "ひじ", "肘"]),
    ("Hand",       "Left", ["hand", "wrist", "手首"]),
    ("UpperLeg",   "Left", ["upperleg", "thigh", "leg", "足", "もも", "腿"]),
    ("LowerLeg",   "Left", ["lowerleg", "calf", "shin", "knee", "ひざ", "膝"]),
    ("Foot",       "Left", ["foot", "ankle", "足首", "脚"]),
    ("Toes",       "Left", ["toe", "つま先", "趾"]),
]

FINGERS = ["thumb", "index", "middle", "ring", "little", "pinky",
           "親指", "人指", "中指", "薬指", "小指"]
# 全角数字也要认：MMD 习惯写「人指１_L」
SEGMENTS = ["proximal", "intermediate", "distal",
            "1", "2", "3", "１", "２", "３"]

# 次生动画骨骼（裙摆 / 长发 / 披帛 / 披风）——决定“动起来像不像活人”
SECONDARY_KEYS = {
    "skirt": ["skirt", "裙", "スカート"],
    "hair": ["hair", "髪", "发", "髮", "twintail", "bangs"],
    "cloth": ["cape", "cloak", "披风", "披帛", "shawl", "sleeve", "袖", "ribbon", "飘带", "veil"],
    "tail": ["tail", "しっぽ", "尾巴", "鬃", "mane"],
}

def find_bone(bones, keyword_list, want_side):
    """在骨骼名里找最匹配的一根。优先：同侧 + 关键词完全靠前。"""
    best = None
    best_score = -1
    for b in bones:
        n = norm(b)
        for kw in keyword_list:
            if norm(kw) not in n:
                continue
            s = side_of(b)
            if want_side:
                if s != want_side:
                    continue
            else:
                if s:            # 中轴骨骼不该带左右标记
                    continue
            score = 100 - len(n)  # 名字越短越可能是主骨（LeftUpperArm 优于 LeftUpperArmTwist01）
            if score > best_score:
                best_score = score
                best = b
    return best

# ---------------------------------------------------------------- 加载

def load(path):
    ext = os.path.splitext(path)[1].lower()
    if ext == ".blend":
        bpy.ops.wm.open_mainfile(filepath=path)
        return
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    elif ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".usdz":
        bpy.ops.wm.usd_import(filepath=path)
    else:
        raise RuntimeError("unsupported input: " + ext)

# ---------------------------------------------------------------- 主流程

def main():
    args = args_after_dashes()
    if len(args) < 1:
        print("usage: audit_humanoid.py -- <model> [out.json]")
        sys.exit(2)
    src = os.path.abspath(args[0])
    out = os.path.abspath(args[1]) if len(args) > 1 else None

    load(src)

    armatures = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]

    report = {
        "source": src,
        "blender": bpy.app.version_string,
        "armature_count": len(armatures),
        "armatures": [],
        "humanoid": {},
        "missing": [],
        "finger_bones": 0,
        "secondary": {},
        "meshes": [],
    }

    if not armatures:
        report["verdict"] = "NO_ARMATURE"
        print("NO ARMATURE — 这副资产是纯静态网格，做不了任何骨骼动画")
    else:
        main_arm = max(armatures, key=lambda a: len(a.data.bones))
        bones = [b.name for b in main_arm.data.bones]
        for a in armatures:
            report["armatures"].append({"name": a.name, "bones": len(a.data.bones)})

        for unity_name, want_side, kws in HUMANOID_TABLE:
            # 左右对称的骨骼要各查一遍，只查左边会漏掉右半身缺失这种致命问题
            sides = [want_side] if want_side is None else ["Left", "Right"]
            for side in sides:
                full = (side + unity_name) if side else unity_name
                hit = find_bone(bones, kws, side)
                report["humanoid"][full] = hit
                if hit is None:
                    report["missing"].append(full)

        finger_detail = {}
        for f in ("thumb", "index", "middle", "ring", "little"):
            finger_detail[f] = sum(1 for b in bones if f in norm(b))
        finger_detail["japanese"] = sum(
            1 for b in bones if any(k in b for k in ("親指", "人指", "中指", "薬指", "小指"))
        )
        report["finger_detail"] = finger_detail
        report["finger_bones"] = sum(
            1 for b in bones
            if (any(k in norm(b) for k in FINGERS)
                or any(k in b for k in ("親指", "人指", "中指", "薬指", "小指")))
            and any(s in norm(b) or s in b for s in SEGMENTS)
        )
        for key, kws in SECONDARY_KEYS.items():
            report["secondary"][key] = sum(1 for b in bones if any(norm(k) in norm(b) for k in kws))

        total_bones = len(bones)
        report["bone_total"] = total_bones

        if report["missing"]:
            report["verdict"] = "NOT_HUMANOID_READY"
        elif report["finger_bones"] < 15:
            report["verdict"] = "HUMANOID_WITHOUT_FINGERS"
        else:
            report["verdict"] = "HUMANOID_READY"

    # 网格统计
    total_polys = 0
    for m in meshes:
        polys = len(m.data.polygons)
        total_polys += polys
        mods = [mod.type for mod in m.modifiers]
        report["meshes"].append({
            "name": m.name,
            "verts": len(m.data.vertices),
            "polys": polys,
            "armature_modifier": "ARMATURE" in mods,
            "vertex_groups": len(m.vertex_groups),
        })
    report["mesh_count"] = len(meshes)
    report["total_polys"] = total_polys

    text = json.dumps(report, ensure_ascii=False, indent=2)
    if out:
        os.makedirs(os.path.dirname(out), exist_ok=True)
        with open(out, "w", encoding="utf-8") as f:
            f.write(text)

    print("=" * 60)
    print("骨架审计:", os.path.basename(src))
    print("结论:", report.get("verdict"))
    print("骨架数:", report["armature_count"], " 骨骼总数:", report.get("bone_total"))
    print("网格数:", report["mesh_count"], " 总面数:", report["total_polys"])
    print("手指骨:", report["finger_bones"], " 次生骨:", report["secondary"])
    print("-" * 60)
    for k, v in report["humanoid"].items():
        print(("  OK   " if v else "  MISS ") + k.ljust(16) + (v or ""))
    print("=" * 60)
    if report["missing"]:
        print("缺骨骼:", ", ".join(report["missing"]))
    if out:
        print("JSON ->", out)

try:
    main()
except Exception:
    traceback.print_exc()
    sys.exit(1)
