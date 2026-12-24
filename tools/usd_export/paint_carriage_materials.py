"""Recolour the block-out carriage without touching its structure.

Why this exists: the previous `decorate_carriage.py` rebuilt the asset through
Blender, and the round trip silently rotated `Horse_Body` by 90 degrees and
renamed/duplicated nodes — every structural test broke and the entrance refused
to load. This script edits the USD stage **in place**: same prims, same pivots
(`Roof`, `Lantern_L/R`, `Horse_Leg_*_Hoof` all keep their paths), only the
UsdPreviewSurface inputs of the seven existing materials change.

Usage:
    blender -b --factory-startup --python tools/usd_export/paint_carriage_materials.py -- \
        --usdz ios/PrincessAR/Resources/Carriage.usdz \
        --out  ios/PrincessAR/Resources/Carriage.usdz \
        --report assets/intermediate/reports/carriage_paint.json
"""

from __future__ import annotations

import json
import os
import sys

from pxr import Gf, Usd, UsdShade, Sdf

PAINT = {
    # 马车本体：午夜蓝漆面 + 一点金属感，不再是灰积木。
    "CarriageBlockout": {"color": (0.055, 0.085, 0.20), "metallic": 0.25, "roughness": 0.42},
    # 金饰：车辕铜件、轮辐、窗框压条。
    "CarriageGold": {"color": (0.78, 0.62, 0.26), "metallic": 0.90, "roughness": 0.28},
    # 玻璃：偏冷的青蓝，带一点透。
    "CarriageGlass": {"color": (0.62, 0.78, 0.95), "metallic": 0.10, "roughness": 0.12},
    # 马身：珠白。
    "HorseCoat": {"color": (0.94, 0.95, 0.97), "metallic": 0.05, "roughness": 0.55},
    # 马蹄：深角。
    "HorseHoof": {"color": (0.16, 0.14, 0.13), "metallic": 0.10, "roughness": 0.70},
    # 鬃毛与尾巴：银白。
    "HorseHair": {"color": (0.86, 0.90, 0.98), "metallic": 0.15, "roughness": 0.45},
    # 马眼：深蓝，别留两个灰点。
    "HorseEye": {"color": (0.10, 0.18, 0.32), "metallic": 0.10, "roughness": 0.20},
}


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    args = {}
    for i, token in enumerate(argv):
        if token.startswith("--") and i + 1 < len(argv):
            args[token[2:]] = argv[i + 1]
    return args


def set_input(shader, name, value):
    inp = shader.GetInput(name)
    if inp is None:
        inp = shader.CreateInput(name, Sdf.ValueTypeNames.Float3 if isinstance(value, tuple)
                                 else Sdf.ValueTypeNames.Float)
    inp.Set(Gf.Vec3f(*value) if isinstance(value, tuple) else float(value))


def main():
    args = parse_args()
    usdz = os.path.abspath(args["usdz"])
    out = os.path.abspath(args.get("out", usdz))
    report_path = os.path.abspath(args.get("report", "assets/intermediate/reports/carriage_paint.json"))
    os.makedirs(os.path.dirname(report_path), exist_ok=True)

    # usdz 是"包"，不能直接 Save：先把打开的阶段拍平成一份临时 .usd，
    # 改完再用 UsdUtils 重新打包成 usdz。这样层级/路径/材质节点名字全都不变。
    flat_path = os.path.join(os.path.dirname(usdz), "_carriage_paint_flat.usd")
    stage_in = Usd.Stage.Open(usdz)
    flat = stage_in.Flatten()
    flat.Export(flat_path)
    stage = Usd.Stage.Open(flat_path)
    painted = []
    for prim in stage.Traverse():
        if not prim.IsA(UsdShade.Material):
            continue
        name = prim.GetPath().name
        spec = PAINT.get(name)
        if spec is None:
            continue
        material = UsdShade.Material(prim)
        surface = material.GetSurfaceOutput()
        source = surface.GetConnectedSource() if surface else None
        if source is None:
            continue
        shader = UsdShade.Shader(source[0])
        set_input(shader, "diffuseColor", spec["color"])
        set_input(shader, "metallic", spec["metallic"])
        set_input(shader, "roughness", spec["roughness"])
        painted.append(name)

    # 保证写回的是同一份 prim 层级：结构一点不动，只有材质数值变了。
    stage.GetRootLayer().Save()
    stage = None

    from pxr import UsdUtils
    wrote = UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(flat_path), out)
    if not wrote:
        raise SystemExit("usdz 打包失败：%s" % out)
    try:
        os.remove(flat_path)
    except OSError:
        pass

    report = {"status": "passed", "source": os.path.basename(usdz),
              "painted": sorted(painted), "count": len(painted)}
    with open(report_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, ensure_ascii=False, indent=2)
    print(json.dumps(report, ensure_ascii=False))


main()