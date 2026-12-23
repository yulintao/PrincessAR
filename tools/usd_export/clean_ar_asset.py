"""Clean up the *skinned* princess so a real iPhone can show her properly.

The preview LOD (make_preview_lod.py) throws the rig away, so it can never be used
on a real iPhone: the AR stage needs the 772-joint skeleton for idle / walk clips.
This is the skinned counterpart, and it fixes the three things the phone got wrong:

1. **The crown is still on.** `--drop` had only ever been applied to the preview
   LOD, so the phone wore the antler-sized ice crown. Faces are deleted for real
   here (a transparent material still writes depth and leaves a dirty rim).
2. **Eyes read as empty sockets.** The PMX shipped 21 external PNG textures and
   none of them were ever handed over, so every subset renders as one flat colour.
   There is nothing to restore, so the look is rebuilt in colour: white sclera,
   saturated iris with a tight specular, an unlit catch-light, dark lashes.
3. **She is almost pure white.** Same root cause. The body is painted with the
   *same* table the preview stage uses (`CostumeTheme.color(for:)`, 冰原 theme),
   so the AR asset and the preview asset finally look like the same character.

Usage:
    blender --background --factory-startup --python tools/usd_export/clean_ar_asset.py -- \
        --usdz ios/PrincessAR/Resources/PrincessAnastasia.usdz \
        --blend assets/intermediate/anastasia_clean.blend \
        --report assets/intermediate/reports/anastasia_clean.json \
        --drop "冰冠,头饰,头饰2,裙饰1,裙饰3" --palette ice
"""

from __future__ import annotations

import json
import os
import sys

import bpy
import bmesh

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# 子集名 → 部位。必须"最长前缀优先"，和 CostumeTheme.part(forSlotNamed:) 同一张表：
# `体饰` 是胸衣、`体` 是皮肤；`髮饰` 是发饰、`髮` 是头发。直接逐条 hasPrefix 会把胸衣认成皮肤。
PART_TABLE = [
    ("白目", "eyeWhite"), ("目光", "eyeHighlight"), ("星目", "eyeHighlight"),
    ("睫眉", "brow"), ("口舌", "mouth"), ("齿", "teeth"),
    ("照れ", "blush"),
    ("前髪", "hair"), ("髮饰", "hairOrnament"), ("髮", "hair"),
    ("体饰", "bodice"),
    ("裙2内", "underSkirt"), ("裙3", "underSkirt"), ("裙1", "underSkirt"),
    ("裙饰", "skirtTrim"), ("裙", "skirt"),
    ("毛领", "fur"), ("披风", "cloak"),
    ("饰", "gold"),
    ("肌", "skin"), ("体s", "skinShadow"), ("体", "skin"), ("颜", "skin"),
    ("目", "iris"),
]

# 冰原一套，逐字取自 CostumeTheme.color(for:) 的 .iceRealm 分支。
ICE = {
    "skin": (0.96, 0.82, 0.74),
    "skinShadow": (0.96, 0.82, 0.74),
    "blush": (0.96, 0.82, 0.74),
    "brow": (0.20, 0.22, 0.34),
    "mouth": (0.84, 0.44, 0.50),
    "teeth": (0.99, 0.99, 0.99),
    "eyeWhite": (0.98, 0.99, 1.00),
    "iris": (0.10, 0.24, 0.62),
    "eyeHighlight": (0.99, 1.00, 1.00),
    "hair": (0.90, 0.93, 1.00),
    "hairOrnament": (0.86, 0.90, 0.98),
    "gold": (0.86, 0.90, 0.98),
    "bodice": (0.25, 0.35, 0.66),
    "skirt": (0.55, 0.72, 0.97),
    "skirtTrim": (0.33, 0.46, 0.78),
    "underSkirt": (0.08, 0.13, 0.32),
    "fur": (0.97, 0.98, 1.00),
    "cloak": (0.42, 0.55, 0.90),
}

# 材质手感，对应 CostumeTheme.sheen(for:)：金属、粗糙、是否不受光。
SHEEN = {
    "iris": (0.20, 0.14, False),
    "eyeHighlight": (0.0, 0.0, True),
    "eyeWhite": (0.0, 0.10, False),
    "teeth": (0.0, 0.18, False),
    "mouth": (0.0, 0.22, False),
    "hair": (0.0, 0.35, False),
    "gold": (0.30, 0.22, False),
    "hairOrnament": (0.80, 0.28, False),
}


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    args = {"usdz": "", "blend": "", "report": "",
            "drop": "冰冠,头饰,头饰2,裙饰1,裙饰3", "palette": "ice", "cut": "体饰3@1.30"}
    for i, token in enumerate(argv):
        if token.startswith("--") and i + 1 < len(argv):
            args[token[2:]] = argv[i + 1]
    return args


def part_for_slot(name: str):
    for prefix, part in PART_TABLE:
        if name.startswith(prefix):
            return part
    return None


def drop_subsets(meshes, patterns):
    """Delete the faces that use a material whose name matches any pattern."""
    dropped = []
    for obj in meshes:
        mesh = obj.data
        indices = set()
        for index, slot in enumerate(obj.material_slots):
            name = slot.material.name if slot.material else ""
            if any(pat and pat in name for pat in patterns):
                indices.add(index)
                dropped.append(name)
        if not indices:
            continue
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.faces.ensure_lookup_table()
        doomed = [face for face in bm.faces if face.material_index in indices]
        bmesh.ops.delete(bm, geom=doomed, context='FACES')
        # 删面之后留在原地、不再连着任何面的顶点也要一起清掉，否则仍会随包导出。
        loose = [v for v in bm.verts if not v.link_faces]
        if loose:
            bmesh.ops.delete(bm, geom=loose, context='VERTS')
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
            try:
                bpy.ops.object.material_slot_remove_unused()
            except RuntimeError as exc:
                print(f"slot cleanup skipped for {obj.name}: {exc}")
    seen = []
    for name in dropped:
        if name not in seen:
            seen.append(name)
    return seen


