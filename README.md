# PrincessAR

把二次元 3D 公主放进现实空间的 iOS 原生 AR 应用：AR 平面检测 → 点击放置 → 360° 旋转 / 双指缩放 → 舞蹈互动，第二阶段加入马匹马车入场 + 公主下车。

技术栈：SwiftUI + ARKit + RealityKit（iOS）、Blender + MMD Tools + OpenUSD（资源转换）、Python（自动化与校验）。

**当前状态：P0（环境）+ P1（资源转换工具）已完成第一轮，等待确认后进入 P2（iOS AR MVP）。** 详见 `docs/progress.md`。

## 快速开始（Windows 主开发机）

```powershell
cd C:\Users\yulintao\Doubao\chats\2026-12-20\new-chat-1\PrincessAR

# 1) 环境检查 / 依赖修复（可重复运行）
powershell -ExecutionPolicy Bypass -File scripts/setup_windows.ps1

# 2) 素材授权门禁 + 生成 assets/manifest.json
e:\ProgramData\miniconda3\python.exe scripts\validate_assets.py

# 3) Python 测试（39 项）
e:\ProgramData\miniconda3\python.exe -m pytest tests\python -q

# 4) 端到端转换：PMX 导入 → VMD 烘焙 → USDZ 导出 → USD 结构校验
e:\ProgramData\miniconda3\python.exe scripts\convert_assets.py `
  --pmx "assets\source\motions\Helltaker_CC0\Balloon\Balloon.pmx" `
  --vmd "assets\source\motions\Helltaker_CC0\Balloon\Balloon_shake.vmd" `
  --name balloon --out-dir "assets\export\samples"
