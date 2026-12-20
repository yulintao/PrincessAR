#!/usr/bin/env python3
"""P1.1 - One-command asset conversion pipeline (PMX -> VMD bake -> USDZ).

Runs the four Blender stages in order, refuses to continue when a stage reports
``failed``, and writes an aggregated report. This is the script CI and the
developer both call; the individual tools stay usable on their own.

    python scripts/convert_assets.py --pmx <file.pmx> --vmd <file.vmd> --name sample
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report, read_json, write_json  # noqa: E402

BLENDER_CANDIDATES = [
    r"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe",
    r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe",
    r"C:\Program Files\Blender Foundation\Blender 4.5\blender.exe",
    r"C:\Program Files\Blender Foundation\Blender 4.2\blender.exe",
]


def find_blender(explicit: str | None) -> str | None:
    for candidate in ([explicit] if explicit else []) + [
        os.environ.get("PRINCESSAR_BLENDER")] + BLENDER_CANDIDATES:
        if candidate and os.path.isfile(candidate):
            return candidate
    return None


def run_stage(report: Report, label: str, script: str, blender: str, stage_args: list[str]) -> dict:
    """Run one Blender stage and load its JSON report."""
    cmd = [blender, "--background", "--factory-startup", "--python",
           os.path.join(PROJECT_ROOT, script), "--"] + stage_args
    proc = subprocess.run(cmd, cwd=PROJECT_ROOT, capture_output=True, text=True,
                          encoding="utf-8", errors="replace")
    report_arg_index = stage_args.index("--report") + 1
    stage_report_path = stage_args[report_arg_index]
    ok = proc.returncode == 0 and os.path.isfile(stage_report_path)

    summary = {"stage": label, "returncode": proc.returncode, "command": cmd,
               "report": stage_report_path}
    if not ok:
        tail = "\n".join((proc.stdout or "").splitlines()[-8:] + (proc.stderr or "").splitlines()[-8:])
        summary.update({"ok": False, "output_tail": tail})
        report.check(f"{label}:completed", False, {"returncode": proc.returncode,
                                                   "tail": tail[-1200:]}, severity="error")
        return summary

    data = read_json(stage_report_path)
    summary.update({"ok": True, "status": data.get("status"),
                    "failed_checks": data.get("failed_checks", []),
                    "warning_checks": data.get("warning_checks", [])})
    report.check(f"{label}:status", data.get("status") != "failed",
                 {"status": data.get("status"),
                  "failed_checks": data.get("failed_checks", [])}, severity="error")
    report.metric(f"{label}_report", os.path.relpath(stage_report_path, PROJECT_ROOT))
    return summary


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="PrincessAR asset conversion pipeline")
    parser.add_argument("--pmx", required=True)
    parser.add_argument("--vmd", required=True)
    parser.add_argument("--name", required=True, help="sample id used in file names")
    parser.add_argument("--blender", default=None, help="path to blender.exe")
    parser.add_argument("--scale", type=float, default=0.08)
    parser.add_argument("--motion-scale", type=float, default=0.08)
    parser.add_argument("--out-dir", default=os.path.join(PROJECT_ROOT, "assets", "export"))
    parser.add_argument("--continue-on-failure", action="store_true")
    parser.add_argument("--expected-frames", type=int, default=0,
                        help="override the frame span taken from the VMD stage")
    parser.add_argument("--report", default=None)
    args = parser.parse_args(argv)

    out_dir = os.path.abspath(args.out_dir)
    report_dir = os.path.join(PROJECT_ROOT, "assets", "intermediate", "reports")
    sample_dir = os.path.join(PROJECT_ROOT, "assets", "intermediate", "samples")
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(sample_dir, exist_ok=True)

    report = Report("convert_assets", inputs={"pmx": os.path.abspath(args.pmx),
                                            "vmd": os.path.abspath(args.vmd),
                                            "name": args.name})
    blender = find_blender(args.blender)
    report.check("blender_found", blender is not None, {"path": blender}, severity="error")
    if not blender:
        data = report.finish(args.report or os.path.join(report_dir,
                                                        f"convert_{args.name}.json"))
        print(f"[convert_assets] status={data['status']} blender not found")
        return 3
    report.metric("blender", blender)

    base_blend = os.path.join(sample_dir, f"{args.name}_base.blend")
    baked_blend = os.path.join(sample_dir, f"{args.name}_baked.blend")
    usdz = os.path.join(out_dir, f"{args.name}.usdz")
    stages = []

    stages.append(run_stage(
        report, "pmx_import", "tools/mmd_import/import_pmx.py", blender,
        ["--pmx", os.path.abspath(args.pmx), "--blend", base_blend,
         "--report", os.path.join(report_dir, f"pmx_import_{args.name}.json"),
         "--scale", str(args.scale)]))
    if not stages[-1]["ok"] and not args.continue_on_failure:
        return finish(report, args, stages)

    stages.append(run_stage(
        report, "vmd_bake", "tools/motion_conversion/import_vmd.py", blender,
        ["--blend", base_blend, "--vmd", os.path.abspath(args.vmd),
         "--out-blend", baked_blend,
         "--report", os.path.join(report_dir, f"vmd_bake_{args.name}.json"),
         "--motion-scale", str(args.motion_scale)]))
    if not stages[-1]["ok"] and not args.continue_on_failure:
        return finish(report, args, stages)

    stages.append(run_stage(
        report, "usd_export", "tools/usd_export/export_usd.py", blender,
        ["--blend", baked_blend, "--out-usdz", usdz,
         "--report", os.path.join(report_dir, f"usd_export_{args.name}.json")]))
    if not stages[-1]["ok"] and not args.continue_on_failure:
        return finish(report, args, stages)

    expected = args.expected_frames
    if not expected:
        vmd_report = os.path.join(report_dir, f"vmd_bake_{args.name}.json")
        if os.path.isfile(vmd_report):
            data = read_json(vmd_report)
            expected = int((data.get("metrics", {}).get("source_action", {}) or {})
                           .get("frame_end", 0))
    stages.append(run_stage(
        report, "usd_validate", "tools/validation/validate_usd.py", blender,
        ["--usdz", usdz, "--report", os.path.join(report_dir, f"usd_validate_{args.name}.json"),
         "--expected-frames", str(expected)]))
    report.metric("expected_frames", expected)

    return finish(report, args, stages)


def finish(report: Report, args, stages) -> int:
    report.metric("stages", stages)
    out = args.report or os.path.join(PROJECT_ROOT, "assets", "intermediate", "reports",
                                      f"convert_{args.name}.json")
    data = report.finish(out)
    print(f"[convert_assets] status={data['status']} report={os.path.relpath(out, PROJECT_ROOT)}")
    for stage in stages:
        print(f"  {stage['stage']}: {'ok' if stage['ok'] else 'FAILED'} "
              f"status={stage.get('status', '-')}")
    return 0 if data["status"] in {"passed", "passed_with_warnings"} else 2


if __name__ == "__main__":
    raise SystemExit(main())
