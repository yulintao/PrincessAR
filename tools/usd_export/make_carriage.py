"""Build the entrance carriage as a low-poly, node-named USDZ (blockout quality).

Why a blockout: PROJECT_SPEC §4.5 needs a carriage that moves in, stops and opens
its door, and we have no licensed carriage model. A procedural blockout keeps the
licence chain clean and, more importantly, lets the *behaviour* be real: the
USDZ carries named nodes (`Body`, `Wheel_FL/FR/RL/RR`, `Door`, `Shaft`) so the
app can spin the wheels and swing the door with plain RealityKit transforms —
no baked animation, nothing to guess about.

Usage:
    blender --background --factory-startup --python tools/usd_export/make_carriage.py -- \
        --out-blend assets/intermediate/carriage/carriage.blend \
        --out-usdz assets/export/carriage/Carriage.usdz \
        --report assets/intermediate/reports/carriage.json
"""

from __future__ import annotations

import math
import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report, parse_cli  # noqa: E402

# Blockout dimensions (metres). Anime-proportioned, a bit small next to a 1.6 m
# princess so the carriage reads as a fairy-tale carriage rather than a van.
WHEEL_RADIUS = 0.34
BODY_W, BODY_L, BODY_H = 1.10, 1.90, 1.00
FLOOR_Z = WHEEL_RADIUS * 2 + 0.06           # body bottom sits above the axles
DOOR_W, DOOR_H = 0.62, 0.78


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--out-blend", required=True)
    parser.add_argument("--out-usdz", required=True)
    parser.add_argument("--report", required=True)
    return parser, parser.parse_args(script_args)


def _box(name, location, size, collection, bevel=0.03):
    import bpy
    from mathutils import Vector

    bpy.ops.mesh.primitive_cube_add(size=1.0, location=location)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = Vector(size)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0:
        modifier = obj.modifiers.new("Bevel", "BEVEL")
        modifier.width = bevel
        modifier.segments = 2
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    for coll in obj.users_collection:
        coll.objects.unlink(obj)
    collection.objects.link(obj)
    return obj


def _wheel(name, location, radius, collection):
    import bpy
    from mathutils import Vector

    # 轮圈用 torus 而不是实心圆柱：实心盘会把辐条完全埋掉，看上去就是个"圆饼"。
    bpy.ops.mesh.primitive_torus_add(major_radius=radius * 0.86, minor_radius=radius * 0.12,
                                     major_segments=18, minor_segments=8,
                                     location=location, rotation=(0, math.pi / 2, 0))
    obj = bpy.context.active_object
    obj.name = name
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    # A capsule hub makes the spin readable in a render.
    bpy.ops.mesh.primitive_cylinder_add(vertices=6, radius=0.07, depth=0.16,
                                        location=location, rotation=(0, math.pi / 2, 0))
    hub = bpy.context.active_object
    hub.name = name + "_hub"
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    for coll in obj.users_collection:
        coll.objects.unlink(obj)
    collection.objects.link(obj)
    for coll in hub.users_collection:
        coll.objects.unlink(hub)
    collection.objects.link(hub)
    # Parent the hub to the wheel so one rotation on `Wheel_*` spins both.
    hub.parent = obj
    hub.matrix_parent_inverse = obj.matrix_world.inverted()
    return obj, hub


def _empty(name, location, collection, size=0.2):
    import bpy

    pivot = bpy.data.objects.new(name, None)
    pivot.empty_display_size = size
    pivot.location = location
    collection.objects.link(pivot)
    return pivot


