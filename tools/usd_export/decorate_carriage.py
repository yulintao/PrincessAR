"""Dress the carriage and the horse: materials, harness, saddle, lanterns, gold rims.

The blockout from make_carriage.py is geometrically fine but ships with **no
materials at all**, so on the phone it is a flat grey toy: "马蹄马匹马车都没装
饰". Two things are done here, both keyed off the node names the app already
relies on (`Body`, `Door`, `Wheel_FL`, `Horse_Head`, ...):

1. paint every existing mesh: midnight-blue lacquer body, crimson cabin, brass
   fittings, pearl-white horse, dark horn hooves, silver mane and tail, amber
   lanterns that are actually emissive;
2. add the parts that were missing: reins from the bit to the coachbox, a saddle
   blanket with a brass border, a gold rim on each wheel, two lanterns with a
   glowing core, and a small crystal crest on the coachbox.

Mesh object names do not survive the USD round-trip (they come back as Cube /
Cone / Cylinder), but the parent pivots do, so every rule keys on the parent.

Usage:
    blender --background --factory-startup --python tools/usd_export/decorate_carriage.py -- \
        --usdz ios/PrincessAR/Resources/Carriage.usdz \
        --blend assets/intermediate/carriage_dressed.blend \
        --report assets/intermediate/reports/carriage_dressed.json
"""

from __future__ import annotations

import json
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

WHEEL_PARENTS = {"Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"}
LEG_PARENTS = {"Horse_Leg_FL", "Horse_Leg_FR", "Horse_Leg_RL", "Horse_Leg_RR",
               "Horse_Knee_FL", "Horse_Knee_FR", "Horse_Knee_RL", "Horse_Knee_RR"}
HORSE_BODY_PARENTS = {"Horse_Body", "Horse_Neck", "Horse_Head"}

# name, base colour, metallic, roughness, emission strength
MATERIALS = {
    "lacquer":     ((0.055, 0.085, 0.20), 0.15, 0.30, 0.0),
    "lacquer_trim": ((0.18, 0.24, 0.42), 0.35, 0.35, 0.0),
    "velvet":      ((0.42, 0.06, 0.10), 0.0, 0.75, 0.0),
    "brass":       ((0.78, 0.62, 0.26), 0.90, 0.22, 0.0),
    "wood":        ((0.13, 0.09, 0.10), 0.0, 0.55, 0.0),
    "tyre":        ((0.045, 0.045, 0.055), 0.0, 0.70, 0.0),
    "horse":       ((0.90, 0.90, 0.93), 0.0, 0.55, 0.0),
    "horse_dark":  ((0.20, 0.16, 0.18), 0.0, 0.60, 0.0),
    "hoof":        ((0.14, 0.12, 0.13), 0.0, 0.45, 0.0),
    "mane":        ((0.86, 0.90, 0.98), 0.0, 0.35, 0.0),
    "eye":         ((0.03, 0.03, 0.05), 0.0, 0.20, 0.0),
    "lantern":     ((1.00, 0.72, 0.34), 0.0, 0.30, 3.0),
    "crystal":     ((0.72, 0.88, 1.00), 0.35, 0.10, 0.6),
}


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    args = {"usdz": "", "blend": "", "report": ""}
    for i, token in enumerate(argv):
        if token.startswith("--") and i + 1 < len(argv):
            args[token[2:]] = argv[i + 1]
    return args


def make_material(key):
    """Create (once) a Principled material from the table above."""
    name = f"carriage_{key}"
    existing = bpy.data.materials.get(name)
    if existing:
        return existing
    colour, metallic, roughness, emission = MATERIALS[key]
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    bsdf = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (*colour, 1.0)
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = emission
    material.diffuse_color = (*colour, 1.0)
    return material


def world_bounds(obj):
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for v in obj.data.vertices:
        p = obj.matrix_world @ v.co
        lo = Vector((min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)))
        hi = Vector((max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)))
    return lo, hi


