#!/usr/bin/env python3
"""P1.3 - Pre-flight analysis of a VMD motion (pure Python, no Blender).

Answers the questions that decide whether a motion can be baked onto a model:

  * which bones does the motion animate?
  * which of those exist on the target model (or on the MMD humanoid standard)?
  * how long is it, at 30 fps, and how many keyframes will be baked?
  * does it need the グルーブ (groove) bone / IK bones the model may not have?

The verdict is deliberately conservative: without a humanoid model whose bone
list covers the motion, the tool reports ``blocked`` instead of pretending the
bake was proven.
"""

from __future__ import annotations

import argparse
import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common import mmd_env  # noqa: E402
from common.reports import Report, write_json  # noqa: E402
from validation.mmdfile import read_pmx, read_vmd, summarize_pmx  # noqa: E402

GROOVE_BONES = {"グルーブ", "groove"}
IK_SUFFIX = "ＩＫ"


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Analyze a VMD motion against a model")
    parser.add_argument("--vmd", required=True)
    parser.add_argument("--pmx", default=None, help="target model (optional)")
    parser.add_argument("--report", default=None)
    parser.add_argument("--min-match", type=float, default=0.85)
    args = parser.parse_args(argv)

    report = Report("analyze_dance", inputs={"vmd": os.path.abspath(args.vmd),
                                            "pmx": os.path.abspath(args.pmx) if args.pmx else None})

    motion = read_vmd(args.vmd)
    report.metric("vmd", {
        "model_name": motion.model_name,
        "bone_tracks": len(motion.bone_tracks),
        "morph_tracks": len(motion.morph_tracks),
        "bone_keyframes": motion.total_bone_keyframes,
        "frame_range": list(motion.frame_range),
        "duration_s": motion.duration_seconds,
    })

    frame_start, frame_end = motion.frame_range
    frames = frame_end - frame_start + 1
    report.check("motion_non_empty", frames > 1, {"frames": frames}, severity="error")
    report.check("duration_plausible", 1.0 <= motion.duration_seconds <= 600.0,
                 {"duration_s": motion.duration_seconds}, severity="warn")

    bone_names = motion.bone_names
    humanoid_hits = [b for b in mmd_env.MMD_HUMANOID_BONES if b in bone_names]
    report.metric("humanoid_bones_animated", humanoid_hits)
    report.check("humanoid_core_animated", len(humanoid_hits) >= 10,
                 {"hits": len(humanoid_hits), "of": len(mmd_env.MMD_HUMANOID_BONES)},
                 severity="error")

    groove = [b for b in bone_names if b in GROOVE_BONES]
    ik_bones = [b for b in bone_names if b.endswith(IK_SUFFIX)]
    report.metric("groove_bones", groove)
    report.metric("ik_bones", ik_bones)
    report.note("Motion needs a グルーブ bone on the model; the CC0 package ships a "
                "manual explaining how to add one." if groove else "no groove bone used")

    if args.pmx:
        model = read_pmx(args.pmx)
        pmx_summary = summarize_pmx(model)
        report.metric("pmx", {k: pmx_summary[k] for k in
                              ("name", "bone_count", "vertex_count", "triangle_count")
                              if k in pmx_summary})
        model_bones = [b.name for b in model.bones]
        match = motion.match_rate(model_bones)
        report.metric("bone_match", match)
        report.check("bone_match_rate", match["match_rate"] >= args.min_match,
                     {"rate": match["match_rate"], "min": args.min_match}, severity="error")
        report.check("model_is_humanoid", len(
            [b for b in mmd_env.MMD_HUMANOID_BONES if b in model_bones]) >= 12,
            {"humanoid_bone_hits": os.path.basename(args.pmx)}, severity="error")
        verdict = "ready_for_bake" if match["match_rate"] >= args.min_match else "retarget_needed"
    else:
        report.note("No target model supplied: match rate cannot be proven, only the "
                    "motion's own bone inventory is reported.")
        verdict = "needs_humanoid_model"
        report.check("target_model_supplied", False,
                     {"reason": "no --pmx given"}, severity="warn")

    report.metric("verdict", verdict)
    report.metric("expected_bake_keys", motion.total_bone_keyframes)

    out = args.report or os.path.join(PROJECT_ROOT, "assets", "intermediate", "reports",
                                      f"dance_analysis_{os.path.splitext(os.path.basename(args.vmd))[0]}.json")
    data = report.finish(out)
    write_json(out, data)
    print(f"[analyze_dance] status={data['status']} verdict={verdict} "
          f"frames={frames} bones={len(bone_names)} report={os.path.relpath(out, PROJECT_ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
