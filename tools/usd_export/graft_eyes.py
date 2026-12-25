"""把"空洞的眼窝"换成真的眼球。

PMX 里的 白目 / 目 / 目光 / 星目 是四张**贴在脸上**的眼卡片，本来是配贴图用的。
我们这套资产没有贴图（授权与体积都不允许把 PMX 纹理打进去），颜色只能靠
`PreviewPalette` 按子集上色，于是卡片被涂成一片白 —— 屏幕上就是两个空洞。

做法：删掉这四张卡片的面，直接在脸里塞两颗真的眼球（巩膜 + 虹膜 + 高光），
按头骨 `頭` 加权，动画时跟着头走。为了不破坏"34 个子集 = 34 条调色"的对应关系，
新几何体**复用原来的材质槽**（白目 / 目 / 星目），不新增槽位。

用法：
    blender --background --factory-startup --python tools/usd_export/graft_eyes.py -- \
        --blend assets/intermediate/anastasia_clean.blend \
        --out-blend assets/intermediate/anastasia_eyes.blend \
        --report assets/intermediate/reports/anastasia_eyes.json
"""

from __future__ import annotations

import json
import os
import sys

import bpy
import bmesh
from mathutils import Vector

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

EYE_CARDS = ["白目", "目", "目光", "星目"]
HEAD_BONE = "頭"


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    args = {"report": ""}
    for i, token in enumerate(argv):
        if token.startswith("--") and i + 1 < len(argv):
            args[token[2:]] = argv[i + 1]
    return args


def slots_for(obj):
    return {mat.name: i for i, mat in enumerate(obj.data.materials)}


def eye_centres(me, card_indices, white_index):
    """用白目卡片自己的顶点算两只眼睛的中心，别信"对称于 0"。"""
    left, right = [], []
    for poly in me.polygons:
        if poly.material_index != white_index:
            continue
        for vi in poly.vertices:
            co = me.vertices[vi].co
            (left if co.x < 0 else right).append(co.copy())
    centres = {}
    for tag, pts in (("left", left), ("right", right)):
        if not pts:
            continue
        centres[tag] = sum(pts, Vector((0, 0, 0))) / len(pts)
    return centres


def add_ellipsoid(bm, centre, radii, material_index):
    before_faces = len(bm.faces)
    result = bmesh.ops.create_uvsphere(bm, u_segments=28, v_segments=18, radius=1.0)
    for vert in result["verts"]:
        vert.co = Vector((
            centre[0] + vert.co.x * radii[0],
            centre[1] + vert.co.y * radii[1],
            centre[2] + vert.co.z * radii[2],
        ))
    bm.faces.ensure_lookup_table()
    for face in bm.faces[before_faces:]:
        face.material_index = material_index
    return result["verts"]


def main():
    args = parse_args()
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args["blend"]))
    obj = next(o for o in bpy.data.objects if o.type == "MESH")
    me = obj.data
    slots = slots_for(obj)
    missing = [name for name in EYE_CARDS + [HEAD_BONE] if name not in slots
               and name not in {g.name for g in obj.vertex_groups}]
    if missing:
        raise SystemExit(f"缺少 {missing}")

    white = slots["白目"]
    card_indices = {slots[name] for name in EYE_CARDS}
    centres = eye_centres(me, card_indices, white)
    if len(centres) != 2:
        raise SystemExit(f"白目 卡片没分成左右两半：{list(centres)}")

    # 卡片本身的进出面在 y=-0.0806…-0.0675（-Y 是脸朝向），虹膜要压在卡片外侧。
    report = {"centres": {k: list(v) for k, v in centres.items()}, "eyes": []}

    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    doomed = [f for f in bm.faces if f.material_index in card_indices]

    # 额前那几片冰晶是 36 个子集里 "饰" 的一部分（z>1.15、贴在脸前 y<-0.082），
    # 就是用户说的"头饰没去掉"。只删这一块，身上的饰件保持不动。
    ornament = slots.get("饰")
    face_shards = 0
    if ornament is not None:
        for face in bm.faces:
            if face.material_index != ornament:
                continue
            centre = face.calc_center_median()
            if centre.z > 1.15 and centre.y < -0.082 and abs(centre.x) < 0.12:
                doomed.append(face)
                face_shards += 1

    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    bm.verts.ensure_lookup_table()
    old_verts = len(bm.verts)

    for tag, centre in centres.items():
        # 巩膜：扁椭球，宽 2.3 cm、高 1.85 cm、进深 1.6 cm —— 必须比眼裂窄一圈，
        # 只有中间一块露出来才像眼睛，露整颗就变成"兔眼"（第一版渲帧就是这个下场）。
        sclera_r = (0.0136, 0.0046, 0.0092)
        # 眼睑外表面在 y≈-0.0806：巩膜前端压到 -0.0810，跟睑缘齐平，不外凸。
        base = (centre.x, -0.0760, centre.z)
        add_ellipsoid(bm, base, sclera_r, white)
        front_y = base[1] - sclera_r[1]

        # 目光：比虹膜大一圈的浅蓝"角膜环"，压在巩膜前 0.4 mm、虹膜后 0.4 mm，
        # 既给出眼白的层次，也保证 目光 子集不空（空子集会在 LOD 里被丢掉，调色表就错位）。
        add_ellipsoid(bm, (centre.x, front_y - 0.0004, centre.z),
                      (0.0090, 0.0026, 0.0092), slots["目光"])

        iris_index = slots["目"]
        iris_pupil = (0.0069, 0.0030, 0.0071)
        add_ellipsoid(bm, (centre.x, front_y - 0.0008, centre.z), iris_pupil, iris_index)
        pupil = (0.0030, 0.0024, 0.0031)
        add_ellipsoid(bm, (centre.x, front_y - 0.0018, centre.z), pupil, slots["睫眉"])

        star_index = slots["星目"]
        add_ellipsoid(bm, (centre.x - 0.0024, front_y - 0.0026, centre.z + 0.0030),
                      (0.0022, 0.0016, 0.0022), star_index)

        report["eyes"].append({
            "centre": [round(centre.x, 4), round(base[1], 4), round(centre.z, 4)],
            "front_y": round(front_y, 4),
        })

    bm.to_mesh(me)
    bm.free()
    me.update()

    head_group = obj.vertex_groups[HEAD_BONE]
    for vi in range(old_verts, len(me.vertices)):
        head_group.add([vi], 1.0, "REPLACE")

    report["removed_card_faces"] = len(doomed) - face_shards
    report["removed_face_shards"] = face_shards
    report["added_vertices"] = len(me.vertices) - old_verts
    report["slot_count"] = len(me.materials)

    out_blend = os.path.abspath(args["out-blend"])
    os.makedirs(os.path.dirname(out_blend), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    if args.get("report"):
        path = os.path.abspath(args["report"])
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(report, fh, ensure_ascii=False, indent=2)
    print(f"[eyes] grafted {report['added_vertices']} verts -> {out_blend}")


if __name__ == "__main__":
    main()
