"""Give a texture-less PMX a coherent flat palette (Blender side).

The user-supplied Anastasia PMX arrived without its 21 texture files, and the
PMX materials are all plain white because the artwork lived entirely in those
textures. Recovering the original art is impossible, so this tool does the only
honest thing: it assigns a **project-authored flat colour per material**, using
the material names (which are intact) to keep the character readable — hair,
skin, dress, iris, brows, mouth, teeth each get their own tone.

It is explicitly *not* a rebuild of the artist's textures: no pattern, no
shading detail, no toon ramp. Output is a clean cel-coloured model, and the
palette lives in a JSON file so it can be tuned without touching code.

Materials whose PMX alpha is 0 (MMD's "hidden until a morph turns it on", e.g.
照れ/blush, 毛领2, 冰冠) are kept transparent instead of being painted over the
face.

Usage:
    blender --background --factory-startup --python tools/mmd_import/apply_flat_palette.py -- \
        --blend anastasia_dance.blend --out-blend anastasia_palette.blend \
        --palette tools/mmd_import/flat_palette.json --report report.json
"""

from __future__ import annotations

import json
import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common import mmd_env  # noqa: E402
from common.reports import Report, parse_cli  # noqa: E402

DEFAULT_PALETTE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "flat_palette.json")
DEFAULT_FALLBACK = "#E8E8F0"


def parse_args():
    parser, script_args = parse_cli()
    parser.add_argument("--blend", required=True)
    parser.add_argument("--out-blend", default=None)
    parser.add_argument("--palette", default=DEFAULT_PALETTE)
    parser.add_argument("--report", required=True)
    return parser, parser.parse_args(script_args)


def hex_to_rgba(value: str, alpha: float) -> tuple:
    value = value.lstrip("#")
    rgb = [int(value[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return (rgb[0], rgb[1], rgb[2], alpha)


def principled_of(material):
    if not material.use_nodes or not material.node_tree:
        return None
    for node in material.node_tree.nodes:
        if node.type == "BSDF_PRINCIPLED":
            return node
    return None


def rebuild_as_principled(material, rgba):
    """mmd_tools builds an ``mmd_shader`` node group, which USD export cannot
    translate into UsdPreviewSurface. Replace it with a plain Principled BSDF so
    the flat colour is what both Blender and RealityKit show."""
    material.use_nodes = True
    tree = material.node_tree
    tree.nodes.clear()
    out = tree.nodes.new("ShaderNodeOutputMaterial")
    out.location = (300, 0)
    bsdf = tree.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (0, 0)
    bsdf.inputs["Base Color"].default_value = rgba
    bsdf.inputs["Roughness"].default_value = 0.8
    if "Metallic" in bsdf.inputs:
        bsdf.inputs["Metallic"].default_value = 0.0
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = rgba[3]
    tree.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return bsdf


def run(args):
    import bpy

    report = Report(stage="flat_palette",
                    inputs={"blend": os.path.abspath(args.blend),
                            "palette": os.path.abspath(args.palette)},
                    tool_version="princessar-flatpalette/1.0")
    report.check("blend_exists", os.path.isfile(args.blend), args.blend, severity="error")
    report.check("palette_exists", os.path.isfile(args.palette), args.palette, severity="error")
    if report.status == "failed":
        report.finish(args.report)
        raise SystemExit(2)

    with open(args.palette, "r", encoding="utf-8") as fh:
        palette = json.load(fh)
    colors = palette.get("colors", {})
    fallback = palette.get("fallback", DEFAULT_FALLBACK)

    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.blend))
    mmd_env.enable_mmd_tools()

    painted, transparent, skipped = {}, [], []
    for material in bpy.data.materials:
        mmd = getattr(material, "mmd_material", None)
        base_alpha = 1.0
        if mmd is not None:
            base_alpha = float(getattr(mmd, "alpha", 1.0))
        # mmd_tools rigid-body debug materials are not part of the character.
        if material.name.startswith("mmd_tools_rigid"):
            skipped.append(material.name)
            continue

        hex_value = colors.get(material.name, fallback)
        rgba = hex_to_rgba(hex_value, base_alpha)
        rebuild_as_principled(material, rgba)

        material.use_backface_culling = False
        material.blend_method = "BLEND" if base_alpha < 1.0 else "OPAQUE"
        painted[material.name] = hex_value
        if base_alpha < 1.0:
            transparent.append({"material": material.name, "alpha": round(base_alpha, 3)})

    report.metric("materials_painted", len(painted))
    report.metric("materials_transparent", len(transparent))
    report.metric("materials_skipped", skipped)
    report.metric("palette_used", painted)
    report.check("something_painted", len(painted) > 0, {"painted": len(painted)},
                 severity="error")

    out = args.out_blend or args.blend
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(out))
    report.artifact("blend", out)
    report.finish(args.report)
    print(f"[flat_palette] status={report.status} report={args.report}")


if __name__ == "__main__":
    parser, args = parse_args()
    run(args)
