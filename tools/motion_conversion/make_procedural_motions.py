"""Author the missing Idle / Walk clips procedurally.

Why procedural instead of downloading a VMD:

* The reference spec asks for Idle and Walk, but every VMD in the wild is
  fan-made and carries no usable licence. Baking one in would put an
  unlicensed motion on the release path.
* These two clips only need a few degrees of sway and a leg cycle, which is
  cheaper to author deterministically than to hunt for a licensed VMD and
  re-target it.

The script never touches the dance clip: it opens the coloured blend, detaches
the dance action, builds a brand new action from a closed-form pose function,
and saves a *copy* whose only animation is the new clip. One clip per blend,
because Blender's USD exporter writes exactly one animation per object, and
RealityKit's animation names are not reliable enough to pick a clip out of a
multi-clip file (measured: "global scene animation" / "default subtree
animation").

Poses are written in **armature space** (`armature_rot` / `armature_delta`)
because MMD bone local axes differ per bone; reasoning about "rotate the arm
about the character's left-right axis" is the only sane way to keep the left and
right sides symmetric.

Usage:
    blender --background --factory-startup --python tools/motion_conversion/make_procedural_motions.py -- \
        --blend assets/intermediate/princess/anastasia_palette.blend \
        --motion idle --out-blend assets/intermediate/princess/anastasia_idle.blend \
        --report assets/intermediate/reports/idle_motion.json
"""

from __future__ import annotations

import math
import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common import mmd_env  # noqa: E402
from common.reports import Report, parse_cli  # noqa: E402

FPS = 30

# Armature-space axes: the PMX faces -Y, +X is the character's left, +Z is up.
AXIS_X = (1.0, 0.0, 0.0)   # pitch: + rotates limbs backwards
AXIS_Y = (0.0, 1.0, 0.0)   # roll: lowers the left arm (+ angle), right arm (-)
AXIS_Z = (0.0, 0.0, 1.0)   # yaw

# MMD bone names as the PMX actually ships them (verified by dumping the rig).
CENTER = "センター"
WAIST = "腰"
UPPER = "上半身"
UPPER2 = "上半身2"
NECK = "首"
HEAD = "頭"
SHOULDER_L, SHOULDER_R = "肩.L", "肩.R"
ARM_L, ARM_R = "腕.L", "腕.R"
ELBOW_L, ELBOW_R = "ひじ.L", "ひじ.R"
FOOT_IK_L, FOOT_IK_R = "足ＩＫ.L", "足ＩＫ.R"

IDLE_DRIVEN = [CENTER, WAIST, UPPER, UPPER2, NECK, HEAD,
               SHOULDER_L, SHOULDER_R, ARM_L, ARM_R, ELBOW_L, ELBOW_R]
WALK_DRIVEN = [CENTER, WAIST, UPPER, NECK, HEAD, ARM_L, ARM_R, ELBOW_L, ELBOW_R,
               FOOT_IK_L, FOOT_IK_R]

IDLE_FRAMES = 61   # 2.0 s at 30 fps, last frame repeats the first
WALK_FRAMES = 31   # 1.0 s at 30 fps, one full left-right stride

# A T/A-pose is not a standing princess: arms must come down before anything
# else reads as "waiting for the user". Measured on the real rig: the rest arms
# sit ~33 deg below horizontal, 35 deg more brings the hands to the hips.
ARM_DOWN_DEG = 35.0
ARM_BACK_DEG = 6.0     # keeps the hands off the skirt
ELBOW_DEG = 10.0


def deg(value):
    return math.radians(value)


def rest_arms():
    """Base offsets shared by both clips: arms down, slight elbow bend."""
    return {
        ARM_L: ({}, [(AXIS_Y, deg(ARM_DOWN_DEG)), (AXIS_X, deg(ARM_BACK_DEG))]),
        ARM_R: ({}, [(AXIS_Y, deg(-ARM_DOWN_DEG)), (AXIS_X, deg(ARM_BACK_DEG))]),
        ELBOW_L: ({}, [(AXIS_X, deg(-ELBOW_DEG))]),
        ELBOW_R: ({}, [(AXIS_X, deg(-ELBOW_DEG))]),
    }


