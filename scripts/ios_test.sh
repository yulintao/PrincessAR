#!/usr/bin/env bash
# P2 - Build + unit-test PrincessAR on a macOS / Xcode machine (local or remote).
#
#   ./scripts/ios_test.sh                    # 生成工程 + 模拟器编译 + 跑单测
#   ./scripts/ios_test.sh device             # 真机编译（需要签名）
#   ./scripts/ios_test.sh --destination 'platform=iOS Simulator,name=iPhone 15'
#
# 说明：
#   * .xcodeproj 由 XcodeGen 从 ios/project.yml 生成，不入库、不手改。
#   * 单元测试只覆盖不依赖真机 AR 的逻辑；真机验收见 docs/testing.md 第 5 节。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: iOS 编译/测试需要 macOS + Xcode（当前 host: $(uname -s)）。" >&2
  echo "可以在远程 Xcode 机器或 GitHub Actions 的 macos-latest runner 上运行本脚本。" >&2
  exit 3
fi

command -v xcodegen >/dev/null 2>&1 || {
  echo "ERROR: 需要 XcodeGen：brew install xcodegen" >&2
  exit 4
}
command -v xcodebuild >/dev/null 2>&1 || {
  echo "ERROR: 需要 Xcode 与 xcode-select -s /Applications/Xcode.app" >&2
  exit 5
}

MODE="simulator"
if [[ "${1:-}" == "device" ]]; then MODE="device"; shift; fi

DESTINATION="platform=iOS Simulator,name=iPhone 16"
if [[ "${1:-}" == "--destination" ]]; then DESTINATION="$2"; fi

echo "== XcodeGen =="
cd ios
xcodegen generate
cd ..

echo "== xcodebuild build =="
if [[ "$MODE" == "device" ]]; then
  xcodebuild -project ios/PrincessAR.xcodeproj -scheme PrincessAR \
    -destination 'generic/platform=iOS' -allowProvisioningUpdates build
else
  xcodebuild -project ios/PrincessAR.xcodeproj -scheme PrincessAR \
    -destination "$DESTINATION" CODE_SIGNING_ALLOWED=NO build
fi

echo "== xcodebuild test =="
if [[ "$MODE" == "device" ]]; then
  echo "跳过单测：真机 test 需要已配置签名与设备，请在 Xcode 里 Run Test。"
else
  xcodebuild -project ios/PrincessAR.xcodeproj -scheme PrincessAR \
    -destination "$DESTINATION" CODE_SIGNING_ALLOWED=NO test
fi

echo "== done =="
