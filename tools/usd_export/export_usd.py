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
    (("export_shapekeys",), False),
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
    # MMD rigs ship hundreds of physics/helper bones. They never deform, and
    # sampling them every frame is what turns a 300 KB test rig into a 65 MB
    # asset, so big models should be exported deform-only.
    parser.add_argument("--only-deform-bones", action="store_true")
    # Blender's exporter samples every frame in the range, so the only real lever
    # on SkelAnimation size is the sample rate. --resample-fps 15 keeps the clip
    # duration identical while halving the number of stored samples.
    parser.add_argument("--resample-fps", type=float, default=None)
    # MMD morphs can be hundreds of blendshapes over a 75k-point mesh; that alone
    # outweighs the skeleton in a USDZ. AR MVP does not drive them, so they are
    # opt-in.
    parser.add_argument("--shape-keys", action="store_true")
    # Animation-only export: keeps the skeleton + SkelAnimation, drops every
    # mesh. Used for the Idle/Walk clips that ship beside the model file, since
    # Blender writes exactly one animation per object and RealityKit cannot
    # reliably tell a clip's name inside a multi-clip file.
    parser.add_argument("--animation-only", action="store_true")
    return parser, parser.parse_args(script_args)


def resample_action(armature, old_fps, new_fps, scene):
    """Retime baked keys so the clip keeps its duration at a lower fps."""
    ratio = new_fps / old_fps
    action = armature.animation_data.action if armature.animation_data else None
    if action is None:
        return 0
    moved = 0
    for fcurve in action.fcurves:
        for key in fcurve.keyframe_points:
            key.co.x = round(key.co.x * ratio)
            key.handle_left.x = round(key.handle_left.x * ratio)
            key.handle_right.x = round(key.handle_right.x * ratio)
        moved += len(fcurve.keyframe_points)
    scene.frame_start = max(1, int(round(scene.frame_start * ratio)))
    scene.frame_end = max(scene.frame_start + 1, int(round(scene.frame_end * ratio)))
    scene.render.fps = int(new_fps)
    return moved


def _replace_with_stub_mesh(meshes, arm):
    """Swap the character geometry for one 2-triangle skinned stub.

    Two hard requirements were measured the expensive way:

    * deleting every mesh makes Blender skip ``UsdSkelRoot``, and RealityKit then
      reports **zero** available animations;
    * keeping a mesh whose geometry was not exported (``export_meshes=False``)
      produces the same result — the SkelRoot is there but no skinned primitive
      exists, so no skeleton is instantiated.

    A stub that is really skinned to one deform bone satisfies both while costing
    a few KB instead of megabytes: the skeleton gets instantiated, the animation
    becomes playable, and nothing visible is drawn.
    """
    import bpy

    for obj in list(meshes):
        bpy.data.objects.remove(obj, do_unlink=True)

    bone_name = None
    for candidate in ("センター", "腰", "上半身"):
        if candidate in arm.data.bones:
            bone_name = candidate
            break
    if bone_name is None:
        deform = [b.name for b in arm.data.bones if b.use_deform]
        bone_name = deform[0] if deform else arm.data.bones[0].name

    mesh = bpy.data.meshes.new("PrincessAR_ClipStub")
    mesh.from_pydata([(0, 0, 0), (0.01, 0, 0), (0.01, 0, 0.01), (0, 0, 0.01)],
                     [], [(0, 1, 2, 3)])
    mesh.update()
    stub = bpy.data.objects.new("PrincessAR_ClipStub", mesh)
    for collection in arm.users_collection or [bpy.context.scene.collection]:
        collection.objects.link(stub)
    stub.vertex_groups.new(name=bone_name).add([0, 1, 2, 3], 1.0, "REPLACE")
    stub.parent = arm
    modifier = stub.modifiers.new("Armature", "ARMATURE")
    modifier.object = arm
    return stub.name, bone_name


def filtered_options(operator):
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

    if args.resample_fps and args.resample_fps != scene.render.fps:
        for arm in [o for o in bpy.data.objects if o.type == "ARMATURE"]:
            keys = resample_action(arm, scene.render.fps, args.resample_fps, scene)
            report.metric("resampled_keys", keys)
        report.metric("resample_to_fps", args.resample_fps)
        report.metric("resampled_frame_range", [scene.frame_start, scene.frame_end])
        report.metric("clip_seconds", round(
            (scene.frame_end - scene.frame_start + 1) / scene.render.fps, 3))

    meshes = mmd_env.mesh_objects()
    if args.animation_only:
        armatures_all = [o for o in bpy.data.objects if o.type == "ARMATURE"]
        report.check("animation_only_has_armature", bool(armatures_all),
                     severity="error")
        stub, stub_bone = _replace_with_stub_mesh(meshes, armatures_all[0])
        report.metric("animation_only_stub_mesh", stub)
        report.metric("animation_only_stub_bone", stub_bone)
        report.metric("animation_only_removed_meshes", len(meshes))
        meshes = mmd_env.mesh_objects()
    report.check("meshes_in_scene", len(meshes) > 0, {"count": len(meshes)},
                 severity="warning" if args.animation_only else "error")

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
    if args.only_deform_bones and "only_deform_bones" in applied:
        applied["only_deform_bones"] = True
    # animation-only still exports meshes: that stub is what makes Blender write
    # UsdSkelRoot and lets RealityKit instantiate the skeleton.
    if args.shape_keys and "export_shapekeys" in applied:
        applied["export_shapekeys"] = True
    if args.frame_step > 1:
        for name in ("export_frame_step", "export_animation_frame_step"):
            if name in available:
                applied[name] = args.frame_step
                break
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
