"""Render a front view of an imported (textured) asset so humans can sanity-check it.

Usage:
    blender --background --factory-startup --python tools/usd_export/render_preview.py -- \
        --blend x.blend --out-png preview.png --size 768
"""

from __future__ import annotations

import math
import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report, parse_cli  # noqa: E402


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--blend", required=True)
    parser.add_argument("--out-png", required=True)
    parser.add_argument("--size", type=int, default=768)
    parser.add_argument("--yaw-deg", type=float, default=0.0,
                        help="camera azimuth around Z; 40 gives a three-quarter view")
    parser.add_argument("--distance", type=float, default=2.6,
                        help="camera distance as a multiple of the bounding radius")
    parser.add_argument("--report", default=None)
    # 想只看脸/只看马车时用这两条把镜头框到局部：中心高度改为 target_z，
    # 外接半径改为 target_radius（米），其余构图逻辑不变。
    parser.add_argument("--target-z", type=float, default=None)
    parser.add_argument("--target-radius", type=float, default=None)
    return parser, parser.parse_args(script_args)


def run(args):
    import bpy
    from mathutils import Vector

    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.blend))
    scene = bpy.context.scene

    corners = []
    for obj in [o for o in bpy.data.objects if o.type == "MESH"]:
        for corner in obj.bound_box:
            corners.append(obj.matrix_world @ Vector(corner))
    low = Vector((min(c[i] for c in corners) for i in range(3)))
    high = Vector((max(c[i] for c in corners) for i in range(3)))
    center = (low + high) / 2
    radius = max((high - low).length / 2, 0.1)
    if args.target_z is not None:
        center.z = args.target_z
    if args.target_radius is not None:
        radius = args.target_radius

    camera_data = bpy.data.cameras.new("PreviewCam")
    camera = bpy.data.objects.new("PreviewCam", camera_data)
    scene.collection.objects.link(camera)
    import math
    yaw = math.radians(args.yaw_deg)
    offset = Vector((-math.sin(yaw) * radius * args.distance,
                     -math.cos(yaw) * radius * args.distance,
                     radius * 0.35))
    camera.location = center + offset  # 模型朝 -Y，yaw=0 是正面
    direction = center - camera.location
    camera.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    scene.camera = camera

    for name in ("EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"):
        if name in {item.identifier for item in
                    bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items}:
            scene.render.engine = name
            break
    scene.render.resolution_x = scene.render.resolution_y = args.size
    scene.render.filepath = os.path.abspath(args.out_png)
    scene.render.image_settings.file_format = "PNG"
    scene.world = bpy.data.worlds.new("PreviewWorld")
    scene.world.use_nodes = True
    # Blender 5.x 新建 world 不一定自带名为 "Background" 的节点（按名字取会 KeyError），
    # 所以按类型找；找不到就自己补一个。
    nodes = scene.world.node_tree.nodes
    background = next((n for n in nodes if n.type == "BACKGROUND"), None)
    if background is None:
        background = nodes.new("ShaderNodeBackground")
        output = next((n for n in nodes if n.type == "OUTPUT_WORLD"), None)
        if output is None:
            output = nodes.new("ShaderNodeOutputWorld")
        scene.world.node_tree.links.new(background.outputs[0], output.inputs["Surface"])
    background.inputs[0].default_value = (0.18, 0.19, 0.22, 1)

    key = bpy.data.objects.new("Key", bpy.data.lights.new("Key", type="AREA"))
    key.data.energy = 400
    key.location = center + Vector((radius * 1.6, -radius * 2.0, radius * 1.8))
    scene.collection.objects.link(key)
    fill = bpy.data.objects.new("Fill", bpy.data.lights.new("Fill", type="AREA"))
    fill.data.energy = 180
    fill.location = center + Vector((-radius * 1.8, -radius * 1.2, radius * 0.9))
    scene.collection.objects.link(fill)

    bpy.ops.render.render(write_still=True)
    print(f"[render_preview] wrote {args.out_png}")


if __name__ == "__main__":
    parser, args = parse_args()
    run(args)
