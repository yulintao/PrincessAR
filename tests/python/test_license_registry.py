"""License-registry and pipeline-report tests.

These encode the task-sheet rules that must never silently regress:
no asset without provenance, no unverified checksum, and no pre-rendered video
pretending to be the AR implementation.
"""

import json
import os
import sys

import pytest

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools", "validation"))

import validate_assets as va  # noqa: E402

LICENSE_DIR = os.path.join(PROJECT_ROOT, "assets", "licenses")
REPORT_DIR = os.path.join(PROJECT_ROOT, "assets", "intermediate", "reports")


@pytest.fixture(scope="module")
def records():
    recs = va.load_records(LICENSE_DIR)
    if not recs:
        pytest.skip("no license records yet")
    return recs


def test_every_record_has_provenance(records):
    for record in records:
        for field in ("id", "name", "type", "source_url", "author", "license",
                      "download_status"):
            assert record.get(field), f"{record.get('id')} missing {field}"


def test_permissions_are_explicit_tri_state(records):
    for record in records:
        if record["download_status"] != "downloaded":
            continue
        for field in va.PERMISSION_FIELDS:
            assert isinstance(record.get(field), bool), \
                f"{record['id']}: {field} must be a boolean, not guesswork"


def test_downloaded_assets_exist_and_checksum_matches(records):
    for record in records:
        if record["download_status"] != "downloaded":
            continue
        files = record.get("files") or []
        assert files, f"{record['id']} claims to be downloaded but lists no files"
        # `local_only` 的文件（原始 zip / 参考 mp4 / 构建产物）故意不进 git，
        # 在新 clone 或 CI 里缺席是预期行为；一旦它们在场，仍然要核校验和。
        local_only = set(record.get("local_only") or [])
        for path in files:
            if path in local_only:
                continue
            assert os.path.isfile(os.path.join(PROJECT_ROOT, path)), path
        packages = [f for f in files if f.lower().endswith(".zip")]
        declared = (record.get("package_sha256") or "").upper()
        if declared and packages:
            for package in packages:
                if not os.path.isfile(os.path.join(PROJECT_ROOT, package)):
                    # local_only 且不在场：没有可核对象，不能判为漂移。
                    continue
                actual = va.sha256_of(os.path.join(PROJECT_ROOT, package))
                assert actual == declared, f"{package} checksum drift"


def test_blocked_assets_claim_no_files(records):
    for record in records:
        if record["download_status"] == "downloaded":
            continue
        assert not record.get("files"), \
            f"{record['id']} is {record['download_status']} but lists files"


def test_release_gate_rejects_non_commercial(records):
    """A record without commercial rights must not pass the release gate."""
    report = va.Report("release_gate_probe")
    probe = {"id": "probe", "name": "probe", "type": "character",
             "source_url": "https://example.com", "author": "someone",
             "license": "CC-BY-NC-4.0", "download_status": "downloaded",
             "commercial_use": False, "modification_allowed": True,
             "redistribution_allowed": False, "files": []}
    va.validate_record(probe, report, for_release=True)
    failed = [c["name"] for c in report.data["checks"]
              if not c["ok"] and c["severity"] == "error"]
    assert any("release_permissions" in name for name in failed), failed


def test_validate_assets_tool_passes():
    rc = va.main(["--licenses", LICENSE_DIR])
    assert rc == 0


def test_manifest_matches_registry(records):
    manifest_path = os.path.join(PROJECT_ROOT, "assets", "manifest.json")
    va.main(["--licenses", LICENSE_DIR])
    with open(manifest_path, "r", encoding="utf-8") as fh:
        manifest = json.load(fh)
    assert manifest["total"] == len(records)
    ids = {entry["id"] for entry in manifest["assets"]}
    assert ids == {record["id"] for record in records}


@pytest.mark.parametrize("report_name", [
    "pmx_import_balloon.json",
    "vmd_bake_balloon.json",
    "usd_export_balloon.json",
    "usd_validate_balloon.json",
    "convert_balloon.json",
    "template_rig.json",
    "vmd_bake_humanoid_dance.json",
    "usd_export_humanoid_dance.json",
    "usd_validate_humanoid_dance.json",
    "pmx_import_anastasia.json",
    "vmd_bake_anastasia.json",
    "usd_export_anastasia.json",
    "usd_validate_anastasia.json",
    "flat_palette_anastasia.json",
    "usd_export_anastasia_palette.json",
    "usd_validate_anastasia_palette.json",
])
def test_pipeline_reports_are_green(report_name):
    path = os.path.join(REPORT_DIR, report_name)
    if not os.path.isfile(path):
        pytest.skip(f"{report_name} not generated yet")
    with open(path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
    assert data["status"] in {"passed", "passed_with_warnings"}, data.get("failed_checks")
    assert not data.get("failed_checks")


@pytest.mark.parametrize("report_name,min_samples", [
    ("usd_validate_balloon.json", 1),
    ("usd_validate_humanoid_dance.json", 1800),
    # Real princess: the bake only counts if the dance actually reached the
    # exported SkelAnimation (15 fps resample => 901 samples for 60 s).
    ("usd_validate_anastasia.json", 900),
    # The flat-palette recolour must not lose the dance: it re-exports from the
    # same baked blend, so the playlist still has to reach SkelAnimation.
    ("usd_validate_anastasia_palette.json", 900),
])
def test_skeletal_animation_survived_export(report_name, min_samples):
    """Guard against the slotted-action trap: an unbound action exports an
    empty SkelAnimation and the dance silently disappears."""
    path = os.path.join(REPORT_DIR, report_name)
    if not os.path.isfile(path):
        pytest.skip(f"{report_name} not generated yet")
    with open(path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
    assert data["metrics"].get("skeleton_joint_samples", 0) >= min_samples, data["metrics"]


def test_flat_palette_covers_every_painted_material():
    """The palette is the whole visual spec for a texture-less model: a typo in
    one hex string means one body part silently renders grey."""
    path = os.path.join(PROJECT_ROOT, "tools", "mmd_import", "flat_palette.json")
    with open(path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
    colors = data["colors"]
    assert len(colors) >= 35, len(colors)
    for name, hex_value in colors.items():
        assert hex_value[0] == "#" and len(hex_value) == 7, (name, hex_value)
        int(hex_value[1:], 16)  # raises on non-hex


def test_flat_palette_reached_the_usdz_materials():
    path = os.path.join(REPORT_DIR, "usd_validate_anastasia_palette.json")
    if not os.path.isfile(path):
        pytest.skip("palette validate report not generated yet")
    with open(path, "r", encoding="utf-8") as fh:
        data = json.load(fh)
    metrics = data["metrics"]
    assert metrics["material_count"] >= 35, metrics
    assert metrics["meshes_with_bound_material"] >= 1, metrics


def test_usdz_is_a_real_package():
    usdz = os.path.join(PROJECT_ROOT, "assets", "export", "samples", "balloon.usdz")
    if not os.path.isfile(usdz):
        pytest.skip("usdz not exported yet")
    with open(usdz, "rb") as fh:
        assert fh.read(4) == b"PK\x03\x04", "USDZ must be a zip container"
    assert os.path.getsize(usdz) > 1024


def test_no_prerendered_video_in_export():
    """Guard rail: exports may only contain USD/JSON, never a stand-in video."""
    export_dir = os.path.join(PROJECT_ROOT, "assets", "export")
    for root, _dirs, names in os.walk(export_dir):
        for name in names:
            assert not name.lower().endswith((".mp4", ".mov", ".avi", ".mkv")), \
                f"pre-rendered video in export: {os.path.join(root, name)}"
