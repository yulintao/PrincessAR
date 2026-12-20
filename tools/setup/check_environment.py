#!/usr/bin/env python3
"""P0 - Reproducible environment inventory.

Writes a machine-readable report instead of relying on screenshots or memory.
Nothing is installed here: the tool only observes and classifies, so a clean
machine records honest "missing" rows that setup_windows.ps1 then fixes.

    python tools/setup/check_environment.py
"""

from __future__ import annotations

import json
import os
import platform
import shutil
import socket
import subprocess
import sys

PROJECT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(PROJECT_ROOT, "tools"))

from common.reports import Report  # noqa: E402

BLENDER_CANDIDATES = [
    r"C:\Program Files\Blender Foundation\Blender 5.3\blender.exe",
    r"C:\Program Files\Blender Foundation\Blender 5.2\blender.exe",
    r"C:\Program Files\Blender Foundation\Blender 4.5\blender.exe",
    r"C:\Program Files\Blender Foundation\Blender 4.2\blender.exe",
    "/Applications/Blender.app/Contents/MacOS/Blender",
]

MMD_TOOLS_PATH = os.path.join(
    os.environ.get("APPDATA", ""), "Blender Foundation", "Blender",
    "5.3", "scripts", "addons", "mmd_tools")

HOSTS = [("github.com", 443), ("pypi.org", 443), ("extensions.blender.org", 443)]
MIN_FREE_GB = 5.0
MIN_PY = (3, 10)


def run(cmd: list[str]) -> tuple[int, str]:
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
        return proc.returncode, (proc.stdout or "").strip()
    except Exception as exc:  # noqa: BLE001
        return 127, repr(exc)


def find_blender() -> str | None:
    for candidate in BLENDER_CANDIDATES:
        if candidate and os.path.isfile(candidate):
            return candidate
    return shutil.which("blender")


def check_host(host: str, port: int) -> bool:
    try:
        with socket.create_connection((host, port), timeout=5):
            return True
    except OSError:
        return False


def main() -> int:
    report = Report("p0_environment")

    # ---- OS / hardware -------------------------------------------------
    report.metric("platform", platform.platform())
    report.metric("machine", platform.machine())
    report.metric("python", sys.version.split()[0])
    report.metric("python_executable", sys.executable)
    report.check("python_version", sys.version_info[:2] >= MIN_PY,
                 {"version": sys.version.split()[0], "min": ".".join(map(str, MIN_PY))},
                 severity="error")

    if os.name == "nt":
        code, out = run(["powershell", "-NoProfile", "-Command",
                         "(Get-CimInstance Win32_OperatingSystem).Caption + ' | ' + "
                         "(Get-CimInstance Win32_OperatingSystem).Version"])
        report.metric("windows", out or "unknown")
        try:
            free = shutil.disk_usage(PROJECT_ROOT).free / (1024 ** 3)
            report.metric("disk_free_gb", round(free, 1))
            report.check("disk_space", free >= MIN_FREE_GB,
                         {"free_gb": round(free, 1), "min_gb": MIN_FREE_GB}, severity="warn")
        except OSError:
            pass

    # ---- toolchain -----------------------------------------------------
    # VS Code is frequently installed outside PATH on Windows, so look in the
    # usual install locations before giving up.
    code_candidates = [
        shutil.which("code"),
        r"E:\program install\Microsoft VS Code\bin\code.cmd",
        r"C:\Program Files\Microsoft VS Code\bin\code.cmd",
        r"C:\Users\%s\AppData\Local\Programs\Microsoft VS Code\bin\code.cmd"
        % os.environ.get("USERNAME", ""),
    ]
    code_path = next((p for p in code_candidates if p and os.path.isfile(p)), None)
    for name, cmd in (("git", ["git", "--version"]),
                      ("code", [code_path, "--version"] if code_path else ["code", "--version"])):
        path = shutil.which(name) or (code_path if name == "code" else None)
        rc, out = run(cmd) if (path or name == "git") else (127, "")
        report.check(f"{name}_available", rc == 0,
                     {"path": path, "version": out.splitlines()[0] if out else None},
                     severity="error" if name == "git" else "warn")

    blender = find_blender()
    report.check("blender_available", blender is not None, {"path": blender}, severity="error")
    if blender:
        rc, out = run([blender, "--background", "--factory-startup", "--python-expr",
                       "import bpy,sys;print('BLENDER_VER', bpy.app.version_string)"])
        version = next((line.split("BLENDER_VER", 1)[1].strip()
                        for line in out.splitlines() if "BLENDER_VER" in line), None)
        report.metric("blender_version", version)
        report.check("blender_version_ok", bool(version), {"version": version},
                     severity="warn")
        # OpenUSD is required for validation; MMD Tools for import/export.
        rc, out = run([blender, "--background", "--factory-startup", "--python-expr",
                       "from pxr import Usd;print('USDPY_OK', Usd.GetVersion())"])
        report.check("blender_usd_module", "USDPY_OK" in out,
                     {"output": out.splitlines()[-1] if out else None}, severity="error")

    mmd_manifest = os.path.join(MMD_TOOLS_PATH, "blender_manifest.toml")
    report.check("mmd_tools_installed", os.path.isfile(mmd_manifest),
                 {"path": MMD_TOOLS_PATH}, severity="error")
    if os.path.isfile(mmd_manifest):
        with open(mmd_manifest, "r", encoding="utf-8") as fh:
            text = fh.read()
        version = next((line.split("=", 1)[1].strip().strip('"')
                        for line in text.splitlines() if line.startswith("version")), None)
        report.metric("mmd_tools_version", version)
    vendor = os.path.join(PROJECT_ROOT, "assets", "vendor", "blender_py313")
    report.check("mdmtools_dependency_vendored", os.path.isdir(vendor),
                 {"vendor_dir": vendor}, severity="warn")
    if os.path.isdir(vendor):
        report.metric("vendored_packages", sorted(os.listdir(vendor))[:12])

    # ---- network / build host -------------------------------------------
    reachable = {f"{host}:{port}": check_host(host, port) for host, port in HOSTS}
    report.metric("network", reachable)
    report.check("network_ok", all(reachable.values()), reachable, severity="warn")

    xcode = shutil.which("xcodebuild")
    report.metric("macos_build_host", {"xcodebuild": xcode, "platform": sys.platform})
    if xcode:
        rc, out = run(["xcodebuild", "-version"])
        report.metric("xcodebuild_version", out.splitlines()[0] if out else None)
    else:
        report.note("No Xcode on this host: iOS signing/device builds must happen on "
                    "macOS or GitHub Actions macOS runners. Windows work continues.")

    data = report.finish(os.path.join(PROJECT_ROOT, "assets", "intermediate", "reports",
                                      "p0_environment.json"))
    print(f"[check_environment] status={data['status']} "
          f"blender={blender} failed={data['failed_checks']}")
    return 0 if data["status"] in {"passed", "passed_with_warnings"} else 2


if __name__ == "__main__":
    raise SystemExit(main())
