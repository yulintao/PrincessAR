"""
bake_skirt_secondary.py — 给裙摆烘焙"次生动画"（布料拖尾感）

问题：现有 action（舞蹈/走路）是 772 根全量烘焙，但里面没有 Skirt_* 的曲线。
裙摆骨虽然建好了、权重也挂上了，却没有一条曲线去驱动它——跳舞时裙子依旧是一块板。

做法：不改原 action（先 copy），按腰部的水平速度驱动一条阻尼弹簧，
       逐帧把角度写进 36 根 Skirt 骨：
         - 段 1/2/3 幅度递增（4° / 9° / 15°），形成由腰到裙底的波
         - 段 2 滞后 2 帧、段 3 滞后 4 帧（布料永远慢半拍）
         - 扇区相位错开，前后摆与左右摆分别用 cos/sin 定符号

用法：
  blender -b --factory-startup --python bake_skirt_secondary.py -- <in.blend> [--out o.blend] [--step 3] [--write]
"""

import json
import math
import os
import sys
import traceback

import bpy

# 幅度保守一点：三段累计约 18°，够看出摆动，又不至于把裙面拉裂。
# 首版用了 4/9/15（累计 45°），渲出来胯部布片直接被撕开。
AMP_BY_SEG = {1: 3.0, 2: 6.0, 3: 9.0}
LAG_BY_SEG = {1: 0, 2: 2, 3: 4}


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not a:
        raise SystemExit("usage: bake_skirt_secondary.py -- <in.blend> [--out o.blend] [--step N] [--write]")
    src = a[0]
    out = None
    step = 3
    write = False
    i = 1
    while i < len(a):
        if a[i] == "--out":
            out = a[i + 1]; i += 2
        elif a[i] == "--step":
            step = max(1, int(a[i + 1])); i += 2
        elif a[i] == "--write":
            write = True; i += 1
        else:
            i += 1
    return src, out, step, write


def skirt_bones(arm):
    out = []
    for pb in arm.pose.bones:
        n = pb.name
        if not n.startswith("Skirt_"):
            continue
        parts = n.split("_")
        if len(parts) < 3:
            continue
        try:
            sector = int(parts[1]); seg = int(parts[2])
        except ValueError:
            continue
        out.append({"pb": pb, "sector": sector, "seg": seg, "name": n})
    return out


def main():
    src, out, step, write = args()
    bpy.ops.wm.open_mainfile(filepath=src)

    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    arm = max(arms, key=lambda o: len(o.data.bones))
    scn = bpy.context.scene

    ad = arm.animation_data
    if not ad or not ad.action:
        raise SystemExit("no active action to bake onto")
    src_act = ad.action
    bones = skirt_bones(arm)
    if not bones:
        raise SystemExit("no Skirt_* bones in this file")

    fs = int(round(src_act.frame_range[0]))
    fe = int(round(src_act.frame_range[1]))
    frames = list(range(fs, fe + 1, step))
    if frames[-1] != fe:
        frames.append(fe)

    hip = arm.pose.bones.get("腰") or arm.pose.bones.get("Hips")
    if hip is None:
        raise SystemExit("no hips bone")

    # ---- 1. 采样腰部世界位置，得到水平速度 ----
    ad.action = src_act
    samples = []
    for f in frames:
        scn.frame_set(f)
        locals_ = arm.matrix_world @ hip.head
        samples.append(locals_)

    speeds = [0.0] * len(samples)
    for i in range(1, len(samples)):
        d = samples[i] - samples[i - 1]
        dt = max(1, frames[i] - frames[i - 1]) / scn.render.fps
        speeds[i] = math.hypot(d.x, d.y) / dt if dt > 0 else 0.0
    vmax = max(speeds) if speeds else 0.0
    vnorm = [min(1.0, s / vmax) if vmax > 1e-6 else 0.0 for s in speeds]

    report = {
        "source": src,
        "action": src_act.name,
        "frame_range": [fs, fe],
        "sampled_frames": len(frames),
        "step": step,
        "skirt_bones": len(bones),
        "fps": scn.render.fps,
        "vmax_m_per_s": round(vmax, 4),
        "write": write,
    }
    print(json.dumps(report, ensure_ascii=False, indent=2))

    if not write:
        print("dry-run：未写入。加 --write 才真正烘焙。")
        return

    # ---- 2. 复制 action，准备写入 ----
    act = src_act.copy()
    act.name = f"{src_act.name}_skirt"
    ad.action = act

    # 扇区角度（用于决定摆动方向）
    sector_ang = {}
    for b in bones:
        w = arm.matrix_world @ b["pb"].head
        sector_ang.setdefault(b["sector"], math.atan2(w.y, w.x))

    target_bones = {b["name"]: b for b in bones}
    for b in bones:
        b["pb"].rotation_mode = "XYZ"

    written = 0
    for i, f in enumerate(frames):
        scn.frame_set(f)
        v = vnorm[i]
        for name, b in target_bones.items():
            seg = b["seg"]
            ang = sector_ang[b["sector"]]
            amp = math.radians(AMP_BY_SEG.get(seg, 6.0)) * v
            # 前后摆：cos(扇区角) 决定正负；左右摆：sin(扇区角)
            rot_x = amp * math.cos(ang)
            rot_z = amp * 0.45 * math.sin(ang)
            # 段间滞后的近似：用速度的移动平均表示（越靠下越慢）
            lag = LAG_BY_SEG.get(seg, 0)
            if lag:
                idx = max(0, i - max(1, lag // step))
                amp_lag = math.radians(AMP_BY_SEG.get(seg, 6.0)) * vnorm[idx]
                rot_x = amp_lag * math.cos(ang)
                rot_z = amp_lag * 0.45 * math.sin(ang)
            b["pb"].rotation_euler = (rot_x, 0.0, rot_z)
            b["pb"].keyframe_insert("rotation_euler", frame=f)
            written += 1

    target = out or os.path.splitext(src)[0] + "_skirtbaked.blend"
    bpy.ops.wm.save_as_mainfile(filepath=target)
    print("=" * 60)
    print(f"烘焙完成：{len(bones)} 根裙摆骨 × {len(frames)} 帧 = {written} 组关键帧")
    print("新 action:", act.name)
    print("SAVED", target)
    print("=" * 60)


try:
    main()
except SystemExit:
    raise
except Exception:
    traceback.print_exc()
    sys.exit(1)
