"""P1.4 - USD export + USDZ packaging with verifiable reporting.

Blender's USD exporter changed option names between 4.x and 5.x, so this script
never passes an option blindly: it introspects the operator's RNA and only
forwards properties that exist in the running build, recording exactly which
options were applied. That keeps the script reusable across Blender versions
instead of silently ignoring a flag that no longer exists.

Usage:
    blender --background --factory-startup --python tools/usd_export/export_usd.py -- \
        --blend baked.blend --out-usdz assets/export/princess_dance.usdz \
        --report report.json
"""

from __future__ import annotations

import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common import mmd_env  # noqa: E402
from common.reports import Report, parse_cli  # noqa: E402

# Desired export configuration expressed as *semantic* options with candidate
# RNA names. Blender renamed several of them between 4.x and 5.x (for example
# ``export_animations`` -> ``export_animation``, ``export_skels`` ->
# ``export_armatures``), so each entry lists the names to try in order.
OPTION_CANDIDATES = [
    (("export_animation", "export_animations"), True),
    (("export_armatures", "export_skels"), True),
    (("only_deform_bones",), False),
    (("export_materials",), True),
    (("export_uvmaps",), True),
    (("export_normals",), True),
    (("export_meshes",), True),
    (("triangulate_meshes",), True),
    (("export_textures_mode",), "NEW"),
    (("relative_paths",), True),
    (("export_custom_properties",), False),
    (("export_cameras",), False),
    (("export_lights",), False),
    (("convert_orientation",), True),
    (("export_global_up_selection",), "Y"),
    (("export_global_forward_selection",), "NEGATIVE_Z"),
    (("convert_scene_units",), "METERS"),
    (("merge_parent_xform",), False),
]


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--blend", required=True)
    parser.add_argument("--out-usdz", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--keep-usdc", action="store_true", default=True)
    parser.add_argument("--frame-step", type=int, default=1)
    return parser, parser.parse_args(script_args)


def filtered_options(operator):
    """Map semantic options onto the RNA names this Blender build exposes."""
    rna = operator.get_rna_type()
    available = {p.identifier for p in rna.properties if p.identifier != "rna_type"}
    applied, unresolved = {}, []
    for names, value in OPTION_CANDIDATES:
        for name in names:
            if name in available:
                applied[name] = value
                break
        else:
            unresolved.append(names[0])
    return applied, unresolved, sorted(available)


def run(args):
    import bpy

    report = Report(stage="usd_export",
                    inputs={"blend": os.path.abspath(args.blend),
                            "out_usdz": os.path.abspath(args.out_usdz)},
                    tool_version="princessar-mmdbridge/1.0")
    report.check("blend_exists", os.path.isfile(args.blend), args.blend, severity="error")
    if report.status == "failed":
        report.finish(args.report)
        raise SystemExit(2)

    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.blend))
    mmd_env.enable_mmd_tools()

    scene = bpy.context.scene
    scene.render.fps = 30
    report.metric("scene_fps", scene.render.fps)
    report.metric("frame_range", [scene.frame_start, scene.frame_end])

    meshes = mmd_env.mesh_objects()
    report.check("meshes_in_scene", len(meshes) > 0, {"count": len(meshes)},
                 severity="error")

    # Pre-flight: a layered action whose slot is not bound evaluates as the
    # rest pose, and the exporter then writes an empty SkelAnimation while
    # still reporting "exported". Catch it here instead of on device.
    armatures = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    report.metric("armature_count", len(armatures))
    for arm in armatures:
        ad = arm.animation_data
        action = ad.action if ad else None
        if action is None:
            continue
        slot = getattr(ad, "action_slot", None)
        report.metric("armature_action_slot", getattr(slot, "name", None))
        mid = scene.frame_start + (scene.frame_end - scene.frame_start) // 2
        moving = []
        for frame in (scene.frame_start, mid):
            scene.frame_set(frame)
            bpy.context.view_layer.update()
            moving.append(sum(1 for pb in arm.pose.bones
                              if pb.rotation_quaternion.angle > 1e-4
                              or pb.location.length > 1e-4))
        report.metric(f"poses_non_rest_at_frames", moving)
        report.check("armature_animation_evaluates", any(count > 0 for count in moving),
                     {"non_rest_bones": moving, "armature": arm.name}, severity="error")
    scene.frame_set(scene.frame_start)

    os.makedirs(os.path.dirname(os.path.abspath(args.out_usdz)), exist_ok=True)
    usdz_target = os.path.abspath(args.out_usdz)
    usdc_path = os.path.splitext(usdz_target)[0] + ".usdc"

    applied, unresolved, available = filtered_options(bpy.ops.wm.usd_export)
    report.metric("usd_export_options_applied", applied)
    report.metric("usd_export_options_unsupported", unresolved)
    if unresolved:
        report.note("semantic options not present in this Blender build: "
                    + ", ".join(unresolved))
    report.metric("usd_export_rna_properties_sample", available[:20])

    # Prefer Blender's own USDZ writer (it packages textures for us). If the
    # build cannot write .usdz directly, fall back to a crate layer that is
    # packaged with OpenUSD below.
    exported = True
    error = None
    used_direct_usdz = False
    try:
        bpy.ops.wm.usd_export(filepath=usdz_target, **applied)
        used_direct_usdz = os.path.isfile(usdz_target)
    except Exception as exc:  # noqa: BLE001
        exported = False
        error = repr(exc)
    report.metric("direct_usdz_export", used_direct_usdz)

    if not used_direct_usdz:
        try:
            bpy.ops.wm.usd_export(filepath=usdc_path, **applied)
            exported = os.path.isfile(usdc_path)
        except Exception as exc:  # noqa: BLE001
            exported = False
            error = repr(exc)
    report.check("usd_exported", exported, error, severity="error")
    if not exported:
        report.finish(args.report)
        raise SystemExit(3)

    if used_direct_usdz:
        report.artifact("usdz", usdz_target)
    else:
        report.check("usdc_written", os.path.isfile(usdc_path),
                     {"path": usdc_path,
                      "bytes": os.path.getsize(usdc_path) if os.path.isfile(usdc_path) else 0},
                     severity="error")
        report.artifact("usdc", usdc_path)

        # ---- package as USDZ ---------------------------------------------
        from pxr import Sdf, UsdUtils

        packaged = True
        package_error = None
        try:
            ok = UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(usdc_path), usdz_target)
            if not ok:
                packaged = False
                package_error = "CreateNewUsdzPackage returned False"
        except Exception as exc:  # noqa: BLE001
            packaged = False
            package_error = repr(exc)
        report.check("usdz_packaged", packaged, package_error, severity="error")
        if os.path.isfile(usdz_target):
            report.artifact("usdz", usdz_target)

    if os.path.isfile(usdz_target):
        with open(usdz_target, "rb") as fh:
            magic = fh.read(4)
        report.check("usdz_magic", magic == b"PK\x03\x04", {"magic": magic.hex()},
                     severity="error")
        report.metric("usdz_bytes", os.path.getsize(usdz_target))

    report.finish(args.report)
    print(f"[usd_export] status={report.status} report={args.report}")


if __name__ == "__main__":
    parser, args = parse_args()
    run(args)
