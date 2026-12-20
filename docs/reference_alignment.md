# 与 ChatGPT 参考实现的对齐表（reference_alignment）

参考文档：用户 2026-12-20 提供的分享对话 <https://chatgpt.com/share/6b27aad1-5d00-83ee-8995-ee764476a8ae>，
其中"给我一个方案，我直接让AI来做"那一轮给出的任务书已整理为 `docs/PROJECT_SPEC.md`（本仓库的需求基线）。

本表的作用：**逐条说明"参考实现要求什么 / 我们做到哪一步 / 没做到的为什么"**。
任何"已实现"都必须能在仓库里找到对应文件；任何"未实现"都必须写明原因和前置条件，不允许含糊。

状态含义：✅ 已实现且可验证 ｜ 🟡 部分实现（有真实代码，但缺资源/缺真机验收）｜ ❌ 未实现（有明确原因）

## 1. 项目定位与原则（§1–§2）

| 要求 | 状态 | 证据 / 说明 |
| --- | --- | --- |
| iOS 原生（Swift/SwiftUI/ARKit/RealityKit/AVFoundation/XCTest），不引入 Unity/Unreal | ✅ | `ios/PrincessAR/`，`Core/AR`、`Core/Animation`、`Core/Audio`、`UI` |
| Blender + MMD Tools + Python + PMX/VMD/USD/USDZ | ✅ | `tools/mmd_import`、`tools/motion_conversion`、`tools/usd_export`，全部真素材跑通 |
| Git + GitHub Actions + macOS Runner | ✅ | 私有仓库 `github.com/yulintao/PrincessAR`；`validate.yml`（Linux + Python 3.12）与 `ios-build.yml`（macos-latest，xcodegen + build + test）均已在 Actions 上真实运行，最新一轮 `BUILD SUCCEEDED` + `TEST SUCCEEDED`，64 条 XCTest / 1 skip / 0 失败（run 50617253823） |
| 每个阶段通过测试和验收才能进下一阶段 | ✅ | `docs/progress.md` 逐轮记录，`pytest tests/python` 45 项全绿 |
| 不能用预渲染视频代替 AR | ✅ | `validate_assets.py` 有专项门禁：导出目录里出现任何视频即判失败 |

## 2. 目录结构（§3）

| 要求 | 状态 | 说明 |
| --- | --- | --- |
| `ios/PrincessAR/{App,Core/{AR,Animation,Audio,Scene},Features/{Princess,Carriage,Dance},UI,Resources,Tests}` | ✅ | 全部存在；`Features/Carriage` 本轮补齐 |
| `assets/{source/{princess,horse,carriage,motions,audio},blender,intermediate,export,licenses}` | 🟡 | `princess`/`motions` 有真素材；`horse`、`carriage`、`audio` 目录尚未建（没有素材前不建空壳，避免"看起来像有资源"） |
| `tools/{setup,asset_discovery,mmd_import,motion_conversion,usd_export,validation}` | ✅ | 另有 `tools/common`（报告与 CLI 公共层） |
| `scripts/{setup_windows.ps1,validate_assets.py,convert_assets.py,build_ios.sh}` | ✅ | 另有 `scripts/ios_test.sh` |
| `docs/{architecture,requirements,asset_spec,conversion_guide,testing,deployment,progress}.md` | ✅ | 本轮再加 `PROJECT_SPEC.md` 与 `reference_alignment.md` |
| `.github/workflows/{validate.yml,ios-build.yml}` | ✅ | 未跑过 |
| `AGENTS.md`、`README.md`、`.gitignore` | ✅ | |

## 3. 核心功能（§4）

