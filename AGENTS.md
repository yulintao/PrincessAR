# AGENTS.md — PrincessAR 开发规则（给 AI Agent 与人类协作者）

本文件是本工程的**操作契约**。任何 Agent 接手本仓库前先读完这里，再读 `docs/`。

需求基线是 `docs/PROJECT_SPEC.md`（来源见该文件头部）：与本文件冲突时以 `PROJECT_SPEC.md` 为准；
凡无法满足的条目必须写进 `docs/reference_alignment.md` 的对齐表，不允许默默跳过或含糊带过。

## 1. 项目一句话

用 iPhone 摄像头 + ARKit/RealityKit 把二次元 3D 公主放进现实空间：马车入场、公主下车、360° 观察、舞蹈互动。**不是预渲染视频，也不是屏幕贴图伪 AR。**

## 2. 环境分工（不可混淆）

| 角色 | 机器 | 能做什么 |
| --- | --- | --- |
| 主开发环境 | Windows（`YULINTAO`，`C:\Users\yulintao\Doubao\chats\2026-12-20\new-chat-1\PrincessAR`） | 资源转换、工具链、Python 测试、Unity 之外的一切 Blender 工作 |
| 构建环境 | macOS + Xcode，或 GitHub Actions macOS runner | 编译、签名、真机部署、RealityKit 真机验收 |

- **Windows 不能构建 iOS**：不允许在 Windows 上声称"构建通过"。模拟器结果 **不等于** 真机验收。
- Windows 上 shell 只有 PowerShell（Bash 被禁用），脚本用 `.ps1`，不要用 `export`、`<<EOF`、`&&`（5.1 不支持）。

## 3. 硬性禁止（违反即视为任务失败）

1. 禁止用预渲染视频、截屏、屏幕坐标贴图冒充 AR 实现。
2. 禁止绕过登录、破解、绕过访问限制下载素材。
3. 禁止虚构"下载成功""已有授权""素材可用"。
4. 禁止把未验证的 USDZ 标记为"可用"（必须有 `validate_usd.py` 报告 + 真机播放记录）。
5. 禁止把模拟器结果标记为真机验收结果。
6. 禁止编造不存在的第三方 API / 库 / 工具版本。
7. 禁止在 `Code/` 里留下不能编译的代码后声称"模块完成"。

## 4. 工作顺序

```
P0 环境  →  P1 资源工具  →  P2 iOS AR MVP  →  P3 马车入场  →  P4 完善  →  P5 发布
```

- 每个阶段先写/更新 `docs/progress.md`，再做，再自测，再记录。
- **第一轮只做 P0 + P1**，完成后停下来等用户确认，不许自行进入 P2。

## 5. 每次改动的自检清单

```powershell
# 1) 环境报告
e:\ProgramData\miniconda3\python.exe tools\setup\check_environment.py

# 2) 授权/素材门禁（含 manifest 刷新）
e:\ProgramData\miniconda3\python.exe scripts\validate_assets.py

# 3) Python 测试
e:\ProgramData\miniconda3\python.exe -m pytest tests\python -q

# 4) （可选）端到端转换冒烟
e:\ProgramData\miniconda3\python.exe scripts\convert_assets.py `
  --pmx "assets\source\motions\Helltaker_CC0\Balloon\Balloon.pmx" `
  --vmd "assets\source\motions\Helltaker_CC0\Balloon\Balloon_shake.vmd" `
  --name balloon --out-dir "assets\export\samples"
```

全绿（`passed` 或 `passed_with_warnings`）才算改完。报告在 `assets/intermediate/reports/`。

## 6. 素材规则（来源与授权）

- 每个素材必须在 `assets/licenses/<id>.json` 里有记录，字段至少包含：
  `name/type/source_url/author/license/commercial_use/modification_allowed/redistribution_allowed/download_status`。
- 三个权限字段是**三态**（`true` / `false` / `null`）。`null` 只允许出现在未下载的候选素材上。
- 授权不明或 `commercial_use=false` 的素材**不得进入发布包**（`validate_assets.py --for-release` 会拦）。
- `assets/source/` 下任何没有记录的文件都会被 `scan_assets.py` 标出来，不要绕过。
- 记录要留证据（`license_evidence`）与校验和（`package_sha256` / `source_published_md5`）。

## 7. 转换链（当前已验证的真实链路）

```
PMX ──mmd_tools.import_model──▶ Blender(.blend)
      └─ 结构检查：骨骼/顶点/材质/贴图/包围盒高度/标准人形骨骼命中

