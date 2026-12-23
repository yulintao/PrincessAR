"""Build a low-poly preview LOD for the princess.

Why: the full asset is 83k triangles over 772 joints; on the iOS Simulator RealityKit
takes >120 s to decode it, so the preview stage shows an empty floor for minutes.
The preview stage does not need skinning or the dance clip -- it needs a shape you
can recognise and rotate. So: import the USDZ, drop armatures/animations, decimate
every mesh, shrink textures, save a .blend, and let export_usd.py package it.

Usage:
    blender --background --factory-startup --python tools/usd_export/make_preview_lod.py -- \
        --usdz ios/PrincessAR/Resources/PrincessAnastasia.usdz \
        --blend assets/intermediate/preview_lod.blend \
        --report assets/intermediate/reports/preview_lod.json \
        --ratio 0.10 --texture 512
"""

from __future__ import annotations

import json
import os
import sys

import bpy
import bmesh

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))


def parse_args():
    argv = sys.argv
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    # 默认把骨架当前的姿势烘进网格（`--pose {}`）：源模型的 rest pose 是 T 字平举，
    # 一删骨架就退回晾衣架造型；骨架的 pose 恰好是双臂自然下垂/叉腰。
    # 传 `--pose none` 才是"要 rest pose"。
    args = {"ratio": 0.10, "texture": 512, "pose": "{}"}
    for i, token in enumerate(argv):
        if token.startswith("--") and i + 1 < len(argv):
            args[token[2:]] = argv[i + 1]
    args["ratio"] = float(args["ratio"])
    args["texture"] = int(args["texture"])
    if str(args["pose"]).strip().lower() in ("none", "rest", ""):
        args["pose"] = None
    return args