| 要求 | 状态 | 证据 / 缺口 |
| --- | --- | --- |
| 4.1 ARKit World Tracking、水平平面检测、点击放置、重新放置、重置、会话异常恢复、权限与设备能力检测 | 🟡 | 代码齐（`ARSessionController`/`ARPlacementManager`/`ARSceneManager`/`ARAvailability`），单测覆盖状态与仲裁；**真机从未运行**，平面检测效果无法在 Windows 断言 |
| 4.1 禁止用屏幕坐标代替真实 AR 定位 | ✅ | 放置走 raycast + ARAnchor，不用屏幕坐标叠加 |
| 4.2 加载本地 USDZ、完整骨骼 | ✅ | `PrincessAnastasia.usdz`：772 关节、74,904 点、83,493 三角；`PrincessAssetTests` 装载断言（已在 CI 模拟器上真实运行并通过：动画存在、包围盒 1.3–2.0 m） |
| 4.2 Idle / Walk 动作 | ✅ | `PrincessAnastasiaIdle.usdz`（61 帧 / 2.0 s 循环）、`PrincessAnastasiaWalk.usdz`（31 帧 / 1.0 s 一步态），由 `tools/motion_conversion/make_procedural_motions.py` 程序化生成（不用来源不明的 VMD，授权链干净），循环闭合 `max_matrix_delta=0`，WORKBENCH 渲染目视验收过。CI 上 `availableAnimations` 非空、播放请求被接受。**真机观感未验收** |
| 4.2 Dance 动作、动画切换、结束回 Idle | 🟡 | 烘焙进 USDZ 的 `Helltaker_like_dance_1min_1` 可播；清单只列这一条（不列没资源的按钮）。"结束回 Idle" 目前等价于回 rest pose |
| 4.2 **模型资源与动画资源分离管理** | 🟡 | 已落地：模型 `PrincessAnastasia.usdz`（含舞蹈）单独一个文件，idle/walk 各一个独立动作 USDZ，`AnimationClip` 用 `file:` 令牌区分，`RealityKitPrincessAnimator` 带缓存与预装载。关键坑已定位：动作 USDZ 必须带**真的被骨架形变的蒙皮图元**（用一个 4 顶点占位网格满足），否则 RealityKit 静默读不到动画。跨实体播放（把动作文件里的 `AnimationResource` 播到模型骨架上）在模拟器只能验证"请求被接受"，**关节是否真的对齐要真机** |
| 4.3 单指水平拖动旋转、双指缩放、单指放置、重置，手势不冲突 | 🟡 | `ARGestureController` + `GestureArbiterTests`（仲裁优先级、冲突拒绝）已覆盖逻辑；触摸手感与稳定性必须真机验收 |
| 4.4 舞蹈列表/播放/暂停/恢复/停止/结束回 Idle/多舞蹈扩展 | 🟡 | `DanceCatalog`（id 唯一、资源名非空校验）+ `AnimationManager`（注入 `playHook`/`stopHook`，全部可单测）；暂停/恢复依赖 RealityKit 控制器，未真机验证 |
| 4.4 舞蹈音乐同步 | 🟡 | 音乐已就位：`tools/audio/make_ambient_music.py` 程序合成 60 s / 22.05 kHz / 单声道 WAV（《冰公主主题》，2.6 MB，峰值 0.757 未削顶），`DanceCatalog.musicName` 指向它，`AudioManager.playMusic` 支持 wav。CI 里 AVFoundation 能打开且格式合法、play 路径通。**与舞蹈的逐帧对齐（偏移 <100 ms）只有真机能验收** |
| 4.5 马车入场（马匹奔跑、车轮、由远及近、减速、停车、开门、下车、到位） | 🟡 | 流程 + 画面都有了：`CarriageEntranceStateMachine`（6 阶段、掉帧补阶段、abort/reset）+ `CarriageMotion`（缓出驶入、车轮转角与行程一致、车门只在停车后开、下车位移归零）+ `CarriageController`（写 RealityKit 变换、11 节点契约校验）+ 积木马车与积木马同一份 USDZ（74,868 B / 3,868 三角，马腿是 4 个 pivot）。马匹步态 `HorseGait` 改为按行程+速度算对角小跑，停稳自动站住。**仍是积木画质**：三节腿、无关节、无慢走/受惊步态；真机观感未验收 |
| 4.6 UI 不遮挡主体，含放置提示、跳舞、舞蹈选择、音乐控制、重置、加载、错误 | 🟡 | 状态横幅、重置/音乐/舞蹈/马车按钮、舞蹈选择面板、音量滑杆（音乐开启时才出现）、加载遮罩、错误弹窗都已在。淡入淡出已做（`AudioFade` smoothstep + `fadeOutAndStop`）。缺的是**真机上的遮挡实测**（HUD 是否压到公主）与淡变的实听手感 |

## 4. 资源自动化（§5）

| 要求 | 状态 | 说明 |
| --- | --- | --- |
| 5.1 素材检索 + 授权记录（含 commercial / modification / redistribution / download_status） | 🟡 | `assets/licenses/` + `validate_assets.py` 门禁已实现；真实记录只有 CC0 舞蹈（DiSK）与自建占位 rig。**公主 PMX 授权未知**（`_pending_user_supplied_anastasia.json`，`release_blocking: true`）；horse / carriage / audio 尚无记录 |
| 5.1 禁止绕过登录/破解/访问限制；授权不明不进发布包 | ✅ | 工具链里没有任何绕登录逻辑；发布门禁会拒绝 `release_blocking` 素材，当前发布包因此不包含公主模型 |
| 5.2 PMX 导入 + 骨骼/贴图/材质/比例检查 + 保存 blend + 报告 | ✅ | `tools/mmd_import/import_pmx.py`、`pmx_import_anastasia.json`（20/20 人形、1.6001 m、21 贴图全缺） |
| 5.3 VMD 导入 + 骨骼名检查 + 匹配率 + 烘焙 + 报告 | ✅ | `import_vmd.py`，`vmd_bake_anastasia.json`（alias 44 / match_rate 1.0 / 52 骨 / 655,928 关键帧）；踩过的坑见 `docs/conversion_guide.md` §3.1、§8 |
| 5.3 处理骨骼映射/坐标系/比例/帧率/四元数/根位移/曲线/烘焙 | ✅ | 坐标与比例：`--scale 0.06` + `--motion-scale` 必须一致；帧率：导出侧 `--resample-fps 15`；四元数与根位移：烘焙成 fcurve 后按 USD SkelAnimation 采样 |
| 5.4 USD 可解析、几何/骨骼/动画/材质存在、不能只看扩展名 | ✅ | `tools/validation/validate_usd.py` 真打开 stage：`sampled_time_count`、`skeleton_joint_samples`、`material_count`、`meshes_with_bound_material` |
| 5.4 RealityKit 真机播放作为最终验收 | ❌ | 无 macOS / 无 iPhone，**从未做过**。这一条不能靠任何本地渲染替代 |
| 贴图缺失时的可用性 | 🟡 | 参考实现没提；我们补了"按材质名平涂"（`apply_flat_palette.py` + `flat_palette.json`，39 材质，已进 USDZ）。原图缺失导致的眼部细节弱已写进 `docs/progress.md` 轮次 4 |

