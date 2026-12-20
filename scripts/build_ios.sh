#!/usr/bin/env bash
# P5 - iOS build helper. Must run on macOS (Xcode toolchain required).
#
#   ./scripts/build_ios.sh            # build for simulator
#   ./scripts/build_ios.sh device     # build for a connected iPhone
#
# On Windows / Linux this script refuses to run instead of pretending to build.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: iOS builds require macOS with Xcode. Current host: $(uname -s)" >&2
  echo "Use the GitHub Actions macOS runner (.github/workflows/ios-build.yml) instead." >&2
  exit 3
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "ERROR: xcodebuild not found. Install Xcode and run: sudo xcode-select -s /Applications/Xcode.app" >&2
  exit 4
fi

TARGET="${1:-simulator}"
PROJECT="ios/PrincessAR.xcodeproj"
if [[ ! -d "$PROJECT" ]]; then
  echo "ERROR: $PROJECT not found. The Xcode project is generated in P2 (see docs/architecture.md)." >&2
  exit 5
fi

case "$TARGET" in
  simulator)
    xcodebuild -project "$PROJECT" -scheme PrincessAR \
      -destination 'platform=iOS Simulator,name=iPhone 16' build
    ;;
  device)
    xcodebuild -project "$PROJECT" -scheme PrincessAR \
      -destination 'generic/platform=iOS' -allowProvisioningUpdates build
    ;;
  *)
    echo "ERROR: unknown target '$TARGET' (use simulator|device)" >&2
    exit 6
    ;;
esac
