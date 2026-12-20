"""Wrap an animation-only USDZ in a ``UsdSkelRoot`` so RealityKit will play it.

Measured problem: Blender exports an armature plus ``UsdSkelAnimation`` but no
``UsdSkelRoot`` when the package carries no *skinned* mesh. RealityKit then
instantiates no skeleton and reports **zero** available animations — the clip is
in the file and in the stage, yet playing it silently does nothing.

This tool re-types the armature's parent prim as ``SkelRoot`` and repackages the
layer, keeping geometry, skeleton and animation untouched.

Usage:
    blender --background --factory-startup --python tools/usd_export/add_skelroot.py -- \
        --usdz in.usdz --out-usdz out.usdz --report report.json
"""

from __future__ import annotations

import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report, parse_cli  # noqa: E402


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--usdz", required=True)
    parser.add_argument("--out-usdz", required=True)
    parser.add_argument("--report", required=True)
    return parser, parser.parse_args(script_args)


def run(args):
    from pxr import Sdf, Usd, UsdSkel, UsdUtils

    report = Report(stage="add_skelroot",
                    inputs={"usdz": os.path.abspath(args.usdz)},
                    tool_version="princessar-mmdbridge/1.0")
    report.check("usdz_exists", os.path.isfile(args.usdz), args.usdz, severity="error")
    if report.status == "failed":
        report.finish(args.report)
        raise SystemExit(2)

    # 1) Unpack the package into an editable crate layer.
    stage = Usd.Stage.Open(os.path.abspath(args.usdz))
    report.check("stage_opens", stage is not None, None, severity="error")
    if stage is None:
        report.finish(args.report)
        raise SystemExit(3)

    work_dir = os.path.dirname(os.path.abspath(args.out_usdz))
    os.makedirs(work_dir, exist_ok=True)
    usdc_path = os.path.join(work_dir, "_skelroot_work.usdc")
    stage.GetRootLayer().Export(usdc_path)
    report.check("layer_exported", os.path.isfile(usdc_path), usdc_path, severity="error")

    edit = Usd.Stage.Open(usdc_path)
    skeletons = [p for p in edit.Traverse() if p.IsA(UsdSkel.Skeleton)]
    report.metric("skeleton_count", len(skeletons))
    report.check("skeleton_present", len(skeletons) > 0, None, severity="error")

    # The SkelRoot must be an ancestor of every skeleton in it. In practice the
    # armature's own parent prim is the right place: retyping it is the minimal
    # change that does not move any transform in the hierarchy.
    retyped = []
    for prim in edit.Traverse():
        if prim.IsA(UsdSkel.Skeleton):
            continue
        children = [c for c in prim.GetChildren()]
        if any(c.IsA(UsdSkel.Skeleton) for c in children):
            prim.SetTypeName("SkelRoot")
            retyped.append(str(prim.GetPath()))
    report.metric("skelroots_created", retyped)

    roots = [p for p in edit.Traverse() if p.IsA(UsdSkel.Root)]
    report.check("skelroot_present", len(roots) > 0,
                 {"paths": [str(p.GetPath()) for p in roots]}, severity="error")

    # A SkelAnimation with no ``skel:animationSource`` link is invisible to
    # players; make sure the relationship survived the round trip.
    for skel in skeletons:
        rel = UsdSkel.Skeleton(skel).GetPrim().GetRelationship("skel:animationSource")
        targets = rel.GetTargets()
        if not targets:
            animations = [p for p in edit.Traverse() if p.IsA(UsdSkel.Animation)]
            if animations:
                rel.SetTargets([Sdf.Path(animations[0].GetPath())])
                report.metric("animation_source_relinked", str(animations[0].GetPath()))
        report.check("animation_source_linked", bool(rel.GetTargets()),
                     {"targets": [str(t) for t in rel.GetTargets()]}, severity="error")

    edit.GetRootLayer().Save()

    # 2) Repackage. Textures are absent in these clips (flat palette materials),
    #    so a plain crate + usdz packaging loses nothing.
    ok = UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(usdc_path),
                                       os.path.abspath(args.out_usdz))
    report.check("usdz_packaged", bool(ok), None, severity="error")
    report.artifact("usdz", os.path.abspath(args.out_usdz))
    if os.path.isfile(args.out_usdz):
        report.metric("out_usdz_bytes", os.path.getsize(args.out_usdz))
    os.remove(usdc_path)

    report.finish(args.report)
    print(f"[add_skelroot] status={report.status}")


if __name__ == "__main__":
    parser, args = parse_args()
    run(args)