## 5. 代码架构（§6）

| 模块 | 状态 | 文件 |
| --- | --- | --- |
| ARSessionController | ✅（可单测部分） | `Core/AR/ARSessionController.swift`（注入 `ARSessionBacking`） |
| ARSceneManager | ✅ | `Core/AR/ARSceneManager.swift` |
| ARPlacementManager | ✅ | `Core/AR/ARPlacementManager.swift` |
| ARGestureController | ✅ | `Core/AR/ARGestureController.swift` |
| PrincessController | ✅ | `Features/Princess/PrincessController.swift`（可注入 `initialEntity`） |
| AnimationManager | ✅ | `Core/Animation/AnimationManager.swift` + `PrincessAnimator.swift` |
| AudioManager | 🟡 | `Core/Audio/AudioManager.swift`（`AudioPlaying` 可注入）；无音频资源 |
| SceneStateMachine（8 态，可追踪，防多动画抢骨骼） | ✅ | `Core/Scene/SceneStateMachine.swift` + `SceneState.swift`，迁移表 + history + 观察者 |
| 入场状态机 | ✅（逻辑） | `Features/Carriage/CarriageEntranceStateMachine.swift` |

## 6. 阶段（§7）

| 阶段 | 状态 | 说明 |
| --- | --- | --- |
| P0 环境检查 | ✅ | `assets/intermediate/reports/p0_environment.json`：Win11 LTSC 26100、Python 3.13.12、Blender 5.3.1、MMD Tools 4.5.14、Git 2.54.0；**没有 xcodebuild** |
| P1 资源转换工具 | ✅ | 真 PMX + 真 VMD 全链路打通，39→45 项 pytest |
| P2 iOS AR MVP | 🟡 | 9 个 XCTest 文件共 64 条，已在 GitHub Actions 的 macOS 模拟器上真编译真跑（1 条真机用例按设计 skip）；**真机验收仍未做**，这是它还是 🟡 的唯一原因 |
| P3 马车入场 | 🟡 | 状态机 + 单测完成；资源与动画为 0，画面未实现 |
| P4 产品完善 | ❌ | 依赖 P3 |
| P5 发布准备 | ❌ | 依赖 P2 真机 + 授权确认（当前 `release_blocking` 未解除） |

## 7. 测试（§8）

| 要求 | 状态 | 说明 |
| --- | --- | --- |
| Python：PMX/VMD 解析、模型完整性、贴图路径、骨骼映射、帧数、USD 解析、授权检查 | ✅ | `pytest tests/python` 45 passed（含 `usd_validate_*` 采样闸门、调色板合法性、视频门禁） |
| iOS：场景初始化、模型加载、动画资源、状态切换、手势、音频、重置 | ✅ | `Tests/` 9 个文件 64 条在 CI macOS runner 上全部执行（`TEST SUCCEEDED`）；AR 跟踪本身仍只能靠真机 |
| 真机：平面检测、比例、定位稳定性、旋转/缩放、舞蹈、流畅度、长时间稳定 | ❌ | 无设备 |
| 不能把 Windows/模拟器结果标成真机通过 | ✅ | `docs/testing.md` 明确分区；`scripts/ios_test.sh` 在 Windows 直接 `exit 3` 而不是假装通过 |

## 8. 已知阻塞与前置条件（按解除顺序）

1. **真机 iPhone**：CI 已给出"能编译、67 条测试能跑"，但独立动作 USDZ 在真机上是否按关节名正确绑定（画面不炸、不 T-pose）、以及 5.4 的真机验证仍必须上真机才能定。
2. **iPhone 真机**：决定 AR 体感、比例、稳定性、手势冲突的最终判定。
3. **公主 PMX 授权**：决定能否进发布包（当前只能本地验证）。
4. **缺的资源**（马车、马匹）：决定 P3 的画面；idle/walk 已用程序化动作补齐，舞蹈音乐已程序合成。
5. 贴图：原作者贴图缺失，已用自绘平涂替代；要还原原画必须补贴图。