```

所有阶段结果落在 `assets/intermediate/reports/*.json`，`status` 只可能是 `passed` / `passed_with_warnings` / `failed`。

## 单独调用工具（Blender 无头模式）

```powershell
$bl = "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"

# 模型导入 + 结构检查
& $bl --background --factory-startup --python tools/mmd_import/import_pmx.py -- `
  --pmx "assets\source\motions\Helltaker_CC0\Balloon\Balloon.pmx" `
  --blend assets/intermediate/samples/balloon_base.blend `
  --report assets/intermediate/reports/pmx_import_balloon.json

# 动作导入 + 骨骼匹配 + 逐帧烘焙
& $bl --background --factory-startup --python tools/motion_conversion/import_vmd.py -- `
  --blend assets/intermediate/samples/balloon_base.blend `
  --vmd "assets\source\motions\Helltaker_CC0\Balloon\Balloon_shake.vmd" `
  --out-blend assets/intermediate/samples/balloon_baked.blend `
  --report assets/intermediate/reports/vmd_bake_balloon.json

# USDZ 导出
& $bl --background --factory-startup --python tools/usd_export/export_usd.py -- `
  --blend assets/intermediate/samples/balloon_baked.blend `
  --out-usdz assets/export/samples/balloon_shake.usdz `
  --report assets/intermediate/reports/usd_export_balloon.json

# USD 结构校验（不依赖扩展名，真的打开 stage）
& $bl --background --factory-startup --python tools/validation/validate_usd.py -- `
  --usdz assets/export/samples/balloon_shake.usdz `
  --report assets/intermediate/reports/usd_validate_balloon.json `
  --expected-frames 1803
```

动作可行性预检（纯 Python，不需要 Blender）：

```powershell
e:\ProgramData\miniconda3\python.exe tools/motion_conversion/analyze_dance.py `
  --vmd "assets\source\motions\Helltaker_CC0\Helltaker_like_dance_1min_1.vmd"
```

## iOS 构建（只能在 macOS）

```bash
./scripts/build_ios.sh simulator   # 或 device
```

Windows 上该脚本会明确拒绝执行，而不是假装构建。CI 用 `.github/workflows/ios-build.yml` 的 macOS runner。

## iOS 工程（P2）

工程文件不入库：`ios/project.yml` 是唯一真相源，`.xcodeproj` 由 XcodeGen 在 macOS 上生成。

```bash
# macOS（或远程 Xcode 机器）
brew install xcodegen
./scripts/ios_test.sh                     # 生成工程 → 模拟器编译 → 跑单测
./scripts/ios_test.sh --destination 'platform=iOS Simulator,name=iPhone 15'
./scripts/ios_test.sh device              # 真机编译（需签名，不做单测）
```

Windows 上 `scripts/ios_test.sh` 会直接 `exit 3`，不会假装构建。CI 用 `.github/workflows/ios-build.yml`（macos-latest，先 `xcodegen generate` 再 build+test）。

### 拿到一个能跑的 App

CI 每轮都会产出一个**模拟器可安装包**（artifact `princessar-simulator-app`）：

```bash
gh run download <run-id> -n princessar-simulator-app -D dist
unzip dist/PrincessAR-simulator.zip            # -> PrincessAR.app
xcrun simctl boot "iPhone 16"                  # 或在 Xcode 里开 Simulator
xcrun simctl install booted PrincessAR.app
xcrun simctl launch booted com.princessar.app
```

模拟器里 AR 会话不可用（`ARWorldTrackingConfiguration.isSupported == false`），App 会走"AR 不可用"的兜底分支并弹提示——这是设计好的行为，**不是崩溃**。要看真实 AR 必须装到 iPhone：用 `./scripts/ios_test.sh device`（需 Apple 开发者签名，免费 Apple ID 也可以，但只能在有 Xcode 的 Mac 上做）。

角色模型 `ios/PrincessAR/Resources/PrincessAnastasia.usdz`（10.76 MB）由用户自备的 PMX 转换而来：828 骨 → 772 关节、74,904 点 / 83,493 三角、60 s 舞蹈烘焙进同一 stage（15 fps、901 采样），39 个材质带 `UsdPreviewSurface` 平涂色。它**没有原作者的贴图**（用户只提供 `.pmx`），配色是本项目自绘的"冰之公主"平涂方案（`tools/mmd_import/flat_palette.json`），也没有授权说明，因此只能用于本地技术验证，不能进发布包；详见 `docs/progress.md` 轮次 3–4。

自建人形 rig 只留在 `assets/export/samples/humanoid_dance.usdz` 当流水线测试夹具（`assets/licenses/internal_humanoid_placeholder.json`）。

## 目录

```
AGENTS.md              操作契约（Agent 必读）
tools/                 自动化工具（Blender 侧 + 纯 Python 侧）
scripts/               面向人的入口
assets/licenses/       素材授权清单（唯一真相源）
assets/manifest.json   汇总清单（由 validate_assets.py 生成）
assets/intermediate/   中间产物与报告
assets/export/         交付的 USDZ
docs/PROJECT_SPEC.md   需求基线（来自 ChatGPT 参考任务书，冲突时以它为准）
docs/reference_alignment.md  参考实现逐条对账（做到哪、没做到的为什么）
docs/                  架构/需求/资源规范/转换指南/测试/部署/进度/对齐
tests/python/          pytest
```

## 已知阻塞

公主角色模型已有真实样本（用户提供的安娜丝塔夏 PMX），但**授权不明 + 原贴图缺失**，需用户确认后才能进发布包。配色已用项目自绘的平涂方案顶上（能看，但不是原画还原，眼部细节尤其弱）。另有 CC0 舞蹈动作可自由使用。详见 `docs/progress.md` 轮次 3–4 与 `assets/licenses/_pending_user_supplied_anastasia.json`。

**Swift 代码已在 macOS 上真编译、真跑测试**：GitHub Actions 的 `ios-build` 工作流（`.github/workflows/ios-build.yml`，macos-latest）完成 `xcodegen generate` → `xcodebuild build` → `xcodebuild test`，最新一轮 **BUILD SUCCEEDED + TEST SUCCEEDED，67 条 XCTest 全跑（1 条按设计 skip 掉需要真机 AR 能力的用例）**。Windows 本机仍没有 Xcode，`scripts/ios_test.sh` 在 Windows 上继续 `exit 3`，不伪造结果。

**动作与音乐**：待机（2.0 s 循环）与行走（1.0 s 一步态）由 `tools/motion_conversion/make_procedural_motions.py` 程序化生成，各自导成一个独立动作 USDZ（1.5 MB / 0.85 MB）；舞蹈音乐由 `tools/audio/make_ambient_music.py` 程序合成 60 s WAV（2.6 MB）。全部素材都是我们算出来的，不依赖来源不明的 VMD/音频。要点：动作 USDZ 必须带一个**真的被骨架形变的蒙皮图元**，否则 RealityKit 的 `availableAnimations` 会是空的（用一个 4 顶点占位网格解决，详见 `docs/testing.md` §8.1）。

模拟器上没覆盖的仍然是**真机验收**：平面检测、比例、定位稳定性、手势体感只能上 iPhone 才能算数，CI 绿不等于真机可用。

## 授权

代码本仓库自持；素材授权逐条记录在 `assets/licenses/`（`_` 前缀的文件是待确认清单，不参与发布门禁）。当前可发布素材均为 CC0 1.0；用户上传的 PMX 授权未知，标 `release_blocking`。

