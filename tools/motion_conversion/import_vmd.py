"""P1.3 - VMD import, bone-match analysis and deterministic baking.

This stage never *assumes* that a VMD matches a model. It measures the match
first (pure-Python parser, before touching Blender), then imports, then bakes
the pose to a per-frame action at a fixed frame rate.

Bake strategy
-------------
VMD stores sparse keys with bezier-ish interpolation that is not representable
in USD/RealityKit. Instead of relying on an operator that may or may not exist
in a given Blender build, this script resamples the evaluated pose bone
transforms frame by frame into a linear action:

    for each frame  ->  scene.frame_set(frame)
    for each bone   ->  read pose_bone.location / rotation_quaternion

The result is a single action with one key per frame per channel, which is the
representation RealityKit consumes after USD export. Quaternion sign flips are
corrected so no interpolation takes the long way round.

Usage:
    blender --background --factory-startup --python tools/motion_conversion/import_vmd.py -- \
        --blend base.blend --vmd motion.vmd --out-blend baked.blend \
        --report report.json --fps 30
"""

from __future__ import annotations

import argparse
import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common import mmd_env  # noqa: E402
from common.reports import Report, parse_cli  # noqa: E402
from validation import mmdfile  # noqa: E402


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--blend", required=True)
    parser.add_argument("--vmd", required=True)
    parser.add_argument("--out-blend", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--fps", type=int, default=30)
    parser.add_argument("--motion-scale", type=float, default=0.08,
                        help="must match the scale the model was imported with")
    parser.add_argument("--no-bake", dest="bake", action="store_false", default=True)
    parser.add_argument("--max-frames", type=int, default=3600)
    return parser, parser.parse_args(script_args)


def _has_slots(action):
    """Blender 4.4+ uses slotted (layered) actions; older builds do not."""
    return hasattr(action, "slots")


def bind_action_slot(obj, action):
    """Assign the action *and* bind its slot.

    In Blender 4.4+ an action lives on a slot, and assigning ``action`` alone
    leaves ``animation_data.action_slot`` unset: the pose then evaluates to the
    rest pose, the USD exporter writes an empty ``SkelAnimation`` and the whole
    export silently loses the animation. Binding the slot explicitly fixes it.
    """
    ad = obj.animation_data or obj.animation_data_create()
    ad.action = action
    if not _has_slots(action):
        return None
    try:
        if len(action.slots):
            ad.action_slot = action.slots[0]
            return action.slots[0].name_display
    except Exception:  # noqa: BLE001 - API differs across 4.x/5.x
        return None
    return None


def bake_pose_to_action(arm_obj, frame_start, frame_end, fps, action_name,
                        bone_names=None):
    """Resample the evaluated pose into a dense linear action.

    ``bone_names`` restricts the bake to the bones the motion actually drives.
    A full MMD character carries 800+ physics/helper bones (q_*, pj_*,
    _shadow_*); baking those would multiply the key count and the USD file size
    for no visible result. Un-keyed bones stay at their rest transform, which is
    exactly what they do in MMD too.
    """
    import bpy
    from mathutils import Quaternion

    scene = bpy.context.scene
    scene.render.fps = fps
    scene.render.fps_base = 1.0

    wanted = set(bone_names) if bone_names else None
    bones = [pb for pb in arm_obj.pose.bones if wanted is None or pb.name in wanted]
    previous_quat = {pb.name: None for pb in bones}
    samples = {pb.name: {"loc": [], "quat": []} for pb in bones}

    for frame in range(frame_start, frame_end + 1):
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        for pb in bones:
            loc = pb.location.copy()
            quat = pb.rotation_quaternion.copy()
            prev = previous_quat[pb.name]
            if prev is not None and prev.dot(quat) < 0.0:
                quat = Quaternion((-quat.w, -quat.x, -quat.y, -quat.z))
            previous_quat[pb.name] = quat
            samples[pb.name]["loc"].append((frame, loc))
            samples[pb.name]["quat"].append((frame, quat))

    action = bpy.data.actions.new(action_name)
    action.use_fake_user = True
    for bone_name, data in samples.items():
        path = f'pose.bones["{bone_name}"]'
        for index in range(3):
            curve = action.fcurves.new(data_path=path + ".location", index=index,
                                       action_group=bone_name)
            curve.keyframe_points.add(len(data["loc"]))
            for point, (frame, loc) in zip(curve.keyframe_points, data["loc"]):
                point.co = (frame, loc[index])
                point.interpolation = "LINEAR"
            curve.update()
        for index in range(4):
            curve = action.fcurves.new(data_path=path + ".rotation_quaternion",
                                       index=index, action_group=bone_name)
            curve.keyframe_points.add(len(data["quat"]))
            for point, (frame, quat) in zip(curve.keyframe_points, data["quat"]):
                point.co = (frame, quat[index])
                point.interpolation = "LINEAR"
            curve.update()
    return action, samples


def run(args):
    import bpy

    report = Report(stage="vmd_bake",
                    inputs={"blend": os.path.abspath(args.blend),
                            "vmd": os.path.abspath(args.vmd),
                            "fps": args.fps},
                    tool_version="princessar-mmdbridge/1.0")
    for key in ("blend", "vmd"):
        path = getattr(args, key)
        report.check(f"{key}_exists", os.path.isfile(path), path,
                     severity="error")
    if report.status == "failed":
        report.finish(args.report)
        raise SystemExit(2)

    # 1) Measure the match with the dependency-free parser first.
    motion = mmdfile.read_vmd(args.vmd)
    vmd_summary = mmdfile.summarize_vmd(motion)
    report.metric("vmd", vmd_summary)
    report.check("vmd_has_bone_tracks", len(motion.bone_tracks) > 0,
                 {"bone_tracks": len(motion.bone_tracks)}, severity="error")
    report.check("vmd_has_keyframes", motion.total_bone_keyframes > 0,
                 {"keyframes": motion.total_bone_keyframes}, severity="error")

    # 2) Open the prepared model and compare against the real armature.
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.blend))
    mmd_info = mmd_env.enable_mmd_tools()
    report.check("mmd_tools_enabled", mmd_info["enabled"], mmd_info)

    arm = mmd_env.primary_armature()
    report.check("armature_present", arm is not None, None, severity="error")
    if arm is None:
        report.finish(args.report)
        raise SystemExit(3)

    model_bones = mmd_env.bone_names(arm)

    # 2b) Bridge the 左腕 / 腕.L naming conventions.
    #     A model imported from PMX carries the *original* MMD bone names (often
    #     腕.L), while VMDs in the wild name the same bone 左腕. Importing with
    #     bone_mapper="PMX" matches by exact original name and then silently
    #     animates only the centre bones (8/52 on this model). "RENAMED_BONES"
    #     + rename_bones feeds the motion through MMD Tools' own 左腕 -> 腕.L
    #     conversion, i.e. the built-in equivalent of a retarget map.
    motion_bones = [track.name for track in motion.bone_tracks]
    alias_plan = mmd_env.plan_bone_aliases(motion_bones, model_bones)
    match = motion.match_rate(model_bones)
    effective = dict(match)
    effective["alias_bones"] = len(alias_plan)
    effective["matched_raw"] = match["matched"]
    effective["matched_effective"] = match["matched"] + len(alias_plan)
    effective["match_rate"] = round(effective["matched_effective"] / max(1, match["motion_bones"]), 4)
    report.metric("bone_match", effective)
    report.check("bone_match_rate", effective["match_rate"] >= 0.85, effective,
                 severity="error")
    if effective["missing"]:
        report.note("unmatched motion bones: " + ", ".join(effective["missing"][:40]))

    # 3) Import the motion onto the armature.
    scene = bpy.context.scene
    scene.render.fps = args.fps
    bpy.ops.object.mode_set(mode="OBJECT") if bpy.context.object and \
        bpy.context.object.mode != "OBJECT" else None
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm

    imported = True
    error = None
    try:
        bpy.ops.mmd_tools.import_vmd(
            filepath=os.path.abspath(args.vmd),
            scale=args.motion_scale,
            margin=1,
            bone_mapper="RENAMED_BONES",
            rename_bones=True,
            use_underscore=False,
            update_scene_settings=True,
        )
    except Exception as exc:  # noqa: BLE001
        imported = False
        error = repr(exc)
    report.check("vmd_imported", imported, error, severity="error")
    if not imported:
        report.finish(args.report)
        raise SystemExit(4)

    source_action = arm.animation_data.action if arm.animation_data else None
    report.check("action_created", source_action is not None,
                 {"action": source_action.name if source_action else None},
                 severity="error")
    if source_action is None:
        report.finish(args.report)
        raise SystemExit(5)

    # VMD frame 0 maps to Blender frame 1 + margin because Blender is 1-based.
    frame_start = int(min(k.co[0] for fc in source_action.fcurves
                          for k in fc.keyframe_points)) if source_action.fcurves else 1
    frame_end = int(max(k.co[0] for fc in source_action.fcurves
                        for k in fc.keyframe_points)) if source_action.fcurves else 1
    report.metric("source_action", {
        "name": source_action.name,
        "fcurves": len(source_action.fcurves),
        "frame_start": frame_start,
        "frame_end": frame_end,
        "frames": frame_end - frame_start + 1,
    })
    expected_frames = motion.frame_range[1] - motion.frame_range[0] + 1
    report.check(
        "frame_count_matches_vmd",
        abs((frame_end - frame_start + 1) - expected_frames) <= 2,
        {"blender_frames": frame_end - frame_start + 1,
         "vmd_frames": expected_frames},
        severity="warn",
    )
    if (frame_end - frame_start + 1) > args.max_frames:
        report.check("frame_count_within_budget", False,
                     {"frames": frame_end - frame_start + 1,
                      "budget": args.max_frames}, severity="error")
        report.finish(args.report)
        raise SystemExit(6)

    scene.frame_start = frame_start
    scene.frame_end = frame_end

    if not args.bake:
        report.note("baking skipped by --no-bake")
        report.check("pose_baked", False, "skipped", severity="warn")
    else:
        animated_bones = sorted({fc.data_path.split('"')[1]
                                 for fc in source_action.fcurves
                                 if fc.data_path.startswith('pose.bones["')})
        report.metric("bake_bone_count", len(animated_bones))
        baked, samples = bake_pose_to_action(
            arm, frame_start, frame_end, args.fps, "PrincessAR_Baked_" + source_action.name,
            bone_names=animated_bones)
        slot = bind_action_slot(arm, baked)
        report.metric("action_slot_bound", slot)
        report.check("action_slot_bound", bool(slot) or not _has_slots(baked),
                     {"slot": slot}, severity="error")
        expected_curves = len(samples) * 7
        report.metric("baked_action", {
            "name": baked.name,
            "fcurves": len(baked.fcurves),
            "expected_fcurves": expected_curves,
            "frames": frame_end - frame_start + 1,
            "keyframes": sum(len(fc.keyframe_points) for fc in baked.fcurves),
        })
        report.check("pose_baked", len(baked.fcurves) == expected_curves,
                     {"fcurves": len(baked.fcurves),
                      "expected": expected_curves}, severity="error")
        report.check("bones_animated", len(samples) > 0,
                     {"bones": len(samples)}, severity="error")

        # Verify the baked result still evaluates: sample a mid frame.
        scene.frame_set(frame_start + (frame_end - frame_start) // 2)
        bpy.context.view_layer.update()
        moved = [pb.name for pb in arm.pose.bones
                 if pb.rotation_quaternion.angle > 1e-4 or pb.location.length > 1e-4]
        report.metric("bones_moved_at_mid_frame", len(moved))
        report.check("animation_has_motion", len(moved) > 0,
                     {"bones_moved": len(moved)}, severity="error")

    scene.frame_set(frame_start)

    os.makedirs(os.path.dirname(os.path.abspath(args.out_blend)), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.out_blend))
    report.check("blend_saved", os.path.isfile(args.out_blend), args.out_blend,
                 severity="error")
    report.artifact("blend", os.path.abspath(args.out_blend))

    report.finish(args.report)
    print(f"[vmd_bake] status={report.status} report={args.report}")


if __name__ == "__main__":
    parser, args = parse_args()
    run(args)
