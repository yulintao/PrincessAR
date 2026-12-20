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

# 3) Python 测试（28 项）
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

占位模型 `ios/PrincessAR/Resources/PrincessPlaceholder.usdz` 由 `assets/export/samples/humanoid_dance.usdz` 拷入（自建人形 rig + CC0 舞蹈数据），只用于验证加载/播放链路，不是产品美术。真实公主模型到位后替换同名文件即可，代码不用改。

## 目录

```
AGENTS.md              操作契约（Agent 必读）
tools/                 自动化工具（Blender 侧 + 纯 Python 侧）
scripts/               面向人的入口
assets/licenses/       素材授权清单（唯一真相源）
assets/manifest.json   汇总清单（由 validate_assets.py 生成）
assets/intermediate/   中间产物与报告
assets/export/         交付的 USDZ
docs/                  架构/需求/资源规范/转换指南/测试/部署/进度
tests/python/          pytest
```

## 已知阻塞

公主角色 PMX 尚无合法免登录来源（niconico / VRoid Hub / Sketchfab 均需登录，按项目规则不绕过）。当前转换链用 CC0 气球配件模型做真实验证；角色模型需用户手动下载（或提供自有模型）后交给同一套流水线。详见 `docs/progress.md` 与 `assets/licenses/candidate_*.json`。

## 授权

代码本仓库自持；素材授权逐条记录在 `assets/licenses/`，当前实际使用的素材均为 CC0 1.0。
