# PrincessAR - Windows development environment setup
#
# Idempotent: safe to run repeatedly. It never downloads assets and never
# touches iOS signing. Run it from the repository root:
#
#   powershell -ExecutionPolicy Bypass -File scripts/setup_windows.ps1
#
# Optional flags:
#   -SkipVendor   do not install the vendored python wheels for MMD Tools
#   -BlenderPath  explicit path to blender.exe

param(
    [string]$BlenderPath = "",
    [switch]$SkipVendor
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location -LiteralPath $root

Write-Host "== PrincessAR Windows setup ==" -ForegroundColor Cyan
Write-Host "repo: $root"

# --- 1. Python -------------------------------------------------------------
$python = $null
foreach ($candidate in @(
        (Join-Path $env:LOCALAPPDATA "Programs\Python\Python313\python.exe"),
        "E:\ProgramData\miniconda3\python.exe",
        "C:\ProgramData\miniconda3\python.exe")) {
    if (Test-Path -LiteralPath $candidate) { $python = $candidate; break }
}
if (-not $python) {
    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd) { $python = $cmd.Source }
}
if (-not $python) { throw "Python 3.10+ not found. Install it and re-run." }
$pyVersion = & $python -c "import sys;print('.'.join(map(str,sys.version_info[:3])))"
Write-Host "python: $python ($pyVersion)"
if ([version]$pyVersion -lt [version]"3.10.0") { throw "Python >= 3.10 required, found $pyVersion" }

# --- 2. Blender ------------------------------------------------------------
if (-not $BlenderPath) {
    foreach ($candidate in @(
            "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe",
            "C:\Program Files\Blender Foundation\Blender 5.2\blender.exe",
            "C:\Program Files\Blender Foundation\Blender 4.5\blender.exe",
            "C:\Program Files\Blender Foundation\Blender 4.2\blender.exe")) {
        if (Test-Path -LiteralPath $candidate) { $BlenderPath = $candidate; break }
    }
}
if (-not $BlenderPath) { throw "Blender 4.2+ not found. Install it or pass -BlenderPath." }
Write-Host "blender: $BlenderPath"
$env:PRINCESSAR_BLENDER = $BlenderPath

# --- 3. MMD Tools present? -------------------------------------------------
$mmdManifest = Join-Path $env:APPDATA "Blender Foundation\Blender\5.3\scripts\addons\mmd_tools\blender_manifest.toml"
if (Test-Path -LiteralPath $mmdManifest) {
    $mmdVersion = (Select-String -LiteralPath $mmdManifest -Pattern '^version' |
        Select-Object -First 1).Line
    Write-Host "mmd_tools: $mmdVersion"
} else {
    Write-Warning "MMD Tools not installed. In Blender: Preferences > Extensions > search 'MMD Tools' > Install."
}

# --- 4. Vendored python wheels (opencc for MMD Tools) ----------------------
if (-not $SkipVendor) {
    $vendor = Join-Path $root "assets\vendor\blender_py313"
    New-Item -ItemType Directory -Force -Path $vendor | Out-Null
    $wheel = Join-Path $env:APPDATA "Blender Foundation\Blender\5.3\scripts\addons\mmd_tools\wheels\opencc_python_reimplemented-0.1.7-py2.py3-none-any.whl"
    if (Test-Path -LiteralPath $wheel) {
        Write-Host "installing vendored wheel: $(Split-Path -Leaf $wheel)"
        & $python -m pip install --no-deps --target $vendor $wheel | Out-Null
        Write-Host "vendor ready: $vendor"
    } else {
        Write-Warning "MMD Tools wheel not found at $wheel - vendor step skipped."
    }
}

# --- 5. Python test/validation dependencies -------------------------------
& $python -m pip install --quiet pytest 2>&1 | Out-Null
& $python -c "import pytest;print('pytest', pytest.__version__)"

# --- 6. Report -------------------------------------------------------------
Write-Host "== environment report ==" -ForegroundColor Cyan
& $python (Join-Path $root "tools\setup\check_environment.py")
& $python (Join-Path $root "tools\validation\validate_assets.py")
Write-Host "done. reports: assets\intermediate\reports\" -ForegroundColor Green
