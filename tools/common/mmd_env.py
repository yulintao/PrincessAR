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
MMD_HUMANOID_BONES = [
    "センター", "上半身", "上半身2", "首", "頭",
    "左肩", "左腕", "左ひじ", "左手首",
    "右肩", "右腕", "右ひじ", "右手首",
    "下半身", "左足", "左ひざ", "左足首",
    "右足", "右ひざ", "右足首",
]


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
    try:
        mod = addon_utils.enable("mmd_tools", default_set=True)
        if mod is not None:
            info["enabled"] = True
            info["module_file"] = getattr(mod, "__file__", None)
            info["version"] = _mmd_version(mod)
    except Exception as exc:  # pragma: no cover - depends on local install
        info["error"] = repr(exc)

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
