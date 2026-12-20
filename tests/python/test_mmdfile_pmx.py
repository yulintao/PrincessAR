"""Pure-Python PMX parser tests (real CC0 fixture, no Blender required)."""

import os
import sys

import pytest

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from validation.mmdfile import ParseError, read_pmx, summarize_pmx  # noqa: E402

BALLOON_PMX = os.path.join(PROJECT_ROOT, "assets", "source", "motions", "Helltaker_CC0",
                           "Balloon", "Balloon.pmx")


@pytest.fixture(scope="module")
def balloon():
    if not os.path.isfile(BALLOON_PMX):
        pytest.skip(f"fixture missing: {BALLOON_PMX}")
    return read_pmx(BALLOON_PMX)


def test_header_and_version(balloon):
    assert balloon.version >= 2.0
    assert balloon.encoding in (0, 1)
    # MMD Tools writes a 0x08 reserved byte after the text encoding field.
    assert balloon.reserved_byte == 0x08


def test_geometry_counts(balloon):
    assert balloon.vertex_count == 20
    assert balloon.triangle_count == 16
    assert len(balloon.bones) == 3


def test_bones_have_names(balloon):
    names = [b.name for b in balloon.bones]
    assert names, "bones must be parsed with names"
    assert all(name for name in names)


def test_materials_reference_textures(balloon):
    summary = summarize_pmx(balloon)
    assert summary["material_count"] >= 1
    assert summary["texture_count"] >= 1, "the model must reference at least one texture"
    resolved = summary["textures_resolved"]
    assert resolved, "texture resolution table must be populated"
    assert all(entry["exists"] for entry in resolved), summary["textures_missing"]
    assert summary["textures_missing"] == []


def test_summary_shape(balloon):
    summary = summarize_pmx(balloon)
    for key in ("name", "bone_count", "vertex_count", "triangle_count",
                "material_count", "texture_count", "textures_resolved", "morph_count"):
        assert key in summary


def test_rejects_non_pmx(tmp_path):
    bogus = tmp_path / "bogus.pmx"
    bogus.write_bytes(b"not a pmx file at all")
    with pytest.raises(ParseError):
        read_pmx(str(bogus))

