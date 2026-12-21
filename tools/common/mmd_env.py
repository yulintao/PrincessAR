"""Shared bootstrap for all Blender-side PrincessAR tooling.

Responsibilities
----------------
1. Resolve the project root and the project-local vendored Python packages
   (MMD Tools needs ``opencc`` which Blender's bundled Python does not ship).
2. Enable the MMD Tools add-on deterministically (independently of the user's
   add-on preferences) so the scripts are reproducible on CI and on a clean
   machine.
3. Provide small helpers shared by the PMX / VMD / USD scripts.

This module must only be imported inside Blender's Python (it imports ``bpy``).
"""

from __future__ import annotations

import os
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VENDOR_DIR = os.path.join(PROJECT_ROOT, "assets", "vendor", "blender_py313")

# MMD standard bone names used by every humanoid MMD model.  The VMD retarget
# check compares the motion bone names against these + the model's own bones.
#
# MMD has *two* naming conventions for side bones and both are "standard":
#   * Japanese prefix style:    左腕 / 右腕   (most Japanese models)
#   * dot-suffix style:         腕.L / 腕.R  (most English/translated models)
# A model using one convention must not be scored as "missing" the other, so
# both are listed here and ``humanoid_hits`` counts them together.
MMD_HUMANOID_BONES = [
    "センター", "上半身", "上半身2", "首", "頭",
    "左肩", "左腕", "左ひじ", "左手首",
    "右肩", "右腕", "右ひじ", "右手首",
    "下半身", "左足", "左ひざ", "左足首",
    "右足", "右ひざ", "右足首",
    # dot-suffix convention
    "肩.L", "腕.L", "ひじ.L", "手首.L",
    "肩.R", "腕.R", "ひじ.R", "手首.R",
    "足.L", "ひざ.L", "足首.L",
    "足.R", "ひざ.R", "足首.R",
]


MMD_HUMANOID_BONE_SLOTS = 20


def humanoid_hits(bones):
    """Standard humanoid bones present, collapsing the two naming conventions
    so a 腕.L model scores the same as a 左腕 model."""
    present = set(bones)
    found = {}
    for name in MMD_HUMANOID_BONES:
        if name in present:
            # Normalise 左腕 -> 腕.L so both spellings map to one slot.
            key = name
            if name.startswith("左"):
                key = name[1:] + ".L"
            elif name.startswith("右"):
                key = name[1:] + ".R"
            found.setdefault(key, name)
    return sorted(found.values())


def add_vendor_path():
    """Make the vendored wheels importable for Blender's bundled Python."""
    if os.path.isdir(VENDOR_DIR) and VENDOR_DIR not in sys.path:
        sys.path.insert(0, VENDOR_DIR)
    return VENDOR_DIR


def enable_mmd_tools(required=True):
    """Enable the mmd_tools add-on; return a dict describing the outcome."""
    import addon_utils

    add_vendor_path()
    info = {"enabled": False, "module_file": None, "version": None}
    # Blender 4.2+ 两种安装形态并存：旧式 legacy add-on（模块名 `mmd_tools`）
    # 和新式 extension（模块名 `bl_ext.blender_org.mmd_tools`）。只按前者启用会在
    # 只装了扩展的机器上直接 RuntimeError，所以两条都试。
    for module_name in ("mmd_tools", "bl_ext.blender_org.mmd_tools"):
        try:
            mod = addon_utils.enable(module_name, default_set=True)
            if mod is not None:
                info["enabled"] = True
                info["module"] = module_name
                info["module_file"] = getattr(mod, "__file__", None)
                info["version"] = _mmd_version(mod)
                break
        except Exception as exc:  # pragma: no cover - depends on local install
            info.setdefault("errors", []).append(f"{module_name}: {exc!r}")

    if required and not info["enabled"]:
        raise RuntimeError(
            "MMD Tools could not be enabled. Run scripts/setup_windows.ps1 first. "
            f"detail={info}"
        )
    return info