def classify(obj):
    """决定一个网格用哪种材质。父节点名是唯一可靠的线索，尺寸/位置再细分。

    实测的车型：墙体是"又高又宽"的薄板（z 0.74…1.86）；窗框是一堆细竖条贴在
    |x|≈0.58 的外壁上；座椅/靠背在舱内 (|x|<0.45, z 0.78…1.2)；底盘横梁在 z<0.8。
    """
    parent = obj.parent.name if obj.parent else ""
    lo, hi = world_bounds(obj)
    size = hi - lo
    centre_z = (lo.z + hi.z) / 2
    centre_x = (lo.x + hi.x) / 2
    thinnest = min(size.x, size.y, size.z)

    if parent in WHEEL_PARENTS:
        # 轮胎是这一组里直径最大的一圈；辐条/轮毂用铜，转起来才有金属反光。
        return "tyre" if max(size.y, size.z) > 0.60 else "brass"
    if parent == "Door":
        return "lacquer"
    if parent == "Body":
        if size.z > 0.9:
            return "lacquer"          # 墙板：整片竖墙，哪怕被切成窄条也是蓝漆
        if size.z > 0.5 and max(size.x, size.y) > 0.4:
            return "lacquer"          # 车顶
        if thinnest < 0.06 and size.z > 0.18 and abs(centre_x) > 0.5:
            return "lacquer_trim"     # 窗框竖条
        if centre_z < 0.80:
            return "wood"             # 底盘横梁
        if abs(centre_x) < 0.45 and centre_z < 1.22:
            return "velvet"           # 座椅、靠背、脚垫
        if thinnest < 0.06:
            return "lacquer_trim"     # 各类饰条
        return "lacquer"
    if parent in LEG_PARENTS:
        if "Knee" in parent:
            return "hoof" if centre_z < 0.28 else "horse"
        return "horse"
    if parent in HORSE_BODY_PARENTS:
        if parent == "Horse_Head" and max(size) < 0.09:
            return "eye"
        return "horse"
    if parent in ("Horse_Mane", "Horse_Tail", "Horse_Tail_2"):
        return "mane"
    if parent in ("Horse_Ear_L", "Horse_Ear_R"):
        return "horse"
    return "lacquer_trim"

def paint(objects):
    counts = {}
    for obj in objects:
        key = classify(obj)
        material = make_material(key)
        obj.data.materials.clear()
        obj.data.materials.append(material)
        counts[key] = counts.get(key, 0) + 1
    return counts


def add_tube(name, points, radius, material_key, parent=None):
    """把一串点连成一根细管——缰绳、装饰条都用它。"""
    curve = bpy.data.curves.new(name, type="CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = radius
    curve.bevel_resolution = 2
    spline = curve.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for index, point in enumerate(points):
        spline.points[index].co = (*point, 1.0)
    obj = bpy.data.objects.new(name, curve)
    bpy.context.scene.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.data.materials.append(make_material(material_key))
    return obj


def add_box(name, location, size, material_key, parent=None, rotation=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=(0, 0, 0))
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    obj.rotation_euler = rotation
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
        obj.location = location
    else:
        obj.location = location
    obj.data.materials.append(make_material(material_key))
    return obj


def add_torus(name, location, major, minor, material_key, parent=None, axis="Z"):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor,
                                     major_segments=20, minor_segments=6,
                                     location=(0, 0, 0))
    obj = bpy.context.active_object
    obj.name = name
    if axis == "X":
        obj.rotation_euler = (0, math.pi / 2, 0)
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.location = location
    obj.data.materials.append(make_material(material_key))
    return obj


def add_uv_sphere(name, location, radius, material_key, parent=None):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=14, ring_count=8, radius=radius,
                                         location=(0, 0, 0))
    obj = bpy.context.active_object
    obj.name = name
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.location = location
    obj.data.materials.append(make_material(material_key))
    return obj


def local_of(parent, world_point):
    """把世界坐标点换到某个 pivot 的本地系——装饰件都挂在 pivot 下，得这么换算。"""
    return parent.matrix_world.inverted() @ Vector(world_point)


def make_pivot(name, location, parent=None):
    """建一个纯 EMPTY pivot。

    USD 往返会**丢掉没有任何孩子的空节点**——上一版重建时 `Roof`、`Lantern_L`、
    `Lantern_R` 就是这么消失的，iOS 侧 `CarriageNode.allCases` 校验直接抛
    "马车资源缺少节点"，入场和跳舞一起变灰。所以这里建的每个 pivot 都必须
    真的挂上孩子（灯球、灯箍、车顶徽记）。
    """
    obj = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(obj)
    obj.empty_display_type = "PLAIN_AXES"
    obj.empty_display_size = 0.05
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.location = location
    return obj