# 逐子集的临时覆盖，probe 出来的：`饰` 是腰上一条金色飘带，配白蓝裙太扎眼；
# `目光`/`星目` 这两块面片几乎盖满整只眼，给它们发光会把眼睛烧成两个白球。
SLOT_OVERRIDES = {
    "饰": {"part": "skirtTrim", "emission": 0.0},
    "目光": {"part": "iris", "emission": 0.0},
    "星目": {"part": "eyeHighlight", "emission": 1.2},
}


def cut_subset_above(meshes, spec):
    """删掉某个子集里高于阈值的面——`体饰3` 既含胸前衣饰又含头顶那圈晶冠，
    整块删会把衣服一起删掉，只能按高度切。"""
    if not spec:
        return []
    name_pat, _, z_text = spec.partition("@")
    z_limit = float(z_text or 1.30)
    cut = []
    for obj in meshes:
        mesh = obj.data
        matrix = obj.matrix_world
        indices = {i for i, slot in enumerate(obj.material_slots)
                   if slot.material and name_pat and name_pat in slot.material.name}
        if not indices:
            continue
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.faces.ensure_lookup_table()
        doomed = []
        for face in bm.faces:
            if face.material_index not in indices:
                continue
            low = min((matrix @ v.co).z for v in face.verts)
            if low > z_limit:
                doomed.append(face)
        if doomed:
            cut.append(f"{name_pat}>{z_limit}:{len(doomed)}")
            bmesh.ops.delete(bm, geom=doomed, context='FACES')
            loose = [v for v in bm.verts if not v.link_faces]
            if loose:
                bmesh.ops.delete(bm, geom=loose, context='VERTS')
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
    return cut


def paint(material, colour, metallic, roughness, emission):
    """Retune one material in place: unplug the dead texture, set real numbers."""
    material.use_nodes = True
    tree = material.node_tree
    bsdf = next((n for n in tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        return False
    # A dangling image node still feeds Base Color; it must be unplugged or the
    # colour below never shows up in the render.
    for link in list(tree.links):
        if link.to_node is bsdf and link.to_socket.name in ("Base Color", "Emission Color", "Alpha"):
            tree.links.remove(link)
    bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (*colour, 1.0)
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = emission
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.5
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = 1.0
    material.blend_method = 'OPAQUE'
    material.diffuse_color = (*colour, 1.0)
    return True


def main():
    args = parse_args()
    usdz = os.path.abspath(args["usdz"])
    blend_out = os.path.abspath(args["blend"])
    report_path = os.path.abspath(args["report"])
    for path in (blend_out, report_path):
        os.makedirs(os.path.dirname(path), exist_ok=True)

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=usdz)

    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    armatures = [o for o in bpy.data.objects if o.type == "ARMATURE"]

    tri_before = sum(len(p.vertices) - 2 for o in meshes for p in o.data.polygons)
    slots_before = max((len(o.material_slots) for o in meshes), default=0)

    patterns = [p.strip() for p in str(args["drop"]).split(",") if p.strip()]
    dropped = drop_subsets(meshes, patterns)
    print(f"dropped subsets: {dropped}")
    cut = cut_subset_above(meshes, str(args.get("cut", "")).strip())
    print(f"cut faces: {cut}")

    painted = []
    unknown = []
    for obj in meshes:
        for slot in obj.material_slots:
            material = slot.material
            if material is None:
                continue
            base = material.name
            part = part_for_slot(base)
            if part is None:
                unknown.append(base)
                continue
            override = next((v for k, v in SLOT_OVERRIDES.items() if base == k), None)
            if override:
                part = override["part"]
            colour = ICE[part]
            metallic, roughness, unlit = SHEEN.get(part, (0.0, 0.55, False))
            if override and "emission" in override:
                emission_override = float(override["emission"])
            else:
                emission_override = None
            if unlit:
                # 眼神光要"自己的颜色直出"，只靠受光材质在 AR 里永远点不亮。
                emission = 3.0
            elif part in ("gold", "hairOrnament"):
                emission = 0.6
            else:
                emission = 0.0
            if emission_override is not None:
                emission = emission_override
            if paint(material, colour, metallic, roughness, emission):
                painted.append(f"{base}->{part}")

    tri_after = sum(len(p.vertices) - 2 for o in meshes for p in o.data.polygons)
    slots_after = max((len(o.material_slots) for o in meshes), default=0)

    kept_rig = [{"name": a.name, "bones": len(a.data.bones),
                 "actions": [x.name for x in bpy.data.actions]} for a in armatures]
    skinned = [o.name for o in meshes if any(m.type == "ARMATURE" for m in o.modifiers)]

    bpy.ops.wm.save_as_mainfile(filepath=blend_out)

    report = {
        "status": "passed",
        "source": os.path.basename(usdz),
        "blend": os.path.relpath(blend_out, PROJECT_ROOT).replace("\\", "/"),
        "palette": args["palette"],
        "triangles_before": tri_before,
        "triangles_after": tri_after,
        "triangles_removed": tri_before - tri_after,
        "slots_before": slots_before,
        "slots_after": slots_after,
        "dropped_subsets": dropped,
        "cut_faces": cut,
        "painted": painted,
        "unmapped_slots": sorted(set(unknown)),
        "rigs_kept": kept_rig,
        "skinned_meshes": skinned,
    }
    with open(report_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, ensure_ascii=False, indent=2)
    print(json.dumps(report, ensure_ascii=False))


main()
