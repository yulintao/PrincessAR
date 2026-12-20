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
- 步骤：`xcodebuild -version` → 若存在 `ios/PrincessAR.xcodeproj` 则编译 + `xcodebuild test`；不存在时**明确输出"iOS project not generated yet (P2)"并成功退出**，不伪造构建成功
- 签名：使用 `secrets.BUILD_CERT_P12` / `secrets.PROVISION_PROFILE`，缺失时只做 unsigned 编译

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
