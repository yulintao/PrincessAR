"""Pure-Python VMD parser tests plus bone-mapping sanity checks."""

import os
import sys

import pytest

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common import mmd_env  # noqa: E402
from validation.mmdfile import ParseError, read_pmx, read_vmd, summarize_vmd  # noqa: E402

MOTIONS = os.path.join(PROJECT_ROOT, "assets", "source", "motions", "Helltaker_CC0")
BALLOON_VMD = os.path.join(MOTIONS, "Balloon", "Balloon_shake.vmd")
DANCE_VMD = os.path.join(MOTIONS, "Helltaker_like_dance_1min_1.vmd")
BALLOON_PMX = os.path.join(MOTIONS, "Balloon", "Balloon.pmx")


@pytest.fixture(scope="module")
def balloon_motion():
    if not os.path.isfile(BALLOON_VMD):
        pytest.skip("fixture missing")
    return read_vmd(BALLOON_VMD)


@pytest.fixture(scope="module")
def dance_motion():
    if not os.path.isfile(DANCE_VMD):
        pytest.skip("fixture missing")
    return read_vmd(DANCE_VMD)


def test_signature_and_model_name(balloon_motion):
    assert balloon_motion.signature.startswith("Vocaloid Motion Data")
    assert balloon_motion.model_name


def test_frame_range(balloon_motion):
    start, end = balloon_motion.frame_range
    assert start >= 0
    assert end > start
    assert balloon_motion.duration_seconds == pytest.approx((end - start) / 30.0, abs=0.01)


def test_dance_carries_full_humanoid(balloon_motion, dance_motion):
    names = dance_motion.bone_names
    assert len(names) >= 40, "a full dance should animate most of the body"
    hits = [b for b in mmd_env.MMD_HUMANOID_BONES if b in names]
    assert len(hits) >= 15, f"only {len(hits)} standard humanoid bones: {hits}"
    assert "グルーブ" in names, "this motion relies on a groove bone"


def test_dance_needs_ik_bones(dance_motion):
    ik = [n for n in dance_motion.bone_names if n.endswith("ＩＫ")]
    assert ik, "dance is expected to animate foot IK bones"


def test_match_rate_on_accessory_is_low(balloon_motion):
    model = read_pmx(BALLOON_PMX)
    model_bones = [b.name for b in model.bones]
    match = balloon_motion.match_rate(model_bones)
    assert match["motion_bones"] >= 1
    assert 0.0 <= match["match_rate"] <= 1.0
    assert match["match_rate"] > 0, "the balloon motion targets a bone the balloon has"


def test_dance_will_not_match_accessory(dance_motion):
    model = read_pmx(BALLOON_PMX)
    match = dance_motion.match_rate([b.name for b in model.bones])
    assert match["match_rate"] < 0.2, "a full dance must not silently 'match' an accessory"


def test_summary_shape(dance_motion):
    summary = summarize_vmd(dance_motion)
    assert summary["bone_track_count"] >= 40
    assert summary["total_bone_keyframes"] > 1000


def test_rejects_non_vmd(tmp_path):
    bogus = tmp_path / "bogus.vmd"
    bogus.write_bytes(b"definitely not a vmd")
    with pytest.raises(ParseError):
        read_vmd(str(bogus))

