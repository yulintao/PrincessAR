"""
add_skirt_rig.py — 给裙摆补一套专用骨骼与权重（Blender 5.x 无界面）

为什么必须做这件事：
  审计结果里 skirt=0 —— 这条裙子没有任何专用骨骼，全靠腰/腿骨带着走。
  后果是：走路时裙摆僵成一块板、转身时不甩、上车时不垂。
  Unity 里再怎么调状态机也救不回来，因为骨架里根本没有那几根骨。

做法（不依赖任何插件）：
  1. 以 Hips 世界坐标为腰线，取腰线以下、裙长以内的网格顶点作"裙摆候选"；
  2. 按方位角均分成 N 个扇区，每个扇区生成一条 S 段的骨链（默认 12×3）；
  3. 顶点的权重：方位角用高斯衰减（相邻两条链柔和过渡），高度用线性渐变
     （越靠下越听末段骨），同时把这几根骨的影响叠加到原有权重上并归一化。

默认 --dry-run：只报告分布，不写任何东西。确认数字合理再加 --write。

用法：
  blender -b --factory-startup --python add_skirt_rig.py -- <in.blend> [--sectors 12] [--segments 3] [--dry-run|--write] [--out out.blend]
"""

import json
import math
import os
import sys
import traceback

import bpy
from mathutils import Vector

DEFAULTS = {"sectors": 12, "segments": 3, "write": False, "out": None, "prefix": "Skirt"}


def parse_args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if not a:
        raise SystemExit("usage: add_skirt_rig.py -- <in.blend> [--sectors N] ...")
    cfg = dict(DEFAULTS)
    cfg["src"] = os.path.abspath(a[0])
    i = 1
    while i < len(a):
        k = a[i]
        if k == "--sectors":
            cfg["sectors"] = int(a[i + 1]); i += 2
        elif k == "--segments":
            cfg["segments"] = int(a[i + 1]); i += 2
        elif k == "--write":
            cfg["write"] = True; i += 1
        elif k == "--dry-run":
            cfg["write"] = False; i += 1
        elif k == "--out":
            cfg["out"] = os.path.abspath(a[i + 1]); i += 2
        elif k == "--prefix":
            cfg["prefix"] = a[i + 1]; i += 2
        else:
            i += 1
    return cfg


def hips_world(arm):
    for name in ("腰", "hips", "Hips", "センター", "center"):
        if name in arm.data.bones:
            b = arm.data.bones[name]
            return arm.matrix_world @ b.head_local, name
    # 兜底：取所有骨里最靠近骨盆高度的
    return arm.matrix_world @ arm.data.bones[0].head_local, arm.data.bones[0].name


