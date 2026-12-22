"""Paint the preview LOD with the iOS costume palette so it can be rendered locally.

Judge "is the costume still one flat blob?" on this machine instead of waiting
~25 minutes for a macOS runner and squinting at a phone screenshot. Recolours the
.blend using the same table the app uses, then hand it to render_preview.py.

Usage:
    blender --background --factory-startup --python tools/usd_export/apply_preview_palette.py -- \
        --blend assets/intermediate/preview_lod.blend \
        --out-blend assets/intermediate/preview_lod_costume.blend
"""

from __future__ import annotations

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bpy  # noqa: E402

from make_preview_palette import pick  # noqa: E402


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
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args["blend"]))

    touched = 0
    for material in bpy.data.materials:
        if not material.use_nodes or not material.node_tree:
            continue
        bsdf = next((n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf is None:
            continue
        colour, roughness = pick(material.name)
        bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
        bsdf.inputs["Roughness"].default_value = roughness
        touched += 1

    out_blend = os.path.abspath(args["out-blend"])
    os.makedirs(os.path.dirname(out_blend), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=out_blend)
    print(f"[costume] recoloured {touched} materials -> {out_blend}")


main()