def average_colour(image: bpy.types.Image):
    """Average RGB of an image, ignoring fully transparent pixels."""
    try:
        width, height = image.size
        if not width or not height:
            return None
        pixels = list(image.pixels)
    except Exception as exc:  # packed file missing, unsupported format ...
        print(f"texture unreadable for {image.name}: {exc}")
        return None
    step = max(1, (width * height) // 4096)
    total = [0.0, 0.0, 0.0]
    weight = 0.0
    channels = image.channels or 4
    for pixel_index in range(0, width * height, step):
        base = pixel_index * channels
        alpha = pixels[base + 3] if channels >= 4 else 1.0
        if alpha <= 0.05:
            continue
        total[0] += pixels[base]
        total[1] += pixels[base + 1]
        total[2] += pixels[base + 2]
        weight += 1
    if weight == 0:
        return None
    return [min(1.0, max(0.0, value / weight)) for value in total]


def material_colour(material: bpy.types.Material):
    """A representative flat colour for a material: its texture average, else base colour."""
    texture_colour = None
    base_colour = None
    if material.use_nodes and material.node_tree:
        for node in material.node_tree.nodes:
            if node.type == "TEX_IMAGE" and node.image is not None and texture_colour is None:
                texture_colour = average_colour(node.image)
            elif node.type == "BSDF_PRINCIPLED" and base_colour is None:
                base_colour = list(node.inputs["Base Color"].default_value)[:3]
    colour = texture_colour or base_colour or list(material.diffuse_color)[:3]
    # Keep it visible: a fully black bake reads as "no model at all".
    if max(colour) < 0.05:
        return [0.22, 0.20, 0.28]
    return colour


def bake_flat_colours(meshes):
    """Replace every material with a texture-free Principled BSDF of the same average colour."""
    cache = {}
    for obj in meshes:
        mesh = obj.data
        for slot in obj.material_slots:
            material = slot.material
            if material is None:
                material = bpy.data.materials.new(name=f"{obj.name}-flat")
                material.use_nodes = True
                slot.material = material
            key = material.name
            if key not in cache:
                cache[key] = material_colour(material)
            colour = cache[key]

            flat = bpy.data.materials.new(name=f"{key}-flat")
            flat.use_nodes = True
            bsdf = flat.node_tree.nodes.get("Principled BSDF")
            bsdf.inputs["Base Color"].default_value = (*colour, 1.0)
            bsdf.inputs["Roughness"].default_value = 0.8
            bsdf.inputs["Metallic"].default_value = 0.0
            if "Specular IOR Level" in bsdf.inputs:
                bsdf.inputs["Specular IOR Level"].default_value = 0.2
            slot.material = flat

        # Vertex colours would multiply the base colour and bring the magenta back.
        for attribute in list(mesh.color_attributes):
            mesh.color_attributes.remove(attribute)

    for material in list(bpy.data.materials):
        if material.users == 0:
            bpy.data.materials.remove(material)
    for image in list(bpy.data.images):
        if image.users == 0:
            bpy.data.images.remove(image)
    return len(cache)


def bake_pose(meshes, armatures, pose_json):
    """把骨骼摆成一个自然姿势，再把形变烘进网格。

    为什么要这一步：源模型是 T/A-pose（双臂平举），直接拿来展示像晾衣架。
    低模又不像全精度资产那样保留 772 根骨头，运行时掰不动，所以只能在烘焙这一步
    把"手臂自然下垂"固化到顶点里。做法是按 `--pose` 给的欧拉角摆姿势，
    再 `modifier_apply` 掉 Armature 修改器——apply 会把当前姿势的形变写进网格。
    """
    if not pose_json:
        return {}
    try:
        rotations = json.loads(pose_json)
    except json.loads as exc:  # pragma: no cover - only a bad CLI argument
        raise SystemExit(f"--pose 不是合法 JSON: {exc}")
    applied = {}
    for arm in armatures:
        for bone_name, euler in rotations.items():
            bone = arm.pose.bones.get(bone_name)
            if bone is None:
                print(f"[pose] 缺骨骼 {bone_name}，跳过")
                continue
            bone.rotation_mode = "XYZ"
            bone.rotation_euler = tuple(float(v) * 3.14159265 / 180.0 for v in euler)
            applied[bone_name] = euler
        bpy.context.view_layer.update()
    for obj in meshes:
        for mod in list(obj.modifiers):
            if mod.type != "ARMATURE":
                continue
            with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
                try:
                    bpy.ops.object.modifier_apply(modifier=mod.name)
                except RuntimeError as exc:
                    print(f"[pose] {obj.name} 的形变没烘上: {exc}")
    print(f"[pose] applied {len(applied)} bones: {sorted(applied)}")
    return applied


def drop_subsets(meshes, patterns):
    """按材质名把整块子集删掉（比如头顶那圈没贴图就变成黑刺的头饰）。

    DCC 里删几何比在 App 里做"透明材质"更干净：透明材质仍然会写深度、
    仍然参与排序，仍旧会在亮背景上留下脏边；直接删面才真的看不见。
    """
    if not patterns:
        return []
    dropped = []
    for obj in meshes:
        mesh = obj.data
        indices = set()
        for index, slot in enumerate(obj.material_slots):
            name = slot.material.name if slot.material else ""
            base = name[:-len("-flat")] if name.endswith("-flat") else name
            if any(pat and pat in base for pat in patterns):
                indices.add(index)
                dropped.append(base)
        if not indices:
            continue
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.faces.ensure_lookup_table()
        doomed = [face for face in bm.faces if face.material_index in indices]
        bmesh.ops.delete(bm, geom=doomed, context='FACES')
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        # 删完面之后，空出来的材质槽要一起清掉，否则 usdc 里仍会多出空子集。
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

    tri_before = 0
    for obj in meshes:
        mesh = obj.data
        tri_before += sum(len(p.vertices) - 2 for p in mesh.polygons)

    posed = bake_pose(meshes, armatures, args.get("pose"))

    # Skinning is useless without a rig, and an Armature modifier blocks nothing here
    # but keeps the dependency alive; drop the modifiers first, then the rigs.
    for obj in meshes:
        for mod in list(obj.modifiers):
            obj.modifiers.remove(mod)
        # Un-parent while keeping the transform so the model stays in place.
        if obj.parent is not None and obj.parent.type == "ARMATURE":
            world = obj.matrix_world.copy()
            obj.parent = None
            obj.matrix_world = world

    for obj in armatures:
        bpy.data.objects.remove(obj, do_unlink=True)
    for action in list(bpy.data.actions):
        bpy.data.actions.remove(action)

    dropped = drop_subsets(meshes, [p for p in str(args.get("drop", "")).split(",") if p.strip()])
    print(f"dropped subsets: {dropped}")

    # Decimate: apply through an override because modifier_apply needs an active object.
    for obj in meshes:
        mod = obj.modifiers.new(name="PreviewDecimate", type="DECIMATE")
        mod.ratio = args["ratio"]
        with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
            try:
                bpy.ops.object.modifier_apply(modifier=mod.name)
            except RuntimeError as exc:  # e.g. multi-user mesh
                print(f"decimate skipped for {obj.name}: {exc}")
                obj.modifiers.remove(mod)

    for image in bpy.data.images:
        if image.size[0] > args["texture"] or image.size[1] > args["texture"]:
            image.scale(args["texture"], args["texture"])

    # Textures do not survive the usdz re-package (the archive ends up with a single
    # .usdc and no images), and RealityKit then paints everything magenta for
    # "missing texture". So bake the look down to flat colours: one Principled BSDF
    # per material, base colour = average of the material's texture (or its own
    # base colour when there is no texture). Result: a texture-free LOD that still
    # reads as the princess instead of a magenta silhouette.
    baked = bake_flat_colours(meshes)

    tri_after = 0
    for obj in meshes:
        tri_after += sum(len(p.vertices) - 2 for p in obj.data.polygons)

    bpy.ops.wm.save_as_mainfile(filepath=blend_out)

    report = {
        "status": "passed",
        "source": os.path.basename(usdz),
        "blend": os.path.relpath(blend_out, PROJECT_ROOT).replace("\\", "/"),
        "decimate_ratio": args["ratio"],
        "texture_max": args["texture"],
        "mesh_objects": len(meshes),
        "triangles_before": tri_before,
        "triangles_after": tri_after,
        "triangles_removed_ratio": round(1 - tri_after / tri_before, 4) if tri_before else 0,
        "materials_baked_flat": baked,
        "dropped_subsets": dropped,
        "posed_bones": posed,
    }
    with open(report_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, ensure_ascii=False, indent=2)
    print(json.dumps(report, ensure_ascii=False))


main()