VMD ──mmd_tools.import_vmd──▶ Action ──逐帧采样烘焙──▶ 确定性 fcurve
      └─ 检查：骨骼匹配率 ≥0.85、帧数、中间帧确有位移

Blender ──wm.usd_export(export_animation=True, export_armatures=True)──▶ .usdz
      └─ pxr 校验：默认 prim / Mesh / 三角面 / UsdSkel 骨骼与关节 /
         时间轴采样 / 材质绑定 / 帧跨度与 VMD 一致
```

- USD 导出算子参数名在 Blender 4.x 与 5.x 之间**变过**（`export_animations` → `export_animation`，`export_skels` → `export_armatures`）。`export_usd.py` 用 `OPTION_CANDIDATES` 做语义映射，不要写死单一名。
- **Blender 4.4+ 的 slotted action 陷阱（踩过一次，很隐蔽）**：`animation_data.action = action` 之后若不设 `animation_data.action_slot`，动作**不求值**（姿态停在 rest pose），USD 导出会生成一个**空的 SkelAnimation**，而导出阶段依旧报成功。对策：`import_vmd.bind_action_slot()` 显式绑槽；`export_usd.py` 导出前用"两帧姿态是否有非 rest 骨骼"做预检；`validate_usd.py` 单独检查 SkelAnimation 的 `rotations/translations` 时间采样（`skeleton_joint_samples`），**不要**把 blendShapeWeights 采样当成骨骼动画证据。
- `bpy.ops.wm.read_factory_settings(use_empty=True)` 会**注销已启用的插件**：必须先 `reset_scene()`，再 `enable_mmd_tools()`。
- MMD Tools 依赖 `opencc`。不要用 C++ 版 `opencc`（它不认 `data/opencc/t2jp` 这种配置路径），要用 addon 自带 wheel `opencc_python_reimplemented`，装到 `assets/vendor/blender_py313`，并在脚本内 `sys.path.insert` 后启用。
- `PYTHONPATH` 对 Blender 内嵌 Python 无效；`--factory-startup` 不加载用户 startup 脚本。别浪费时间。

## 8. 已知阻塞（写进记录，不要假装不存在）

- **公主角色 PMX 未获得**：niconico 官方 Alicia Solid、VRoid Hub、Sketchfab、Booth 均需登录；GitHub 公开仓库只有非角色测试模型（`CrystalCluster.pmx`）。按规则不能绕登录。→ 需要用户手动下载后交给 `scripts/convert_assets.py`，或用户提供自有/已购模型。
- 当前 P1 的"完整 PMX 转换验证"由 CC0 气球配件模型完成（真实素材、真实链路），**它没有标准人形骨骼，不能承载舞蹈动作**。

## 9. 目录职责

```
ios/PrincessAR/{App,Core/{AR,Animation,Audio,Scene},Features/{Princess,Carriage,Dance},UI,Resources,Tests}
   iOS 源码（P2 起）。SwiftUI + ARKit + RealityKit，MVVM + Controller + Manager。
assets/source/{princess,horse,carriage,motions,audio}
   原始素材（不入库大文件）。每个都要有 licenses 记录。
assets/blender          Blender 场景/脚本素材
assets/intermediate     中间产物（.blend、报告 JSON）
assets/export           交付产物（.usdz）
assets/licenses         授权清单（唯一真相源）
assets/vendor           项目内 vendored python 包（不提交）
tools/{setup,asset_discovery,mmd_import,motion_conversion,usd_export,validation}
   所有自动化工具（Blender 侧脚本必须能 `--background --factory-startup` 无头运行）
scripts/                面向人的入口（setup_windows.ps1 / convert_assets.py / validate_assets.py / build_ios.sh）
tests/python            pytest（不依赖 Blender 的部分）
docs/                   架构、需求、资源规范、转换指南、测试、部署、进度
```

## 10. 报告与状态语义

`tools/common/reports.py` 的 `Report` 是所有工具的契约：

- `severity="error"` 的检查失败 → 阶段 `failed`，流水线**必须停**。
- `severity="warn"` 失败 → `passed_with_warnings`，允许继续但要写进进度。
- 每个阶段都要写 JSON 报告，路径在 `--report`，不允许只在 stdout 打印结论。

## 11. 交付纪律

- 每个阶段交付：源代码 + 目录 + 安装运行说明 + 自动化脚本 + 测试报告 + 已知问题 + 下一阶段清单。
- 所有依赖记录版本；所有素材记录来源；所有阶段结果更新 `docs/progress.md`。
- 遇到环境阻塞：写阻塞原因 + 给可执行替代方案 + **继续做不依赖该环境的任务**。
