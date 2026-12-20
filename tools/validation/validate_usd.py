"""P1.5 - USD/USDZ structural validation with OpenUSD (pxr).

Existence of a ``.usdz`` file proves nothing. This validator opens the package
through the same OpenUSD runtime Apple's toolchain uses and checks:

  * the layer/package opens and has a default prim,
  * geometry exists (mesh prims, point counts),
  * a skeleton exists (UsdSkelSkeleton / SkelRoot) when one is expected,
  * animation exists: time samples on skeleton joints or skinned transforms,
  * materials exist and are bound,
  * the time range is non-empty and matches the expected frame count.

Run inside Blender's Python (it ships pxr):

    blender --background --factory-startup --python tools/validation/validate_usd.py -- \
        --usdz assets/export/sample.usdz --report report.json --expect-skeleton

It can also run under any Python that has the ``usd-core`` wheel installed.
"""

from __future__ import annotations

import argparse
import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report, parse_cli  # noqa: E402


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--usdz", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--expect-skeleton", action="store_true", default=True)
    parser.add_argument("--no-expect-skeleton", dest="expect_skeleton",
                        action="store_false")
    parser.add_argument("--min-triangles", type=int, default=1)
    parser.add_argument("--expected-frames", type=int, default=0)
    return parser, parser.parse_args(script_args)


def validate(path, expect_skeleton, min_triangles, expected_frames):
    from pxr import Usd, UsdGeom, UsdSkel, UsdShade

    report = Report(stage="usd_validate", inputs={"usdz": os.path.abspath(path)},
                    tool_version="princessar-usdvalidate/1.0")
    report.check("file_exists", os.path.isfile(path),
                 {"bytes": os.path.getsize(path) if os.path.isfile(path) else 0},
                 severity="error")
    if report.status == "failed":
        return report.finish()

    stage = Usd.Stage.Open(path)
    report.check("stage_opens", stage is not None, None, severity="error")
    if stage is None:
        return report.finish()

    default_prim = stage.GetDefaultPrim()
    report.check("default_prim", bool(default_prim),
                 {"default_prim": str(default_prim.GetPath()) if default_prim else None},
                 severity="error")

    mesh_prims = [p for p in stage.Traverse() if p.IsA(UsdGeom.Mesh)]
    total_points = 0
    total_tris = 0
    for prim in mesh_prims:
        mesh = UsdGeom.Mesh(prim)
        points = mesh.GetPointsAttr().Get() or []
        counts = mesh.GetFaceVertexCountsAttr().Get() or []
        total_points += len(points)
        total_tris += sum(max(0, c - 2) for c in counts)
    report.metric("mesh_prim_count", len(mesh_prims))
    report.metric("total_points", total_points)
    report.metric("total_triangles", total_tris)
    report.check("meshes_present", len(mesh_prims) > 0, {"count": len(mesh_prims)},
                 severity="error")
    report.check("triangles_above_minimum", total_tris >= min_triangles,
                 {"triangles": total_tris, "minimum": min_triangles}, severity="error")

    skeletons = [p for p in stage.Traverse() if p.IsA(UsdSkel.Skeleton)]
    skel_roots = [p for p in stage.Traverse() if p.IsA(UsdSkel.Root)]
    joint_counts = []
    for prim in skeletons:
        joints = UsdSkel.Skeleton(prim).GetJointsAttr().Get() or []
        joint_counts.append(len(joints))
    report.metric("skeleton_count", len(skeletons))
    report.metric("skel_root_count", len(skel_roots))
    report.metric("joint_counts", joint_counts)
    if expect_skeleton:
        report.check("skeleton_present", len(skeletons) > 0,
                     {"skeleton_count": len(skeletons)}, severity="error")
        report.check("skeleton_has_joints", any(c > 0 for c in joint_counts),
                     {"joint_counts": joint_counts}, severity="error")

    # ---- animation -------------------------------------------------------
    start = stage.GetStartTimeCode()
    end = stage.GetEndTimeCode()
    time_samples = 0
    skel_samples = 0
    skel_joint_samples = 0
    animated_attrs = []
    for prim in stage.Traverse():
        is_skel_anim = prim.IsA(UsdSkel.Animation)
        for attr in prim.GetAttributes():
            if attr.GetNumTimeSamples() > 0:
                time_samples += attr.GetNumTimeSamples()
                if is_skel_anim:
                    skel_samples += attr.GetNumTimeSamples()
                    if attr.GetName() in ("rotations", "translations", "scales", "joints"):
                        skel_joint_samples += attr.GetNumTimeSamples()
                if len(animated_attrs) < 12:
                    animated_attrs.append(f"{attr.GetPath()} ({attr.GetNumTimeSamples()} samples)")
    report.metric("stage_start_frame", start)
    report.metric("stage_end_frame", end)
    report.metric("animated_attribute_count", len(animated_attrs))
    report.metric("sampled_time_count", time_samples)
    report.metric("skeleton_animation_samples", skel_samples)
    report.metric("skeleton_joint_samples", skel_joint_samples)
    report.metric("animated_attribute_samples", animated_attrs)
    report.check("stage_has_time_range", end is not None and start is not None and end >= start,
                 {"start": start, "end": end}, severity="error")
    report.check("animation_present", time_samples > 0,
                 {"time_samples": time_samples}, severity="error")
    # A blend-shape (morph) track alone is NOT skeletal animation: a dancing
    # princess needs animated joint rotations/translations. Check those
    # explicitly, otherwise an empty SkelAnimation passes silently.
    report.check("skeleton_joint_animation_present", skel_joint_samples > 0,
                 {"joint_samples": skel_joint_samples, "skel_samples": skel_samples,
                  "hint": "empty SkelAnimation => action slot unbound or animation "
                          "not exported"}, severity="error")
    if expected_frames:
        span = (end - start + 1) if (end is not None and start is not None) else 0
        report.check("frame_span_matches", abs(span - expected_frames) <= 2,
                     {"usd_frames": span, "expected": expected_frames}, severity="warn")

    # ---- materials -------------------------------------------------------
    materials = [p for p in stage.Traverse() if p.IsA(UsdShade.Material)]
    bound = 0
    for prim in mesh_prims:
        rel = UsdShade.MaterialBindingAPI(prim).GetDirectBindingRel()
        if rel and rel.GetTargets():
            bound += 1
    report.metric("material_count", len(materials))
    report.metric("meshes_with_bound_material", bound)
    report.check("materials_present", len(materials) > 0,
                 {"count": len(materials)}, severity="warn")
    report.check("materials_bound", bound > 0,
                 {"meshes": len(mesh_prims), "bound": bound}, severity="warn")

    report.note("structural validation only; RealityKit on-device playback "
                "remains the final acceptance criterion")
    return report.finish()


def run(args):
    report_path = args.report
    try:
        report = validate(args.usdz, args.expect_skeleton, args.min_triangles,
                         args.expected_frames)
    except Exception as exc:  # noqa: BLE001
        fallback = Report(stage="usd_validate", inputs={"usdz": args.usdz})
        fallback.check("validator_ran", False, repr(exc), severity="error")
        fallback.finish(report_path)
        raise
    from common.reports import write_json

    write_json(report_path, report)
    print(f"[usd_validate] status={report['status']} report={report_path}")


if __name__ == "__main__":
    parser, args = parse_args()
    run(args)
