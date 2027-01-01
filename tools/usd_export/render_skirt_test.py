"""
render_skirt_test.py — 裙摆骨的"看得见"的验证

纯数字（骨骼数 36、权重 13723 顶点）不能证明裙子真的会动。这个脚本渲三帧：
  A  rest            —— 原始姿态，看裙型基线
  B  leg             —— 只抬左腿，看裙面被顶着穿模的样子（问题现场）
  C  leg+skin        —— 同样抬腿，但给裙摆骨加上扇形外摆，看是否让开腿

用法：
  blender -b --factory-startup --python render_skirt_test.py -- <in.blend> <outdir>
"""

import math
import os
import sys
import traceback

import bpy
from mathutils import Vector

FRAME_PX = 640
SAMPLES = 16


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(a) < 2:
        raise SystemExit("usage: render_skirt_test.py -- <in.blend> <outdir>")
    return os.path.abspath(a[0]), os.path.abspath(a[1])


def clear_pose(arm):
    for pb in arm.pose.bones:
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (0.0, 0.0, 0.0)
        pb.location = (0.0, 0.0, 0.0)
        pb.scale = (1.0, 1.0, 1.0)


def raise_leg(arm):
    """抬左大腿——MMD 骨架里 '足_L' 就是左大腿。"""
    for name, ang in (("足_L", -42.0), ("ひざ_L", 55.0)):
        if name in arm.pose.bones:
            pb = arm.pose.bones[name]
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = (math.radians(ang), 0.0, 0.0)


def flare_skirt(arm, hips_z, power=1.0):
    """让裙摆骨按扇区朝外张开，段数越靠下摆得越多（模拟布料被腿顶开）。"""
    for pb in arm.pose.bones:
        n = pb.name
        if not n.startswith("Skirt_"):
            continue
        parts = n.split("_")
        if len(parts) < 3:
            continue
        try:
            seg = int(parts[2])
        except ValueError:
            continue
        world_head = arm.matrix_world @ pb.head
        ang = math.atan2(world_head.y, world_head.x)
        # 用方位角的 cos/sin 决定往哪边摆：正前方（+Y 或 -Y）的骨往前顶
        side = math.sin(ang)
        amp = math.radians(9.0) * seg * power
        pb.rotation_mode = "XYZ"
        pb.rotation_euler = (amp * max(0.15, abs(side)), 0.0, amp * 0.35 * (1.0 if math.cos(ang) >= 0 else -1.0))


def setup_render(outdir):
    scn = bpy.context.scene
    try:
        scn.render.engine = "BLENDER_EEVEE_NEXT"
    except TypeError:
        scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x = FRAME_PX
    scn.render.resolution_y = FRAME_PX
    scn.render.resolution_percentage = 100
    scn.render.image_settings.file_format = "PNG"
    try:
        scn.eevee.taa_render_samples = SAMPLES
    except AttributeError:
        pass

    world = bpy.data.worlds.new("SkirtTestWorld") if not bpy.data.worlds else bpy.data.worlds[0]
    scn.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0.055, 0.06, 0.075, 1.0)
        bg.inputs[1].default_value = 1.1

    def add_light(name, loc, energy, size=3.0):
        d = bpy.data.lights.new(name, type="AREA")
        d.energy = energy
        d.size = size
        o = bpy.data.objects.new(name, d)
        o.location = loc
        bpy.context.collection.objects.link(o)
        direction = Vector((0.0, 0.0, 0.80)) - Vector(loc)
        o.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
        return o

    add_light("KeyLight", (0.9, -1.6, 2.0), 260)
    add_light("FillLight", (-1.4, -1.1, 1.2), 110)
    add_light("RimLight", (0.2, 1.8, 1.6), 150)

    cam_data = bpy.data.cameras.new("SkirtCam")
    cam_data.lens = 62.0
    cam = bpy.data.objects.new("SkirtCam", cam_data)
    cam.location = (0.85, -1.75, 0.86)
    target = Vector((0.0, 0.0, 0.70))
    cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(cam)
    scn.camera = cam

    os.makedirs(outdir, exist_ok=True)
    return scn


def main():
    src, outdir = args()
    bpy.ops.wm.open_mainfile(filepath=src)

    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    arm = max(arms, key=lambda o: len(o.data.bones))
    hips_z = 0.963
    if "腰" in arm.data.bones:
        hips_z = (arm.matrix_world @ arm.data.bones["腰"].head_local).z

    scn = setup_render(outdir)
    shots = []

    def shoot(tag):
        path = os.path.join(outdir, f"{tag}.png")
        scn.render.filepath = path
        bpy.ops.render.render(write_still=True)
        shots.append(path)
        print("RENDERED", path)

    clear_pose(arm)
    bpy.context.view_layer.update()
    shoot("skirt-a-rest")

    clear_pose(arm)
    raise_leg(arm)
    bpy.context.view_layer.update()
    shoot("skirt-b-leg")

    clear_pose(arm)
    raise_leg(arm)
    flare_skirt(arm, hips_z)
    bpy.context.view_layer.update()
    shoot("skirt-c-leg-flare")

    print("=" * 60)
    for p in shots:
        print("OUT", p)
    print("=" * 60)


try:
    main()
except SystemExit:
    raise
except Exception:
    traceback.print_exc()
    sys.exit(1)
