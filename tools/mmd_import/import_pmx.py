"""P1.2 - Automated PMX import + structural inspection (runs inside Blender).

Usage (PowerShell):
    blender --background --factory-startup --python tools/mmd_import/import_pmx.py -- \
        --pmx assets/source/princess/Balloon.pmx \
        --blend assets/intermediate/princess_base.blend \
        --report assets/intermediate/reports/pmx_import.json \
        --scale 0.08

What it validates (all of it is reported, none of it is assumed):
  * the file parses and imports without an exception,
  * an armature (skeleton) exists and how many bones it carries,
  * geometry is present and non-degenerate,
  * materials exist and every referenced texture file is reachable on disk,
  * the resulting bounding box gives a plausible real-world height,
  * the MMD-standard humanoid bones present in the model (drives VMD matching).
"""

from __future__ import annotations

import argparse
import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common import mmd_env  # noqa: E402
from common.reports import Report, parse_cli  # noqa: E402


def build_parser():
    parser, _ = parse_cli()
    parser.add_argument("--pmx", required=True)
    parser.add_argument("--blend", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--scale", type=float, default=0.08,
                        help="Blender units per MMD unit (0.08 => 1.6 m for a 20-unit model)")
    parser.add_argument("--clean-model", action="store_true", default=True)
    parser.add_argument("--no-clean", dest="clean_model", action="store_false")
    return parser


def main():
    run(build_parser().parse_args(parse_cli()[1]))


def inspect_textures(meshes):
    """Return texture records with a real on-disk existence check."""
    import bpy

    records, seen = [], set()
    for obj in meshes:
        for slot in obj.material_slots:
            mat = slot.material
            if mat is None:
                continue
            if mat.name in seen:
                continue
            seen.add(mat.name)
            images = []
            # Blender 4.x+ materials store textures in node trees.
            if mat.use_nodes and mat.node_tree:
                for node in mat.node_tree.nodes:
                    if node.type == "TEX_IMAGE" and node.image:
                        img = node.image
                        path = bpy.path.abspath(img.filepath) if img.filepath else None
                        images.append({
                            "image": img.name,
                            "filepath": img.filepath,
                            "absolute_path": path,
                            "exists": bool(path and os.path.isfile(path)),
                            "packed": bool(img.packed_file),
                        })
            records.append({"material": mat.name, "images": images})
    return records


def run(args):
    import bpy

    report = Report(
        stage="pmx_import",
        inputs={"pmx": os.path.abspath(args.pmx), "scale": args.scale},
        tool_version="princessar-mmdbridge/1.0",
    )

    if not os.path.isfile(args.pmx):
        report.check("pmx_file_exists", False, args.pmx)
        report.finish(args.report)
        raise SystemExit(2)
    report.check("pmx_file_exists", True, {"bytes": os.path.getsize(args.pmx)})

    # NOTE: factory-reset unregisters add-ons, so the scene must be reset
    # *before* MMD Tools is enabled.
    scene = mmd_env.reset_scene()
    scene.render.fps = 30
    mmd_info = mmd_env.enable_mmd_tools()
    report.metric("mmd_tools_version", mmd_info.get("version"))
    report.check("mmd_tools_enabled", mmd_info["enabled"], mmd_info)

    try:
        bpy.ops.mmd_tools.import_model(
            filepath=os.path.abspath(args.pmx),
            scale=args.scale,
            clean_model=args.clean_model,
            fix_ik_links=True,
            log_level="ERROR",
        )
        imported = True
        err = None
    except Exception as exc:  # noqa: BLE001
        imported = False
        err = repr(exc)
    report.check("pmx_imported", imported, err, severity="error")
    if not imported:
        report.finish(args.report)
        raise SystemExit(3)

    meshes = mmd_env.mesh_objects()
    armatures = mmd_env.find_armatures()
    arm = mmd_env.primary_armature()

    report.check("armature_present", arm is not None,
                 {"armature_count": len(armatures)}, severity="error")
    bones = mmd_env.bone_names(arm) if arm else []
    report.metric("bone_count", len(bones))
    report.metric("bones", bones)
    report.check("skeleton_non_empty", len(bones) > 0, {"bone_count": len(bones)}, severity="error")

    verts = sum(len(m.data.vertices) for m in meshes)
    tris = sum(len(p.vertices) - 2 for m in meshes for p in m.data.polygons)
    report.metric("mesh_object_count", len(meshes))
    report.metric("vertex_count", verts)
    report.metric("triangle_count", tris)
    report.check("geometry_present", verts > 0, {"vertices": verts}, severity="error")

    materials = []
    for m in meshes:
        for slot in m.material_slots:
            if slot.material and slot.material.name not in materials:
                materials.append(slot.material.name)
    report.metric("materials", materials)
    report.check("materials_present", len(materials) > 0, {"count": len(materials)}, severity="error")

    textures = inspect_textures(meshes)
    images = [img for mat in textures for img in mat["images"]]
    missing = [img for img in images if not img["exists"] and not img["packed"]]
    report.metric("textures", images)
    report.check(
        "textures_resolved",
        len(missing) == 0,
        {"total": len(images), "missing": [m["image"] for m in missing]},
        severity="warn",
    )

    bbox = mmd_env.world_bbox(meshes)
    report.metric("bbox_m", bbox)
    height = bbox["size"][2] if bbox else 0.0
    report.metric("height_m", height)
    # A humanoid princess is between 1.2 m and 2.0 m tall; accessories are tiny.
    report.check(
        "real_world_scale_plausible",
        1.2 <= height <= 2.0,
        {"height_m": height, "rule": "humanoid 1.2-2.0 m"},
        severity="warn",
    )

    humanoid_hits = [b for b in mmd_env.MMD_HUMANOID_BONES if b in bones]
    report.metric("mmd_humanoid_bone_hits", humanoid_hits)
    report.check(
        "mmd_humanoid_skeleton",
        len(humanoid_hits) >= 12,
        {"hits": len(humanoid_hits), "of": len(mmd_env.MMD_HUMANOID_BONES)},
        severity="warn",
    )

    shape_keys = [m.data.shape_keys.name for m in meshes if m.data.shape_keys]
    report.metric("shape_key_blocks", shape_keys)

    os.makedirs(os.path.dirname(os.path.abspath(args.blend)), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.blend))
    report.check("blend_saved", os.path.isfile(args.blend), args.blend, severity="error")
    report.artifact("blend", os.path.abspath(args.blend))

    report.finish(args.report)
    print(f"[pmx_import] status={report.status} report={args.report}")


if __name__ == "__main__":
    main()