def main():
    cfg = parse_args()
    bpy.ops.wm.open_mainfile(filepath=cfg["src"])

    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    if not arms:
        raise SystemExit("no armature in file")
    arm = max(arms, key=lambda o: len(o.data.bones))
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        raise SystemExit("no mesh in file")
    # 取面数最大的网格当身体（这套资产只有一个网格，但按面数取更稳）
    body = max(meshes, key=lambda o: len(o.data.polygons))

    hip_pos, hip_name = hips_world(arm)
    hip_z = hip_pos.z

    mw = body.matrix_world
    verts = []
    for v in body.data.vertices:
        w = mw @ v.co
        verts.append(w)

    zs = [w.z for w in verts]
    z_min, z_max = min(zs), max(zs)
    height = z_max - z_min

    # 腰线以下 4%~32% 身高判为裙摆带（避开腰带以上、也避开脚踝以下的鞋）
    band_top = hip_z - height * 0.02
    band_bottom = hip_z - height * 0.34
    cx, cy = hip_pos.x, hip_pos.y

    candidates = []
    # 判断"这是腿还是裙"最可靠的不是几何，而是权重：腿上的顶点主要听腿骨。
    leg_keys = ("足", "ひざ", "つま先", "太もも", "leg", "foot", "toe", "knee", "thigh", "ankle")
    leg_ids = {g.index for g in body.vertex_groups
               if any(k in g.name.lower() or k in g.name for k in leg_keys)}
    upper_keys = ("上半身", "胸", "肩", "腕", "ひじ", "手首", "首", "頭",
                  "spine", "chest", "shoulder", "arm", "hand", "neck", "head")
    upper_ids = {g.index for g in body.vertex_groups
                 if any(k in g.name.lower() or k in g.name for k in upper_keys)}
    for idx, w in enumerate(verts):
        if not (band_bottom <= w.z <= band_top):
            continue
        r = math.hypot(w.x - cx, w.y - cy)
        if r < 0.02:
            continue
        leg_w = sum(ge.weight for ge in body.data.vertices[idx].groups if ge.group in leg_ids)
        if leg_w > 0.5:
            continue
        # 披帛、袖片、胸前挂饰的上端其实挂在肩/腕/上半身，若把它们算作裙摆，
        # 就会被裙底骨拽着跑，出现"布片撕裂横飞"。
        upper_w = sum(ge.weight for ge in body.data.vertices[idx].groups if ge.group in upper_ids)
        if upper_w > 0.25:
            continue
        ang = math.atan2(w.y - cy, w.x - cx)
        candidates.append({"i": idx, "z": w.z, "r": r, "ang": ang})

    report = {
        "source": cfg["src"],
        "armature": arm.name,
        "bone_total": len(arm.data.bones),
        "hips_bone": hip_name,
        "hips_z": round(hip_z, 4),
        "mesh": body.name,
        "mesh_verts": len(verts),
        "height": round(height, 4),
        "band": [round(band_bottom, 4), round(band_top, 4)],
        "candidate_verts": len(candidates),
        "dry_run": not cfg["write"],
        "sectors": [],
    }

    if not candidates:
        print(json.dumps(report, ensure_ascii=False, indent=2))
        raise SystemExit("no skirt candidate vertices — 上调 band 或检查模型坐标")

    n = cfg["sectors"]
    buckets = [[] for _ in range(n)]
    for c in candidates:
        idx = int((c["ang"] + math.pi) / (2 * math.pi) * n) % n
        buckets[idx].append(c)

    # 温和的半径过滤：只削掉明显的内衬/裙撑内侧，不要削掉裙面本身
    for k in range(n):
        b = buckets[k]
        if not b:
            continue
        rmax = max(x["r"] for x in b)
        cutoff = max(0.05, 0.35 * rmax)
        buckets[k] = [x for x in b if x["r"] >= cutoff]

    kept = sum(len(b) for b in buckets)
    report["skirt_verts_after_radius_filter"] = kept

    for k, b in enumerate(buckets):
        if not b:
            report["sectors"].append({"sector": k, "count": 0})
            continue
        rs = sorted(x["r"] for x in b)
        zz = sorted(x["z"] for x in b)
        report["sectors"].append({
            "sector": k,
            "count": len(b),
            "r_median": round(rs[len(rs) // 2], 4),
            "z_top": round(zz[-1], 4),
            "z_bottom": round(zz[0], 4),
        })

    print(json.dumps(report, ensure_ascii=False, indent=2))

    if not cfg["write"]:
        print("dry-run：未写入任何文件。确认数字合理后加 --write。")
        return

    # ---------------- 真正建骨 ----------------
    seg = cfg["segments"]
    prefix = cfg["prefix"]
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")

    prev_z = hip_z
    created = []
    for k, b in enumerate(buckets):
        if not b:
            continue
        angles = [x["ang"] for x in b]
        mean_ang = math.atan2(
            sum(math.sin(a) for a in angles) / len(angles),
            sum(math.cos(a) for a in angles) / len(angles),
        )
        # 骨链半径取"裙底那一段"的中位半径：裙子越往下越外扩，
        # 用全段中位会把骨链埋进裙子里，摆起来就穿模。
        low = sorted(b, key=lambda x: x["z"])[:max(1, len(b) // 3)]
        r_med = sorted(x["r"] for x in low)[len(low) // 2]
        z_bot = min(x["z"] for x in b)
        parent_name = hip_name
        for s in range(seg):
            t0 = s / seg
            t1 = (s + 1) / seg
            z0 = hip_z + (z_bot - hip_z) * t0
            z1 = hip_z + (z_bot - hip_z) * t1
            r0 = 0.55 * r_med + 0.45 * r_med * t0
            r1 = 0.55 * r_med + 0.45 * r_med * t1
            name = f"{prefix}_{k:02d}_{s + 1}"
            eb = arm.data.edit_bones.new(name)
            eb.head = Vector((cx + r0 * math.cos(mean_ang), cy + r0 * math.sin(mean_ang), z0))
            eb.tail = Vector((cx + r1 * math.cos(mean_ang), cy + r1 * math.sin(mean_ang), z1))
            eb.parent = arm.data.edit_bones[parent_name] if parent_name in arm.data.edit_bones else None
            eb.use_connect = s > 0
            created.append({"name": name, "sector": k, "segment": s + 1,
                            "head": list(eb.head), "tail": list(eb.tail)})
            parent_name = name

    bpy.ops.object.mode_set(mode="OBJECT")

    # ---------------- 权重 ----------------
    # 权威重算：裙摆带内的顶点，先清掉原有裙带范围内的腿骨影响，再按角度×高度分配。
    for c in created:
        if c["name"] not in body.vertex_groups:
            body.vertex_groups.new(name=c["name"])

    # 记录每根新骨的角度与段范围，用于权重计算
    meta = []
    for c in created:
        hx = (c["head"][0] + c["tail"][0]) / 2
        hy = (c["head"][1] + c["tail"][1]) / 2
        meta.append({
            "name": c["name"],
            "ang": math.atan2(hy - cy, hx - cx),
            "z0": c["head"][2],
            "z1": c["tail"][2],
            "seg": c["segment"],
        })

    sigma = math.pi / max(cfg["sectors"], 1) * 0.85
    group_by_index = {g.index: g for g in body.vertex_groups}
    skirt_share = 0.6   # 裙摆骨占 60%，剩下的留给原有的腰/腿权重，避免完全切断
    touched = 0
    touched_list = []
    for cand in candidates:
        vi = cand["i"]
        ang = cand["ang"]
        z = cand["z"]
        weights = {}
        for m in meta:
            d = abs((ang - m["ang"] + math.pi) % (2 * math.pi) - math.pi)
            w_ang = math.exp(-(d * d) / (2 * sigma * sigma))
            if w_ang < 0.02:
                continue
            # 高度：落在该段 z 范围内给满
            lo, hi = min(m["z0"], m["z1"]), max(m["z0"], m["z1"])
            if lo - 0.02 <= z <= hi + 0.02:
                w_seg = 1.0
            else:
                dist = (lo - z) if z < lo else (z - hi)
                w_seg = max(0.0, 1.0 - dist / 0.06)
            if w_seg <= 0:
                continue
            weights[m["name"]] = w_ang * w_seg
        total = sum(weights.values())
        if total <= 0:
            continue

        # 先把顶点现有的权重读出来（写的时候这些条目会变，必须先快照）
        snapshot = []
        for ge in body.data.vertices[vi].groups:
            g = group_by_index.get(ge.group)
            if g is not None:
                snapshot.append((g.name, ge.weight))

        # 原有权重整体缩到 (1 - skirt_share)，裙摆骨按比例吃下 skirt_share
        for name, w in snapshot:
            body.vertex_groups[name].add([vi], w * (1.0 - skirt_share), "REPLACE")
        for name, w in weights.items():
            body.vertex_groups[name].add([vi], skirt_share * w / total, "REPLACE")
        touched_list.append(vi)
        touched += 1

    # ---------------- 权重平滑 ----------------
    # 扇区高斯权重在边界处是突变的，直接拿去摆会沿边界撕开布料。
    # 用网格连通性做几轮拉普拉斯平滑，让相邻扇区/相邻段之间过渡连续。
    adj_map = {vi: [] for vi in touched_list}
    set_t = set(touched_list)
    for e in body.data.edges:
        a, b = e.vertices
        if a in set_t and b in set_t:
            adj_map[a].append(b)
            adj_map[b].append(a)

    sk_names = [g.name for g in body.vertex_groups if g.name.startswith(prefix)]
    sk_ids = {body.vertex_groups[n].index: n for n in sk_names}
    cur = {}
    for vi in touched_list:
        w = {}
        for ge in body.data.vertices[vi].groups:
            nm = sk_ids.get(ge.group)
            if nm and ge.weight > 1e-6:
                w[nm] = ge.weight
        cur[vi] = w

    for _ in range(3):
        nxt = {}
        for vi, w in cur.items():
            nbs = adj_map.get(vi) or []
            acc = {}
            cnt = 0
            for nb in nbs:
                for k, v in cur[nb].items():
                    acc[k] = acc.get(k, 0.0) + v
                cnt += 1
            if cnt == 0:
                nxt[vi] = w
                continue
            keys = set(w) | set(acc)
            blended = {k: 0.5 * w.get(k, 0.0) + 0.5 * (acc.get(k, 0.0) / cnt) for k in keys}
            s = sum(blended.values())
            if s <= 1e-9:
                nxt[vi] = w
            else:
                nxt[vi] = {k: v / s * sum(w.values()) for k, v in blended.items()}
        cur = nxt

    # 先清空这些顶点在裙骨组上的旧权重，再写平滑后的值
    all_touched = list(touched_list)
    for nm in sk_names:
        body.vertex_groups[nm].remove(all_touched)
    for vi, w in cur.items():
        for nm, val in w.items():
            if val > 1e-5:
                body.vertex_groups[nm].add([vi], val, "REPLACE")
    print(f"权重已平滑 3 轮，覆盖 {len(all_touched)} 个顶点")

    out = cfg["out"] or os.path.splitext(cfg["src"])[0] + "_skirt.blend"
    bpy.ops.wm.save_as_mainfile(filepath=out)
    print("=" * 60)
    print(f"新增裙摆骨 {len(created)} 根（{cfg['sectors']} 向 × {seg} 段），影响顶点 {touched} 个")
    print("已保存:", out)
    print("=" * 60)


try:
    main()
except SystemExit:
    raise
except Exception:
    traceback.print_exc()
    sys.exit(1)
