"""Dump the per-subset material colour of a usdz, in subset order.

Why: at runtime RealityKit gives us `model.materials` and a bunch of mesh parts
but no names, and painting every part the same pearl is what made the costume
look monotonous. The subset order here matches the order the parts appear in,
so this becomes the palette the app paints each part with.

Usage:
    blender --background --factory-startup --python tools/usd_export/dump_palette.py -- \
        --usdz ios/PrincessAR/Resources/PrincessAnastasiaPreview.usdz \
        --out assets/intermediate/reports/preview_palette.json
"""

from __future__ import annotations

import json
import os
import sys

from pxr import Usd, UsdGeom, UsdShade


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    args = {}
    for i, token in enumerate(argv):
        if token.startswith("--") and i + 1 < len(argv):
            args[token[2:]] = argv[i + 1]
    return args


def main():
    args = parse_args()
    out_path = os.path.abspath(args["out"])
    os.makedirs(os.path.dirname(out_path), exist_ok=True)

    stage = Usd.Stage.Open(args["usdz"])
    mesh = None
    for prim in stage.Traverse():
        if prim.IsA(UsdGeom.Mesh):
            mesh = UsdGeom.Mesh(prim)
            break
    if mesh is None:
        raise SystemExit("no mesh in this usdz")

    entries = []
    for subset in UsdGeom.Subset.GetGeomSubsets(UsdGeom.Imageable(mesh)):
        binding, _ = UsdShade.MaterialBindingAPI(subset).ComputeBoundMaterial()
        colour = None
        if binding:
            material = UsdShade.Material(binding)
            surface = material.GetSurfaceOutput()
            source = surface.GetConnectedSource() if surface else None
            if source:
                shader = UsdShade.Shader(source[0])
                for key in ("diffuseColor", "baseColor"):
                    value = shader.GetInput(key).Get() if shader.GetInput(key) else None
                    if value is not None:
                        colour = [round(float(c), 4) for c in value]
                        break
        entries.append({
            "subset": subset.GetPath().name,
            "material": binding.GetPath().name if binding else None,
            "rgb": colour or [0.91, 0.9, 0.95],
        })

    payload = {"source": os.path.basename(args["usdz"]), "count": len(entries), "entries": entries}
    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=2)
    print(f"[palette] wrote {len(entries)} entries -> {out_path}")


main()
