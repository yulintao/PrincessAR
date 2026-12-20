"""Import a glTF/GLB (or a static USDZ) into a .blend so the USD pipeline can eat it.

RealityKit cannot load ``.glb``; every非-Blender asset has to become a ``.blend``
first. This is the missing front door of the pipeline: it only *imports* and
reports what came in (meshes, triangles, materials, textures, armatures,
animations), plus an optional decimation step for assets that are far too heavy
to ship.

Usage:
    blender --background --factory-startup --python tools/usd_export/import_gltf.py -- \
        --input model.glb --out-blend assets/intermediate/reference/model.blend \
        --report assets/intermediate/reports/import_model.json [--decimate-triangles 12000]
"""

from __future__ import annotations

import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report, parse_cli  # noqa: E402


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--input", required=True)
    parser.add_argument("--out-blend", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--decimate-triangles", type=int, default=0,
                        help="non-zero: reduce the largest mesh to roughly this many triangles")
    return parser, parser.parse_args(script_args)


def scene_stats():
    import bpy
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    armatures = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    tris = 0
    verts = 0
    for obj in meshes:
        verts += len(obj.data.vertices)
        obj.data.calc_loop_triangles()
        tris += len(obj.data.loop_triangles)
    images = [im for im in bpy.data.images if im.source in {"FILE", "SEQUENCE", "MOVIE"}]
    return {
        "mesh_objects": len(meshes),
        "vertices": verts,
        "triangles": tris,
        "armatures": [a.name for a in armatures],
        "pose_bones": sum(len(a.pose.bones) for a in armatures),
        "actions": [a.name for a in bpy.data.actions],
        "materials": [m.name for m in bpy.data.materials],
        "images": [{"name": im.name, "size": list(im.size), "packed": bool(im.packed_file)}
                   for im in images],
        "has_uv": all(any(uv.name for uv in obj.data.uv_layers) for obj in meshes) if meshes else False,
    }


def run(args):
    import bpy

    report = Report(stage="import_gltf",
                    inputs={"input": os.path.abspath(args.input)},
                    tool_version="princessar-mmdbridge/1.0")
    exists = os.path.isfile(args.input)
    report.check("input_exists", exists, args.input, severity="error")
    if not exists:
        report.finish(args.report)
        raise SystemExit(2)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    extension = os.path.splitext(args.input)[1].lower()
    if extension in {".glb", ".gltf"}:
        bpy.ops.import_scene.gltf(filepath=os.path.abspath(args.input))
    elif extension in {".usdz", ".usd", ".usdc"}:
        # Blender 的 USD 导入算子叫 wm.usd_import（不是 stage_import_usd）。
        bpy.ops.wm.usd_import(filepath=os.path.abspath(args.input))
    elif extension == ".obj":
        bpy.ops.wm.obj_import(filepath=os.path.abspath(args.input))
    elif extension == ".stl":
        bpy.ops.wm.stl_import(filepath=os.path.abspath(args.input))
    else:
        report.check("supported_extension", False, extension, severity="error")
        report.finish(args.report)
        raise SystemExit(4)

    stats = scene_stats()
    report.metric("imported", stats)
    report.check("has_geometry", stats["mesh_objects"] > 0 and stats["triangles"] > 0,
                 severity="error")
    report.check("textures_unpacked_or_packed",
                 all(im["size"] and min(im["size"]) > 0 for im in stats["images"])
                 if stats["images"] else True,
                 {"images": stats["images"]}, severity="warn")

    if args.decimate_triangles > 0:
        bpy.context.view_layer.objects.active = None
        before = stats["triangles"]
        for obj in [o for o in bpy.data.objects if o.type == "MESH"]:
            obj.select_set(True)
        largest = max((o for o in bpy.data.objects if o.type == "MESH"),
                      key=lambda o: len(o.data.polygons), default=None)
        if largest is not None:
            bpy.context.view_layer.objects.active = largest
            modifier = largest.modifiers.new("Decimate", "DECIMATE")
            modifier.ratio = min(1.0, args.decimate_triangles / max(1, len(largest.data.polygons)))
            bpy.ops.object.modifier_apply(modifier=modifier.name)
        after = scene_stats()
        report.metric("decimate", {"triangles_before": before, "triangles_after": after["triangles"],
                                   "requested": args.decimate_triangles})
        report.metric("imported_after_decimate", after)

    os.makedirs(os.path.dirname(os.path.abspath(args.out_blend)), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.out_blend))
    report.check("blend_saved", os.path.isfile(args.out_blend), args.out_blend, severity="error")
    report.artifact("blend", os.path.abspath(args.out_blend))
    report.metric("blend_bytes", os.path.getsize(args.out_blend) if os.path.isfile(args.out_blend) else 0)
    report.finish(args.report)
    print(f"[import_gltf] status={report.status} tris={stats['triangles']}")


if __name__ == "__main__":
    parser, args = parse_args()
    run(args)