def pose_idle(t):
    """``t`` in [0, 1]. Returns {bone: (delta_dict, rotations_list)}."""
    breath = math.sin(2.0 * math.pi * t)          # one breath per loop
    sway = math.sin(2.0 * math.pi * t)            # slow weight shift
    nod = math.sin(2.0 * math.pi * t + 0.6)       # head lags the breath

    pose = rest_arms()
    pose[CENTER] = ({"loc": (0.0, 0.0, 0.004 * breath)}, [])
    pose[WAIST] = ({}, [(AXIS_Z, deg(1.4) * sway)])
    pose[UPPER] = ({}, [(AXIS_X, deg(-1.8) * breath)])
    pose[UPPER2] = ({}, [(AXIS_X, deg(-1.2) * breath)])
    pose[NECK] = ({}, [(AXIS_X, deg(1.4) * nod)])
    pose[HEAD] = ({}, [(AXIS_X, deg(1.6) * nod), (AXIS_Z, deg(1.2) * sway)])
    pose[SHOULDER_L] = ({}, [(AXIS_X, deg(-0.8) * breath)])
    pose[SHOULDER_R] = ({}, [(AXIS_X, deg(-0.8) * breath)])
    pose[ARM_L] = (pose[ARM_L][0], pose[ARM_L][1] + [(AXIS_Y, deg(1.8) * sway)])
    pose[ARM_R] = (pose[ARM_R][0], pose[ARM_R][1] + [(AXIS_Y, deg(-1.8) * sway)])
    pose[ELBOW_L] = (pose[ELBOW_L][0], pose[ELBOW_L][1] + [(AXIS_X, deg(1.2) * sway)])
    pose[ELBOW_R] = (pose[ELBOW_R][0], pose[ELBOW_R][1] + [(AXIS_X, deg(-1.2) * sway)])
    return pose


def pose_walk(t):
    """One stride per loop. Foot IK carries the legs through their constraints."""
    import bpy  # noqa: F401  (kept for symmetry with the other pose helpers)

    stride = math.sin(2.0 * math.pi * t)
    bob = math.sin(4.0 * math.pi * t)             # two bobs per stride

    swing = 0.11    # metres of armature-space foot travel
    lift = 0.030    # swinging foot lifts instead of skating
    pose = rest_arms()
    pose[CENTER] = ({"loc": (0.0, 0.0, 0.006 * bob)}, [])
    pose[WAIST] = ({}, [(AXIS_Z, deg(2.0) * stride)])
    pose[UPPER] = ({}, [(AXIS_Z, deg(-3.0) * stride), (AXIS_X, deg(-2.0))])
    pose[NECK] = ({}, [(AXIS_Z, deg(1.5) * stride)])
    pose[HEAD] = ({}, [(AXIS_Z, deg(1.2) * stride)])
    pose[ARM_L] = (pose[ARM_L][0], pose[ARM_L][1] + [(AXIS_X, deg(12.0) * stride)])
    pose[ARM_R] = (pose[ARM_R][0], pose[ARM_R][1] + [(AXIS_X, deg(-12.0) * stride)])
    pose[ELBOW_L] = (pose[ELBOW_L][0], pose[ELBOW_L][1] + [(AXIS_X, deg(-6.0) * max(0.0, stride))])
    pose[ELBOW_R] = (pose[ELBOW_R][0], pose[ELBOW_R][1] + [(AXIS_X, deg(-6.0) * max(0.0, -stride))])
    pose[FOOT_IK_L] = ({"loc": (0.0, swing * stride, lift * max(0.0, stride))}, [])
    pose[FOOT_IK_R] = ({"loc": (0.0, -swing * stride, lift * max(0.0, -stride))}, [])
    return pose