def _loft_tube(name, rings, collection, segments=10, parent=None, smooth=True):
    """Loft a tube through elliptical rings: the honest way to get a horse barrel.

    `rings` is a list of `(center, half_width_x, half_height_z)`; the tube is swept
    along the ring order (so the spine can curve up into the neck). This gives a
    rounded body from ~160 triangles instead of stacking bevelled boxes, which is
    what made the first horse read as a llama.
    """
    import bpy
    import bmesh
    from mathutils import Matrix

    verts = []
    for (center, w, h) in rings:
        cx, cy, cz = center
        for k in range(segments):
            angle = 2 * math.pi * k / segments
            verts.append((cx + w * math.cos(angle), cy, cz + h * math.sin(angle)))

    faces = []
    for r in range(len(rings) - 1):
        for k in range(segments):
            k2 = (k + 1) % segments
            a = r * segments + k
            b = r * segments + k2
            c = (r + 1) * segments + k2
            d = (r + 1) * segments + k
            faces.append((a, b, c, d))
    # 两端封口（ngon 在导出时会被三角化）
    faces.append(tuple(range(segments - 1, -1, -1)))
    last = (len(rings) - 1) * segments
    faces.append(tuple(last + k for k in range(segments)))

    mesh = bpy.data.meshes.new(f"{name}_Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.update()

    # 绕向外侧：从 pydata 建出来的法线方向不可靠，统一重算。
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()

    if smooth:
        for poly in mesh.polygons:
            poly.use_smooth = True

    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
        obj.location = (0, 0, 0)
    return obj


def _child_box(name, parent, local_location, size, collection, bevel=0.02, rotation_x=0.0):
    """A box parented to a pivot, so one rotation on the pivot moves the whole limb.

    `matrix_parent_inverse` must stay identity: then the child's location is read
    in the pivot's local frame, which is exactly what the leg/neck pivots need.
    (A non-identity inverse would cancel the pivot's own transform and leave the
    child sitting at its raw local coordinates — that is what broke the first
    horse build: legs appeared detached from the body.)
    """
    from mathutils import Euler, Matrix

    box = _box(name, (0, 0, 0), size, collection, bevel=bevel)
    box.parent = parent
    box.matrix_parent_inverse = Matrix.Identity(4)
    box.location = local_location
    if rotation_x:
        box.rotation_euler = Euler((rotation_x, 0, 0), "XYZ")
    return box


# Horse blockout (metres). A pony-sized horse so it reads as "fairy-tale pony"
# next to a 1.60 m princess instead of dwarfing the carriage.
HORSE_Y = 1.80                     # body centre, in front of the carriage
HORSE_BODY_L, HORSE_BODY_W, HORSE_BODY_H = 1.10, 0.44, 0.48
HORSE_BELLY_Z = 0.86               # leg pivots sit here; legs reach the ground
HORSE_BODY_Z = HORSE_BELLY_Z + HORSE_BODY_H / 2
HORSE_LEG_X = 0.15
HORSE_FRONT_Y = 0.40
HORSE_REAR_Y = -0.44


def _parent_to(obj, parent, local_location, root, rotation_euler=None):
    """把任意 mesh 挂到一个 pivot 下（本地坐标，`matrix_parent_inverse` 必须单位阵）。"""
    from mathutils import Matrix

    for coll in obj.users_collection:
        coll.objects.unlink(obj)
    root.objects.link(obj)
    obj.parent = parent
    obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.location = local_location
    if rotation_euler is not None:
        obj.rotation_euler = rotation_euler
    return obj


def _build_horse(root, nodes):
    """A node-named blockout horse: 4 leg pivots + neck + head + tail.

    Same contract style as the carriage: the app rotates `Horse_Leg_*` about
    local X to make the trot, and `Horse_Neck` / `Horse_Tail` for secondary
    motion. Nothing is baked, so the gait length always equals the distance
    actually travelled.
    """
    import bpy
    from mathutils import Matrix

    # `Horse_Body` 是契约节点（EMPTY），真正的躯体是它下面的放样网格。
    # 轮次 21：躯体/脖子/头/尾巴/鞍毯全部挂到 `Horse_Body` 下，App 才能用一个
    # 节点让"马身"整体上下起伏；四条腿仍留在 root（蹄要踩在地上，不能跟着弹）。
    body_pivot = _empty("Horse_Body", (0, HORSE_Y, HORSE_BODY_Z), root)
    nodes["Horse_Body"] = body_pivot
    # 放样网格用**父节点本地坐标**（y/z 都减去 pivot 的位置），否则会被父节点
    # 再平移一次——这是轮次 15 踩过的坑（整匹马飞到车厢上方）。
    _loft_tube("Horse_BodyMesh",
               [((0, -0.52, -0.08), 0.10, 0.12),
                ((0, -0.40, -0.09), 0.19, 0.22),
                ((0, -0.12, -0.11), 0.21, 0.24),
                ((0, 0.18, -0.12), 0.20, 0.23),
                ((0, 0.42, -0.10), 0.19, 0.23),
                ((0, 0.55, -0.05), 0.15, 0.19)],
               root, segments=12, parent=body_pivot)

    # Neck + head：脖子也走放样（3D 脊线拱起、变细），整根挂在 `Horse_Neck` pivot 下，
    # 所以脖子绕 X 一转，头会跟着走（不是"脖子转、头留在原地"）。
    # 环坐标是 pivot 的本地坐标：先向上、再向前，就是一条马脖子的弧。
    neck_pivot = _empty("Horse_Neck", (0, HORSE_Y + 0.46, 1.02), root)
    neck_pivot.parent = body_pivot
    neck_pivot.matrix_parent_inverse = Matrix.Identity(4)
    neck_pivot.location = (0.0, 0.46, 1.02 - HORSE_BODY_Z)
    _loft_tube("Horse_NeckMesh",
               [((0, -0.02, 0.00), 0.15, 0.17),
                ((0, 0.02, 0.14), 0.14, 0.15),
                ((0, 0.05, 0.27), 0.13, 0.14),
                ((0, 0.10, 0.38), 0.12, 0.13),
                ((0, 0.20, 0.44), 0.11, 0.11),
                ((0, 0.28, 0.45), 0.10, 0.10)],
               root, segments=10, parent=neck_pivot, smooth=True)

    # 头：从"方块"改成沿 Y 轴放样的头骨（后脑 → 额 → 鼻梁 → 口鼻 → 鼻头）。
    # 环是头 pivot 的本地坐标，所以点头时整颗头（含眼、鼻、耳）一起动。
    head_pivot = _empty("Horse_Head", (0.0, 0.30, 0.45), root)
    head_pivot.parent = neck_pivot
    head_pivot.matrix_parent_inverse = Matrix.Identity(4)
    _loft_tube("Horse_HeadMesh",
               [((0, -0.13, 0.035), 0.078, 0.098),
                ((0, -0.04, 0.020), 0.112, 0.138),
                ((0, 0.07, -0.015), 0.106, 0.130),
                ((0, 0.17, -0.055), 0.090, 0.104),
                ((0, 0.25, -0.090), 0.073, 0.080),
                ((0, 0.31, -0.108), 0.058, 0.060)],
               root, segments=10, parent=head_pivot)

    # 眼睛：两颗深色小球，位置在颊侧、额线下方——低模马有没有眼神，全靠这两球。
    for sx, name in ((1, "Horse_Eye_L"), (-1, "Horse_Eye_R")):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=10, ring_count=6, radius=0.034,
                                             location=(0, 0, 0))
        eye = bpy.context.active_object
        eye.name = name
        _parent_to(eye, head_pivot, (sx * 0.092, 0.025, 0.020), root)
    # 鼻孔：口鼻末端的两个小黑点，读成"马鼻子"而不是一根管子。
    for sx, name in ((1, "Horse_Nostril_L"), (-1, "Horse_Nostril_R")):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=8, ring_count=5, radius=0.016,
                                             location=(0, 0, 0))
        nostril = bpy.context.active_object
        nostril.name = name
        _parent_to(nostril, head_pivot, (sx * 0.034, 0.295, -0.110), root)
    # 耳朵：锥体（不是小方块），略外张，立在额顶。
    # 轮次 26：每只耳朵单独一根 pivot（`Horse_Ear_L/R`），网格改名 `Horse_EarMesh_L/R`
    # 挂到 pivot 原点，旋转从网格搬到 pivot 上——App 才能让两只耳朵各自抖一下，
    # 而且抖动是"绕 pivot 根部转"，不会像整体旋转那样把耳根拔离头顶。
    for sx, name in ((1, "Horse_Ear_L"), (-1, "Horse_Ear_R")):
        ear_pivot = _empty(name, (sx * 0.055, -0.030, 0.105), root, size=0.06)
        ear_pivot.parent = head_pivot
        ear_pivot.matrix_parent_inverse = Matrix.Identity(4)
        ear_pivot.rotation_euler = (-0.16, sx * 0.16, 0.0)
        bpy.ops.mesh.primitive_cone_add(vertices=6, radius1=0.046, radius2=0.008, depth=0.145,
                                       location=(0, 0, 0))
        ear_mesh = bpy.context.active_object
        ear_mesh.name = f"Horse_EarMesh_{'L' if sx > 0 else 'R'}"
        _parent_to(ear_mesh, ear_pivot, (0, 0, 0), root)
        nodes[name] = ear_pivot
    # 鬃毛：贴着脖子的背脊（薄楔形），从额后一直拖到肩；跟着脖子一切动。
    # 轮次 23：鬃毛单独挂一个 pivot（`Horse_Mane`），这样 App 可以让它比脖子
    # 慢半拍地晃（次级运动），而不是像一块焊死的板。
    mane_pivot = _empty("Horse_Mane", (0, 0, 0), root)
    mane_pivot.parent = neck_pivot
    mane_pivot.matrix_parent_inverse = Matrix.Identity(4)
    _loft_tube("Horse_ManeMesh",
               [((0, 0.06, 0.30), 0.030, 0.055),
                ((0, 0.14, 0.36), 0.030, 0.050),
                ((0, 0.24, 0.40), 0.026, 0.044)],
               root, segments=6, parent=mane_pivot)
    nodes["Horse_Mane"] = mane_pivot
    nodes["Horse_Head"] = head_pivot
    nodes["Horse_Neck"] = neck_pivot

    # Legs: two joints per leg. Shoulder/hip pivot swings the whole leg (walk/trot),
    # knee pivot folds the lower leg so the hoof lifts off the ground instead of
    # dragging through it like a pool cue.
    legs = {}
    for tag, sy in (("F", 1), ("R", -1)):
        for side, sx in (("L", 1), ("R", -1)):
            name = f"Horse_Leg_{tag}{side}"
            y = HORSE_Y + (HORSE_FRONT_Y if sy > 0 else HORSE_REAR_Y)
            pivot = _empty(name, (sx * HORSE_LEG_X, y, HORSE_BELLY_Z), root, size=0.12)
            # 上段也是放样的小圆柱（从肩球到膝），不再是方 box——否则曲面躯体配方腿。
            _loft_tube(f"{name}_Upper",
                       [((0, 0, -0.01), 0.082, 0.088),
                        ((0, 0, -0.18), 0.072, 0.078),
                        ((0, 0, -0.42), 0.060, 0.066)],
                       root, segments=8, parent=pivot)
            knee = _empty(f"Horse_Knee_{tag}{side}", (0, 0, -0.42), root, size=0.09)
            knee.parent = pivot
            knee.matrix_parent_inverse = Matrix.Identity(4)
            knee.location = (0, 0, -0.42)
            _loft_tube(f"{name}_Lower",
                       [((0, 0, -0.01), 0.058, 0.062),
                        ((0, 0, -0.20), 0.048, 0.052),
                        ((0, 0, -0.38), 0.044, 0.048)],
                       root, segments=8, parent=knee)
            # 蹄：圆柱（前缘略长），不是方盒子——方蹄在侧面看就是"腿上加了一截木头"。
            bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=0.058, depth=0.095,
                                               location=(0, 0, 0))
            hoof_obj = bpy.context.active_object
            hoof_obj.name = f"{name}_Hoof"
            hoof_obj.scale = (1.0, 1.22, 1.0)
            _parent_to(hoof_obj, knee, (0, 0.014, -0.425), root)
            legs[name] = pivot
            nodes[name] = pivot
            nodes[f"Horse_Knee_{tag}{side}"] = knee

    # Tail: pivot at the rump top, hangs back and down. 尾也挂在 Horse_Body 下，
    # 马身上下起伏时尾巴跟着走（否则尾巴会钉在半空）。
    tail_pivot = _empty("Horse_Tail", (0, HORSE_Y - HORSE_BODY_L / 2 + 0.02, 1.30), root)
    tail_pivot.parent = body_pivot
    tail_pivot.matrix_parent_inverse = Matrix.Identity(4)
    tail_pivot.location = (0.0, -(HORSE_BODY_L / 2) + 0.02, 1.30 - HORSE_BODY_Z)
    _child_box("Horse_TailMesh", tail_pivot, (0, -0.05, -0.22), (0.09, 0.11, 0.50), root,
               bevel=0.04, rotation_x=0.42)
    # 轮次 24：尾巴分两段。`Horse_Tail_2` 是尾梢 pivot，挂在上半段末端，
    # 这样 App 可以让尾梢比根段更晚、更大一点地甩（真实的尾巴是"鞭子"，不是木棒）。
    tail_tip = _empty("Horse_Tail_2", (0, 0, 0), root)
    tail_tip.parent = tail_pivot
    tail_tip.matrix_parent_inverse = Matrix.Identity(4)
    tail_tip.location = (0.0, -0.06, -0.36)
    _child_box("Horse_TailMesh2", tail_tip, (0, 0, -0.19), (0.075, 0.085, 0.38), root,
               bevel=0.03, rotation_x=0.28)
    nodes["Horse_Tail_2"] = tail_tip
    nodes["Horse_Tail"] = tail_pivot

    HorseSpec = {
        "body_length_m": HORSE_BODY_L,
        "withers_height_m": round(HORSE_BODY_Z + HORSE_BODY_H / 2, 3),
        "leg_pivot_z_m": HORSE_BELLY_Z,
        "front_leg_y_m": round(HORSE_Y + HORSE_FRONT_Y, 3),
        "rear_leg_y_m": round(HORSE_Y + HORSE_REAR_Y, 3),
    }
    return legs, HorseSpec


