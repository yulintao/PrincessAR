"""Uniform JSON reporting used by every PrincessAR tool.

A report is the only thing downstream stages trust: the conversion pipeline
refuses to continue when a stage reports ``status = failed``.
"""

from __future__ import annotations

import json
import os
import traceback
from datetime import datetime, timezone


class Report:
    def __init__(self, stage, inputs=None, tool_version=None):
        self.stage = stage
        self.started = datetime.now(timezone.utc).isoformat()
        self.data = {
            "stage": stage,
            "schema_version": "1.0.0",
            "started_at_utc": self.started,
            "tool_version": tool_version,
            "inputs": inputs or {},
            "checks": [],
            "metrics": {},
            "artifacts": [],
            "notes": [],
        }

    # -- checks -----------------------------------------------------------
    def check(self, name, ok, detail=None, severity="error"):
        """Record a pass/fail check.

        ``severity='error'`` fails the stage, ``'warn'`` only lowers the status
        to ``passed_with_warnings``.
        """
        entry = {"name": name, "ok": bool(ok), "severity": severity}
        if detail is not None:
            entry["detail"] = detail
        self.data["checks"].append(entry)
        return entry

    def metric(self, key, value):
        self.data["metrics"][key] = value
        return value

    def note(self, text):
        self.data["notes"].append(text)
        return text

    def artifact(self, kind, path, extra=None):
        entry = {"kind": kind, "path": path}
        if extra:
            entry.update(extra)
        self.data["artifacts"].append(entry)
        return entry

    # -- outcome ----------------------------------------------------------
    def fail(self, reason):
        self.data.setdefault("failures", []).append(reason)
        return reason

    @property
    def status(self):
        failed = [c for c in self.data["checks"] if not c["ok"] and c["severity"] == "error"]
        warned = [c for c in self.data["checks"] if not c["ok"] and c["severity"] == "warn"]
        if failed:
            return "failed"
        if warned:
            return "passed_with_warnings"
        return "passed"

    def finish(self, path=None):
        self.data["status"] = self.status
        self.data["finished_at_utc"] = datetime.now(timezone.utc).isoformat()
        self.data["failed_checks"] = [
            c["name"] for c in self.data["checks"] if not c["ok"] and c["severity"] == "error"
        ]
        self.data["warning_checks"] = [
            c["name"] for c in self.data["checks"] if not c["ok"] and c["severity"] == "warn"
        ]
        if path:
            write_json(path, self.data)
            self.data["report_path"] = path
        return self.data


def write_json(path, payload):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=2, sort_keys=False)
    return path


def read_json(path):
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def guard(report, fn, out_path):
    """Run ``fn`` and always write a report, even when it raises."""
    try:
        fn()
    except Exception as exc:
        report.fail(f"{type(exc).__name__}: {exc}")
        report.check("stage_completed", False, traceback.format_exc(), severity="error")
        raise
    finally:
        report.finish(out_path)


def parse_cli(argv=None):
    """Parse arguments that follow Blender's ``--`` separator."""
    import argparse
    import sys

    argv = argv if argv is not None else sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else []
    parser = argparse.ArgumentParser()
    return parser, args