MOTIONS = {
    "idle": {"pose": pose_idle, "frames": IDLE_FRAMES,
             "driven": IDLE_DRIVEN, "action": "PrincessAR_Idle"},
    "walk": {"pose": pose_walk, "frames": WALK_FRAMES,
             "driven": WALK_DRIVEN, "action": "PrincessAR_Walk"},
}


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--blend", required=True)
    parser.add_argument("--motion", required=True, choices=sorted(MOTIONS))
    parser.add_argument("--out-blend", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--render-preview", default=None,
                        help="optional PNG path; renders the loop midpoint")
    return parser, parser.parse_args(script_args)


def compose(rotations):
    """Compose armature-space (axis, angle) pairs into one rotation matrix."""
    from mathutils import Matrix
    from mathutils import Vector

    total = Matrix.Identity(3)
    for axis, angle in rotations:
        total = Matrix.Rotation(angle, 3, Vector(axis)) @ total
    return total


def apply_bone(pb, delta, rotations):
    """Set a pose bone from an armature-space rotation list + offset."""
    basis = pb.bone.matrix_local.to_3x3()
    if rotations:
        world = compose(rotations)
        pb.rotation_quaternion = (basis.inverted() @ world @ basis).to_quaternion()
    else:
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
    offset = delta.get("loc", (0.0, 0.0, 0.0))
    if any(offset):
        from mathutils import Vector
        pb.location = basis.inverted() @ Vector(offset)
    else:
        pb.location = (0.0, 0.0, 0.0)


def clear_previous_action(arm):
    """Drop the dance action so the new clip is the file's only animation."""
    import bpy

    if arm.animation_data:
        arm.animation_data.action = None
        arm.animation_data_clear()
    removed = []
    for action in list(bpy.data.actions):
        if action.users == 0:
            removed.append(action.name)
            bpy.data.actions.remove(action)
    return removed


def reset_pose(arm):
    for pb in arm.pose.bones:
        pb.location = (0.0, 0.0, 0.0)
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)
        pb.rotation_mode = "QUATERNION"


def author(arm, spec, scene):
    """Key the pose function densely, one key per frame."""
    import bpy

    frames = spec["frames"]
    action = bpy.data.actions.new(spec["action"])
    action.use_fake_user = True
    arm.animation_data_create()
    bind = None
    if hasattr(action, "slots"):
        slot = action.slots[0] if len(action.slots) else \
            action.slots.new(id_type="OBJECT", name=spec["action"])
        arm.animation_data.action = action
        arm.animation_data.action_slot = slot
        bind = slot.name_display
    else:
        arm.animation_data.action = action

    driven = [name for name in spec["driven"] if name in arm.pose.bones]
    missing = [name for name in spec["driven"] if name not in arm.pose.bones]

    for frame in range(1, frames + 1):
        # both clips loop, so the last frame must land exactly on the first
        t = (frame - 1) / (frames - 1)
        pose = spec["pose"](t)
        scene.frame_set(frame)
        for name in driven:
            pb = arm.pose.bones[name]
            delta, rotations = pose.get(name, ({}, []))
            apply_bone(pb, delta, rotations)
            pb.keyframe_insert("rotation_quaternion", frame=frame, group=name)
            pb.keyframe_insert("location", frame=frame, group=name)
        bpy.context.view_layer.update()

    for fcurve in action.fcurves:
        for key in fcurve.keyframe_points:
            key.interpolation = "LINEAR"
        fcurve.update()
    return action, driven, missing, bind