def build(report):
    import math

    import bpy
    from mathutils import Matrix, Vector

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene

    root = bpy.data.collections.new("Carriage")
    scene.collection.children.link(root)

    nodes = {}

    # Chassis + body
    # 车身改成"壳体"：`Body` 节点是 EMPTY（App 只用它校验存在），真正的墙是几块板，
    # 侧墙按"下沿 + 上沿 + 三段竖条"拼出两个真正的窗洞。这样从外面能看见车厢里，
    # 而不是"实心木箱 + 外面贴一块玻璃"。
    nodes["Body"] = _empty("Body", (0, 0, FLOOR_Z + BODY_H / 2), root, size=0.3)
    nodes["Chassis"] = _box("Chassis", (0, 0, FLOOR_Z - 0.02),
                            (BODY_W * 0.94, BODY_L * 1.02, 0.10), root, bevel=0.01)
    # Roof: a squashed box reads as a canopy from AR distance.
    nodes["Roof"] = _box("Roof", (0, 0, FLOOR_Z + BODY_H + 0.06),
                         (BODY_W * 1.06, BODY_L * 1.04, 0.12), root)
    # Driver bench
    nodes["Bench"] = _box("Bench", (0, BODY_L / 2 + 0.20, FLOOR_Z + 0.28),
                          (0.86, 0.40, 0.22), root)

    # --- 车厢壳体 -------------------------------------------------------------
    WALL_T = 0.05
    WIN_Y = 0.60                       # 两扇侧窗沿 Y 的位置（车门居中，窗在前/后）
    WIN_W, WIN_H = 0.36, 0.30
    WIN_Z = FLOOR_Z + BODY_H * 0.60
    TOP_Z = FLOOR_Z + BODY_H
    win_lo, win_hi = WIN_Z - WIN_H / 2, WIN_Z + WIN_H / 2
    for sx, side in ((1, "L"), (-1, "R")):
        x = sx * (BODY_W / 2 - WALL_T / 2)
        _box(f"WallSide_{side}_Bottom", (x, 0, (FLOOR_Z + win_lo) / 2),
             (WALL_T, BODY_L, win_lo - FLOOR_Z), root, bevel=0.0)
        _box(f"WallSide_{side}_Top", (x, 0, (win_hi + TOP_Z) / 2),
             (WALL_T, BODY_L, TOP_Z - win_hi), root, bevel=0.0)
        # 竖条夹出"后窗 /（车门洞）/ 前窗"。车门只在 -X 那一侧，所以那一侧的中段
        # 必须留空（开门后能看见里面）；另一侧中间是一整块墙，否则车厢会被开成通洞。
        if sx < 0:
            spans = ((-BODY_L / 2, -(WIN_Y + WIN_W / 2)),
                     (-(WIN_Y - WIN_W / 2), -DOOR_W / 2),
                     (DOOR_W / 2, WIN_Y - WIN_W / 2),
                     (WIN_Y + WIN_W / 2, BODY_L / 2))
        else:
            spans = ((-BODY_L / 2, -(WIN_Y + WIN_W / 2)),
                     (-(WIN_Y - WIN_W / 2), WIN_Y - WIN_W / 2),
                     (WIN_Y + WIN_W / 2, BODY_L / 2))
        for index, (y0, y1) in enumerate(spans):
            _box(f"WallSide_{side}_Strip{index}", (x, (y0 + y1) / 2, WIN_Z),
                 (WALL_T, y1 - y0, WIN_H), root, bevel=0.0)
    for sy, tag in ((1, "F"), (-1, "B")):
        _box(f"WallEnd_{tag}", (0, sy * (BODY_L / 2 - WALL_T / 2), FLOOR_Z + BODY_H / 2),
             (BODY_W - 2 * WALL_T, WALL_T, BODY_H), root, bevel=0.0)
    _box("CabinFloor", (0, 0, FLOOR_Z + 0.02),
         (BODY_W - 2 * WALL_T, BODY_L - 2 * WALL_T, 0.04), root, bevel=0.0)

    # --- 内饰：透过窗洞能看见的东西 -----------------------------------------
    _box("CabinSeat", (0, -0.18, FLOOR_Z + 0.34), (0.62, 0.62, 0.11), root, bevel=0.04)
    _box("CabinSeatBase", (0, -0.18, FLOOR_Z + 0.16), (0.50, 0.52, 0.20), root, bevel=0.03)
    _box("CabinBackrest", (0, -0.52, FLOOR_Z + 0.55), (0.60, 0.10, 0.36), root, bevel=0.04)
    # 窗边垂帘：两块薄板挂在窗洞内侧，把"空窗洞"读成"拉开的窗帘"。
    for sx, side in ((1, "L"), (-1, "R")):
        _box(f"CabinCurtain_{side}", (sx * (BODY_W / 2 - WALL_T - 0.02), WIN_Y, WIN_Z),
             (0.018, 0.12, WIN_H + 0.02), root, bevel=0.0)

    # Wheels (front/rear × left/right). Left is +X, matching the character rig.
    wheels = {}
    for side, sx in (("L", 1), ("R", -1)):
        for pos, sy in (("F", 1), ("R", -1)):
            name = f"Wheel_{pos}{side}"
            wheel, hub = _wheel(name, (sx * (BODY_W / 2 + 0.06),
                                       sy * (BODY_L / 2 - 0.34),
                                       WHEEL_RADIUS), WHEEL_RADIUS, root)
            wheels[name] = (wheel, hub)
            nodes[name] = wheel
    # Axles tie the wheels to the chassis visually.
    for pos, sy in (("F", 1), ("R", -1)):
        _box(f"Axle_{pos}", (0, sy * (BODY_L / 2 - 0.34), WHEEL_RADIUS),
             (BODY_W + 0.10, 0.06, 0.06), root, bevel=0.01)

    # Side door: hinged at its own rear edge, so a single rotation about Z opens it.
    # Hinge sits at the door's forward edge, on the body's left wall; the panel
    # occupies local (-Y, +Z) from there, so rotating `Door` about Z swings it.
    door_pivot = bpy.data.objects.new("Door", None)
    door_pivot.empty_display_size = 0.2
    door_pivot.location = (-BODY_W / 2 - 0.03, DOOR_W / 2, FLOOR_Z - 0.02)
    root.objects.link(door_pivot)
    door_panel = _box("DoorPanel", (0, 0, 0), (0.05, DOOR_W, DOOR_H), root, bevel=0.015)
    door_panel.parent = door_pivot
    door_panel.matrix_parent_inverse = Matrix.Identity(4)
    door_panel.location = (0.0, -DOOR_W / 2, DOOR_H / 2 + 0.02)
    nodes["Door"] = door_pivot

    # Two lanterns at the rear corners: they are the only "magic" cue at blockout level.
    from bpy_extras.object_utils import world_to_camera_view  # noqa: F401  (import check only)
    for sx, name in ((1, "Lantern_L"), (-1, "Lantern_R")):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=8, radius=0.07,
                                             location=(sx * (BODY_W / 2 - 0.08),
                                                       -BODY_L / 2 - 0.04,
                                                       FLOOR_Z + BODY_H + 0.02))
        lantern = bpy.context.active_object
        lantern.name = name
        for coll in lantern.users_collection:
            coll.objects.unlink(lantern)
        root.objects.link(lantern)
        nodes[name] = lantern

    # Shafts: two poles running forward to the horse.
    for sx, name in ((1, "Shaft_L"), (-1, "Shaft_R")):
        _box(name, (sx * 0.32, BODY_L / 2 + 0.55, FLOOR_Z - 0.10),
             (0.05, 1.10, 0.05), root, bevel=0.0)

    # One material for the carriage blockout: warm lacquer + gold trim would need
    # textures, which a blockout deliberately avoids. Assigned *before* the horse
    # is built so the two never share a colour.
    material = bpy.data.materials.new("CarriageBlockout")
    material.use_nodes = True
    principled = material.node_tree.nodes.get("Principled BSDF")
    if principled is not None:
        principled.inputs["Base Color"].default_value = (0.29, 0.17, 0.20, 1)
        principled.inputs["Metallic"].default_value = 0.25
        principled.inputs["Roughness"].default_value = 0.45
    for obj in root.objects:
        if obj.type == "MESH":
            obj.data.materials.append(material)

    # --- 装饰层：不改契约节点，只往既有 pivot 下面挂静态零件 -------------------
    # 四根顶柱：让"箱子"读成"车厢"。
    for sx in (1, -1):
        for sy in (1, -1):
            _box(f"Pillar_{'L' if sx > 0 else 'R'}{'F' if sy > 0 else 'B'}",
                 (sx * (BODY_W / 2 - 0.12), sy * (BODY_L / 2 - 0.12),
                  FLOOR_Z + BODY_H - 0.10),
                 (0.07, 0.07, 0.12), root, bevel=0.01)

    # 轮辐：挂在轮子节点下，所以轮子一转辐条跟着转，不会"轮盘转、辐条不转"。
    for name, (wheel, _hub) in wheels.items():
        for index in range(6):
            angle = math.pi * index / 6
            spoke = _box(f"{name}_Spoke{index}", (0, 0, 0),
                         (0.025, 0.05, WHEEL_RADIUS * 1.72), root, bevel=0.0)
            spoke.parent = wheel
            spoke.matrix_parent_inverse = Matrix.Identity(4)
            spoke.location = (0, 0, 0)
            spoke.rotation_euler = (angle, 0, 0)

    # 车门把手：挂在门 pivot 下，开门时跟着走。
    handle = _box("DoorHandle", (0, 0, 0), (0.06, 0.05, 0.05), root, bevel=0.02)
    handle.parent = door_pivot
    handle.matrix_parent_inverse = Matrix.Identity(4)
    handle.location = (0.05, -DOOR_W * 0.75, DOOR_H * 0.55)

    # 檐口金边：两条细长条，AR 距离下就是"有做工"的第一眼线索。
    for sy, tag in ((1, "F"), (-1, "B")):
        _box(f"Trim_{tag}", (0, sy * (BODY_L / 2 + 0.005), FLOOR_Z + BODY_H - 0.02),
             (BODY_W * 1.02, 0.02, 0.03), root, bevel=0.0)
    # 车厢两侧的竖金条
    for sx, tag in ((1, "L"), (-1, "R")):
        _box(f"TrimSide_{tag}", (sx * (BODY_W / 2 + 0.005), 0, FLOOR_Z + BODY_H / 2),
             (0.02, BODY_L * 0.96, 0.03), root, bevel=0.0)

    # 马鞍毯：让"马背上一块布"把马和车厢的配色连起来。
    # 高度必须贴住放样躯体的背线（ring 顶 ≈ 1.23 m），按旧方块高度算会飘在半空。
    blanket = _box("Horse_SaddleBlanket", (0, HORSE_Y, 1.235),
                   (0.46, 0.50, 0.025), root, bevel=0.01)

    # --- 车窗：两侧各两扇真窗洞（墙已按窗洞拼装）+ 车门一扇 ----------------------------------
    # 侧窗不再贴玻璃板：洞里是空的，能直接看见座椅和垂帘；只保留金色窗框勾边。
    for sx, side in ((1, "L"), (-1, "R")):
        for sy, pos in ((1, "F"), (-1, "B")):
            x = sx * (BODY_W / 2 + 0.008)
            # 上下横框 + 左右竖框
            for dz in (1, -1):
                _box(f"WindowFrame_{side}{pos}{'Top' if dz > 0 else 'Bottom'}",
                     (x + sx * 0.004, sy * WIN_Y, WIN_Z + dz * (WIN_H / 2 + 0.02)),
                     (0.03, WIN_W + 0.06, 0.028), root, bevel=0.0)
            for dy in (1, -1):
                _box(f"WindowFrame_{side}{pos}{'F' if dy > 0 else 'B'}",
                     (x + sx * 0.004, sy * WIN_Y + dy * (WIN_W / 2 + 0.01), WIN_Z),
                     (0.03, 0.028, WIN_H + 0.06), root, bevel=0.0)

    # 车门上的小窗（挂在门 pivot 下，开门时跟着一起转）。
    door_glass = _box("WindowGlass_Door", (0, 0, 0), (0.012, 0.26, 0.26), root, bevel=0.0)
    door_glass.parent = door_pivot
    door_glass.matrix_parent_inverse = Matrix.Identity(4)
    door_glass.location = (0.035, -DOOR_W / 2, DOOR_H * 0.70)
    door_frame = _box("WindowFrame_Door", (0, 0, 0), (0.02, 0.32, 0.32), root, bevel=0.0)
    door_frame.parent = door_pivot
    door_frame.matrix_parent_inverse = Matrix.Identity(4)
    door_frame.location = (0.045, -DOOR_W / 2, DOOR_H * 0.70)

    # --- 车身成为真正的 pivot（悬挂起伏的前提）--------------------------------
    # `Body` 原来是空 EMPTY（只给 App 校验"节点存在"），墙、顶、座椅全是 root 的孩子，
    # 所以写 `Body` 的位移等于空转——轮次 21 已经在马身上踩过这个坑。这里把整节车厢
    # （壳体、内饰、垂帘、门窗框、灯笼、车门 pivot）挂到 `Body` 下，本地坐标 = 原世界
    # 坐标 − `Body` 原点；底盘、车轴、车轮、辕杆仍留在 root，它们是"行走机构"，
    # 车厢弹跳时轮子必须还压在地上。
    body_pivot = nodes["Body"]
    body_origin = body_pivot.location.copy()
    cabin_prefixes = ("WallSide_", "WallEnd_", "Cabin", "Pillar_", "Trim",
                      "WindowFrame_", "Roof", "Bench", "Lantern_")
    cabin_members = [obj for obj in list(root.objects)
                     if obj is not body_pivot
                     and obj.name.startswith(cabin_prefixes)
                     and obj.parent is None]
    cabin_members.append(door_pivot)
    for obj in cabin_members:
        world = obj.location.copy()
        obj.parent = body_pivot
        obj.matrix_parent_inverse = Matrix.Identity(4)
        obj.location = world - body_origin

    legs, horse_spec = _build_horse(root, nodes)
    # 鞍毯挂到马身 pivot 上：马身起伏 2 cm 时毯子不能留在原地穿模。
    # 必须等 `_build_horse` 建完 `Horse_Body` 之后再挂。
    blanket.parent = nodes["Horse_Body"]
    blanket.matrix_parent_inverse = Matrix.Identity(4)
    blanket.location = (0.0, 0.0, 1.235 - HORSE_BODY_Z)
    # Tugs link the shaft tips to the horse's chest so it doesn't look unharnessed.
    for sx in (1, -1):
        _box(f"Tug_{'L' if sx > 0 else 'R'}",
             (sx * 0.30, BODY_L / 2 + 1.02, FLOOR_Z - 0.06),
             (0.035, 0.62, 0.035), root, bevel=0.0)

    gold = bpy.data.materials.new("CarriageGold")
    gold.use_nodes = True
    gold_bsdf = gold.node_tree.nodes.get("Principled BSDF")
    if gold_bsdf is not None:
        gold_bsdf.inputs["Base Color"].default_value = (0.55, 0.40, 0.14, 1)
        gold_bsdf.inputs["Metallic"].default_value = 0.55
        gold_bsdf.inputs["Roughness"].default_value = 0.38
    coat = bpy.data.materials.new("HorseCoat")
    coat.use_nodes = True
    coat_bsdf = coat.node_tree.nodes.get("Principled BSDF")
    if coat_bsdf is not None:
        coat_bsdf.inputs["Base Color"].default_value = (0.84, 0.83, 0.80, 1)
        coat_bsdf.inputs["Roughness"].default_value = 0.55
    hair = bpy.data.materials.new("HorseHair")
    hair.use_nodes = True
    hair_bsdf = hair.node_tree.nodes.get("Principled BSDF")
    if hair_bsdf is not None:
        hair_bsdf.inputs["Base Color"].default_value = (0.34, 0.29, 0.33, 1)
        hair_bsdf.inputs["Roughness"].default_value = 0.70
    # 蹄：比毛色更深，不然白毛白蹄，腿脚会糊成一根。
    hoof = bpy.data.materials.new("HorseHoof")
    hoof.use_nodes = True
    hoof_bsdf = hoof.node_tree.nodes.get("Principled BSDF")
    if hoof_bsdf is not None:
        hoof_bsdf.inputs["Base Color"].default_value = (0.13, 0.11, 0.12, 1)
        hoof_bsdf.inputs["Roughness"].default_value = 0.35
    glass = bpy.data.materials.new("CarriageGlass")
    glass.use_nodes = True
    glass_bsdf = glass.node_tree.nodes.get("Principled BSDF")
    if glass_bsdf is not None:
        glass_bsdf.inputs["Base Color"].default_value = (0.13, 0.17, 0.24, 1)
        glass_bsdf.inputs["Roughness"].default_value = 0.12
        glass_bsdf.inputs["Metallic"].default_value = 0.20
    # 眼睛/鼻孔：近黑、低粗糙度，出一个小高光就有眼神。
    eye = bpy.data.materials.new("HorseEye")
    eye.use_nodes = True
    eye_bsdf = eye.node_tree.nodes.get("Principled BSDF")
    if eye_bsdf is not None:
        eye_bsdf.inputs["Base Color"].default_value = (0.04, 0.035, 0.04, 1)
        eye_bsdf.inputs["Roughness"].default_value = 0.22
    # 座椅绒布：暗红丝绒，透过窗洞看进去是"里面有人坐的地方"。
    upholstery = bpy.data.materials.new("CarriageUpholstery")
    upholstery.use_nodes = True
    upholstery_bsdf = upholstery.node_tree.nodes.get("Principled BSDF")
    if upholstery_bsdf is not None:
        upholstery_bsdf.inputs["Base Color"].default_value = (0.38, 0.09, 0.15, 1)
        upholstery_bsdf.inputs["Roughness"].default_value = 0.82
    # 灯笼：自发光暖光。AR 里没有真实光源，只能让灯笼自己"亮"。
    lantern_mat = bpy.data.materials.new("CarriageLantern")
    lantern_mat.use_nodes = True
    lantern_bsdf = lantern_mat.node_tree.nodes.get("Principled BSDF")
    if lantern_bsdf is not None:
        lantern_bsdf.inputs["Base Color"].default_value = (1.0, 0.72, 0.36, 1)
        lantern_bsdf.inputs["Roughness"].default_value = 0.30
        for key, value in (("Emission Color", (1.0, 0.70, 0.34, 1)), ("Emission Strength", 4.0)):
            if key in lantern_bsdf.inputs:
                lantern_bsdf.inputs[key].default_value = value
    for obj in root.objects:
        if obj.type != "MESH":
            continue
        if "Hoof" in obj.name:
            obj.data.materials.append(hoof)
        elif obj.name.startswith(("Horse_Eye", "Horse_Nostril")):
            obj.data.materials.append(eye)
        elif obj.name.startswith("WindowGlass_"):
            obj.data.materials.append(glass)
        elif obj.name.startswith(("CabinSeat", "CabinBackrest")):
            obj.data.materials.append(upholstery)
        elif obj.name.startswith("Lantern_"):
            obj.data.materials.append(lantern_mat)
        elif obj.name.startswith("Horse_"):
            obj.data.materials.append(hair if ("Mane" in obj.name or "Tail" in obj.name or "SaddleBlanket" in obj.name) else coat)
        elif obj.name.startswith(("Trim_", "TrimSide_", "Pillar_", "DoorHandle", "WindowFrame_", "CabinCurtain_")):
            obj.data.materials.append(gold)
        else:
            # 墙体、地板、轮辐、车辕拉杆这类"结构件"跟车身同色。
            obj.data.materials.append(material)

    meshes = [o for o in root.objects if o.type == "MESH"]
    triangles = 0
    for obj in meshes:
        obj.data.calc_loop_triangles()
        triangles += len(obj.data.loop_triangles)

    low = Vector((min(o.matrix_world.translation.x for o in meshes),
                  min(o.matrix_world.translation.y for o in meshes),
                  0.0))
    report.metric("parts", sorted(nodes.keys()))
    report.metric("mesh_objects", len(meshes))
    report.metric("triangles", triangles)
    report.metric("wheel_radius_m", WHEEL_RADIUS)
    report.metric("body_size_m", [BODY_W, BODY_L, BODY_H])
    report.metric("floor_z_m", round(FLOOR_Z, 3))
    report.check("door_is_separate_node", "Door" in nodes, severity="error")
    report.check("four_wheels", sum(1 for n in nodes if n.startswith("Wheel_")) == 4,
                 severity="error")
    # 兜底：任何一个 mesh 没材质都会渲染成默认白，一眼就假。
    report.check("every_mesh_has_material",
                 all(len(o.data.materials) > 0 for o in root.objects if o.type == "MESH"),
                 severity="error")
    report.check("wheel_spokes",
                 sum(1 for o in root.objects if "_Spoke" in o.name) == 24,
                 severity="error")
    report.check("horse_four_legs",
                 sum(1 for n in nodes if n.startswith("Horse_Leg_")) == 4,
                 severity="error")
    report.check("horse_legs_are_pivots",
                 all(getattr(v, "type", None) == "EMPTY"
                     for k, v in nodes.items() if k.startswith("Horse_Leg_")),
                 severity="error")
    report.check("horse_four_knees",
                 sum(1 for n in nodes if n.startswith("Horse_Knee_")) == 4,
                 severity="error")
    report.check("knees_are_pivots",
                 all(getattr(v, "type", None) == "EMPTY"
                     for k, v in nodes.items() if k.startswith("Horse_Knee_")),
                 severity="error")
    report.metric("horse", horse_spec)
    # 轮次 21：马身必须是 pivot，且脖子/尾巴/鞍毯都挂它下面——App 只用一个
    # `Horse_Body` 上下的位移，就能让"马身+脖子+头+尾"一起起伏，腿留在原地。
    report.check("horse_body_is_pivot",
                 getattr(nodes.get("Horse_Body"), "type", None) == "EMPTY",
                 severity="error")
    report.check("horse_neck_follows_body",
                 getattr(nodes["Horse_Neck"], "parent", None) is nodes["Horse_Body"],
                 severity="error")
    report.check("horse_mane_is_pivot",
                 getattr(nodes.get("Horse_Mane"), "type", None) == "EMPTY",
                 severity="error")
    report.check("horse_mane_follows_neck",
                 getattr(nodes["Horse_Mane"], "parent", None) is nodes["Horse_Neck"],
                 severity="error")
    report.check("horse_tail_follows_body",
                 getattr(nodes["Horse_Tail"], "parent", None) is nodes["Horse_Body"],
                 severity="error")
    report.check("horse_tail_two_segments",
                 getattr(nodes.get("Horse_Tail_2"), "type", None) == "EMPTY"
                 and getattr(nodes["Horse_Tail_2"], "parent", None) is nodes["Horse_Tail"],
                 severity="error")
    # 轮次 25：整节车厢必须挂在 `Body` 下——否则 App 写 `Body` 的位移是空转
    # （壳体和座椅还是 root 的孩子，车厢不会弹）。车轮必须留在 root 外，
    # 否则"车厢弹跳"会把轮子一起抬离地面。
    report.check("body_is_cabin_pivot",
                 all(getattr(o, "parent", None) is nodes["Body"] for o in cabin_members)
                 and len(cabin_members) >= 20,
                 severity="error")
    report.check("wheels_stay_on_ground",
                 all(wheel.parent is None for wheel, _hub in wheels.values()),
                 severity="error")
    # 轮次 26：两只耳朵必须是挂在头上的 pivot，网格挂在 pivot 原点下。
    report.check("horse_ears_are_pivots",
                 all(getattr(nodes.get(n), "type", None) == "EMPTY"
                     for n in ("Horse_Ear_L", "Horse_Ear_R"))
                 and all(getattr(nodes[n], "parent", None) is nodes["Horse_Head"]
                         for n in ("Horse_Ear_L", "Horse_Ear_R"))
                 and all(bpy.data.objects.get(f"Horse_EarMesh_{s}") is not None
                         and bpy.data.objects[f"Horse_EarMesh_{s}"].parent is nodes[f"Horse_Ear_{s}"]
                         for s in ("L", "R")),
                 severity="error")
    # 轮次 18 的三条硬检查：车身必须是壳体（否则"窗洞"是假的）、窗洞要真的空、
    # 马必须有眼睛，否则又退回"方块头"。
    # 门那一侧（−X）中段留门洞，所以是 5 块（上下沿 + 3 段竖条）；另一侧 6 块，共 11 块。
    # 这里改成按 `bpy.data.objects` 数（墙体已经挂到 `Body` 下，root.objects 只剩
    # 行走机构和马的腿了）。
    report.check("body_is_shell",
                 getattr(nodes.get("Body"), "type", None) == "EMPTY"
                 and sum(1 for o in bpy.data.objects if o.name.startswith("WallSide_")) == 11,
                 severity="error")
    report.check("cabin_window_openings",
                 sum(1 for o in root.objects if o.name.startswith("WindowFrame_")) == 17
                 and not any(o.name.startswith("WindowGlass_L")
                             or o.name.startswith("WindowGlass_R") for o in root.objects),
                 severity="error")
    report.check("cabin_has_interior",
                 {"CabinSeat", "CabinBackrest", "CabinFloor"} <= {o.name for o in root.objects},
                 severity="error")
    report.check("horse_has_eyes",
                 {o.name for o in root.objects} >= {"Horse_Eye_L", "Horse_Eye_R"},
                 severity="error")
    report.check("hooves_are_round",
                 all(len(o.data.vertices) >= 24
                     for o in root.objects if o.name.endswith("_Hoof")),
                 severity="error")
    report.check("low_poly", triangles < 12000, {"triangles": triangles}, severity="warn")

    # Frame range is irrelevant for a static asset; keep a 1-frame scene so the
    # exporter never writes a bogus 0-sample animation.
    scene.frame_start = scene.frame_end = 1
    return nodes


def main(args):
    import bpy

    report = Report(stage="make_carriage", tool_version="princessar-mmdbridge/1.0")
    build(report)

    os.makedirs(os.path.dirname(os.path.abspath(args.out_blend)), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.out_blend))
    report.artifact("blend", os.path.abspath(args.out_blend))
    print(f"[make_carriage] wrote {args.out_blend}")
    report.finish(args.report)
    print("[make_carriage] export with tools/usd_export/export_usd.py next")


if __name__ == "__main__":
    parser, args = parse_args()
    main(args)
