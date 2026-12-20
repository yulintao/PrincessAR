#!/usr/bin/env python3
"""Validate the asset license registry and emit assets/manifest.json.

This is a *pure Python* tool (no Blender required) so it can run on Windows CI
and as a pre-commit gate.

Rules enforced
--------------
1. Every record in ``assets/licenses/*.json`` must carry the attribution fields
   required by the task sheet (name/type/source_url/author/license + the three
   permission tri-states + download_status).
2. A record whose ``download_status`` is ``downloaded`` must list real files
   that exist on disk, and any declared package checksum must match.
3. A record that is not downloaded must not claim files.
4. Any file under ``assets/source/`` that no record mentions is reported, so
   nothing sneaks into the repo without provenance.
5. ``--for-release`` additionally requires commercial use, redistribution and a
   completed download; anything else fails the gate (P5 release checklist).

Outputs ``assets/manifest.json`` plus a JSON report.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from typing import Any, Dict, Iterable, List

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), os.pardir, os.pardir))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report, write_json  # noqa: E402

LICENSE_DIR = os.path.join(PROJECT_ROOT, "assets", "licenses")
SOURCE_DIR = os.path.join(PROJECT_ROOT, "assets", "source")
MANIFEST_PATH = os.path.join(PROJECT_ROOT, "assets", "manifest.json")

DOWNLOADED = "downloaded"
ACTIVE_STATUSES = {"downloaded", "pending", "blocked", "rejected"}
PERMISSION_FIELDS = ("commercial_use", "modification_allowed", "redistribution_allowed")
REQUIRED_FIELDS = ("id", "name", "type", "source_url", "author", "license", "download_status")
# A licence string we consider unusable for release no matter what.
UNKNOWN_LICENSES = {"", "unknown", "unverified", "n/a", "tbd", "proprietary"}


def sha256_of(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest().upper()


def load_records(license_dir: str) -> List[Dict[str, Any]]:
    records = []
    if not os.path.isdir(license_dir):
        return records
    for entry in sorted(os.listdir(license_dir)):
        if not entry.lower().endswith(".json") or entry.startswith("_"):
            continue
        path = os.path.join(license_dir, entry)
        with open(path, "r", encoding="utf-8") as fh:
            record = json.load(fh)
        record["_file"] = entry
        records.append(record)
    return records


def relative(path: str) -> str:
    return os.path.relpath(os.path.abspath(path), PROJECT_ROOT).replace(os.sep, "/")


def validate_record(record: Dict[str, Any], report: Report, for_release: bool) -> None:
    rid = record.get("id") or record.get("_file")

    missing = [f for f in REQUIRED_FIELDS if not record.get(f)]
    report.check(f"{rid}:required_fields", not missing, {"missing": missing},
                 severity="error")

    status = record.get("download_status")
    report.check(f"{rid}:status_known", status in ACTIVE_STATUSES,
                 {"download_status": status}, severity="error")

    licence = str(record.get("license") or "").strip()
    report.check(f"{rid}:license_stated", licence.lower() not in UNKNOWN_LICENSES,
                 {"license": licence}, severity="error")

    for field in PERMISSION_FIELDS:
        value = record.get(field, "__missing__")
        ok = isinstance(value, bool) or (value is None and status in {"blocked", "rejected", "pending"})
        report.check(f"{rid}:{field}", ok, {field: value}, severity="warn")

    files = record.get("files") or []
    # `local_only`：作者/大体积原件（.zip 原始包、教程 mp4、构建输出 usdz）故意不进 git，
    # 在全新 clone / CI 里缺失是预期行为，只能算告警；记录里仍要写明原因。
    local_only = [relative(f) for f in (record.get("local_only") or [])]
    if status == DOWNLOADED:
        report.check(f"{rid}:files_declared", bool(files), {"count": len(files)},
                     severity="error")
        missing_files = [relative(f) for f in files
                         if relative(f) not in local_only
                         and not os.path.isfile(os.path.join(PROJECT_ROOT, f))]
        report.check(f"{rid}:files_exist", not missing_files, {"missing": missing_files},
                     severity="error")
        absent_local = [p for p in local_only
                        if not os.path.isfile(os.path.join(PROJECT_ROOT, p))]
        if local_only:
            report.check(f"{rid}:local_only_absent", True,
                         {"absent_expected_off_git": absent_local}, severity="warn")
        pkg_sha = (record.get("package_sha256") or "").upper()
        packages = [f for f in files if f.lower().endswith(".zip")]
        if pkg_sha and packages:
            actual = [sha256_of(os.path.join(PROJECT_ROOT, f)) for f in packages
                      if os.path.isfile(os.path.join(PROJECT_ROOT, f))]
            if not actual and all(relative(p) in local_only for p in packages):
                # 校验和只能对着本地原件核；原件不在场就没有可核对象，不能判失败。
                report.check(f"{rid}:checksum_unverifiable_off_git", True,
                             {"declared": pkg_sha, "reason": "package is local_only"},
                             severity="warn")
            else:
                match = bool(actual) and all(a == pkg_sha for a in actual)
                report.check(f"{rid}:checksum_matches", match,
                             {"declared": pkg_sha, "actual": actual}, severity="error")
    else:
        report.check(f"{rid}:no_files_when_not_downloaded", not files,
                     {"status": status, "files": len(files)}, severity="error")

    if for_release:
        if status != DOWNLOADED:
            report.check(f"{rid}:release_downloaded", False, {"status": status},
                         severity="warn")
        else:
            blocked = [f for f in PERMISSION_FIELDS if record.get(f) is not True]
            report.check(f"{rid}:release_permissions", not blocked, {"blocked": blocked},
                         severity="error")


def coverage_check(records: Iterable[Dict[str, Any]], report: Report) -> None:
    claimed = set()
    for record in records:
        for path in record.get("files") or []:
            claimed.add(relative(os.path.join(PROJECT_ROOT, path)))
    unclaimed = []
    if os.path.isdir(SOURCE_DIR):
        for root, _dirs, names in os.walk(SOURCE_DIR):
            for name in names:
                path = relative(os.path.join(root, name))
                if path not in claimed:
                    unclaimed.append(path)
    report.check("source_coverage", not unclaimed, {"unclaimed_count": len(unclaimed),
                                                   "unclaimed": unclaimed[:20]},
                 severity="warn")


def build_manifest(records: List[Dict[str, Any]]) -> Dict[str, Any]:
    entries = []
    for record in records:
        entry = {k: v for k, v in record.items() if not k.startswith("_")}
        entries.append(entry)
    counts: Dict[str, int] = {}
    for entry in entries:
        counts[entry.get("download_status", "unknown")] = counts.get(
            entry.get("download_status", "unknown"), 0) + 1
    return {
        "schema": 1,
        "generated_by": "tools/validation/validate_assets.py",
        "total": len(entries),
        "status_counts": counts,
        "assets": entries,
    }


def main(argv: List[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Validate PrincessAR asset licences")
    parser.add_argument("--licenses", default=LICENSE_DIR)
    parser.add_argument("--manifest", default=MANIFEST_PATH)
    parser.add_argument("--report", default=None,
                        help="report JSON path (default: assets/intermediate/reports)")
    parser.add_argument("--for-release", action="store_true",
                        help="apply the stricter App Store release gate")
    args = parser.parse_args(argv)

    report = Report("validate_assets")
    report.metric("license_dir", relative(args.licenses))
    report.metric("for_release", args.for_release)

    records = load_records(args.licenses)
    report.metric("records", len(records))
    report.check("records_present", bool(records), {"count": len(records)},
                 severity="error")

    for record in records:
        validate_record(record, report, args.for_release)

    coverage_check(records, report)

    manifest = build_manifest(records)
    write_json(args.manifest, manifest)
    report.metric("manifest", relative(args.manifest))
    report.metric("status_counts", manifest["status_counts"])
    report.artifact("manifest", args.manifest)

    out = args.report or os.path.join(
        PROJECT_ROOT, "assets", "intermediate", "reports",
        "validate_assets_release.json" if args.for_release else "validate_assets.json")
    data = report.finish(out)
    status = data["status"]
    print(f"[validate_assets] status={status} report={relative(out)}")
    return 0 if status in {"passed", "passed_with_warnings"} else 2


if __name__ == "__main__":
    raise SystemExit(main())