def _mmd_version(mod):
    """Read the MMD Tools version from the extension manifest or bl_info."""
    try:
        from mmd_tools import blender_manifest_toml as _  # noqa: F401
    except Exception:
        pass
    try:
        import re

        init_path = getattr(mod, "__file__", None)
        if init_path:
            manifest = os.path.join(os.path.dirname(init_path), "blender_manifest.toml")
            if os.path.exists(manifest):
                with open(manifest, "r", encoding="utf-8") as fh:
                    for line in fh:
                        if line.strip().startswith("version"):
                            return line.split("=", 1)[1].strip().strip('"')
    except Exception:
        pass
    bl_info = getattr(mod, "bl_info", None) or {}
    version = bl_info.get("version")
    return ".".join(str(v) for v in version) if version else None


def reset_scene():
    """Start from an empty, deterministic scene."""
    import bpy

    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 30
    scene.render.fps_base = 1.0
    # Broken by design in MMD, disabled here so baking is deterministic.
    return scene


def find_armatures():
    import bpy

    return [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]


def primary_armature():
    """Return the armature that looks like the imported MMD model."""
    import bpy

    arms = find_armatures()
    if not arms:
        return None
    # Prefer the one with an MMD Tools rig property.
    for arm in arms:
        if arm.mmd_type == "ROOT" or getattr(arm, "mmd_root_type", None):
            return arm
    return max(arms, key=lambda a: len(a.data.bones))


def bone_names(armature):
    return [b.name for b in armature.data.bones]


# ---------------------------------------------------------------------------
# Bone-name conventions
# ---------------------------------------------------------------------------
# MMD models name side bones either 左腕 (Japanese prefix) or 腕.L (dot suffix)
# and a given VMD uses exactly one of the two. Importing a motion onto a model
# that uses the other convention silently animates only the centre bones, so
# the mismatch must be bridged explicitly instead of being assumed away.

_SIDE_PREFIX = {"左": ".L", "右": ".R"}


def vmd_name_to_dot(name):
    """左腕 -> 腕.L (returns None when the name has no side prefix)."""
    for prefix, suffix in _SIDE_PREFIX.items():
        if name.startswith(prefix) and len(name) > 1:
            return name[1:] + suffix
    return None


def dot_name_to_vmd(name):
    """腕.L -> 左腕 (returns None when the name has no .L/.R suffix)."""
    for prefix, suffix in _SIDE_PREFIX.items():
        if name.endswith(suffix) and len(name) > len(suffix):
            return prefix + name[: -len(suffix)]
    return None


def plan_bone_aliases(motion_bones, model_bones):
    """Return {model_bone_name: motion_bone_name} for bones that differ only
    by naming convention. The *motion* is what gets renamed: MMD Tools binds
    meshes by bone name, so renaming the armature would detach the geometry."""
    model = set(model_bones)
    plan = {}
    for name in motion_bones:
        if name in model:
            continue
        candidate = vmd_name_to_dot(name)
        if candidate and candidate in model:
            plan.setdefault(candidate, name)
    return plan


def mesh_objects():
    import bpy

    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def world_bbox(objs):
    """Axis-aligned world-space bounding box of the given mesh objects."""
    from mathutils import Vector

    lo = Vector((float("inf"),) * 3)
    hi = Vector((float("-inf"),) * 3)
    found = False
    for obj in objs:
        for corner in obj.bound_box:
            w = obj.matrix_world @ Vector(corner)
            lo = Vector((min(lo.x, w.x), min(lo.y, w.y), min(lo.z, w.z)))
            hi = Vector((max(hi.x, w.x), max(hi.y, w.y), max(hi.z, w.z)))
            found = True
    if not found:
        return None
    return {"min": [round(v, 4) for v in lo], "max": [round(v, 4) for v in hi],
            "size": [round(v, 4) for v in (hi - lo)]}


def scene_units():
    import bpy

    unit = bpy.context.scene.unit_settings
    return {"system": unit.system, "scale_length": unit.scale_length}
