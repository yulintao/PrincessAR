# 部署与 CI

## 1. 环境拓扑

```
Windows 主开发机 (YULINTAO)
   ├─ 资源转换（Blender 5.3.1 无头 + MMD Tools 4.5.14 + pxr）
   ├─ Python 测试 / 授权门禁
   └─ git push
                     │
GitHub Actions ──────┼─▶ validate (ubuntu-latest): pytest + 授权门禁 + 报告归档
                     └─▶ ios-build (macos-latest): xcodebuild 编译 + XCTest
                             │
                          TestFlight / App Store
```

Windows **不做** iOS 编译。没有 Mac 时用 `macos-latest` runner 出编译与测试证据。

## 2. 本地交付流程

```powershell
# 1) 全量自检
e:\ProgramData\miniconda3\python.exe tools\setup\check_environment.py
e:\ProgramData\miniconda3\python.exe scripts\validate_assets.py
e:\ProgramData\miniconda3\python.exe -m pytest tests\python -q

# 2) 转换
e:\ProgramData\miniconda3\python.exe scripts\convert_assets.py --pmx ... --vmd ... --name ...

# 3) 拷入资源（P2 起）
Copy-Item assets\export\princess.usdz ios\PrincessAR\Resources\ -Force

# 4) 提交前确认 assets\manifest.json 已刷新（validate_assets.py 自动写）
```

## 3. CI：`.github/workflows/validate.yml`

- 触发：push / PR 到 `main`，和手动 `workflow_dispatch`
- 内容：Python 3.12、`pytest tests/python`、`validate_assets.py`（非 release 模式）、上传 `assets/intermediate/reports/` 与 `assets/manifest.json` 为 artifact
- 不做 Blender 转换（runner 无 Blender）；转换在本地跑，报告随提交归档

## 4. CI：`.github/workflows/ios-build.yml`

- 触发：push 到 `main` 且改动 `ios/**`，或手动
- runner：`macos-latest`
- 步骤：`xcodebuild -version` → `xcodegen generate` → `xcodebuild build`（`-derivedDataPath build`）→ `xcodebuild test` → 打包模拟器 `.app` → 上传 artifact
- 判定：日志里的 `BUILD SUCCEEDED` / `TEST SUCCEEDED` 用 `grep -q` 检查，**不靠退出码猜**
- 产物：
  - `princessar-xcode-logs`：`xcodebuild-build.log`、`xcodebuild-test.log`
  - `princessar-simulator-app`：`PrincessAR-simulator.zip`（约 16.0 MB，run 50711031637）
- 签名：**当前没有任何签名 secret**，全程 `CODE_SIGNING_ALLOWED=NO`。CI 产出的模拟器 `.app` 只能装在模拟器；
  真机包见 4.2（未签名 `.ipa`，需要你自己重签才能装）。

## 4.2 真机包（未签名 `.ipa`）

CI 新增一步 `Archive for device (unsigned .ipa)`：`xcodebuild archive -configuration Release -sdk iphoneos
-destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`，
然后把 `Products/Applications/PrincessAR.app` 塞进 `Payload/` 打成 `.ipa`。
产物：`princessar-iphoneos-ipa`（`PrincessAR-unsigned.ipa`，约 11.8 MB，首次绿为 run `51248945321`）。

**它是什么**：iPhoneOS（arm64）Release 构建的完整 app 包，`Info.plist`、二进制、`Assets.car`、
5 个 `.usdz`（含 10.7 MB 全精度资产与 4.6 MB 预览资产）、主题 `wav` 都在里面。
**它不是什么**：没有签名，装进真机前必须用它自己的开发者证书重签；CI 也没有设备，所以
"真机 AR / 真机语音 / 端侧大模型"仍然零验收。

重签与安装（任选一种，都需要你自己的 Apple ID 或企业证书）：

```bash
# A. 有 Mac + 开发者账号：Xcode 直接打开工程，选你的 Team，Run 到真机（最省事）
cd ios && xcodegen generate && open PrincessAR.xcodeproj

# B. 只有未签名 ipa + Mac：用 Xcode 的自动签名重签（示例，需替换 Team ID）
#    或者用 Sideloadly / AltStore / SideStore 这类工具输入 Apple ID 让它代签
gh run download <run-id> -n princessar-iphoneos-ipa -D dist   # 得到 PrincessAR-unsigned.ipa

# C. 校验包内容（不需要 Mac）
unzip -l dist/PrincessAR-unsigned.ipa | head -20
```

装到真机后，第一件事按 §5 的真机清单跑：AR 平面检测、语音权限与五种指令、三套换装、
端侧大模型回答是否真的走 Foundation Models。

## 4.1 拿到 CI 的模拟器包并运行

