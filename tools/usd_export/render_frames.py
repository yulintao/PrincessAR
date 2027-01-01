"""
render_frames.py — 按帧号渲一组验收图（可选正/侧/特写机位）

用法：
  blender -b --factory-startup --python render_frames.py -- <in.blend> <outdir> --frames 1,120,240 [--camera front|side|low] [--prefix tag]
"""

import math
import os
import sys
import traceback

import bpy
from mathutils import Vector

PX = 720
CAMS = {
    "front": ((0.85, -1.75, 0.86), (0.0, 0.0, 0.70), 62.0),
    "side": ((1.95, -0.55, 0.92), (0.0, 0.05, 0.72), 58.0),
    "low": ((0.55, -1.95, 0.42), (0.0, 0.0, 0.55), 55.0),
}


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if len(a) < 2:
        raise SystemExit("usage: render_frames.py -- <in.blend> <outdir> --frames 1,2,3 [--camera front] [--prefix x]")
    src, outdir = a[0], a[1]
    frames, cam, prefix = [1], "front", "f"
    i = 2
    while i < len(a):
        if a[i] == "--frames":
            frames = [int(x) for x in a[i + 1].split(",") if x.strip()]; i += 2
        elif a[i] == "--camera":
            cam = a[i + 1]; i += 2
        elif a[i] == "--prefix":
            prefix = a[i + 1]; i += 2
        else:
            i += 1
    return src, outdir, frames, cam, prefix


def setup(outdir, cam_key):
    scn = bpy.context.scene
    try:
        scn.render.engine = "BLENDER_EEVEE_NEXT"
    except TypeError:
        scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x = PX
    scn.render.resolution_y = PX
    scn.render.resolution_percentage = 100
    scn.render.image_settings.file_format = "PNG"
    try:
        scn.eevee.taa_render_samples = 16
    except AttributeError:
        pass

    world = bpy.data.worlds[0] if bpy.data.worlds else bpy.data.worlds.new("W")
    scn.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0.055, 0.06, 0.075, 1.0)
        bg.inputs[1].default_value = 1.1

    def light(name, loc, energy, size=3.0):
        d = bpy.data.lights.new(name, type="AREA")
        d.energy = energy
        d.size = size
        o = bpy.data.objects.new(name, d)
        o.location = loc
        bpy.context.collection.objects.link(o)
        o.rotation_euler = (Vector((0.0, 0.0, 0.80)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()

    light("KeyLight", (0.9, -1.6, 2.0), 260)
    light("FillLight", (-1.4, -1.1, 1.2), 110)
    light("RimLight", (0.2, 1.8, 1.6), 150)

    loc, tgt, lens = CAMS.get(cam_key, CAMS["front"])
    cd = bpy.data.cameras.new("Cam")
    cd.lens = lens
    cam_obj = bpy.data.objects.new("Cam", cd)
    cam_obj.location = loc
    cam_obj.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(cam_obj)
    scn.camera = cam_obj

    os.makedirs(outdir, exist_ok=True)
    return scn


def main():
    src, outdir, frames, cam_key, prefix = args()
    bpy.ops.wm.open_mainfile(filepath=src)
    scn = setup(outdir, cam_key)
    print("ACTION", bpy.context.scene.frame_current,
          [o for o in bpy.data.objects if o.type == "ARMATURE"][0].animation_data.action.name
          if [o for o in bpy.data.objects if o.type == "ARMATURE"] else "none")
    for f in frames:
        scn.frame_set(f)
        bpy.context.view_layer.update()
        path = os.path.join(outdir, f"{prefix}-{f:04d}.png")
        scn.render.filepath = path
        bpy.ops.render.render(write_still=True)
        print("RENDERED", path)


try:
    main()
except SystemExit:
    raise
except Exception:
    traceback.print_exc()
    sys.exit(1)
