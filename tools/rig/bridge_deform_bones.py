"""
bridge_deform_bones.py — 把标准骨和 D 骨接起来

事实（由 map_deform_bones.py 量出来）：
  腰/上半身 是层级骨，形变由 上半身2 承担，没问题；
  但 足_L / ひざ_L / 足首_L / つま先_L 及其右侧，自己一根顶点都不带，
  真正吃权重的是 足D_L / ひざD_L …，而且 D 骨与标准骨 head 完全重合、彼此不是父子。

结果就是：转标准骨 → 网格不动；转 D 骨 → 腿动 45 mm。
Unity Humanoid、iClone、任何按标准骨名写动画的工具都会在此翻车。

这个脚本给 D 骨加 Copy Rotation 约束（target = 对应标准骨，WORLD 空间），
让"标准骨驱动"重新成立，同时不碰 D 骨自身的位置与缩放。

安全检查（任何一条不满足就跳过该骨并报告）：
  - D 骨没有自己的约束
  - D 骨没有被动画曲线驱动（否则约束会与既有动画打架）
  - 两骨 rest 旋转差 < 5°（否则静止态就会扭）

用法：
  blender -b --factory-startup --python bridge_deform_bones.py -- <in.blend> [--out out.blend] [--write]
"""

import json
import math
import os
import sys
import traceback

import bpy

HUMANOID_LEGS = [
    ("LeftUpperLeg", "足_L"),
    ("RightUpperLeg", "足_R"),
    ("LeftLowerLeg", "ひざ_L"),
    ("RightLowerLeg", "ひざ_R"),
    ("LeftFoot", "足首_L"),
    ("RightFoot", "足首_R"),
    ("LeftToes", "つま先_L"),
    ("RightToes", "つま先_R"),
]
# D 骨也可能出现在手指/肩等位置，这里顺带扫一遍全部骨，凡 "X D_L" 形态都尝试
EXTRA_PAIRS = []


def d_candidates(name):
    out = []
    if "_" in name:
        base, side = name.rsplit("_", 1)
        out += [f"{base}D_{side}", f"D{base}_{side}", f"{name}_D", f"{base}_{side}D"]
    out += [f"{name}D", f"D{name}"]
    return out


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not a:
        raise SystemExit("usage: bridge_deform_bones.py -- <in.blend> [--out o.blend] [--write]")
    src = a[0]
    out = None
    write = False
    i = 1
    while i < len(a):
        if a[i] == "--out":
            out = a[i + 1]; i += 2
        elif a[i] == "--write":
            write = True; i += 1
        else:
            i += 1
    return src, out, write


def iter_fcurves(act):
    """Blender 5.x 把 action.fcurves 挪进了 layer/strip/channelbag，这里兼容两代。"""
    legacy = getattr(act, "fcurves", None)
    if legacy is not None:
        for fc in legacy:
            yield fc
        return
    for layer in getattr(act, "layers", []):
        for strip in getattr(layer, "strips", []):
            for slot in getattr(act, "slots", []):
                try:
                    cb = strip.channelbag(slot)
                except Exception:
                    cb = None
                if cb:
                    for fc in cb.fcurves:
                        yield fc


def animated_paths(arm):
    """收集所有被 F-Curve 驱动过的 pose.bones[...] 路径。"""
    paths = set()
    ad = arm.animation_data
    if not ad:
        return paths
    datas = []
    if ad.action:
        datas.append(ad.action)
    for tr in ad.nla_tracks:
        for st in tr.strips:
            if st.action:
                datas.append(st.action)
    for act in datas:
        for fc in iter_fcurves(act):
            if fc.data_path.startswith("pose.bones["):
                paths.add(fc.data_path)
    return paths


def main():
    src, out, write = args()
    bpy.ops.wm.open_mainfile(filepath=src)

    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    arm = max(arms, key=lambda o: len(o.data.bones))
    bones = {b.name: b for b in arm.data.bones}
    driven = animated_paths(arm)

    # 1) 显式的腿链
    pairs = []
    for label, std in HUMANOID_LEGS:
        if std in bones:
            for cand in d_candidates(std):
                if cand in bones:
                    pairs.append((label, std, cand))
                    break

    # 2) 顺带发现：任何"标准骨无顶点组、D 骨有顶点组"的其它骨
    body = max([o for o in bpy.data.objects if o.type == "MESH"], key=lambda o: len(o.data.polygons))
    grp = {g.index: g.name for g in body.vertex_groups}
    wc = {}
    for v in body.data.vertices:
        for g in v.groups:
            n = grp.get(g.group)
            if n and g.weight > 1e-4:
                wc[n] = wc.get(n, 0) + 1
    seen = {p[1] for p in pairs}
    for name in bones:
        if name in seen or name.startswith("Skirt"):
            continue
        if wc.get(name, 0) > 0:
            continue
        for cand in d_candidates(name):
            if cand in bones and wc.get(cand, 0) > 0 and cand not in seen:
                pairs.append(("auto", name, cand))
                seen.add(name)
                break

    results = []
    bridged = 0
    for label, std, dfm in pairs:
        row = {"humanoid": label, "standard": std, "deform": dfm}
        b_std, b_dfm = bones[std], bones[dfm]
        rest_gap = math.degrees(b_std.matrix_local.to_quaternion().rotation_difference(
            b_dfm.matrix_local.to_quaternion()).angle)
        row["rest_rot_gap_deg"] = round(rest_gap, 2)
        pb = arm.pose.bones[dfm]
        has_constraint = len(pb.constraints) > 0
        is_animated = any(f'"{dfm}' in p for p in driven)
        row["existing_constraints"] = has_constraint
        row["driven_by_fcurve"] = is_animated

        skip = None
        if has_constraint:
            skip = "已有约束，不叠加"
        elif is_animated:
            skip = "已被动画曲线驱动，加约束会打架"
        elif rest_gap > 5.0:
            skip = f"rest 朝向差 {row['rest_rot_gap_deg']}°，会扭"
        row["skip_reason"] = skip

        if write and skip is None:
            c = pb.constraints.new("COPY_ROTATION")
            c.name = "BridgeFromStandard"
            c.target = arm
            c.subtarget = std
            c.owner_space = "WORLD"
            c.target_space = "WORLD"
            c.mix_mode = "REPLACE"
            c.influence = 1.0
            bridged += 1
            row["bridged"] = True
        else:
            row["bridged"] = False
        results.append(row)

    report = {"source": src, "write": write, "pairs_found": len(pairs),
              "bridged": bridged, "rows": results}
    print(json.dumps(report, ensure_ascii=False, indent=2))

    if write:
        target = out or os.path.splitext(src)[0] + "_bridged.blend"
        bpy.ops.wm.save_as_mainfile(filepath=target)
        print("SAVED", target)


try:
    main()
except SystemExit:
    raise
except Exception:
    traceback.print_exc()
    sys.exit(1)
