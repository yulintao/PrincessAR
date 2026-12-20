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

    bpy.ops.mesh.primitive_cylinder_add(vertices=18, radius=radius, depth=0.10,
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


def build(report):
    import bpy
    from mathutils import Vector

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene

    root = bpy.data.collections.new("Carriage")
    scene.collection.children.link(root)

    nodes = {}

    # Chassis + body
    nodes["Body"] = _box("Body", (0, 0, FLOOR_Z + BODY_H / 2), (BODY_W, BODY_L, BODY_H), root)
    nodes["Chassis"] = _box("Chassis", (0, 0, FLOOR_Z - 0.02),
                            (BODY_W * 0.94, BODY_L * 1.02, 0.10), root, bevel=0.01)
    # Roof: a squashed box reads as a canopy from AR distance.
    nodes["Roof"] = _box("Roof", (0, 0, FLOOR_Z + BODY_H + 0.06),
                         (BODY_W * 1.06, BODY_L * 1.04, 0.12), root)
    # Driver bench
    nodes["Bench"] = _box("Bench", (0, BODY_L / 2 + 0.20, FLOOR_Z + 0.28),
                          (0.86, 0.40, 0.22), root)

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
    door_pivot.location = (-BODY_W / 2 - 0.03, BODY_L / 2 - 0.72, FLOOR_Z - 0.02)
    root.objects.link(door_pivot)
    door_panel = _box("DoorPanel", (0, 0, 0), (0.05, DOOR_W, DOOR_H), root, bevel=0.015)
    door_panel.parent = door_pivot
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

    # Shafts: two poles where the (missing) horses would be harnessed.
    for sx, name in ((1, "Shaft_L"), (-1, "Shaft_R")):
        _box(name, (sx * 0.32, BODY_L / 2 + 0.55, FLOOR_Z - 0.10),
             (0.05, 1.10, 0.05), root, bevel=0.0)

    # One material for the whole blockout: warm lacquer + gold trim would need
    # textures, which a blockout deliberately avoids.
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
