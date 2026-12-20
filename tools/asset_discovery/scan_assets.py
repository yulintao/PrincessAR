#!/usr/bin/env python3
"""Scan ``assets/source`` and emit provenance stubs for unregistered files.

Used when a new asset lands in the repo: run this, copy the emitted stub into
``assets/licenses/<id>.json``, fill in author/license/URLs by hand (never
guess), then run ``tools/validation/validate_assets.py``.

The tool never downloads anything and never fills licence fields automatically:
licencing is a human decision.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), os.pardir, os.pardir))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report  # noqa: E402

SOURCE_DIR = os.path.join(PROJECT_ROOT, "assets", "source")
LICENSE_DIR = os.path.join(PROJECT_ROOT, "assets", "licenses")

MODEL_EXT = {".pmx", ".pmd", ".vrm", ".fbx", ".glb", ".gltf", ".blend"}
MOTION_EXT = {".vmd", ".bvh"}
AUDIO_EXT = {".mp3", ".wav", ".m4a", ".ogg", ".flac"}
IMAGE_EXT = {".png", ".jpg", ".jpeg", ".tga", ".dds", ".bmp"}


def hash_file(path: str, algo: str = "sha256") -> str:
    digest = hashlib.new(algo)
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest().upper()


def classify(name: str) -> str:
    ext = os.path.splitext(name)[1].lower()
    if ext in MODEL_EXT:
        return "model"
    if ext in MOTION_EXT:
        return "motion"
    if ext in AUDIO_EXT:
        return "audio"
    if ext in IMAGE_EXT:
        return "texture"
    if ext == ".zip":
        return "package"
    return "other"


def registered_paths() -> set:
    known = set()
    if not os.path.isdir(LICENSE_DIR):
        return known
    for entry in os.listdir(LICENSE_DIR):
        if not entry.endswith(".json"):
            continue
        with open(os.path.join(LICENSE_DIR, entry), "r", encoding="utf-8") as fh:
            record = json.load(fh)
        for path in record.get("files") or []:
            known.add(os.path.normpath(os.path.join(PROJECT_ROOT, path)))
    return known


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Scan assets/source for provenance gaps")
    parser.add_argument("--source", default=SOURCE_DIR)
    parser.add_argument("--stubs", default=os.path.join(LICENSE_DIR, "_pending_stubs.json"))
    parser.add_argument("--report", default=os.path.join(
        PROJECT_ROOT, "assets", "intermediate", "reports", "scan_assets.json"))
    args = parser.parse_args(argv)

    report = Report("scan_assets")
    known = registered_paths()
    scanned, unknown = 0, []
    by_dir: dict[str, dict] = {}

    for root, _dirs, names in os.walk(args.source):
        for name in names:
            path = os.path.join(root, name)
            scanned += 1
            if os.path.normpath(path) in known:
                continue
            rel = os.path.relpath(path, PROJECT_ROOT).replace(os.sep, "/")
            folder = os.path.relpath(root, args.source).replace(os.sep, "/")
            entry = {
                "path": rel,
                "bytes": os.path.getsize(path),
                "sha256": hash_file(path),
                "type": classify(name),
            }
            by_dir.setdefault(folder, {"folder": folder, "files": []})["files"].append(entry)
            unknown.append(entry)

    report.metric("files_scanned", scanned)
    report.metric("unregistered", len(unknown))
    report.check("all_files_registered", not unknown, {"unregistered": len(unknown)},
                 severity="warn")

    stubs = {
        "note": "Fill in name/type/source_url/author/license by hand before moving "
                "these entries into assets/licenses/<id>.json. Never invent a licence.",
        "groups": list(by_dir.values()),
    }
    os.makedirs(os.path.dirname(os.path.abspath(args.stubs)), exist_ok=True)
    with open(args.stubs, "w", encoding="utf-8") as fh:
        json.dump(stubs, fh, ensure_ascii=False, indent=2)
    report.artifact("stubs", args.stubs)

    data = report.finish(args.report)
    print(f"[scan_assets] status={data['status']} unregistered={len(unknown)} "
          f"stubs={os.path.relpath(args.stubs, PROJECT_ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