def decorate(nodes):
    """补上缺的装饰件。全部挂在已有 pivot 下，保证"动起来还连着"。

    坐标都是先用 probe 量出来的世界坐标（见 docs §28），再换到父节点本地系：
    车身 x±0.583 / y −1.06…1.35 / z 0.74…1.86；马背 z≈1.25 在 y 1.28…2.35；
    马头 y 2.43…2.87；车辕 Cube_025/026 在 x±0.32、y 0.95…2.05、z≈0.64。
    """
    added = []

    body = nodes.get("Body")
    horse_body = nodes.get("Horse_Body")

    # 车轮：每只轮子加一圈铜环 + 一个轴头球。轮子是绕 X 轴转的，环也绕 X 摆。
    for key, wheel in nodes_items(nodes, WHEEL_PARENTS):
        lo, hi = world_bounds_of(wheel)
        radius = max(hi.z - lo.z, hi.y - lo.y) / 2
        centre = local_of(wheel, ((lo + hi) / 2))
        added.append(add_torus(f"{key}_GoldRim", centre + Vector((0.02, 0, 0)),
                               radius * 0.97, radius * 0.055, "brass",
                               parent=wheel, axis="X").name)
        added.append(add_uv_sphere(f"{key}_HubCap", centre + Vector((0.10, 0, 0)),
                                   radius * 0.17, "brass", parent=wheel).name)

    # 鞍毯：盖在马背上（z 1.26），前后各压一道铜边；挂 `Horse_Body` 下跟着起伏。
    if horse_body is not None:
        added.append(add_box("Horse_SaddleBlanket",
                             local_of(horse_body, (0.0, 1.80, 1.265)),
                             (0.52, 0.66, 0.045), "velvet", parent=horse_body).name)
        for tag, y in (("F", 1.55), ("R", 2.05)):
            added.append(add_box(f"Horse_SaddleTrim_{tag}",
                                 local_of(horse_body, (0.0, y, 1.27)),
                                 (0.56, 0.05, 0.032), "brass", parent=horse_body).name)
        # 鞍桥：马背正中一枚小铜扣，让鞍毯不只是一块布。
        added.append(add_box("Horse_SaddleBoss",
                             local_of(horse_body, (0.0, 1.80, 1.30)),
                             (0.10, 0.12, 0.05), "brass", parent=horse_body).name)

    # 缰绳：两股，从马嘴两侧（±0.10, 2.80, 1.36）沿车辕（±0.32, 1.0, 0.66）拉到车头。
    if body is not None:
        for side, sign in (("L", 1), ("R", -1)):
            points = [local_of(body, (sign * 0.10, 2.80, 1.36)),
                      local_of(body, (sign * 0.20, 2.30, 1.10)),
                      local_of(body, (sign * 0.30, 1.70, 0.82)),
                      local_of(body, (sign * 0.32, 1.10, 0.70))]
            add_tube(f"Rein_{side}", [tuple(v) for v in points], 0.012, "wood",
                     parent=body)
        # 灯：车头两侧各挂一盏，灯芯自发光，夜里能亮。
        # 每盏灯自带一个 `Lantern_L/R` pivot（iOS 侧按这个名字做呼吸缩放），
        # 灯球和灯箍都挂在 pivot 下，灯才会一起亮、一起鼓。
        for side, sign in (("L", 1), ("R", -1)):
            anchor = (sign * 0.60, 1.28, 1.14)
            pivot = make_pivot(f"Lantern_{side}", local_of(body, anchor), parent=body)
            added.append(pivot.name)
            added.append(add_uv_sphere(f"Lantern_{side}_Glow", Vector((0, 0, 0)),
                                       0.072, "lantern", parent=pivot).name)
            added.append(add_torus(f"Lantern_{side}_Hoop", Vector((0, 0, 0.09)),
                                   0.082, 0.010, "brass", parent=pivot).name)
        # 车顶：`Roof` pivot 挂在车身上，徽记挂在它下面，屋顶就永远"在"。
        roof = make_pivot("Roof", local_of(body, (0.0, 1.30, 1.92)), parent=body)
        added.append(roof.name)
        added.append(add_box("Coach_Crest", Vector((0, 0, 0)),
                             (0.10, 0.04, 0.13), "crystal", parent=roof,
                             rotation=(0, 0, math.pi / 8)).name)
    return added

def nodes_items(nodes, keys):
    for key in sorted(keys):
        obj = nodes.get(key)
        if obj is not None:
            yield key, obj


def world_bounds_of(obj):
    """pivot 本身是 EMPTY，没有顶点；用它所有网格孩子的世界包围盒。"""
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for child in obj.children_recursive:
        if child.type != "MESH":
            continue
        for v in child.data.vertices:
            p = child.matrix_world @ v.co
            lo = Vector((min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)))
            hi = Vector((max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)))
    if lo.x > hi.x:
        return Vector((0, 0, 0)), Vector((0.34, 0.34, 0.34))
    return lo, hi


def main():
    args = parse_args()
    usdz = os.path.abspath(args["usdz"])
    blend_out = os.path.abspath(args["blend"])
    report_path = os.path.abspath(args["report"])
    for path in (blend_out, report_path):
        os.makedirs(os.path.dirname(path), exist_ok=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=usdz)

    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    counts = paint(meshes)

    nodes = {o.name: o for o in bpy.data.objects if o.type == "EMPTY"}
    added = decorate(nodes)

    tris = sum(len(p.vertices) - 2 for o in bpy.data.objects
               if o.type == "MESH" for p in o.data.polygons)
    bpy.ops.wm.save_as_mainfile(filepath=blend_out)

    report = {
        "status": "passed",
        "source": os.path.basename(usdz),
        "blend": os.path.relpath(blend_out, PROJECT_ROOT).replace("\\", "/"),
        "mesh_materials": counts,
        "added_nodes": added,
        "added_count": len(added),
        "triangles": tris,
        "pivots": sorted(nodes.keys()),
    }
    with open(report_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, ensure_ascii=False, indent=2)
    print(json.dumps({k: report[k] for k in ("mesh_materials", "added_count", "triangles")},
                     ensure_ascii=False))


main()
