"""Print what a packaged .usdz really contains: meshes, primvars, materials.

Why: RealityKit paints magenta when it cannot resolve a material, and "which
primvar/material is actually inside the archive" is not something we can see
from Blender or from a PNG. This dumps the facts.

Usage:
    blender --background --factory-startup --python tools/usd_export/inspect_usd.py -- \
        --usdz ios/PrincessAR/Resources/PrincessAnastasiaPreview.usdz
"""

from __future__ import annotations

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
    stage = Usd.Stage.Open(args["usdz"])
    print(f"[inspect] default prim = {stage.GetDefaultPrim().GetPath()}")

    meshes = 0
    primvars = set()
    material_bindings = []
    for prim in stage.Traverse():
        if prim.IsA(UsdGeom.Mesh):
            meshes += 1
            mesh = UsdGeom.Mesh(prim)
            for attr in prim.GetAttributes():
                name = attr.GetName()
                if attr.GetTypeName() == "token[]" or "primvars" in name or name in ("displayColor", "normals", "points", "faceVertexCounts"):
                    primvars.add(name)
            binding, _ = UsdShade.MaterialBindingAPI(mesh).ComputeBoundMaterial()
            if meshes <= 3:
                print(f"[inspect] mesh {prim.GetPath()} -> material {binding.GetPath() if binding else None}")

    print(f"[inspect] mesh count = {meshes}")

    for prim in stage.Traverse():
        if not prim.IsA(UsdGeom.Mesh):
            continue
        mesh = UsdGeom.Mesh(prim)
        for name in ("displayColor", "displayOpacity"):
            primvar = UsdGeom.PrimvarsAPI(mesh).GetPrimvar(name)
            if not primvar or not primvar.HasValue():
                print(f"[inspect] {name}: absent")
                continue
            values = primvar.Get()
            size = len(values)
            if name == "displayColor":
                tally = {}
                for value in values:
                    key = tuple(round(float(channel), 3) for channel in value)
                    tally[key] = tally.get(key, 0) + 1
                top = sorted(tally.items(), key=lambda item: -item[1])[:5]
                print(f"[inspect] displayColor: {size} values, {len(tally)} distinct, top5={top}")
            else:
                print(f"[inspect] {name}: {size} values, min={min(values)} max={max(values)}")
        # which materials do the geometry subsets bind?
        for subset in UsdGeom.Subset.GetGeomSubsets(UsdGeom.Imageable(mesh)):
            binding, _ = UsdShade.MaterialBindingAPI(subset).ComputeBoundMaterial()
            print(f"[inspect] subset {subset.GetPath().name} -> {binding.GetPath() if binding else None}")

    print(f"[inspect] attribute names seen = {sorted(primvars)}")

    for prim in stage.Traverse():
        if prim.IsA(UsdShade.Material):
            material = UsdShade.Material(prim)
            surface = material.GetSurfaceOutput()
            shader = None
            if surface:
                source = surface.GetConnectedSource()
                if source:
                    shader = UsdShade.Shader(source[0])
            if shader:
                inputs = {i.GetBaseName(): i.Get() for i in shader.GetInputs()}
                diff = inputs.get("diffuseColor", inputs.get("baseColor"))
                print(f"[inspect] material {prim.GetPath()} shader inputs = {sorted(inputs)} diffuseColor={diff}")
            else:
                print(f"[inspect] material {prim.GetPath()} has no surface shader")
            break


main()