def render_preview(scene, spec, path):
    """Render the loop midpoint from the front so the pose can be eyeballed."""
    import bpy

    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.render.resolution_x = 720
    scene.render.resolution_y = 960
    # Quarter loop = peak of the swing / breath, the frame worth eyeballing.
    scene.frame_set(1 + (spec["frames"] - 1) // 4)

    cam = bpy.data.cameras.new("preview_cam")
    cam_obj = bpy.data.objects.new("preview_cam", cam)
    scene.collection.objects.link(cam_obj)
    cam_obj.location = (0.0, -3.2, 1.0)
    cam_obj.rotation_euler = (math.radians(80), 0.0, 0.0)
    scene.camera = cam_obj

    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    return os.path.isfile(path)


def run(args):
    import bpy

    spec = MOTIONS[args.motion]
    report = Report(stage=f"procedural_{args.motion}",
                    inputs={"blend": os.path.abspath(args.blend),
                            "motion": args.motion},
                    tool_version="princessar-mmdbridge/1.0")
    report.check("blend_exists", os.path.isfile(args.blend), args.blend,
                 severity="error")
    if report.status == "failed":
        report.finish(args.report)
        raise SystemExit(2)

    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.blend))
    mmd_env.enable_mmd_tools()
    arm = mmd_env.primary_armature()
    report.check("armature_present", arm is not None, None, severity="error")
    if arm is None:
        report.finish(args.report)
        raise SystemExit(3)

    scene = bpy.context.scene
    scene.render.fps = FPS
    scene.render.fps_base = 1.0
    scene.frame_start = 1
    scene.frame_end = spec["frames"]

    cleared = clear_previous_action(arm)
    report.metric("actions_cleared", cleared)
    reset_pose(arm)
    bpy.context.view_layer.update()

    action, driven, missing, bind = author(arm, spec, scene)
    report.metric("action_name", action.name)
    report.metric("action_slot", bind)
    report.metric("driven_bones", driven)
    report.check("driven_bones_resolved", not missing, missing)
    report.metric("keyed_fcurves", len(action.fcurves))
    report.metric("frames", [1, spec["frames"]])
    report.metric("clip_seconds", round((spec["frames"] - 1) / FPS, 3))

    # Loop closure: the first and last frame must agree, otherwise the clip
    # visibly snaps when it repeats.
    scene.frame_set(1)
    bpy.context.view_layer.update()
    first = {name: arm.pose.bones[name].matrix.copy() for name in driven}
    scene.frame_set(spec["frames"])
    bpy.context.view_layer.update()
    worst = 0.0
    for name in driven:
        a, b = first[name], arm.pose.bones[name].matrix
        worst = max(worst, max(abs(a[r][c] - b[r][c]) for r in range(4) for c in range(4)))
    report.check("loop_closed", worst < 1e-3, {"max_matrix_delta": round(worst, 6)},
                 severity="error")

    # Sanity: the pose must actually leave the rest pose, otherwise we exported
    # an "empty" clip that reports success (the exact failure mode this project
    # has been bitten by before). Sample several frames: a subtle idle passes
    # through its neutral point mid-loop, so one frame is not enough.
    best = {"moving_bones": 0, "frame": None, "sample": []}
    for frame in (1, 1 + (spec["frames"] - 1) // 4, 1 + (spec["frames"] - 1) // 2,
                  1 + 3 * (spec["frames"] - 1) // 4, spec["frames"]):
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        moved = [pb.name for pb in arm.pose.bones
                 if pb.rotation_quaternion.angle > deg(0.5)
                 or pb.location.length > 1e-5]
        if len(moved) > best["moving_bones"]:
            best = {"moving_bones": len(moved), "frame": frame, "sample": moved[:10]}
    report.check("pose_differs_from_rest", best["moving_bones"] >= len(driven) // 2,
                 best, severity="error")

    if args.render_preview:
        ok = render_preview(scene, spec, os.path.abspath(args.render_preview))
        report.check("preview_rendered", ok, args.render_preview)
        report.artifact("preview", os.path.abspath(args.render_preview))

    os.makedirs(os.path.dirname(os.path.abspath(args.out_blend)), exist_ok=True)
    scene.frame_set(1)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args.out_blend))
    report.artifact("blend", os.path.abspath(args.out_blend))
    report.check("out_blend_exists", os.path.isfile(args.out_blend),
                 os.path.abspath(args.out_blend), severity="error")
    report.finish(args.report)
    print(f"[make_procedural_motions] motion={args.motion} status={report.status}")


if __name__ == "__main__":
    parser, args = parse_args()
    run(args)