```bash
gh run download <run-id> -n princessar-simulator-app -D dist
unzip dist/PrincessAR-simulator.zip            # -> PrincessAR.app
xcrun simctl boot "iPhone 16"
xcrun simctl install booted PrincessAR.app
xcrun simctl launch booted com.princessar.app
```

模拟器里 `ARWorldTrackingConfiguration.isSupported == false`，App 会走"AR 不可用"的兜底分支并弹提示——设计内行为，不是崩溃。要在模拟器里看 AR，只能自己注入一段视频流喂给 `ARWorldTrackingConfiguration`，本项目**没做**这个假 AR；预渲染视频当 AR 是明令禁止的。

## 5. 真机安装（只能在有 Xcode 的 Mac 上做）

CI 的 `.app` 是模拟器架构（`arm64-apple-ios17.0-simulator`），**不能**装 iPhone。想在真机上看，只有下面这条路：

1. 在 Mac 上 `brew install xcodegen`，克隆仓库，`cd ios && xcodegen generate`
2. 用 Xcode 打开 `ios/PrincessAR.xcodeproj`
3. `PrincessAR` target → Signing & Capabilities → 勾 Automatically manage signing → Team 选自己的 Apple ID（免费账号够用，证书 7 天有效）
4. 选中自己的 iPhone（需信任该 Mac 的开发者证书：设置 → 通用 → VPN与设备管理）
5. Run。第一次会要点"允许访问相机"
6. 想给别人装：改用 `./scripts/ios_test.sh device` 后从 Xcode 导出 `.ipa`（需要付费开发者账号，免费账号不能分发）

**验收清单**（真机必须逐条实测，不能用模拟器结果代替）：
- 平面检测：扫桌面能不能出网格，放置后是否有明显漂移
- 比例：公主相对真实桌面是否是 1.6 m 的观感（`placementScale`）
- 手势：单指旋转、双指缩放不打架（`GestureArbiter`）
- 入场：马车从远处驶入、减速、停车、开门、公主下车、走到位；马腿是否跟车轮同节奏
- HUD 遮挡：底部按钮组是否压到公主本体
- 音频：淡入是否"渐起"而不是"啪"一下；拖动滑杆是否即时生效
- 合影：首次点「合影」会弹相册写入权限；同意后相册里出现带 AR 内容的截图；拒绝后 HUD 显示「保存失败：…」而不是静默
- 语音控制：点「语音」→ 第一次要弹麦克风与语音识别两个权限 → 说「跳支舞」「停下」「坐马车」「拍张照」「换件衣服」，
  每条都要真的触发对应动作，且 `voiceStatus` 显示「听懂了：…」；说「今天天气不错」应显示"没听懂"而不是乱动
- 语音识别语种：Zhuo 中文识别在真机上应走端侧（`requiresOnDeviceRecognition = true`），断网也要能识别；
  若机型不支持端侧，会退回在线识别，界面上要能看出来（当前只在 `voiceStatus` 里区分）
- 换装：点「换装」（或说「换件衣服」）三次，冰原 → 月光 → 暖炉 三套必须都生效，
  且背景/地台/轮廓光跟着换主题（`CostumeTheme.stagePalette` 只在 `.nonAR` 生效，真机 AR 背景仍是相机流）
- 端侧大模型：iOS 26 机型上「对话」应走 Foundation Models（`backendLabel` 显示设备端模型），
  回答不该是脚本话术；连续两轮失败后应自动降级为脚本且 `backendLabel` 如实写明"已转脚本"

这些条目在真机上没测过之前，`docs/reference_alignment.md` 里对应的行只能写 🟡，不许写 ✅。

## 5. 签名与发布（P5）

1. Apple Developer Program 账号 + App ID `com.princessar.app`
2. 证书/描述文件存 GitHub Secrets（base64），CI 中导入临时 keychain
3. `xcodebuild -exportArchive` 出 `.ipa` → `xcrun altool --upload-app` 到 TestFlight
4. App Store 素材：截图（AR 场景、舞蹈、马车入场）、隐私说明（**相机**用途必须写清"用于 AR 空间定位与公主放置"）、素材授权清单 `docs/asset_license_manifest.md`

## 6. 隐私与合规

- `NSCameraUsageDescription`：用于 AR 场景定位与 3D 公主呈现，不上传视频帧
- 若接入任何分析 SDK，需在隐私清单声明；首版建议零第三方 SDK
- 素材授权：发布包内所有素材必须 `commercial_use=true` 且 `redistribution_allowed=true`（`validate_assets.py --for-release` 强制）

## 7. 回滚

资源问题（比例/动画断裂/授权争议）优先回滚 `assets/export/*.usdz` 到上一版并重跑 `validate_usd.py`；代码问题回滚 tag，两者分开记录在 `docs/progress.md`。
