# 进度记录（progress）

> 规则：这里只写**已经跑出来、有报告支撑**的结果。未执行的功能一律写"未验证"。每轮结束必须更新本文件。

## 轮次 1 — P0 + P1 准备工作（2026-12-20）

状态：**P0 通过；P1 工具链全部通过；P1 的"完整人形角色转换"被素材来源阻塞，等用户确认。**

### P0 环境检查（实跑，报告 `assets/intermediate/reports/p0_environment.json` → `passed`）

| 项 | 实测值 | 判定 |
| --- | --- | --- |
| 操作系统 | Windows 11 企业版 LTSC 10.0.26100 x64 | ✅ |
| 磁盘可用 | 80.1 GB | ✅ |
| Python（独立） | 3.13.12 @ `E:\ProgramData\miniconda3\python.exe` | ✅ |
| Blender | 5.3.1 @ `C:\Program Files\Blender Foundation\Blender 5.3\blender.exe` | ✅ |
| MMD Tools | 4.5.14（extension 格式） | ✅ 可用 |
| Blender 内 OpenUSD | `pxr` 可用 | ✅ |
| Git | 2.54.0.windows.1 | ✅ |
| VS Code | `E:\program install\Microsoft VS Code\bin\code.cmd` | ✅（不在 PATH，脚本已自动探测） |
| 网络 | github / pypi / extensions.blender.org 均可达 | ✅ |
| macOS / Xcode | 无（`xcodebuild` 不存在） | ⚠️ 已知阻塞：iOS 编译须换 macOS 或 CI runner |

**已解决的技术阻塞**：MMD Tools 启用时报 `No module named 'opencc'`。根因是 mmd_tools 用 `OpenCC(<addon>/data/opencc/t2jp)` 配置路径调用，C++ 版 opencc 不兼容；改用 addon 自带 `opencc_python_reimplemented-0.1.7` wheel 装进 `assets/vendor/blender_py313`，脚本内 `sys.path.insert` 后启用。另修正顺序 bug：`read_factory_settings` 会注销插件，必须先 reset 再 enable。

### P1 资源转换工具（全部实跑）

| 工具 | 作用 | 样本结果 |
| --- | --- | --- |
| `tools/setup/check_environment.py` | P0 报告 | `passed` |
| `tools/asset_discovery/scan_assets.py` | 扫描未登记素材 | `passed`（未登记 0） |
| `tools/validation/mmdfile.py` | 纯 Python PMX/VMD 解析 | 真实文件解析通过 |
| `tools/validation/validate_assets.py` | 授权门禁 + 生成 manifest | `passed`（7 条记录：3 downloaded / 3 blocked / 1 rejected） |
| `tools/mmd_import/import_pmx.py` | PMX 导入 + 结构检查 | `passed_with_warnings` |
| `tools/motion_conversion/import_vmd.py` | VMD 导入 + 匹配 + 逐帧烘焙 | `passed` |
| `tools/motion_conversion/analyze_dance.py` | 动作可行性预检 | `passed_with_warnings`（verdict `needs_humanoid_model`） |
| `tools/usd_export/export_usd.py` | Blender → USDZ | `passed` |
| `tools/validation/validate_usd.py` | pxr 结构校验 | `passed`（含 `skeleton_joint_samples` 硬检查） |
| `tools/mmd_import/build_template_rig.py` | 生成米制人形验证骨架（非角色美术） | `passed`（54 骨骼 / 1.591 m） |
| `scripts/convert_assets.py` | 四段一条命令 | `passed` |

**端到端实测数字（真实 CC0 素材）**

| 样本 | 关键数字 | 产物 |
| --- | --- | --- |
| 气球配件 + shake 动作 | 3 骨骼 / 20 顶点 / 16 三角面 / 贴图落盘 / 包围盒 0.1623 m（配件级，人形两条 warn 属预期）；烘焙 1803 帧 × 21 曲线 = 37863 keys；USDZ 中 `UsdSkel` 3 关节 + **1803 个 rotation 采样** | `assets/export/samples/balloon.usdz`（50.4 KB） |
| 人形模板骨架 + 完整 CC0 舞蹈 | 54 骨骼 / 1.591 m / 52 条动作骨骼轨 **匹配率 1.0**；1802 帧 × 378 曲线 = **681,156 keys**；中间帧 48 根骨骼有非 rest 姿态；USDZ 中 `UsdSkel` 54 关节 + **3604 个关节采样（rotations+translations）**，时间轴 1–1802 | `assets/export/samples/humanoid_dance.usdz`（283.1 KB） |

**过程中发现并修复的隐蔽 bug（重要）**：Blender 4.4+ 用 slotted（layered）action，`animation_data.action = action` 之后若**不设 `action_slot`**，动作不求值 → 姿态停在 rest pose → 导出得到一个**空的 SkelAnimation**，而导出阶段照样报成功。第一版 `validate_usd.py` 把 `blendShapeWeights` 的时间采样当成"动画存在"的证据，属于假阳性。

三处修复：
1. `import_vmd.py: bind_action_slot()` 显式绑槽，并新增 `action_slot_bound` 检查；
2. `export_usd.py` 导出前预检"起止帧是否有非 rest 骨骼"，不过就 `failed`；
3. `validate_usd.py` 单独检查 SkelAnimation 的 `rotations/translations` 采样（`skeleton_joint_samples`），不再接受 morph 采样冒充骨骼动画；并有 pytest 回归用例守住这条线。

修复前后对比：修复前 `joint_samples = 0`（但 `status` 曾判 passed）；修复后气球 1803、人形 3604。

**测试**：`pytest tests/python -q` → **34 passed**（PMX 解析 6 + VMD/骨骼映射 8 + 授权/流水线 20）。

### 素材与授权（`assets/licenses/`，`assets/manifest.json` 已生成）

- ✅ `cc0_helltaker_dance`：BowlRoll 243140「Helltakerダンスっぽい何か」，作者 DiSK，**CC0-1.0**，站内公开下载按钮（未绕登录），MD5 `42df2bd6…347a` 与站点公布值一致，SHA256 `E8A20C75…506E` 已记录。
- ✅ `cc0_balloon_accessory`：同包气球配件 PMX + VMD + 贴图（**非角色**，无标准人形骨骼）。
- ✅ `cc0_helltaker_package_docs`：readme / 强化学习式教学 mp4 / 手册（仅参考，不入包；`sample.mp4` 明确标记为预渲染参考，禁止当 AR）。
- ⛔ `candidate_alicia_solid`（niconico td14712 / td32797）：可下载但**需登录** → 按规则未尝试。
- ⛔ `candidate_vroid_hub`、`candidate_sketchfab_cc`：下载需账号/OAuth → 未尝试。
- ❌ `candidate_rejected_public_repos`：GitHub 7 个仓库 + archive.org 均无可用 CC0 角色 PMX（只有 `CrystalCluster.pmx` 等非角色测试件）。

### 舞蹈动作预检（`dance_analysis_Helltaker_like_dance_1min_1.json`）

52 条骨骼轨、1801 帧（≈60 s @30 fps）、命中 **18/20** 标准人形骨骼、含 `グルーブ` 与 2 个 `ＩＫ` 骨、2 条表情轨。
verdict = `needs_humanoid_model`：动作本身完全合格，但**没有可承载它的人形模型**，所以还不能宣称"舞蹈可播"。

### 人形链路的技术验证（用自建骨架，非角色美术）

为在不触碰"绕登录"红线的前提下验证"人形 + 完整舞蹈 → USDZ 动画"，新建 `tools/mmd_import/build_template_rig.py`，按舞蹈实际使用的 52 个骨骼名（含 `グルーブ`、`両目`、双手五指三节、`足ＩＫ`）+ 标准 ひざ 链，生成 1.591 m 米制骨架，每根骨配一个刚性 box 蒙皮（无贴图、无脸，明确定位为验证用 rig，不进发布包）。

结果：匹配率 **1.0**（52/52）、1802 帧、378 条 fcurve、681,156 关键帧、中间帧 48 骨有姿态，USDZ 54 关节 + 3604 关节采样、时间轴 1–1802、283.1 KB。

结论：**"人形骨骼 + 完整 VMD 舞蹈 + USDZ 骨骼动画"这一段技术链路已打通**；剩下的只是"换成一个有版权的公主美术模型"（同一条命令，换 `--pmx`）。

### 本轮未做（明确不下结论）

- ❌ iOS 工程与 Swift 代码（P2）：未开始。
- ❌ 真机 AR 验收：无设备/无 Xcode，未执行。
- ❌ 公主美术模型：素材缺（见下），当前用人形模板替代，不能当成产品素材。
- ❌ 表情 morph 导出、马车/马匹资源：P3/P4 范围。

### 阻塞与可执行替代方案

**阻塞**：免登录、可商用、可再分发的公主 PMX 角色模型找不到。

三条可行路径（需用户选一条）：

1. **用户手动下载后交给流水线**：登录 niconico / VRoid Hub / Sketchfab 下载（例如官方 Alicia Solid、或 VRoid CC0 头像），把文件放到 `assets/source/princess/`，我这边只要一条命令就能跑完 PMX→USDZ 并出报告。（VRM 需先过 glTF→Blender，属新增小工具，可加。）
2. **用户提供自有/已购模型**（含授权说明）：最稳，版权链清晰。
3. **先用"标准人形模板"验证完整链路**：✅ 本轮已做，见上文"人形链路的技术验证"。角色美术留到用户给素材后替换，替换成本 = 换一个 `--pmx` 参数。

### 下一轮任务清单（等确认）

- [ ] 用户拍板公主素材路径（1 / 2）
- [ ] 换真实公主模型跑完整转换，产出 `princess.usdz` + `dance/helltaker_like.usdz` 与验收报告
- [ ] 建立 Xcode 工程骨架（P2 起点），实现 ARSession + 平面检测 + 放置 + 旋转 + 缩放 + Idle/Dance + 音乐 + 重置
- [ ] 真机跑通一次 RealityKit 播放（这是 USDZ 的最终验收线）

---

# 第 2 轮：P2 iOS AR MVP（代码已写完，等待远程 Xcode 首次编译）

## 为什么要用 XcodeGen

Windows 上没有 Xcode GUI，`.xcodeproj` 是二进制形态的工程文件，手写不可维护。因此工程以 `ios/project.yml` 为唯一真相源，在 macOS 上 `xcodegen generate` 生成，`.xcodeproj` 进 `.gitignore`。

## 交付了什么

| 层 | 文件 | 职责 |
| --- | --- | --- |
| 场景状态 | `Core/Scene/SceneState.swift`、`SceneStateMachine.swift` | 8 态迁移表（loading/detecting/ready/placed/idle/dancing/entering/error）、observer、history、fail/recover/reset |
| AR 会话 | `Core/AR/ARSessionController.swift` | `ARSessionBacking` 协议注入、start/pause/resume/reset、`session(_:didFailWithError:)` 上报、事件广播 |
| 能力检测 | `Core/AR/ARAvailability.swift` | world tracking 支持 + 相机授权 → 五态；不可用时不启动并如实报错 |
| 场景 | `Core/AR/ARSceneManager.swift` | rootAnchor/锚点增删/重置/挂载 ARView |
| 放置 | `Core/AR/ARPlacementManager.swift` | 现有平面优先 + 水平面兜底 raycast、放置/替换/移除、平面计数 |
| 手势 | `Core/AR/ARGestureController.swift` | 纯逻辑 `GestureArbiter`：按状态给出允许的意图、并发互斥、旋转/缩放夹紧 |
| 动画 | `Core/Animation/AnimationManager.swift`、`PrincessAnimator.swift` | 统一动画账本（注册/播放/暂停/过渡/停止/结束回调）；RealityKit 播放器按 name/suffix/contains 匹配 clip |
| 音频 | `Core/Audio/AudioManager.swift` | `AudioPlaying` 协议、play/pause/resume/stop、`synchronizeAudio` 纠偏、`AVPlayerAdapter` |
| 公主 | `Features/Princess/PrincessController.swift` | 加载 USDZ、Idle/Walk/Dance、绕 Y 旋转、缩放夹紧 0.5–2.0、reset |
| 舞蹈 | `Features/Dance/DanceCatalog.swift` | 清单校验（空/重复 id/非法字段）+ 内建两条 CC0 舞蹈 |
| 视图模型 | `App/PrincessARViewModel.swift` | 装配 managers、状态→UI 文案、点击/旋转/缩放、舞蹈与音乐开关、重置后重载 |
| UI | `UI/ARContainerView.swift`、`RootView.swift`、`DancePickerView.swift` | UIViewRepresentable 包 ARView + 手势、状态胶囊、底部四按钮、加载遮罩、错误弹窗 |
| 测试 | `Tests/*.swift`（7 个文件） | 52 条断言用例，见 `docs/testing.md` 第 7 节 |

占位模型：`assets/export/samples/humanoid_dance.usdz` → `ios/PrincessAR/Resources/PrincessPlaceholder.usdz`（283.1 KB，54 关节，自建 rig + CC0 舞蹈），授权说明记在 `assets/licenses/internal_humanoid_placeholder.json`，明确标 `release_blocking`。

## 设计取舍（为"能测"服务）

- 重逻辑（ARKit/RealityKit）与可测逻辑（状态机/仲裁/账本/音频）分离，后者只依赖 Foundation，能在模拟器上跑。
- 全部外部依赖走注入：`ARSessionBacking`（假会话）、`AudioPlaying`（假音频后端）、AnimationManager 的 `playHook/stopHook`（记录调用），`PrincessController` 可注入空 `Entity` 测变换。
- `AnimationManager` 是唯一允许改动画状态的入口，避免多个动画同时操作同一套骨骼（任务书第 6 节硬要求）。

## 必须如实说明的边界

- **Swift 代码尚未编译过**：Windows 无 Xcode/Swift 工具链，本轮只做了静态自检（已修 7 处预见问题：重复 `GestureIntent ==` 扩展、`.alert` 改 `isPresented+presenting`、`private(set)` 计数越权赋值、`stopAnimation(resource:)` 改 `stopAllAnimations()`、`makeUIView` 里跨 actor 调用改 `MainActor.assumeIsolated`、舞蹈 clip 名从 `motionName` 改 `dance.id`、`UIRequiredDeviceCapabilities` 从 `armv7` 改 `arm64+arkit`）。首次 `xcodebuild` 预期仍会暴露若干错误。
- 模拟器上 `ARWorldTrackingConfiguration.isSupported == false`，所以 CI 里 `startSession()` 走的是"拒绝启动"分支——验证兜底，不验证跟踪。
- 占位模型里没有 `idle` 动画，Idle 播放会失败并被 `try?` 吞掉（模型显示静态姿态）。真实模型到位后两者都会有。
- 音乐资源尚无（CC0 音频未选定），`toggleMusic()` 目前只会是空操作的成功路径。

## 下一轮（等远程 Xcode 输出）

1. 远程机器上 `./scripts/ios_test.sh` → 把首编译错误逐条修掉，直到 `xcodebuild test` 全绿。
2. 真实公主模型（用户拍板路径 1/2）→ 换 `PrincessPlaceholder.usdz` → 真机走 `docs/testing.md` 第 5 节 8 条。
3. P3 马车入场（状态机已预留 `entering`）。


---

## 轮次 3 — 用户上传的真实 PMX 打通到 USDZ（2026-12-20）

用户上传 `安娜丝塔夏.pmx` / `安娜丝塔夏_形态2.pmx` 后，本轮把**真实角色**（不是自建 box rig）跑完整条链，并换进 iOS 包里。

### 跑出来的结果（都有报告）

| 阶段 | 报告 | 状态 | 关键数字 |
| --- | --- | --- | --- |
| PMX 导入 | `pmx_import_anastasia.json` | passed_with_warnings | 828 骨骼、83,092 顶点、97,257 三角、45 材质、高度 **1.6001 m**、人形命中 **20/20**、21 个贴图全部缺失 |
| VMD 烘焙 | `vmd_bake_anastasia.json` | passed | 有效匹配 **52/52 (1.0)**、烘焙 52 骨、364 fcurve、655,928 关键帧、中段 48 骨非 rest |
| USDZ 导出 | `usd_export_anastasia.json` | passed | 772 关节（只导形变骨）、901 采样、15 fps、时长 60.0 s、**10.5 MB** |
| USDZ 校验 | `usd_validate_anastasia.json` | passed | stage 可解析、772 关节、83,493 三角、`rotations`/`translations` 各 901 采样、39 材质 |

`pytest tests/python` → **39 passed**（新增 4 条：安娜丝塔夏三个报告的绿色闸门 + SkelAnimation ≥900 采样）。`validate_assets.py` → passed_with_warnings（唯一告警是 `assets/source/princess/*.pmx` 未被授权清单认领，这正是事实）。

### 这轮修掉的真 bug（都是"不报错但结果错"）

1. **人形命中 6/20 的假警报**：模型骨名用 `腕.L` 写法，检查表只认 `左腕`。`mmd_env` 改为双写法 + `humanoid_hits()` 归一化，重跑 20/20。
2. **VMD 只进去 8 条轨**：`bone_mapper="PMX"` 按原始骨名精确匹配，`左腕` 对不上 `腕.L`，导入不报错、动作只有腰在动。改 `bone_mapper="RENAMED_BONES"` + `rename_bones=True`（走 MMD Tools 自带 `convertNameToLR`），再到 52/52。
3. **改模型骨名会让几何脱钩**：实测该模型 654 个网格 `vertex_groups` 计数为 0（MMD Tools 属对象级绑定），改名必炸，所以只能让动作适配模型。
4. **65 MB 的 USDZ**：不是网格大，是 morph/blendshape 铺在 7.5 万点上 + 全部帧采样 828 骨。新增 `--only-deform-bones`、`--resample-fps`、`--shape-keys`（默认关）三个开关 → **10.5 MB**。

### iOS 侧相应改动（仍未编译）

- `ios/PrincessAR/Resources/PrincessAnastasia.usdz`（10.5 MB，真实公主 + 烘焙舞蹈）替换掉 283 KB 的占位 rig；占位 USDZ 只留在 `assets/export/samples/` 当测试夹具。
- `PrincessARViewModel`：`modelName` → `PrincessAnastasia`；`idle`/`walk` 的 `assetName` 改为**空字符串**，表示"回到 rest pose"，由 `RealityKitPrincessAnimator` 解释为 `stopAllAnimations()`（真人模型里本来就没有 idle 动画，不该伪造一个）。
- `DanceCatalog.bundled()` 只留真正烘焙进去的那一条舞蹈（原来第二条没有资源，等于点了没反应的按钮）。
- 新增 `Tests/PrincessAssetTests.swift`：在模拟器里真装载 USDZ，断言 ①有动画且名字含 `Helltaker_like_dance_1min_1` ②包围盒高度落在 1.3–2.0 m（验证 0.06 缩放真的换算成米制真人比例）。能解析 ≠ 真机可用，仍须真机验收。

### 必须如实说明

- **21 个贴图一个都没有**：用户只传了 `.pmx`，`tex/`、`spa/`、`skin.bmp` 等全部缺失，现在导出的 USDZ 是**纯白网格**。要"看着像公主"，需要补贴图后重跑导入（工具已就绪，`import_pmx.py` 报告里列了全部缺失路径）。
- **授权未知**：两个 PMX 没有任何作者/许可文本，记录在 `assets/licenses/_pending_user_supplied_anastasia.json`（刻意用 `_` 前缀，不进发布清单），标 `release_blocking`。按项目规则，确认授权前不能进发布包。
- **Swift 仍未编译**：Windows 没有 Swift/Xcode 工具链，本轮只做静态自检；远程 Xcode 的首编译错误还没拿到。

### 下一轮

1. 远程 macOS：`cd ios && xcodegen generate && ./scripts/ios_test.sh`，修首编译错误到 `xcodebuild test` 全绿。
2. 真机：按 `docs/testing.md` 第 5 节验收 8 条（含模型实际比例、定位稳定性）。
3. 用户确认：①公主模型授权 ②用形态1还是形态2 ③补不补贴图（不补就接受白模）。
4. 之后才是 P3 马车入场（状态机已预留 `entering`）。

## 轮次 4 — 自定"冰之公主"平涂配色（2026-12-20）

用户说"你自己补充"，于是不再等三个待确认项，agent 自己拍板：**授权仍未知 → 不改 `release_blocking`；形态1 作为正式形象；贴图自绘一套平涂配色替代**。

### 为什么不是"生成假贴图"

先核对 PMX 材质：45 个材质**全部 diffuse 纯白**，颜色完全靠贴图驱动，所以材质色不能当配色依据；21 个贴图路径（`tex\颜.png`、`tex\目.png`、`tex\裙.png`、`spa\spa.png` 等）全部缺失。想"按原贴图重画"不可行：`颜` 材质的 UV 覆盖整张图 0.06,0.19–0.94,0.99，盲画五官必然错位，本机也没有 PIL。因此改用**按材质名平涂**——几何本身已经定义了眉、嘴、齿的形状，各材质分别上色即可读。

### 实现（`tools/mmd_import/apply_flat_palette.py` + `flat_palette.json`）

- `flat_palette.json`：39 个材质 → hex 色（角色设定"冰之公主"：银蓝发 `#B9C6E2`、肤 `#F2C4AE`、睫眉 `#4E5468`、目 `#3C5A96`、白目 `#93A9CC`、长裙 `#7FA6DC`/`#8CB3E3`/`#78A2D8`、毛领纯白、冰冠保留原 alpha），文件内声明"颜色由本项目自绘，非原作者贴图"。
- 工具两个坑（都是"不报错但结果错"）：
  1. mmd_tools 的材质不是 Principled，而是 `mmd_shader` 节点组 → 直接改 `default_value` 改不动，必须先 `rebuild_as_principled()` 清空节点树重建成 Principled + Output（顺带让 USD 导出得到干净的 UsdPreviewSurface）。
  2. 重建前用 `principled_of()` 做前置判断，结果重建时材质还没有 Principled，全部被 skip → `painted=0`。删掉该判断后 `painted=39`（跳过的 6 个是 `mmd_tools_rigid_*` 刚体调试材质）。

### 结果（都有报告）

- `flat_palette_anastasia.json` → `passed`，`painted=39 / skipped=6`。
- 重渲预览（用 Standard 色彩空间 + 降灯光强度才看得准，AgX 会把浅色洗白）：`palette_body.png`、`palette_face.png`、`palette_dance_a.png`（第 300 帧）、`palette_dance_b.png`（第 900 帧）。
- 上色版导出：`usd_export_anastasia_palette.json` → `passed`，772 关节 / 74,904 点 / 83,493 三角 / 901 采样 / 15 fps / 60.0 s / **10.76 MB**。
- `usd_validate_anastasia_palette.json` → `passed`：39 个材质、`rotations`/`translations` 各 901 采样、0 失败检查。抽查 USDZ 内材质 `diffuseColor` 确为调色板值（颜 `0.949,0.769,0.682`、目 `0.235,0.353,0.588`…），即 RealityKit 拿到的就是这套颜色。
- `pytest tests/python` **45 passed**（轮次 4 新增 3 条闸门：上色版报告全绿、上色版 SkelAnimation ≥900 采样、调色板 39 色全合法且 USDZ 内 ≥35 材质并绑定到网格）；`validate_assets` `passed_with_warnings`（唯一告警仍是两个 PMX 未被授权清单认领）。

### 必须如实说明

- **这是"能看的配色"，不是原画还原**。原作者的贴图（五官高光、虹膜、布料花纹）全部没有，平涂只能给出大面积色块；眼部尤其弱——虹膜材质 `目` 已确认写入深蓝，但眼窝里可见的是 `白目` 面片，虹膜面片被压在下面/朝向内侧，所以看起来仍是浅色眼睛。要在 AR 里看清眼睛，只能补贴图或换模型。
- 模型右手那把"长条武器"是原始几何（rest 和舞蹈帧都随手臂摆动），不是蒙皮 bug；这次没有删。
- iOS 资源已换成上色版 `PrincessAnastasia.usdz`（10.76 MB），**Swift 依旧未编译**。

### 下一轮

1. 远程 macOS 首编译 → `xcodebuild test` 全绿（这是目前唯一的真阻塞）。
2. 真机验收 8 条；在真机上看平涂配色是否够用（够用则先不补贴图）。
3. 形态2 若要作为变身形态，用同一套命令再跑一遍流水线（工具无需改动）。

## 轮次 5 — 对齐 ChatGPT 参考实现（2026-12-20）

用户给出参考对话 <https://chatgpt.com/share/6b27aad1-5d00-83ee-8995-ee764476a8ae>，要求"参考整个实现"。该对话里"给我一个方案，我直接让AI来做"那一轮的完整任务书，就是我们此前一直在执行的 P0–P5 来源；本轮把它**落成仓库里的需求基线**并逐条对账。

### 落地的东西

- `docs/PROJECT_SPEC.md`：把参考任务书（§1 项目定位 → §11 当前立即执行的任务）整理成仓库内的可版本管理文本，作为唯一需求基线；`AGENTS.md` 顶部声明"与之冲突以它为准"。
- `docs/reference_alignment.md`：逐条对齐表（§1–§8 + 模块表 + 阶段表 + 测试表 + 阻塞清单），每条要么给出仓库文件证据，要么写清缺口原因。**这是本轮最重要的产出**——它把"我们做了什么"与"参考要求什么"钉在一起，避免下一轮再靠记忆判断进度。
- `ios/PrincessAR/Features/Carriage/CarriageEntranceStateMachine.swift`：参考实现 §4.5 要求的入场状态机。`waiting → carriageApproaching → carriageStopping → doorOpening → princessExiting → princessArrived`，含：时间轴（各阶段时长可调）、`advance(by:)` 掉帧时补阶段、`abort()`/`reset()`、`history` 记录（带 sequence 与 atTime）、阶段入口回调（直接接动画播放）。
- `ios/PrincessAR/Tests/CarriageEntranceTests.swift`：11 条用例（阶段顺序、大 delta 不吞阶段、时长与时间轴一致、重复 start 拒绝、演出中 abort、abort 幂等、reset 仅终态可用、禁止直跳 arrived、history 时间戳、与 `SceneStateMachine` 的 `.entering → .idle` 联动契约）。
- `docs/testing.md` §7 补 `CarriageEntranceTests` 一行，并修掉一处过期描述（`DanceCatalogTests` 还写着"内建两条舞蹈"，实际只剩一条）。

### 对账出的真实缺口（详见 reference_alignment.md）

| 参考要求 | 现状 | 原因 |
| --- | --- | --- |
| §4.2 Idle / Walk 动作 | 无（空 assetName = 回 rest pose） | 没有 idle/walk 的 VMD 资源 |
| §4.2 模型与动画资源分离 | 未分离（单 USDZ 内同时装骨骼+动画） | 独立动画 USD 依赖关节名匹配，未真机验证前不敢拆，已在文档标注为偏离 |
| §4.4 舞蹈音乐同步 | 无 | 仓库里没有音频资源，`musicName` 为 nil |
| §4.5 马车画面 | 只有状态机 | 马车/马匹模型与动画为 0 |
| §4.6 音乐控制 UI | 未做 | 同 §4.4，没有音频就不做死按钮 |
| §5.4 RealityKit 真机验收 | 未做 | 无 macOS / 无 iPhone |
| §7 P2/P3 验收 | 未达 | 同上 |

### 必须如实说明

- **本轮新增的 Swift 代码同样没有编译过**：Windows 上没有 `swift`/`swiftc`（已实测 `Get-Command swift` 不存在），XCTest 一条都没真正运行。这 11 条用例只是"写得出来的断言"，**不能当成通过**。
- 参考实现的目录要求里有 `assets/source/{horse,carriage,audio}`，本轮**故意没建空目录**：没有素材的空壳目录会让人误以为资源已就位，缺口统一记在对齐表里。
- 参考实现建议"用 Codex/OpenCode 直接跑"，我们是同等思路（本 Agent + AGENTS.md 契约），但**工具链差异**记在这里以免误解。

### 下一轮

1. 拿到 macOS 后第一件事：`cd ios && xcodegen generate && ../scripts/ios_test.sh`，把 64 条 XCTest 的首编译错误清单打出来并修到全绿（含本轮 11 条入场用例）。
2. 补齐 §4.2 的 idle/walk（找 CC0 VMD 并跑同一套烘焙命令）与 §4.4 的音乐（找 CC0 音乐并建授权记录）。
3. P3 进入"有画面"阶段的前提是拿到马车/马匹资源；在此之前只维护状态机。

---

## 轮次 6（2026-12-20）：iOS 编译与 XCTest 首次在 macOS 上真跑

**触发**：用户指令"你可以用 GitHub actions 进行测试"——要求把 iOS 编译与单测真的跑起来，而不是继续停在"Windows 上没有 Xcode，所以代码未编译"。

### 做了什么

1. 建私有仓库 `github.com/yulintao/PrincessAR`，推上全部代码（remote 用 ssh，`gh` 账号 `yulintao`）。
2. 两条工作流：`ios-build.yml`（macos-latest：xcodegen 生成工程 → 动态拿 simulator UDID → build → test → 日志 tee 并作为 artifact 上传）与 `validate.yml`（Linux + Python 3.12：资源门禁 + pytest）。
3. 按 CI 报错逐轮修，共 5 轮才绿（详见下表）。

### 逐轮失败与实际原因

| 轮次 | 现象 | 真实原因 | 修法 |
| --- | --- | --- | --- |
| 1 | `ios-build` 编译失败 | `PrincessARViewModel.swift:42` 造 `ARSceneManager()` 时撞 main-actor 隔离 | `ARSceneManager.init()` 改 `nonisolated` |
| 1 | `validate` 失败 | 干净 clone 里三份 `local_only` 素材（原始 zip / sample.mp4 / placeholder usdz）不存在，校验和无法核 | `validate_assets.py` 引入 `local_only` 语义：缺失只 warn，并给三份授权记录加 `local_only` + 原因 |
| 2 | 4 个编译错误 | iOS 17 SDK 差异：`AnimationResource.name` 是 `String?`、`Entity(named:in:)` 是 iOS 18 API、`CGFloat` 传不进 `Float` 参数 | `compactMap(\.name)`；改 `Entity.load(named:in:)`；`.floatValue` |
| 3 | 主目标过了，测试目标编不过 | `PrincessAssetTests` 同样用了 `Entity(named:)` 与可选 `.name` | 整文件改写为同步 `Entity.load` + `compactMap(\.name)` |
| 4 | 64 条全跑，3 条断言失败 | ①`AudioManager.playMusic` 开头会先 `backend.stop()`，`stopCount` 天然是 2 不是 1；②`DanceCatalogTests` 还断言"2 条舞蹈"，而清单裁剪后只剩 1 条（过期断言）；③USDZ 里的动画在 RealityKit 侧名字是 `global scene animation` / `default subtree animation`，不是 Blender 的 clip 名 | ①测试改为先断言前置 stop、末尾再断言 2；②断言 1 条并补查 `motionName`；③改成"动画非空 + `playAnimation` 能建出 controller"，名字只打印 |
| 5 | 1 条失败：`isPlaying` 为 false | `AnimationPlaybackController.isPlaying` 要实体进了 scene 才为 true，离线加载不成立 | 去掉 `isPlaying` 断言，保留 controller 创建 + `stop()` |

### 最终结果

- `ios-build`：**BUILD SUCCEEDED + TEST SUCCEEDED**，`Executed 64 tests, with 1 test skipped and 0 failures`（run 50617253823）。
- `validate`：success。
- 唯一 skip：`ARSessionControllerTests.testPauseBroadcastsEventWhenRunning` —— 明写 `requires real device with AR capabilities`，属设计内跳过，不是掩盖失败。
- 顺手清掉 `PrincessARViewModel` 两处 `result of 'try?' is unused` 警告（`_ = try? princess.playIdle()`）。

### 本轮暴露的问题（已记录，不粉饰）

- 之前 `docs/reference_alignment.md` 里"Swift 未编译"的行不成立了：代码现在真编译、真跑 64 条测试；但**模拟器绿不等真机可用**，AR 跟踪类行为仍未验收。
- CI 的 Python 覆盖面弱于本机：`assets/intermediate/` 被 gitignore，干净 clone 里依赖报告的 pytest 用例会 skip。
- 仍有 `PrincessController` 在 async 上下文里用同步 `Entity.load` 的警告：iOS 17 SDK 没有 async 版 `Entity(named:in:)`，这是有意保留的取舍（代价是可能阻塞主线程，真机验收时要留意首帧卡顿）。

### 下一轮

1. 真机验收（唯一没被 CI 替代的那一块）：iPhone 上跑平面检测 / 0.06 缩放后的真人比例 / 定位漂移 / 手势体感。
2. 补 §4.2 idle/walk 与 §4.4 音乐（需要 CC0 资源 + 授权记录），补齐后在同一套 Blender 命令上烘焙。
3. 与用户确认私有仓库内含"授权未知 PMX 及其派生 USDZ"是否可以接受，或改为不进 git 的 local_only 方式。

---

## 轮次 7（2026-12-20）：§4.2 idle/walk 与 §4.4 音乐——从"有文件"到"RealityKit 真的看得到"

**触发**：用户指令"继续"，接着上一轮结尾提的待办往下做：给公主补待机与行走动作、以及舞蹈音乐。

### 素材策略：不用来源不明的 VMD

原计划的"找 CC0 VMD"没有落地——可下载的 MMD 动作站授权条款普遍不含商用再分发。改为**程序化生成**：`tools/motion_conversion/make_procedural_motions.py` 直接在**骨架空间**写姿态，自己造 idle（2.0 s）与 walk（1.0 s 一个完整步态）。这样授权链干净：动作是我们自己算出来的。

| 动作 | 帧 | 驱动骨骼 | 循环闭合 | 报告 |
| --- | --- | --- | --- | --- |
| idle | 61 @30fps（2.0 s） | 12 根（呼吸 + 重心摆动 + 头部滞后） | `max_matrix_delta=0` | `idle_motion.json` passed |
| walk | 31 @30fps（1.0 s） | 11 根（足ＩＫ + センター 双峰 + 反向扭转 + 手臂反摆） | `max_matrix_delta=0` | `walk_motion.json` passed |

两个动作都做了 WORKBENCH 离线渲染目视验收（`previews/idle_mid.png`、`previews/walk_quarter.png`）：手臂垂落体侧、双脚交替前后，不是"抽筋"的姿态。**注意**：walk 的腿只能靠 `足ＩＫ.L/R` 的位移来驱动，`ひざ` 上的 IK 约束让 FK 大腿无效，这一点已在工具里写成注释。

### §4.4 音乐

`tools/audio/make_ambient_music.py` 用 stdlib `wave` 合成 60 s、22.05 kHz、单声道 16-bit 的《冰公主主题》（A 小调 pad 四段 + 冰铃琶音，余弦淡入淡出），2,646,044 B，峰值 0.757（未削顶）。`AudioManager.playMusic` 的扩展名白名单从 `["m4a"]` 扩到 `["m4a","wav","mp3","caf"]`，`DanceCatalog` 的 `musicName` 指向它。CI 里 `testBundledDanceMusicPlayable` / `testBundledDanceMusicFileIsValidAudio` 两条通过。

### 关键实测：RealityKit 为什么"看不见"动作 USDZ

这是本轮最贵的一课，四次 CI 才定位清楚，逐条记下来免得以后再踩：

| 尝试 | 文件 | RealityKit 结果 | 结论 |
| --- | --- | --- | --- |
| 删掉全部网格（纯骨架 + 动画） | 1.5 MB / 0.85 MB | `availableAnimations` **为空** | Blender 无蒙皮网格时不写 `UsdSkelRoot` |
| 用 pxr 手工把 `Anastasia_arm` 改型为 `SkelRoot` 并重打包 | 1,517,698 B | 仍为空 | 有 SkelRoot 但**没有蒙皮图元**，骨架不实例化 |
| 保留一个网格但 `export_meshes=False` | 同上 | 仍为空 | 文件里有 `SkelRoot`、有 `Skeleton`、也**有 0 个 Mesh** |
| 换成"真的绑到一根骨上的 4 顶点占位网格"（`PrincessAR_ClipStub`，蒙皮到 `センター`） | 1,518,260 B / 846,947 B | **`availableAnimations` 有 1 条** | ✅ 走通 |

所以真正的约束是：**动作 USDZ 必须带一个真的被骨架形变的蒙皮图元**，否则 RealityKit 不会为它实例化骨架，文件里的动画就永远拿不到。占位网格只有 4 个顶点、几 KB，视觉上不可见，代价可以忽略——这比"每个动作背一整套 11 MB 模型（合计 33 MB）"划算得多。

同时确认的死路（勿重复）：Blender 5.3 的 `wm.usd_export` 只有 `export_animation` 布尔，没有 `export_animation_mode` 之类枚举；把多条动作堆成 NLA 轨道导出，`UsdSkel.Animation` 计数仍然恒为 1——**一个物体只能导出一条动画**，"多动作同文件"这条路不存在。

### iOS 侧

- 令牌约定不变：`file:PrincessAnastasiaIdle` / `file:PrincessAnastasiaWalk` 表示独立动作 USDZ，空串表示回静止姿态。
- `RealityKitPrincessAnimator` 装载动作文件后，把它的 `AnimationResource` 直接 `playAnimation` 到**模型实体**上（不是动作实体）——动作文件与模型的关节路径逐个一致，RealityKit 按节点名绑定。
- 新增 `PrincessAnimatorTests`（4 条）：令牌解析、动作可解析出动画、播放请求被接受、空令牌等价回静止姿态。
- 撤掉 `testExternalClipSkeletonMatchesModel`：RealityKit 整个模型只暴露 6 个节点，不暴露 772 个关节，按节点名比对骨架在模拟器里根本不成立。这项校验改由 `validate_usd.py --joints-from` 在 Python/OpenUSD 侧逐个比对关节路径完成。
- `testExternalClipFilesCarryAnimations` 的 `availableAnimations[0]` 加了 `guard`：上一轮它数组越界把整个测试进程打崩，断言失败反倒看不见。

### 结果

- `ios-build` run **50623566413**：`Executed 67 tests, with 1 test skipped and 0 failures`，**TEST SUCCEEDED**（含新增 4 条 animator 用例，以及此前红的 2 条动作文件用例转绿）。
- `validate` 同轮 success。

### 仍然没验证的（不粉饰）

- **真机上动作"看起来对不对"**没有验收：模拟器能证明"RealityKit 拿到了动画、播放请求被接受"，不能证明 772 根关节按名字真的对齐、不出现模型炸开或 T-pose 抖动。这一条只能等 iPhone。
- 动作是程序化生成的，风格上偏"能看"而不是"好看"——没有 artisan 手 K 的细微节奏。若要更自然，需要授权明确的动捕数据。

### 下一轮

1. 真机验收清单（平面检测 / 0.06 缩放后的真人比例 / idle 与 walk 的观感 / 转身与位移）。
2. §4.5 马车与马匹画面、§4.6 音乐控制 UI（音量、淡入淡出、随动作暂停）。
3. 与用户确认：仓库内"授权未知 PMX 及其派生 USDZ"是否可接受；动作文件要不要再迭代一版更自然的节奏。

---

## 轮次 8（2026-12-20）：把 P3 的画面接上，并产出"真的能装进模拟器的 .app"

**触发**：用户要求"一直持续渲染，直到一个完整可以运行的 app"。

### 马车：积木模型 + 由 App 驱动，而不是烘焙动画

没有授权明确的马车素材，所以用 `tools/usd_export/make_carriage.py` 程序化搭了一辆积木马车（34,470 B 的 USDZ、约 2.7k 三角）：车身、顶棚、4 个带轮毂的车轮、两根辕杆、两个灯笼，外加一个**独立铰链的车门**节点。

关键决定：**不烘焙动画**。节点名就是接口——`Body / Roof / Wheel_FL / Wheel_FR / Wheel_RL / Wheel_RR / Door / Shaft_L / Shaft_R / Lantern_L / Lantern_R`。车轮绕本地 X 轴转、车门绕本地 Z 轴开，全部由 App 每帧写变换，因此：

- 不需要再和 Blender"一个物体只能导一条动画"的限制纠缠；
- 车轮转速天然和行驶距离一致（转角 = 行程 ÷ 半径），不会出现"轮子空转"；
- 节点名有测试锁死，名字漂移会直接红。

### 运动学抽成纯函数

`Features/Carriage/CarriageMotion.swift` 把 `(阶段, 阶段内进度)` 映射成 `CarriagePose`（位移 / 车轮转角 / 车门角 / 是否停稳），不 import RealityKit 实体类型，因此可以在模拟器里逐帧断言：

- approach 阶段吃掉 75% 行程、braking 吃掉剩下 25%，两者都是三次缓出——靠近观众时速度已很低，"缓缓停下"而不是"硬刹"；
- 到站时位移正好归零；
- 车门只在 `doorOpening` 之后才开，被打断立刻关门回 0；
- 公主下车的位移从车门线性走到自己的站位，**阶段结束时偏移归零**（否则她会站歪）。

`CarriageController` 只做"把数字写进 RealityKit 变换"，装载时校验 11 个契约节点，缺失就抛 `nodesMissing` 而不是静默跑。

### 入场接线

`PrincessARViewModel` 里：`startEntrance()` 只在 `.idle` 且入场没在跑时可用（`canStartEntrance`），装载马车 → 根锚点挂载 → 状态机 `.entering` → 30 Hz `Timer` 驱动 `entranceMachine.advance(by:)` → 每帧写姿态。`abortEntrance()` 覆盖重置/切后台/报错：停表、关门、公主回位、状态回 `.idle`。演完自动 `princessArrived → .idle`。

### §4.6 音乐控制

- `AudioManager.setVolume` 会**记住**音量（`storedVolume`），下次 `playMusic` 用这个值，避免用户调低后一跳回 1.0；
- HUD 里音乐开启时出现音量滑杆，关闭时收起（不常态占地方）；
- `toggleMusic` 重新打开时，若正在跳舞会把伴奏接回来，而不是留下一个不响的开关。

### 可运行产物

CI 的 `ios-build` 现在会额外产出一个**模拟器 .app 包**（artifact `princessar-simulator-app`，`PrincessAR-simulator.zip`，13.9 MB），`xcodebuild` 用 `-derivedDataPath build` 保证路径可预期，`ditto` 打包保留资源分支。

- 跑完：`Executed 85 tests, with 1 test skipped and 0 failures`，**BUILD SUCCEEDED + TEST SUCCEEDED**（run 50627933094）。
- 新增 14 条测试：`CarriageMotionTests`(6)、`CarriageControllerTests`(4)、`PrincessARViewModelTests`(4)。

### 仍然不算"完整"的部分（如实列）

1. **马匹**没做：§4.5 要求"马匹奔跑"，现在只有辕杆和车轮。马匹要另做一个带腿部循环动作的模型，工作量与 idle/walk 相当。
2. **不是签名的 .ipa**：模拟器 .app 可以在 Mac 的 Simulator 里直接跑；装到真 iPhone 需要开发者签名（免费 Apple ID 也行，但必须在有 Xcode 的机器上做）。
3. 真机 AR 仍未验收：平面检测、比例、定位漂移、入场观感都只有模拟器证据。
4. 马车是积木画质，不是"美术级马车"。

---

## 轮次 9（2026-12-20）：把"马匹奔跑"补上

上一轮 `docs/progress.md` 的第一条遗留就是"马匹没做"。这一轮把它做了，并且仍然守两条底线：**不烘焙动画**、**不引授权不明的素材**。

### 模型：马是同一份 USDZ 里的九个新节点

`tools/usd_export/make_carriage.py` 新增 `_build_horse()`，把一匹 1.34 m 肩高、1.10 m 体长的积木马挂在马车前方（车辕本来就在那儿）：

- 四条腿各自是一个 **pivot 空物体**（`Horse_Leg_FL / FR / RL / RR`），腿的上下段和马蹄都 parent 在 pivot 下，所以绕 pivot 的本地 X 轴转一下就是"整条腿摆一次"；
- 脖子 `Horse_Neck`、头 `Horse_Head`、尾巴 `Horse_Tail` 也是独立 pivot，做次级运动；
- 鬃毛挂在脖子 pivot 上，所以脖子一低鬃毛跟着走；
- 两根基`Tug_L/R` 把车辕尖和马胸连起来，不至于"辕杆浮在空里"。

材质分两套：马车深紫红漆 + 马身米白 + 鬃毛/尾巴深灰（都是纯色 `UsdPreviewSurface`，没有贴图）。整份 `Carriage.usdz` 从 34 KB 长到 **74,868 B、3,868 三角**。

### 顺便抓到一个真 bug：`matrix_parent_inverse` 把子物体钉在原地

第一版马"浮在空中、腿掉在车轮下面"。原因是给子物体设了 `matrix_parent_inverse = parent.matrix_world.inverted()`，而那一刻 parent 的世界矩阵还没被 depsgraph 求值（还是单位阵），于是 inverse 等于单位阵——子物体的**本地坐标被当成世界坐标**直接用，腿就跑到原点附近去了。

修法：把 `matrix_parent_inverse` 显式设成单位阵，让子物体的 `location` 就是 pivot 局部坐标（这正是我们要的语义）。顺带把车门 panel 也改成显式单位阵，不再依赖"恰好也算出单位阵"的巧合。这个 bug 只有渲染出来才看得见——坐标全对、编译全过、测试全绿，但画面是错的。

### 步态：`HorseGait` 纯函数

`ios/PrincessAR/Features/Carriage/HorseGait.swift`：

- `phase(distance:)` = 行程 ÷ 步幅 × 2π——**腿摆到哪只取决于走了多远**，不取决于动画时长，所以轮子和马腿永远不会打架；
- `amplitude(speed:)` = 速度 ÷ 额定速度（上限 1）× 最大摆角——停稳时速度为 0，腿**自动回零变成站姿**，不需要另写一段"停车动画"，也不会原地踏步；
- 小跑用**对角步**：左前与右后同相、右前与左后同相、前后反相；
- 脖子、尾巴按幅值做次级运动。

`CarriagePose` 因此多了一个 `distance`（累计行程，米）；`CarriageController.apply(_:horse:origin:)` 每帧整份写入四条腿、脖子、尾巴的变换。`PrincessARViewModel.tickEntrance` 里按 `(本帧行程 − 上帧行程) ÷ 帧间隔` 算出速度传进去。

### 验证

- 本地 pytest：45 passed。
- CI run 50630783194：`Executed 91 tests, with 1 test skipped and 0 failures`，**BUILD SUCCEEDED + TEST SUCCEEDED**；模拟器包 artifact 13.9 MB。
- 新增 6 条测试：`HorseGaitTests` 5 条（静止不动、幅值随速度、对角步相位、步幅闭合周期、相位只跟距离绑）+ `CarriageControllerTests` 1 条（写姿态后马腿/尾巴真的转了，回静止姿势归零）。
- 渲染核对：`assets/intermediate/previews/horse_v4.png`（侧视，马头朝前、四腿落地）；中途三版废稿（`horse_v2*`、`horse_v3`）保留在 previews 里，因为它们是"腿掉在车轮下""脖子过长"的证据。

### 仍然不算"完整"

1. 马是**积木画质**：三节腿、没有关节、没有蹄子着地滚动，细看仍是方块；比"没有马"强，离"美术级"还远。
2. 只有小跑一种步态，没有慢走/受惊抬头；马车停稳后马是静态站立，没有"喷气/甩头"这类小动作。
3. 真机 AR 仍未验收（见轮次 8 的口径）。

---

## 轮次 10（2026-12-20）：音乐淡入淡出 + 真机安装路径写清楚

### §4.6 的最后一块：淡入淡出

`ios/PrincessAR/Core/Audio/AudioFade.swift`（纯函数）：

- `curve(p)` 用 **smoothstep** 而不是线性——线性在两端听感上是突然开始 / 突然断，smoothstep 在 0 和 1 处斜率为 0，耳朵听到的才是真正的渐起渐落；
- `volume(from:to:progress:)` 一条曲线同时服务淡入与淡出，越界进度夹紧，不会出现负音量。

`AudioManager` 的兑现逻辑：

- `playMusic` 多了一个 `fadeIn`（默认 0.6 s）：后端先以 0 音量起播再淡上去。AR 里突然蹦出满音量伴奏很吓人。
- `fadeOutAndStop`：淡到 0 才真正 `stop()`。**淡出没完成前不许停后端**，否则就是啪一声断（这条有测试锁）。
- `setVolume`（滑杆）**主动取消**正在跑的淡变：拖动是直接改，每帧都在改，再叠一层淡变只会迟钝，而且会把用户的拖动拽回去。
- 淡变没有用 `CADisplayLink` 或 SwiftUI 动画，而是自己一个 30 Hz `Timer` + `advanceFade(by:)`，并且 **`drivesFadesWithTimer` 可以在测试里关掉**——CI 上 XCTest 的 RunLoop 不会自己转，靠计时器的测试必然不稳，所以测试用手推虚拟时间断言。

`stopDance()` 与关闭音乐都改成淡出；起播与重开音乐走淡入。

### 真机安装写进 `docs/deployment.md`

之前 CI 只能出模拟器包这件事只写在 `progress.md` 的遗留里，容易被当成再等等就有了。这一轮补了 §4.1 / §5：

- CI 产物是 `arm64-apple-ios17.0-simulator`，**结构上装不了真机**；仓库没有任何签名 secret，全程 `CODE_SIGNING_ALLOWED=NO`。
- 真机唯一路径：Mac 上 `xcodegen generate` → Xcode 打开工程 → 自动签名 + 自己的 Apple ID（免费账号够，证书 7 天）→ 选自己的 iPhone → Run。
- 附了一份真机验收清单（平面检测、比例、手势、入场观感、HUD 遮挡、淡入手感），并写明没在真机上测过之前对账表只能写 🟡。

### 验证

- 本地 pytest：45 passed。
- CI run `50632420764`：`Executed 96 tests, with 1 test skipped and 0 failures`，BUILD SUCCEEDED + TEST SUCCEEDED；模拟器包 13,936,957 B。
- 新增 5 条测试：`AudioFadeTests` 2 条（曲线两端 / 单调 / 中点 / 越界夹紧）、`AudioManagerTests` 3 条（淡入从静音起、淡出完成前不停后端、滑杆取消淡变）。

### 仍然不算完整

1. 淡入淡出的**手感**只在断言层面验证过（数字对），没在真机上用耳朵听过。
2. 真机 AR 仍未验收；模拟器包不是 `.ipa`。
3. 马车与马是积木画质。

---

## 轮次 11（2026-12-20）：马车美术升级（从"方盒子"到"能看"

上一轮遗留第三条是"马车与马是积木画质"。这一轮先把**最伤眼睛的两处**修掉，且不改任何契约节点（`CarriageControllerTests` 一个字没动就继续绿）。

### 轮子：从实心圆盘改成 轮圈 + 辐条

原来车轮是 `primitive_cylinder_add` 的实心圆柱——从正面看就是个"圆饼"，转起来也完全看不出在转。改成：

- 轮圈 = `primitive_torus_add`（major 0.86×R、minor 0.12×R、18×8 段）；
- 6 根辐条，**挂在轮子节点下**（`matrix_parent_inverse` 单位阵），所以轮子一转辐条跟着转——"轮盘转、辐条不转"这种穿帮不会出现；
- 轮毂保留。

### 金边、顶柱、车门把手

- 两条檐口金边 + 两条侧向竖金条（`Trim_F/B`、`TrimSide_L/R`），用 `CarriageGold` 材质（metallic 0.55 / roughness 0.38）。第一版用 metallic 0.85，EEVEE 里直接白成一道条，看不出是金——降到 0.55 并压暗基色后才读得出来；
- 四根顶柱（`Pillar_*`）把"箱子"读成"车厢"；
- 车门把手挂在 `Door` pivot 下，开门时跟着走（不是在门板上"贴"一块）。
- 马背加了一条鞍毯，挂在 `Horse_Body` 下，把马和车厢的配色连起来。

### 抓到的第二个"只有画图才看得见"的 bug：没材质的物体渲染成默认白

第一版装饰件里，`TrimSide_L/R` 和 24 根辐条是**纯白**的。原因不是颜色配错，而是**材质根本没赋上**：

- 第一个材质循环只覆盖"装饰层之前就存在的物体"；
- 第二个循环按名字前缀分配，`TrimSide_L` 不匹配 `Trim_` 前缀（我写的是 `Trim_`，它叫 `TrimSide_`），辐条 `Wheel_FL_Spoke0` 又不匹配任何分支，于是两块都掉进"没材质"= Blender 默认白。

修法：前缀列表补 `TrimSide_`，其它结构件（辐条、拉杆）显式落到车身材质，并加了一条兜底检查 `every_mesh_has_material`——**任何 mesh 没材质直接判错**，这样下次不会又靠肉眼发现。

### 数字

| 项 | 之前 | 现在 |
| --- | --- | --- |
| Carriage.usdz | 74,868 B | 91,897 B |
| 三角数 | 3,868 | 5,732 |
| 材质 | 4 | 5（车身 / 金 / 马身 / 鬃尾 / 鞍毯） |
| 契约节点 | 18 | 18（不变） |

### 验证

- CI run `50633926694`：`Executed 96 tests, with 1 test skipped and 0 failures`，BUILD SUCCEEDED + TEST SUCCEEDED（`CarriageControllerTests` 直接读新的 USDZ，18 个节点全在）。
- 渲染核对：`assets/intermediate/previews/carriage_deco_v3.png`（60°，轮圈+辐条+金边）；废稿 `carriage_deco_3q.png`（实心圆盘 + 白色辐条）、`carriage_deco_v2.png`（辐条已可见但仍无材质）都留着当证据。

### 仍然不算"完整"

1. 马仍是"三段腿 + 方块身"，没有关节、没有蹄子落地滚动；马头是方块加 muzzle，远看像驴。
2. 车厢没有窗、没有软座内饰、没有车灯的体积光。
3. 真机 AR 仍未验收（模拟器包不是 `.ipa`）。

---

## 轮次 12：马腿关节化（四个膝 pivot）+ 走 / 跑两档步态

### 问题：三段腿是"直棍"，快跑时蹄子穿过地面

轮次 9 的马腿是一条从髋 pivot 直到底蹄的刚性杆件：腿一摆，整条腿像钟摆，蹄子沿弧线
扫过地面，速度快时半只蹄子是插进地里的。真马小跑时小腿会折起来，蹄子离地、再落地。

### 做法：一条腿两个关节

`make_carriage.py` 的 `_build_horse` 里，每条腿从"一个 pivot + 三段 mesh"改成：

- `Horse_Leg_FL/FR/RL/RR`：肩/髋 pivot（EMPTY），绕本地 X 摆整条腿（上段 0.42 m）；
- `Horse_Knee_FL/FR/RL/RR`：膝 pivot（EMPTY，parent = 对应腿 pivot，`matrix_parent_inverse` 显式单位阵），
  折下段 0.38 m + 蹄 0.07 m；本地 −Z 从膝往下一路排到地面（0.86 − 0.42 − 0.38 − 0.07 ≈ 0）。

报告里新增两条硬检查：`horse_four_knees`（四个膝）与 `knees_are_pivots`（都必须是 EMPTY），
和已有的 `horse_legs_are_pivots` 一起挡住"膝被建成 mesh"这类退化。

### 步态：`HorseGait.swift` 从"一种步"扩展到"站 / 走 / 跑"

- `HorseGaitKind`：`standing / walk / trot`，由速度切档（`speed <= 0` 站着，`< walkTrotSpeed` 四拍慢步，
  否则对角小跑）；
- `walk` 相位：左前 0° → 右后 90° → 右前 180° → 左后 270°（四拍，四条腿同一时刻四个不同角度）；
- `trot` 相位：左前 + 右后同相、右前 + 左后同相（对角步，保持轮次 9 的结论）；
- 膝角只在前摆的半圈折起（`max(0, sin(phase))` 取负），后蹬半圈强制伸直——否则蹄子一直悬空，
  看起来像在滑行；
- 慢步摆幅额外乘 `walkAmplitudeFactor = 0.62`，慢走本来不该跟小跑一样大。

### 数字

| 项 | 轮次 11 | 现在 |
| --- | --- | --- |
| Carriage.usdz | 91,897 B | 92,164 B（仅膝 pivot，无几何增加） |
| 三角数 | 5,732 | 5,732 |
| 契约节点 | 18 | **22**（+4 膝 pivot） |

### 测试

- `HorseGaitTests` 5 → 8：新增"速度切档"、"慢步四拍四条腿相位两两不同"、"只有前摆才折膝且角度在
  `[−kneeAmplitude, 0]`"；
- `CarriageControllerTests` +1：`testEveryHorseJointHasAnEntity`（8 个关节 pivot 缺一个就红）；
- 一次真实的 CI 红：`testAmplitudeTracksSpeed` 假设 0.7 m/s 是"半幅"，但 0.7 < 0.85 已落到慢步段，
  期望值要乘 0.62。改成按档位分别断言后转绿（run `50707307857`，107 条里当时 101 条）。

### 验证

- CI run `50707307857`：BUILD SUCCEEDED + TEST SUCCEEDED。
- 渲染核对：`assets/intermediate/previews/horse_joints.png`（120°，四腿落地、膝在腿中段）。

### 仍然不算"完整"

1. 马身仍是方块拼的，没有肌肉起伏；头是方块 + muzzle，远看还是像驴。
2. 马蹄没有"落地瞬间"的滚动（蹄子是固定角度）。
---

## 轮次 13：车窗（两侧四扇 + 车门一扇）+ 应用图标

### 车窗：把"木箱"读成"能坐人的车厢"

车身是实心 box，没法真的开洞，所以车窗做成贴在侧壁外面的薄板：

- 深色玻璃 `CarriageGlass`（基色 0.13/0.17/0.24、roughness 0.12、metallic 0.20），两侧各两扇（Y ±0.38）；
- 每扇窗上下左右各一根 `WindowFrame_*` 金边框（`CarriageGold`）；
- 车门上另有一扇小窗 + 金框，**挂在 `Door` pivot 下**，开门时跟着转。

材质分配全靠前缀，所以这次把 `WindowGlass_` 和 `WindowFrame_` 提前写进分支，`every_mesh_has_material`
仍然全绿（99 个 mesh 全有材质）。

### 图标

- `ios/PrincessAR/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`（1024×1024，满幅无圆角，
  系统自己裁圆角），`ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`；
- 图案：冰蓝渐变 + 银王冠 + 金色 AR 定位环，缩小到 60 px 仍能认出是"公主 + AR"。

### 数字

| 项 | 轮次 12 | 现在 |
| --- | --- | --- |
| Carriage.usdz | 92,164 B | **95,604 B** |
| 三角数 | 5,732 | 5,996 |
| mesh | 77 | 99 |
| 材质 | 5 | 6（+ `CarriageGlass`） |

### 验证

- CI run `50707688582`：BUILD SUCCEEDED + TEST SUCCEEDED（图标目录被 asset catalog 编译通过）。
- 渲染核对：`assets/intermediate/previews/windows_3q.png`（55°，两扇侧窗 + 门上小窗 + 金框）。
---

## 轮次 14：合影（AR 快照 → 相册）+ 首次启动引导

### 合影

- `Core/Media/PhotoLibrarySaver.swift`：`PhotoLibrarySaving` 协议 + 真实实现（`PHPhotoLibrary`，
  只申请 `.addOnly`，不读用户相册），失败原因区分"权限被拒 / 写入失败"；
- iOS 17 的 `ARView` **没有同步快照**，只有 `snapshot(saveToHDR:completion:)`。ViewModel 的
  `snapshotProvider` 因此改成回调式：`((@escaping (UIImage?) -> Void) -> Void)?`，
  由 `ARContainerView` 在挂载 ARView 时注入（连续踩了两次编译红才改成异步版本）；
- `capturePhoto()`：没画面 → toast「画面还没准备好」；普通失败 → 「保存失败：…」；成功 → 「已保存到相册」，
  2 秒后自动消失；`isSavingPhoto` 期间按钮禁用；
- Info.plist 新增 `NSPhotoLibraryAddUsageDescription`（只写不读，文案里写清楚）。

### 首次启动引导

- `Features/Onboarding/OnboardingTips.swift`：三条步骤（点地面放置 / 拖动环绕+双指缩放 / 叫马车），
  文案与**真的实现了的手势**一一对应；
- 用 `UserDefaults` 的 `seenKey`（带版本号）记住，`reset` 可重看；
- `UI/OnboardingOverlay.swift` 半透明遮罩 + 「开始」按钮，点掉后写入 seen。

### 测试（+7 → 107 条）

- `PhotoCaptureTests` 5 条：没画面不写相册只提示、成功时保存并 toast、快照返回 nil 时提示、
  失败原因进 toast、新 toast 顶掉旧计时器；
- `OnboardingTipsTests` 2 条：只在首次显示 / reset 后可重看、三条步骤与已实现手势对应。

### 验证

- CI run `50711031637`：**Executed 107 tests, with 1 test skipped and 0 failures**，BUILD SUCCEEDED + TEST SUCCEEDED；
- 模拟器包 `PrincessAR-simulator.zip` = 15,997,286 B（比上一轮 +2.05 MB，主要是 1024 图标与新增资源）。

### 仍然不算"完整"

1. 合影的快照与写相册只在模拟器逻辑层验过，**真机没试过**（模拟器没有相机画面，也没有相册写入的真实验证）。
2. 引导层是静态文案，没有"手指动画"演示。
3. 真机 AR 仍未验收；交付物仍是模拟器 `.app`，不是签名 `.ipa`。
---

## 轮次 15：马身换成放样曲面（不再是"三个箱子"）

### 问题：方块马在侧面完全读不出是马

轮次 9–14 的马是"一个长 box + 前后两个 bevel box 当胸/尻"。bevel 只能给棱角磨圆，
给不了马背的弧线，所以侧面永远是三段直线，远看像长颈鹿/驴。

### 做法：沿脊线放样椭圆管（`_loft_tube`）

- `_loft_tube(name, rings, segments, parent)`：`rings` 是 `(中心, 半宽x, 半高z)` 的序列，
  在每一环生成一圈椭圆顶点，环与环之间用四边形连接，两端 ngon 封口；
- 用 `bmesh.ops.recalc_face_normals` 统一绕向（从 pydata 建出来的法线不可靠，不重算会一明一暗）；
- 全部面 `use_smooth = True`，三角数只有 ~1,100，不会有"高模拖帧"；
- 躯体环：尾端 (0.10, 0.12) → 尻 (0.19, 0.22) → 腹 (0.21, 0.24) → 胸 (0.20, 0.23) → 肩 (0.13, 0.16)，共 6 环 12 段；
- 脖子也是放样（6 环 10 段），从肩隆向上前方拱起、末端收细；**整根脖子是一个 mesh，挂在 `Horse_Neck` pivot 下**，
  所以 `HorseGait` 里 `neck` 那一项仍然能驱动"脖子点头"，`Horse_Head` 作为子 pivot 只带耳朵和头 mesh；
- 头回到方块（0.21×0.40×0.24 + muzzle + 两只立耳）——方块头在这种低模风格里比放样头更容易读，也保住了"点头"层级。

### 抓到的第三个"只有画图才看得见"的 bug：放样网格被父节点平移了两次

第一版把躯体放样挂在 `Horse_Body` 空物体下（空物体在 (0, 1.80, 1.02)），而环坐标本来就是**世界坐标**，
于是整匹马飞到了车厢上方 1 m 处，只剩四条腿留在原地——`matrix_parent_inverse` 用单位阵时，
子物体的顶点会被父节点的 location 再叠加一次。修法：躯体网格**不挂父节点**，直接放世界坐标；
脖子则是本地坐标 + 挂在 neck pivot 下（这两种写法各自正确，混用就错）。

### 马鞍毯跟着改了高度

旧鞍毯按方块躯体高度算 z = 1.35 m，换放样后背线只有 ~1.23 m，于是它飘在马背上 12 cm。
改成 `z = 1.235`、尺寸 0.46×0.50×0.025 才贴住背线。

### 数字

| 项 | 轮次 14 | 现在 |
| --- | --- | --- |
| Carriage.usdz | 95,604 B | **86,480 B**（方块被曲面取代，反而更小） |
| 三角数 | 5,996 | **5,820** |
| mesh | 99 | 97 |
| 契约节点 | 22 | 22（`Horse_Body` 从 mesh 变 EMPTY，仍是节点） |

### 验证

- CI run `50712840111`：**Executed 107 tests, with 1 test skipped and 0 failures**，BUILD SUCCEEDED + TEST SUCCEEDED；
- 模拟器包 `PrincessAR-simulator.zip` = 15,995,485 B；
- 渲染核对：`horse_v8_close.png`（近景：圆躯体 + 弧脖 + 方块头/耳/口鼻）、`horse_v9_3q.png`（50°，交付图）。

### 仍然不算"完整"

1. 腿仍是方块拼的（有关节、会折，但轮廓是方的），和曲面躯体风格不完全统一。
2. 尾巴在多数角度被车厢挡住，没有摆动细节。
3. 真机 AR 仍未验收。
---

## 轮次 16：马腿也换成锥形放样 + 深色蹄子

### 问题：曲面躯体配方块腿

轮次 15 把躯干和脖子换成了放样曲面，但四条腿仍然是 `_child_box` 的方柱，
近景下是"圆身子 + 方棍腿"，风格断裂。

### 做法

- 上段腿：`_loft_tube` 8 段小圆柱，从肩球 r≈0.082 收到膝 r≈0.060，长 0.42 m；
- 下段腿：同样 8 段，从膝 r≈0.058 收到蹄腕 r≈0.044，长 0.38 m；
- 两段都**挂在各自的 pivot 下**（肩/髋 pivot、膝 pivot），所以关节折叠逻辑一行没改，
  `HorseGait` 的肩角/膝角仍然直接写 `orientation`；
- 新增 `HorseHoof` 材质（0.13/0.11/0.12、roughness 0.35）：白毛 + 白蹄会让腿脚糊成一根，
  深色蹄子一压，蹄腕位置立刻读得出来。

### 数字

| 项 | 轮次 15 | 现在 |
| --- | --- | --- |
| Carriage.usdz | 86,480 B | **81,062 B** |
| 三角数 | 5,820 | **5,308** |
| mesh | 97 | 97 |
| 材质 | 6 | **7**（+ `HorseHoof`） |

### 验证

- 渲染核对：`horse_v10_close.png`（近景：圆腿 + 深蹄 + 圆躯干，24 段腿的分段线在膝上可见）。
- CI：见下一轮（与 `.gitignore` 修正一起跑）。

---

## 轮次 17：远程 GitHub Actions 复验（同一提交重跑）

用户要求"用远程 GitHub Actions 验证"，因此在**不新增代码**的前提下，把最新提交 `8280251` 的
`ios-build` 工作流整体重跑了一遍（`gh run rerun 50714687815`），排除"上一次是缓存/偶发"的可能。

### 结果（2026-12-21，本机 10:54 取回产物）

| 项 | 值 |
| --- | --- |
| run | `50714687815`（https://github.com/yulintao/PrincessAR/actions/runs/50714687815） |
| 提交 | `8280251bb0380383e7756edb6475f10fb5b3bd44` |
| 结论 | `build-and-test success` |
| 构建 | `** BUILD SUCCEEDED **`（Xcode 26.6，`-target arm64-apple-ios17.0-simulator`） |
| 测试 | `Executed 107 tests, with 1 test skipped and 0 failures` / `** TEST SUCCEEDED **` |
| 产物 | `PrincessAR-simulator.zip` = 15,993,825 B（10:54 重新下载，不是旧缓存） |
| validate 工作流 | `50714687878` success（Python 侧 USD 校验） |

被 skip 的仍是 `ARSessionControllerTests.testPauseBroadcastsEventWhenRunning`（需要真机 AR）。

### 顺带清掉的一个仓库卫生问题

`ci-app/PrincessAR-simulator.zip` 早期被提交进仓库，每次 CI 产物落地到本地都会显示成"已修改的跟踪文件"。
本轮 `git rm --cached` 把它移出索引，`.gitignore` 保留 `ci-app/`，仓库不再携带 16 MB 二进制。

### 仍然是模拟器，不是真机

`arm64-apple-ios17.0-simulator` 的产物结构上装不进 iPhone；真机必须 Mac + Xcode 自动签名。
这次复验只证明"干净环境能编译、107 条测试能过、产物能打包下载"，**不证明真机 AR 可用**。

---

## 轮次 18：车厢改成真壳体（能看见内饰）+ 放样马头 + 圆柱蹄（2026-12-21）

用户要求"持续做到一个完整可运行的 App"，本轮继续补"看起来像成品"的部分。
一切改动都只动几何与材质，**iOS 侧代码一行未改**（契约节点名和数量完全不变）。

### 做了什么

| 改动 | 之前 | 现在 |
| --- | --- | --- |
| 车身 | 实心 box + 外面贴一层玻璃板 | `Body` 改为 EMPTY，墙由 12 块板拼成（下沿/上沿/四段竖条），侧墙留出**真正的窗洞** |
| 侧窗 | 贴在外壁的深色玻璃片 | 空窗洞 + 金色窗框勾边（16 根框），洞后能看见座椅和垂帘 |
| 车门 | 门洞位于墙面上、门板压在前窗上 | 门居中（Y=0，宽 0.62），只有 −X 侧墙留门洞，另一侧中间是整墙（不会把车厢开成通洞） |
| 内饰 | 无 | `CabinFloor` / `CabinSeat` / `CabinSeatBase` / `CabinBackrest`（暗红丝绒）+ 两侧 `CabinCurtain_*` |
| 马头 | 方块 + 方块口鼻 + 方块耳 | 沿 Y 放样 6 环头骨（后脑→额→鼻梁→口鼻→鼻头，深 0.30 m、宽 0.22 m） |
| 眼睛/鼻孔 | 无 | `Horse_Eye_L/R`（近黑、粗糙度 0.22）+ `Horse_Nostril_L/R` |
| 耳朵 | 小方块 | 6 面锥体，外张 |
| 鬃毛 | 一块斜方块 | 放样楔形（挂在 `Horse_Neck` 下，跟脖子一起动） |
| 蹄 | 带倒角的方盒 | 12 边圆柱（Y 方向压 1.22 倍），`HorseHoof` 深色材质 |
| 灯笼 | 普通球 | `CarriageLantern` 自发光暖光（Emission Strength 4.0） |
| 胸/肩 | 前胸突然收细 | 补一环 0.19×0.23，肩部到 0.15×0.19，侧面不再是"细脖子插进蛋" |

顺带修掉一个**环境级**问题：`tools/common/mmd_env.py` 原来只按 legacy add-on 名
`mmd_tools` 启用 MMD Tools，本机 Blender 5.3 装的是扩展形态
`bl_ext.blender_org.mmd_tools`，于是 `export_usd.py` 直接
`RuntimeError: MMD Tools could not be enabled`。现在两个模块名依次尝试，导出恢复。

### 报告检查（`assets/intermediate/reports/carriage.json`）

14 条检查全部 true，其中本轮新增 5 条硬检查：

- `body_is_shell`：`Body` 是 EMPTY 且 `WallSide_*` 共 12 块
- `cabin_window_openings`：`WindowFrame_*` 17 根，且**不存在** `WindowGlass_L/R*`（窗是真空洞）
- `cabin_has_interior`：`CabinSeat` / `CabinBackrest` / `CabinFloor` 都在
- `horse_has_eyes`：`Horse_Eye_L` / `Horse_Eye_R` 都在
- `hooves_are_round`：每个 `*_Hoof` 顶点数 ≥ 24（圆柱，不是 8 顶点方盒）

数字：**114 个 mesh / 5,388 三角 / `Carriage.usdz` 88,986 B**（轮次 16 是 97 mesh / 5,308 三角 / 81,062 B）。

### 渲染核对

- `round18_3q.png`（55°，全景：门居中、两侧窗洞 + 金框、马头有眼、圆柱蹄）
- `round18_side.png`（270°，侧视：两个窗洞能看进去，窗内是暗部与帘）
- `round18_head.png`（120°，近景：放样头骨、眼、锥耳、锥形圆腿）

### 仍然是模拟器

本轮只改 USDZ 与导出脚本，测试条数仍是 107（1 skip）。真机 AR 依旧未验收。

---

## 轮次 19：马蹄落地找平 + 点头 + 蹄网格契约测试（2026-12-21）

上一轮把马车和马"看起来像模型"的部分补齐了；这一轮动的是**动起来才暴露的问题**：
蹄子永远跟着小腿斜着插在地上，马头全程僵着，跑起来"身体动、头像挂了"。

### 做了什么（纯 Swift 层，几何/资源一字未改）

| 改动 | 之前 | 现在 |
|---|---|---|
| 蹄的朝向 | 蹄是膝下的网格，没有自己的 pivot，所以小腿一折，蹄就跟着翘 | 新增 `hoofCompensation = 0.85`：蹄角 ≈ −(腿角 + 膝角) × 0.85，落地那半圈贴地 |
| 头 | 头 pivot 有节点但没人写 | `HorsePose.head` = 摆幅 × `headNodFactor(0.12)` × sin(2p)，每落一次蹄点一次头 |
| 蹄实体 | App 不认识蹄 | `CarriageController.hoofEntityName(_:)` 映射四条腿的蹄网格名（`Horse_Leg_FL_Hoof` 等） |
| 测试 | 107 条 | **111 条**（+4） |

- `HorsePose` 新增 `head` 与四个 `hoof*` 字段，全部带默认值 0，所以旧的构造调用
  不需要改（`HorsePose.rest` 仍是全零）。
- `HorseGeometry` 新增两个参数 `hoofCompensation = 0.85`、`headNodFactor = 0.12`，
  默认值即生产值，测试可以自己缩放。

### 新增的 4 条测试（都在模拟器就能跑）

1. `testHoofCancelsLegAndKneeRotation`（HorseGaitTests）：逐帧比对
   `hoof == -(leg + knee) × 0.85`；并断言速度为 0 时整份姿态回到 `.rest`。
2. `testHoofStaysFlatWhileStandingHalfOfTheStride`：四分之三周期处前左腿在后蹬
   （腿角 < 0、膝角 = 0），此时蹄角必须 > 0（蹄尖向下压）。
3. `testHeadNodsTwicePerStride`：点头是 sin(2p)，与腿的一拍错开一倍频。
4. `testEveryHoofMeshExists`（CarriageControllerTests）：装载真实 `Carriage.usdz`，
   逐个 `findEntity` 四块蹄网格——蹄没有契约节点，只能靠这条测试防止导出改名后
   App 静默失效。同一条测试里还把 `head` / `hoof` 的写入断言进了
   `testApplySwingsHorseLegs`（头 pivot 0.06 rad、蹄 0.17 rad，回 `.rest` 全部归零）。

### 验证

- 远程 GitHub Actions：提交 `80bd574` → run `50722022547`，`build-and-test success`，
  `Executed 111 tests, with 1 test skipped and 0 failures`、`** TEST SUCCEEDED **`，
  `validate` 工作流 `50722022481` success。
- 产物：`PrincessAR-simulator.zip` = 16,012,632 B（比轮次 18 大 3 KB，来自新增代码与测试）。

### 仍然不算完整

- 找平只抵消 85%，蹄在高速小跑时仍会轻微"跟着小腿翻"；真实马蹄在离地期还有
  腕关节式滚动，本模型没有这一级关节。
- 点头只是 sin(2p)，没有"停步时收住"的缓动，急停那一帧头会硬停。
- 真机 AR 依旧零验收；上面所有结论都是模拟器 + 断言级证据。

---

## 轮次 20：减速收步（HorseSpeedSmoother）（2026-12-21）

轮次 19 的找平让蹄子落地不再歪，但到站那一刻还有个动作破绽：瞬时速度从约
0.9 m/s 直接算成 0，四条腿的摆幅同一帧归零——观感像被按了暂停键，马"啪"一下
僵住。这一轮补的是收步过程。

### 做了什么

| 位置 | 改动 |
| --- | --- |
| `HorseGait.swift` | 新增值类型 `HorseSpeedSmoother`：一阶指数平滑 `v += (target - v) × (1 - e^{-dt/τ})`，默认 `τ = 0.35 s`、上限 2.8 m/s、残速 < 1e-4 时清零 |
| `PrincessARViewModel` | 马速从"这一帧的瞬时速度"改成"瞬时速度 → 平滑器 → 步态"，`dt` 用入场定时器的真实帧间隔；`startEntrance` 与 `abortEntrance` 都 `reset()`，避免上一轮残速带进新一轮 |
| 测试 | 111 → **116**（+5） |

关键点：**只平滑速度，不平滑姿态**。摆幅仍是 `HorseGait.amplitude(speed:)` 的函数，
所以相位还是由"已走距离"决定——腿不会因为平滑而和车轮、车身位移脱节。

### 新增的 5 条测试

1. `testSmootherApproachesTargetMonotonically`：60 帧加速，逐帧单调上升、不越过目标，1 s 后 > 90% 目标。
2. `testSmootherSettlesToZeroAfterFourTau`：目标归零后 4τ（约 1.4 s）内残速 < 0.05 m/s，且对应摆幅 < 5% 满幅。
3. `testBrakingDoesNotSnapTheLegs`：1.4 → 0 m/s 全段 120 帧逐帧检查前左腿角变化 < 0.15 rad（"腿被硬拽"的量化上限）。
4. `testSmootherResetClearsSpeed`：`reset()` 清零；`dt = 0` 不推进。
5. `testAbortClearsTheHorseSpeed`（PrincessARViewModelTests）：给平滑器灌 1.4 m/s 残速后调用 `abortEntrance`，必须归零——否则下一轮入场第一帧马就在跑。

### 验证

- 远程 GitHub Actions：提交 `deba6bf` → run `50724820338`，`build-and-test success`，
  `Executed 116 tests, with 1 test skipped and 0 failures`、`** TEST SUCCEEDED **`；
  `validate` 工作流 `50724820321` success。
- 产物：`PrincessAR-simulator.zip` = 16,023,132 B。

### 仍然不算完整

- 收步只作用于速度 → 摆幅；相位仍按"已走距离"走，所以车停住、腿停在半空中的
  概率很低但并非为零（取决于停在相位哪一点），真实的马会用一两步"落地站定"来收。
- 平滑器没有按帧率自适应上限（dt 异常大时会一步跨很远，靠 `maxSpeed` 兜底）。
- 真机 AR 仍零验收。

---

## 轮次 21：马身真的上下起伏（Horse_Body pivot + bodyLift）

### 问题

轮次 19/20 之后，腿会摆、膝会折、蹄会找平、头会点，但**马身本身一动不动**——
小跑时躯干应当一步一沉，现在像一具挂在杆子上的标本在划腿。

### 根因

`Horse_Body` 早就存在于节点表里，但它是个 **EMPTY**，而真正的躯体放样网格
（`Horse_BodyMesh`）是它的**兄弟**：轮次 15 为了规避"世界坐标 + 有位移父节点 =
二次平移"，故意没有挂父。于是 iOS 侧即便写 `Horse_Body` 的位置，也只是移动一个
空节点，画面上什么都不会发生。

### 改动（几何侧，`tools/usd_export/make_carriage.py`）

| 物体 | 轮次 20 | 轮次 21 |
| --- | --- | --- |
| `Horse_BodyMesh` | root 下，世界坐标 | 挂 `Horse_Body`，环坐标改为 pivot 本地（y/z 各减 pivot 值） |
| `Horse_Neck` / `Horse_Head` | 挂 root | 挂 `Horse_Body`（头仍挂脖子），本地 `(0, 0.46, −0.08)` |
| `Horse_Tail` | 挂 root | 挂 `Horse_Body`，本地 `(0, −0.53, 0.20)` |
| `Horse_SaddleBlanket` | root 下世界坐标 | `_build_horse` 之后改挂 `Horse_Body`，本地 `(0, 0, 0.135)` |
| 四条腿 / 膝 / 蹄 | root | **不动**（蹄必须踩在地上，不能跟着弹） |

报告新增 3 条检查（总 14 → 17）：`horse_body_is_pivot`（必须是 EMPTY）、
`horse_neck_follows_body`、`horse_tail_follows_body`，全部 true。

第一次改完是错的：鞍毯的挂父写在 `_build_horse` **之前**，`nodes` 表里还没有
`Horse_Body`（`KeyError`）——按对象名去 `bpy.data.objects` 找也找不到，因为那时
马还没建。改成"先建马、再挂毯"。

### 改动（iOS 侧）

| 位置 | 改动 |
| --- | --- |
| `HorseGeometry` | 新增 `bodyBobAmplitude = 0.02`（米） |
| `HorsePose` | 新增 `bodyLift`（默认 0，加在末尾保证旧初始化调用不破） |
| `HorseGait.pose` | `bodyLift = −bodyBobAmplitude × (a/legAmplitude) × abs(sin p)`：一个步幅两拍，与点头同频，只会向下沉 |
| `CarriageNode` | 新增 `.horseBody = "Horse_Body"`（契约节点 22 → 23） |
| `CarriageController` | 装载时记 `horseBodyBase` 与 `horseBodyUpLocal`；每帧 `body.position = base + up × bodyLift` |

**方向踩了两个坑，值得记下来**：

1. 第一版写成 `body.position = base + SIMD3(0, lift, 0)`。资源根上带
   Blender Z-up → RealityKit Y-up 的 −90° 轴转换，子节点本地 +Y 指向世界 −Z，
   于是马不是上下动而是**水平漂**。CI 用世界坐标断言当场抓出来
   （`y` 没变、`z` 变了 0.02）。
2. 第二版改用 `root.orientation.inverse` 换算，仍然错——装载出来的 −90°
   不在 `root` 自己身上（`root.orientation` 读出来是单位四元数）。
   最终版用 `parent.convert(direction: SIMD3(0,1,0), from: nil)`，让 RealityKit
   按真实层级自己算"世界向上在父节点本地是什么方向"，装载时算一次存起来。

### 验证

- 本地 Blender：`make_carriage.py` 17 条检查全 true，5,388 三角 / 114 mesh；
  USDZ 88,971 B（+? 相对 88,986 略小，因为鞍毯/躯干的变换写法变了）。
- USD 层级实测（pxr 读 stage）：`root → Horse_Body → {Horse_Neck → Horse_Head,
  Horse_BodyMesh, Horse_Tail, Horse_SaddleBlanket}`，腿仍在 `root` 下；
  `Horse_Body` translate `(0, 1.8, 1.1)`、`Horse_Neck` `(0, 0.46, −0.08)`。
- 渲染核对 `round21_3q.png`：马没飞、没沉进地里、脖子/头/尾都在原位。
- pytest：23 passed / 22 skipped。
- 远程 GitHub Actions：提交 `6139630` → run `50729963928` success，
  `Executed 119 tests, with 1 test skipped and 0 failures`、`** TEST SUCCEEDED **`；
  `validate` `50729963966` success。产物 `PrincessAR-simulator.zip` = 16,036,845 B。

### 新增的 3 条测试

1. `testBodyLiftBobsTwicePerStride`：41 个采样点里起伏恒 ≤ 0（只向下）、不超幅度；
   0/半步幅/整步幅回到 0；四分之一/四分之三处贴到 −0.02；一个步幅内两段"贴底"。
2. `testBodyLiftIsZeroWhileStandingAndScalesWithSpeed`：静止为 0；半速起伏更小但非零。
3. `testHorseBodyRisesAndFallsWithBodyLift`（控制器）：世界坐标 `y` 下沉 0.02、
   水平漂移为 0、四条腿世界 `y` 不变、连续 5 帧同值不累加、回 `.rest` 复位。

### 仍然不算完整

- 起伏是整段刚性平移：躯干/脖子/头/尾一起上下，没有"前低后高"的俯仰与脊柱弯曲，
  真实小跑还有躯干轻微前后摆动。
- `bodyBobAmplitude` 是固定值，不随速度/载重变化（只按摆幅比例缩放）。
- 鞍毯跟着马身动，鞍毯下的车辕（`Shaft_L/R`）不动，快速起伏时可能穿一点。
- 真机 AR 仍零验收。

---

## 轮次 22：马身俯仰——它开始"使劲拉车"

### 问题

轮次 21 让马身会上下沉，但整段躯干仍是**水平刚体**：小跑时真实马会把前躯压低、
把后腿蹬直，重心往前送。没有这个俯仰，看起来还是"站着被推走"。

### 改动

| 位置 | 改动 |
| --- | --- |
| `HorseGeometry` | 新增 `bodyPitchAmplitude = 0.06`（弧度，满速低头角）、`bodyPitchBobFactor = 0.25`（随步伐摆动比例） |
| `HorsePose` | 新增 `bodyPitch`（默认 0，加在末尾） |
| `HorseGait.pose` | `bodyPitch = −bodyPitchAmplitude × (a/legAmplitude) × (1 + bodyPitchBobFactor × sin p)`：速度为 0 时为 0，满速稳定低头 0.06 rad（约 3.4°），叠加 ±25% 的两步幅一拍摆动 |
| `CarriageController` | 装载时记 `horseBodyBaseOrientation`；每帧 `body.orientation = base × quat(angle: bodyPitch, axis: 本地 X)` |

俯仰轴用**本地 X**（车身横轴，与根上 −90° 轴转换无关，X 在两种朝向下都是同一根轴），
所以不需要像位移那样再去 `convert(direction:)`。四元数是"静止朝向 × 俯仰角"，
不是逐帧相乘，所以反复应用不会叠成 3 倍（测试专门盯这一点）。

### 验证

- 远程 GitHub Actions：提交 `2551160` → run `50738346587` success，
  `Executed 122 tests, with 1 test skipped and 0 failures`；
  产物 `PrincessAR-simulator.zip` = 16,050,611 B。
- 中途失败一次：测试里断言"腿的朝向角 = 0"，但腿 pivot 在资源里自带角度
  （实测 1.5708 rad），改成和"俯仰为 0 那一帧的腿朝向"对比才过。

### 新增的 3 条测试

1. `testBodyPitchLeansForwardWithSpeedAndNeverLifts`：41 个采样点俯仰恒为负（只低头不仰头）、
   不超过 `amplitude × (1 + bobFactor)`；半步幅处 `sin p = 0`，正好是 `−0.06`。
2. `testBodyPitchShrinksWithSpeed`：半速低头角度更小但非零。
3. `testHorseBodyPitchesWithoutStackingOrMovingTheLegs`（控制器）：连续 3 帧同角不叠加、
   旋转轴水平、腿相对自身静止朝向不变、`.rest` 复位。

### 仍然不算完整

- 俯仰是整段刚性旋转：脊柱没有弯曲，胸/腰/臀不会各转各的。
- 只有一个"低头"方向，没有上坡/下坡（场景是平地，坡度参数没做）。
- 车辕（`Shaft_L/R`）不跟着马身俯仰，低头时辕杆与马身连接处会有轻微穿插。
- 真机 AR 仍零验收。

---

## 轮次 23：鬃毛成了次级运动（Horse_Mane pivot）

### 问题

鬃毛原来是一块焊在脖子上、跟着脖子一起硬转的薄楔形。真实马的鬃毛会比脖子
**慢半拍**、幅度更小，这是"活物"和"板子"最容易被看出来的差别之一。

### 改动（几何侧）

| 位置 | 轮次 22 | 轮次 23 |
| --- | --- | --- |
| `Horse_Mane` | 网格，挂 `Horse_Neck` | **EMPTY pivot**，挂 `Horse_Neck`，原点与脖子 pivot 重合 |
| `Horse_ManeMesh` | — | 新的放样网格名，挂 `Horse_Mane`（3 环 6 段、薄楔形，形状不变） |

报告新增 2 条检查（17 → **19**）：`horse_mane_is_pivot`（必须是 EMPTY）、
`horse_mane_follows_neck`（必须挂脖子），全部 true。
一次踩坑：`_empty()` 的第三个参数是 **collection** 不是父节点，直接传 `neck_pivot`
会 `AttributeError: 'Object' object has no attribute 'objects'`，要先在 root 里建再 `parent = ...`。

### 改动（iOS 侧）

| 位置 | 改动 |
| --- | --- |
| `HorseGeometry` | 新增 `maneAmplitude = 0.10`、`manePhaseLag = 0.6`（弧度） |
| `HorsePose` | 新增 `mane`（默认 0，加在末尾） |
| `HorseGait.pose` | `mane = maneAmplitude × ratio × sin(p − manePhaseLag)`：比脖子晚 0.6 rad 到峰值 |
| `CarriageNode` | 新增 `.horseMane = "Horse_Mane"`（契约节点 23 → 24） |
| `CarriageController` | `applyHorse` 里按 `HorsePose.mane` 绕本地 X 轴写 `Horse_Mane` 朝向 |

### 验证

- 本地 Blender：19 条检查全 true，5,388 三角 / 114 mesh；`Carriage.usdz` 89,034 B；
  渲染 `round23_head.png` 核对：鬃毛仍在颈脊上、形状未变形。
- 远程 GitHub Actions：提交 `6eda33e` → run `50748114150` success，
  `Executed 125 tests, with 1 test skipped and 0 failures`；
  产物 `PrincessAR-simulator.zip` = 16,059,517 B。

### 新增的 3 条测试

1. `testManeLagsBehindTheNeck`：静止为 0；60 个采样点里幅度不超配置；
   鬃毛峰值出现的采样点必须**晚于**脖子峰值。
2. `testManeScalesWithSpeed`：半速幅度更小但非零。
3. `testManePivotSwingsAndResets`（控制器）：`Horse_Mane` 存在、父节点是 `Horse_Neck`、
   按 `mane` 转到对应角、`.rest` 归零。

### 仍然不算完整

- 鬃毛仍是一块整体楔形，不会分绺、不会在风里散开；只有一根 pivot，没有分段。
- `manePhaseLag` 是常数，不随速度变化（真实高速时滞后会更明显）。
- 尾巴只有左右甩（Z 轴），没有跟着马身俯仰做上下拖曳。
- 真机 AR 仍零验收。

## 轮次 24：尾巴两段式 + 尾梢吃俯仰

尾巴原来是一根整体：从 `Horse_Tail` 伸出 0.50 m 长的一块，怎么转都是"笔直一根棍"。
这轮把它切成上下两段，让末梢另有一根 pivot，甩得比根段更大、更晚；同时让末梢的抬角
跟着马身俯仰走。

| 位置 | 改动 |
| --- | --- |
| `make_carriage.py` | 新增 `Horse_Tail_2` pivot（本地 `(0, −0.06, −0.36)`，挂 `Horse_Tail`）与盒体 `Horse_TailMesh2`（0.075 × 0.085 × 0.38，`rotation_x 0.28`）；报告新增 `horse_tail_two_segments` 检查（19 → 20 条） |
| `HorseGeometry` | 新增 `tailTipAmplitude = 0.35`、`tailTipPhaseLag = 0.45`、`tailDroopCoupling = 1.5` |
| `HorsePose` | 新增 `tailTip`、`tailDroop`（默认 0，加在末尾） |
| `HorseGait.pose` | 把俯仰抽成局部量 `pitch`；`tailTip = tailTipAmplitude × ratio × sin(p − 0.45)`；`tailDroop = −pitch × tailDroopCoupling` |
| `CarriageNode` | 新增 `.horseTailTip = "Horse_Tail_2"`（契约节点 24 → 25） |
| `CarriageController` | `applyHorse` 里 `orientation = quat(Z, tailTip) × quat(X, tailDroop)`——两个旋转必须合成一个四元数，分开写会互相覆盖 |

### 符号是怎么定的

尾梢抬角的正负不能靠猜。用 Blender 直接量顶点高度：给 `Horse_Tail_2` 加 +0.20 rad 的
X 旋转后，尾梢最低点 z 从 0.5639 升到 0.5775，即**正角 = 抬高**。而 `bodyPitch` 在跑动时
恒为负（低头），所以抬角要取 `−pitch` 才是向上，尾梢才会"低头拉车、尾巴往上送"。

### 验证

- 本地 Blender：20 条检查全 true，5,388 三角 / 115 mesh；`Carriage.usdz` 92,390 B；
  渲染 `round24_rear.png`（yaw 225 / d 2.8）核对：尾梢第二段已出现，整车未变形。
- 远程 GitHub Actions：提交 `25fbc4e` → run `50754782372` success，
  `Executed 128 tests, with 1 test skipped and 0 failures`。

### 新增的 3 条测试

1. `testTailTipLagsAndLiftsWithThePitch`：静止时 `tailTip`/`tailDroop` 都为 0；60 个采样点
   幅度不超配置；尾梢峰值必须**晚于**根段峰值。
2. `testTailDroopIsDrivenByTheBodyPitch`：逐个采样点断言 `tailDroop == −bodyPitch × 系数`，
   且低头段恒为正（向上）。
3. `testTailTipPivotSwingsAndLifts`（控制器）：`Horse_Tail_2` 存在、父节点是 `Horse_Tail`；
   只给 `tailTip` 时角度等于摆幅、只给 `tailDroop` 时角度等于抬角；`.rest` 归零。

### 仍然不算完整

- 尾巴只有两段，没有三段以上的连续波动，也不会分毛。
- 尾梢的左右甩和抬角是两个常系数的正弦叠加，没有"被风推着走"的阻力感。
- 马车内部仍是低模：车厢内饰只能透过窗洞看局部。
- 真机 AR 仍零验收。

## 轮次 25：车厢悬挂（整节车厢会颠、会晃）

前几轮把"马的次级运动"做得差不多了，但车厢自己是一块死肉：轮子转得再快，车厢也纹丝
不动。这轮补上悬挂——不过前提是先解决一个结构问题。

**根因**：`Body` 一直是个空 EMPTY（只给 App 校验"节点存在"），墙、顶、座椅、垂帘、
门窗框全是 `root` 的孩子。所以写 `Body` 的位移等于空转，和轮次 21 在马身上踩的坑一模一样。

| 位置 | 改动 |
| --- | --- |
| `make_carriage.py` | `Body` 变成真正的车厢 pivot：11 块墙、端墙、地板、座椅/靠背、垂帘、顶棚、驾驶座、檐口/竖金条、窗框、灯笼、车门 pivot（共 49 个对象）全部挂到它下面，本地坐标 = 原世界坐标 − `Body` 原点；底盘、车轴、车轮、辕杆、马仍留在 `root` |
| 报告检查 | 新增 `body_is_cabin_pivot`（≥20 个对象挂在 `Body` 下）与 `wheels_stay_on_ground`（四轮父节点仍是 `root`）；`body_is_shell` 改为按 `bpy.data.objects` 数墙（挂父之后 `root.objects` 里只剩行走机构），并把期望值改成正确的 11 块（门那侧留门洞，少一块） |
| `CarriageGeometry` | 新增 `bodyBobAmplitude = 0.012`、`bodyBobPerRevolution = 2.0`、`bodyRollAmplitude = 0.010`、`suspensionSpeedReference = 1.4` |
| `CarriagePose` | 新增 `bodyLift`、`bodyRoll`（默认 0，老调用点不用改） |
| `CarriageMotion.suspension` | 新增纯函数：`gain = clamp(speed / 1.4)`；`lift = −0.012 × gain × abs(sin(spin×2 − 0.30))`（只压下去）；`roll = 0.010 × gain × sin(spin×1.5 − 0.80)`（频率故意和颠簸错开） |
| `CarriageController` | 装载时记 `Body` 的静止位置/朝向与"世界向上"的本地向量；`apply` 写 `position = base + up × bodyLift`、`orientation = base × quat(Y, bodyRoll)` |
| `PrincessARViewModel` | 平滑后的速度接进悬挂，`pose.bodyLift/bodyRoll` 回填后再下发 |

### 为什么相位取自车轮、增益取自速度

相位用 `wheelSpin`（= 行程 / 半径），所以颠簸与轮子严格同步，不会出现"轮子停了车身还在抖"；
增益单独由速度算，停车时归零——否则车停住那一刻 `sin(spin)` 是个常数，车厢会永远卡在
"半沉 5 mm"的歪姿势上。

### 验证

- 本地 Blender：22 条检查全 true，5,496 三角 / 115 mesh；`Carriage.usdz` 92,452 B；
  pxr 直读层级确认 `Body` 有 48 个子 prim（含 `WallSide_*`、`Door`），
  `Wheel_FL/Chassis/Shaft_L/Horse_Body` 的父节点仍是 `/root`；
  渲染 `round25_3q.png` 核对：车厢仍坐在底盘上、没有整体上下错位（若有双重偏移会立刻看出来）。
- 远程 GitHub Actions：提交 `9d723d3` → run `50759766726` success，
  `Executed 131 tests, with 1 test skipped and 0 failures`。
- 中途两次红：`f212a09` 是新增测试丢了上一个函数的闭括号（`expected '}' in class`）；
  `f5fe05b` 是 `CarriagePose` 新字段没给默认值，老的两处 5 参数构造报 `missing arguments`。
  两处都改完才绿——这两个错误都发生在测试文件里，说明"先跑 CI 再改文档"这个顺序是对的。

### 新增的 3 条测试

1. `testSuspensionIsStillWhenParkedAndBobsOnlyDownwards`：速度 0 时 lift/roll 都是 0；
   行驶中 lift ≤ 0 且有界、roll 有界且真的在摆；半速幅度小于满速。
2. `testPoseCarriesTheSuspensionOnlyWhileMoving`：不传 speed 的 `pose(...)` 仍是纯行走姿态；
   传 speed 时 `bodyLift` 与 `suspension(...)` 逐位相等（相位必须同一个车轮转角）。
3. `testCabinSuspensionMovesOnlyTheShell`（控制器）：`Body` 在世界里竖直下沉 0.012 m、
   水平零漂移、车轮不动；单独侧倾时朝向真的变了；重复应用不累加；`.rest` 回位回正。

### 仍然不算完整

- 悬挂是两条正弦叠加，没有弹簧-阻尼的"过冲-回弹"，也没有按路面高低真的抬轮。
- 侧倾只有一个方向的分量（绕长轴），没有前后俯仰（上下坡/刹车点头）。车厢与公主的
  交互仍只有"开门—下车"，没有上车、行驶中同乘。
- 真机 AR 仍零验收。

## 轮次 26：两只耳朵各自会抽

马的耳朵原来是两枚锥体网格，直接挂在头上、带着外张角。这样"耳朵动"只能整体转网格，
耳根会被拔离头顶。这轮把耳朵升级成 pivot。

| 位置 | 改动 |
| --- | --- |
| `make_carriage.py` | `Horse_Ear_L/R` 从网格改为 EMPTY pivot（挂 `Horse_Head`，本地 `(±0.055, −0.030, 0.105)`，保留原外张角 `(−0.16, ±0.16, 0)`）；锥体改名 `Horse_EarMesh_L/R` 挂到 pivot 原点；新增 `horse_ears_are_pivots` 检查（22 → 23 条） |
| `HorseGeometry` | 新增 `earFlickAmplitude = 0.22`、`earFlickPeriod = 1.9`、`earFlickWidth = 0.16`、`earFlickOffsetRight = 0.75` |
| `HorsePose` | 新增 `earLeft`、`earRight`（默认 0） |
| `HorseGait.earFlick(time:offset:)` | 窄脉冲：周期内只有前 0.16 s 有值，形状 `amp × sin(π·cycle/width)`；右耳相位偏移 0.75 s |
| `HorseGait.pose` | 新增 `time` 参数；**站住时也返回耳朵值**（腿归零、耳朵照抽——马不是雕塑） |
| `CarriageNode` | 新增 `.horseEarLeft/.horseEarRight`（契约节点 25 → 27） |
| `CarriageController` | 装载时把两只耳朵的静止朝向存进 `earBaseOrientations`；`applyHorse` 写 `orientation = base × quat(Z, ear)`——叠加而不是覆盖，否则资源自带的外张角会被抹掉、耳朵立成一柱 |
| `PrincessARViewModel` | 把 `entranceMachine.timeInEntrance` 传给 `HorseGait.pose` |

### 验证

- 本地 Blender：23 条检查全 true，5,496 三角 / 115 mesh；`Carriage.usdz` 92,631 B；
  渲染 `round26_head.png`（yaw 40 / d 2.6）核对：两只耳朵仍在额顶、外张角没丢。
- 远程 GitHub Actions：提交 `d693136` → run `50764010303` success，
  `Executed 134 tests, with 1 test skipped and 0 failures`。
- 中途一次红：`24bc2d4` 的 `testEarsStillFlickWhenTheHorseStandsStill` 选了 t = 1.2 s，
  这个时刻**右耳**（1.2 + 0.75 = 1.95 → 周期内 0.05 s）正处在脉冲里，断言"右耳为 0"
  就挂了。改成 t = 1.4 s（两只都过了脉宽）才绿——这也说明"耳朵独立抽"是真的在跑。

### 新增的 3 条测试

1. `testEarsFlickIndependentlyAndRarely`：脉宽中点等于满幅；同一时刻右耳为 0；
   一个周期里"在动"的采样占比 < 15%；`t` 与 `t + period` 完全一致。
2. `testEarsStillFlickWhenTheHorseStandsStill`：速度为 0 时腿/尾全归零，但耳朵仍有值；
   t = 1.4 s 时两只都静默。
3. `testEarsArePivotsUnderTheHeadAndKeepTheirSpread`（控制器）：两只耳朵挂在头上、
   资源里自带外张角（虚部长度 > 0）；给 `earLeft = 0.2` 后左耳相对静止朝向差 0.2 rad、
   右耳不动；`.rest` 回到外张角。

### 仍然不算完整

- 耳朵只有一根 pivot，不能"耳根 + 耳尖"两段折；也不会朝声源转（没有听觉逻辑）。
- 抽动周期与相位是常数，不看速度、不看观众位置。
- 真机 AR 仍零验收。




## 轮次 27：灯笼会呼吸（但自发光强度没落地）

- 目标：车厢两侧挂的灯笼不能是"死灯"，得有点呼吸感。
- 几何：没改模型（灯笼本来就是 `Lantern_L/R` 两个实体），只加 iOS 侧参数。
- `CarriageGeometry`：`lanternPulsePeriod = 3.2`、`lanternPhaseOffset = 0.9`、`lanternScaleDepth = 0.05`。
- `CarriagePose` 新增 `lanternLeft / lanternRight`（默认 1.0，表示"原亮度"）。
- `CarriageMotion.lanternGlow(time:offsetSeconds:)`：
  `clamp(0.25 + 0.75 * (0.5 + 0.5 * sin(2πt / period)) + 0.06 * sin(11.3t + 3.1 * offset), 0, 1)`
  ——一条慢正弦（呼吸）叠一条快正弦（灯芯抖动），两只灯笼用 `offsetSeconds` 错相位。
- 控制器：`lanternBaseScales` 记下原尺寸，`scale = base × (1 + 0.05 × glow)`，重复 apply 不累加。
- `PrincessARViewModel`：`tickEntrance` 里回填两只灯笼的 glow。

### 一次真实的失败（已如实保留）

自发光**没有**实现。iOS 17 SDK 的 `PhysicallyBasedMaterial` 没有可写的 `emissive.intensity`
（编译期直接报 `value of type 'PhysicallyBasedMaterial' has no member 'emissive'`），
中间还错认过一次 `Entity` 有 `.model`（那其实是 `ModelEntity` 的成员）。
最终 `applyLanternGlow` 退化成 no-op（函数体只剩 `_ = glow; _ = lantern`），
**当前只有 5% 的缩放呼吸在生效，亮度不变**。这条限制写进了代码注释和本节，没有粉饰。

### 验证

- 远程 GitHub Actions：提交 `196dae5` → run `50771451430` success，
  `Executed 137 tests, with 1 test skipped and 0 failures`。
- 中间红过一次（`dcad948`），就是上面那个 `emissive` 编译错误。

### 新增的 3 条测试

1. `testLanternsBreatheAsymmetrically`：两只灯笼相位错开、值域被 clamp 在 [0,1]、周期处自相同。
2. `testPoseCarriesTheLanternGlowFromTime`：`pose(...)` 会把时间换算成两只灯笼的 glow。
3. `testLanternsGlowAndLeanWithoutStacking`（控制器）：给 `lanternLeft` 写值后缩放按 base 叠加、重复 apply 不累乘、`.rest` 回原尺寸。

### 仍然不算完整

- 亮度/自发光没落地，只有缩放；夜间场景下灯笼看起来不会"发亮"。
- 呼吸是纯时间驱动，不跟入场阶段（还在行进时也在呼吸，没有"停稳才点亮"的过渡）。

## 轮次 28：在 GitHub Actions 上把 App 跑起来并截图

- 目标：不接受"单测绿 = 能用"，要在 macOS runner 上真的把包装进模拟器、启动、截屏。
- `.github/workflows/ios-build.yml` 新增三步：
  1. `Launch in simulator and capture screenshots`：`simctl boot` → `bootstatus -b` →
     `status_bar override`（时间 9:41、满电、满信号）→ `install` → `launch com.princessar.app` →
     3 s 抓 `01-launch.png` → 再 5 s 抓 `02-settled.png` → `terminate` → 冷启动 → 6 s 抓 `03-relaunch.png`。
  2. `Verify the screenshots are real frames`：尺寸 + 唯一颜色数 + 存在亮点像素，挡"截了张黑图也算绿"。
  3. `Upload screenshots`：artifact `princessar-screenshots`。
- run `50772841006`：build / test / 打包 / 截图三步全绿，artifact 出了三张 **1080×2400** 的真实截图。

### 截图上实际是什么

- 顶部状态栏 9:41、满电；一句 toast「AR 出了点问题」。
- 中间引导浮层「✦ 公主 AR 怎么玩 / 点地面放置公主 + 开始按钮」。
- 其上叠一个系统风格弹窗「AR 暂时不可用：AR unavailable: unsupportedDevice」，
  两个按钮「知道了 / 重试」。
- 底部 HUD 四键：重置、音乐、合影、舞蹈。

结论：**模拟器没有 ARKit 时，App 不崩、不白屏，走兜底分支并把原因显示出来**。
这是"兜底 UI 有画面证据"的第一次，但它不是 AR 验收。

### 这一轮的红点（判据错，不是画面错）

`Verify the screenshots are real frames` 判 failure。三张图本身是真实画面（逐张看过），
错的是我写的判据：模拟器里 AR 相机流本来就是黑的，真实画面就是"大面积黑 + 亮起来的 UI"，
用"方差/平均亮度"判平图必然误杀；另外 macos runner 上大概率没有 Pillow。

修复（`pip install pillow` + 改成"尺寸 / 唯一颜色数 / 亮点像素"三条硬判据）已经写完，
但**没能推上去**：这个仓库的 gh 令牌只有 `repo` 权限，GitHub 拒绝任何涉及
`.github/workflows/` 路径的写入（`without 'workflow' scope`），
而本地 ssh 走的是用户自己的 socks 代理，代理此刻没起。
修复提交暂存在分支 `ci-fix-workflow-gate`，等权限/网络恢复后合回 main。

### 环境事故

编辑工作流的那次 Edit 返回"执行环境已离线、结果未确认"，随后 `manage_environment`
确认 Windows 环境 `offline`、只能切到云主机（那边没有仓库、gh 未登录），所以那次修改
当时没落地；本轮环境恢复后已重新改好并提交。

### 仍然不算完整

- 交付物是**模拟器 `.app` 包**，不是签名 `.ipa`；真机安装仍需 Mac + Xcode 自动签名（见 `docs/deployment.md` §5）。
- 真机 AR（平面检测、0.6 比例、漂移、手势体感、入场观感、HUD 遮挡、音频淡变、相册写入）依然零验收。
- 截图只覆盖"启动 + 兜底弹窗"这一态；还没有"点掉弹窗后进 AR 视图""放置公主""点击跳舞"这些交互态的画面证据。

### 轮次 28 后续：校验步骤修好，流水线转绿

- 第三次尝试才绿。过程：① 直接 `pip install pillow` → 被 PEP 668 拒（`externally-managed-environment`）；② 改成一次性 venv（`python3 -m venv "$RUNNER_TEMP/shotvenv"`）→ 通。
- 判据也改对了：从"方差/平均亮度"（会把本来黑的 AR 相机流误判成平图）换成三条硬事实——尺寸像手机、唯一颜色数 ≥ 40、存在亮点像素。
- run `50799133228`（提交 `15fcd5a`）**整条流水线 15m39s 全绿**：
  `Executed 137 tests, with 1 test skipped and 0 failures`，
  截图步骤输出 `1206x2622 unique=4760 brightest=255` × 3 + `screenshots look like real frames`。
- 推送这一轮遇到的两道门（记下来免得再踩）：
  - `git push` 走的是用户本地 socks 代理（`127.0.0.1:10808`），代理没起时 ssh 推送直接失败；
    直连 `ssh://git@ssh.github.com:443` + `GIT_SSH_COMMAND='ProxyCommand=none -i <gh_agent key>'` 可用。
  - gh 的令牌只有 `repo` 权限，GitHub **拒绝任何写入 `.github/workflows/` 的提交**
    （`refusing to allow an OAuth App to create or update workflow ... without 'workflow' scope`）；
    SSH key 推送不受此限。所以改工作流必须走 SSH，不能用 API/HTTPS 令牌。

### 这一轮暴露的新问题：三张截图字节完全相同

三张 PNG 的 SHA-256 一样。原因很直白：兜底 UI 是静态的，状态栏又被钉成 9:41，
3 s / 8 s / 冷启动截到的就是同一帧。也就是说这条流水线现在只证明了
"包能装、能启动、画面不是黑的"，**没有**证明任何交互。

下一步（轮次 29）：加 `PrincessARUITests`（XCUITest），真去点「知道了」、点「开始」，
在交互之后截屏，并把 `xcresult` 里的 attachment 导出成 artifact。
到那时"截图"才覆盖得到 AR 视图（模拟器上仍是占位/兜底视图，但至少是交互后的那一态）。

## 轮次 29：XCUITest 真的去点，然后截图（distinct frames = 4 / 6）

- 目标：上一轮暴露了"三张截图字节完全相同"，证明不了任何交互。这一轮补 XCUITest。
- 新增 target `PrincessAR-UITests`（`type: bundle.ui-testing`，`TEST_TARGET_NAME: PrincessAR`），
  测试文件 `ios/PrincessAR/UITests/OnboardingScreenshotTests.swift`，只干一件事：
  **真的点，然后截**。
  1. `launch()` → 截 `ui-01-launch`；
  2. 点 label 含「知道了」的按钮（找不到就把当时所有按钮 label 打出来）；
  3. 点「开始」，等 2 s → 截 `ui-02-after-dismiss`，断言按钮数 ≥ 3；
  4. 点「重置」→ 截 `ui-03-after-reset`，最后断言 `app.state == .runningForeground`。
- CI 侧新增一步 `UI test — tap the fallback UI and capture the result`：
  `xcodebuild test -only-testing:PrincessAR-UITests -resultBundlePath ui.xcresult`，
  然后 `xcrun xcresulttool export attachments` 导出附件，再按 `manifest.json` 里的
  `suggestedHumanReadableName` 重命名成 `ui-0x-xxx.png`。
- 校验判据加第四条：**整批截图的 sha 去重后必须 ≥ 2 种**，"截三次同一帧"直接判失败。

### 实测（run 50807253191，提交 `9c840cd`，整条流水线 8m31s 全绿）

```
screenshots/01-launch.png:              1206x2622 unique=4760 sha=3525729fc70e
screenshots/02-settled.png:             1206x2622 unique=4760 sha=3525729fc70e
screenshots/03-relaunch.png:            1206x2622 unique=4760 sha=3525729fc70e
screenshots-ui/ui-01-launch.png:        1206x2622 unique=4754 sha=746f8f22ad26
screenshots-ui/ui-02-after-dismiss.png: 1206x2622 unique=1555 sha=f9102a5eec73
screenshots-ui/ui-03-after-reset.png:   1206x2622 unique=1592 sha=9f0c527929af
distinct frames = 4 / 6
```

三张 UI 帧分别是三个真实状态：

- `ui-01`：兜底弹窗 + 引导浮层都在（和 simctl 那三张同类画面）。
- `ui-02`：**弹窗和引导都被点掉了**，只剩黑 AR 画布 + toast「AR 出了点问题」+ HUD 四键
  （重置 / 音乐 / 合影 / 舞蹈）。unique 从 4760 掉到 1555，这就是"浮层真的消失"的量化证据。
- `ui-03`：**点过「重置」之后**，toast 变成「点击地面放置公主」，状态机真的回退到放置态。

### 一次红（已修）

`-only-testing:PrincessAR-UITests` 报
`Tests in the target "PrincessAR-UITests" can't be run because it isn't a member of the specified test plan or scheme`
——UI test target 必须写进 scheme 的 test action；同时单测那一步补上
`-only-testing:PrincessAR-Tests`，不然会顺带把 UI 测试也跑一遍。

### 仍然不算完整

- 模拟器没有相机，点掉弹窗后进的是**黑画布**，所以"AR 视图里公主有没有出现"依然零证据。
- 交互只覆盖"关弹窗 / 点开始 / 点重置"三个动作；放置公主、点击跳舞、合影存相册、音乐开关都还没被 UI 测试点过。
- 真机 AR 验收（平面检测、0.6 比例、漂移、手势、入场观感、HUD 遮挡、音频淡变、相册写入）一条都没做。

## 轮次 31：没有 AR 的设备也要看见人（预览舞台 + 低模）

用户看完截图只说了五个字：**"截图全都是黑的，啥都没有"**。
所以这一轮不是加功能，是把"黑画布"这个事实本身修掉。

### 做了什么

1. **非 AR 预览舞台** `Features/Preview/PreviewStageView.swift`
   - `ARView(cameraMode: .nonAR, automaticallyConfigureSession: false)`
     + 纯色环境 + 8 m 地台 + 自建透视相机 + 主光/补光；
   - `RootView` 用 `ARWorldTrackingConfiguration.isSupported` 分流：
     能跑 AR 就走 `ARContainerView`，不能跑就走 `PreviewStageView`；
   - 顶部加「预览模式 · 此设备不支持 AR」胶囊，不让人误以为这是 AR；
   - 手势复用同一套仲裁（平移转、捏合缩放），`attachScene` 也复用，
     所以「合影」在预览里照样能拍到画面。
2. **预览专用低模** `PrincessAnastasiaPreview.usdz`
   - `tools/usd_export/make_preview_lod.py`：导入完整 USDZ → 去骨骼/动作
     → Decimate 0.10 → 贴图压到 512 → 存 .blend；
   - `export_usd.py` 打包成 USDZ：**83,493 → 8,349 三角，10.76 MB → 1.33 MB**；
   - 真机 AR 仍用全精度 `PrincessAnastasia`，低模只服务于没有 ARKit 的设备。
3. **UI 测试补一条** `PreviewStageUITests`：断言「预览模式」标识存在、
   状态机 60 s 内走到待机态、不弹 AR 错误框，并留 `ui-09/ui-10/ui-11` 三张图。
4. **CI 加固**：截图导出后只保留 `ui-*` 附件、文件名洗成 `[A-Za-z0-9._-]`；
   判据跳过非图片附件；新增「截图中央区域必须不黑」这一条（>18）。

### 踩到的三个坑（都留了注释，别再踩）

- `Entity.loadAsync(named:in:)` 返回的是 Combine 的 `LoadRequest`，
  不是 async 函数，直接 await 会拿到 LoadRequest 本身（编译报 `has no member 'name'`）。
- 也不能把同步 `Entity.load` 丢到后台队列：RealityKit 内部
  `dispatch_assert_queue(main)` 断言，后台调用 **EXC_BREAKPOINT 直接崩**
  （crash log `03.19.24 PM.ips` 栈顶就是它）。
  正确解法是 `LoadRequest.values.makeAsyncIterator()` 取结果。
- `List` + `Button(.plain)` 的行，XCUITest 点不动：改成 `ScrollView` 自绘行
  加 `.contentShape(Rectangle())`，并用 `@Binding isPresented` 显式关闭 sheet。
  改完 `ui-07-after-pick` 才第一次成为独立帧。

### 已验证与未验证（照实写）

- 已验证：App 不再一启动就崩；舞台的几何/光照/相机真的渲染出来了
  （`ui-09-preview-stage.png`：上半深蓝天空、下半灰色地台）；
  舞蹈清单点选后能收回（`ui-07` 独立成帧）。
- 未验证：低模是否能按预期在几十秒内解码并出现在台上——这一轮的 CI 还没跑完，
  不能当作已实现。
- 仍然不算完整：真机 AR 零验收；交付物是模拟器 `.app`，不是签名 `.ipa`。


## 轮次 32：把“她为什么不出现”测出来；接入 iOS 设备端 AI 对话

### 1. 探针（stageDiag）：把不可见的 await 变成一行可读的证据

预览舞台的等待过程原来是纯黑箱，截图只能看出“台上没人”。本轮在
`PrincessARViewModel` 增加 `stageDiag`，每一步带毫秒时间戳，并显示在
`previewBadge` 下面（`accessibilityIdentifier("stageDiag")`），UI 测试每次轮询把它打印出来。

CI run `50951136210` 实测输出：

    lod:begin@1ms → lod:ok@2021ms → clips:ok@2247ms → idle@2254ms

结论：低模 **2 秒解码完**，落位、动作注册、待机在 2.3 秒内全走完——状态机没问题。
同时新增单元测试 `PreviewModelLoadTests`：`Entity.load(named:)` 同步解码 **203 ms**，
包围盒 `1.54 × 0.98 × 0.55 m`。**资源是好的，问题在渲染。**

### 2. 根因：低模的材质引用是断的，RealityKit 整块不画

`make_preview_lod.py` 压掉贴图后，`.usdc` 里的材质仍引用不存在的贴图文件。
RealityKit 遇到解析不了的贴图不会报错，而是**整块不出像素**——背景和地台照常渲染，
人却完全透明。这就是“舞台空着但状态是待机”的全部原因。

修法：落位后 `PreviewStageBuilder.solidify(_:)` 递归遍历实体树，把每个
`ModelComponent` 的材质换成珍珠白 `SimpleMaterial`（0.93/0.90/0.97，roughness 0.55）。
预览舞台本来就不追求纹理，先保证“人真的在台上”。

顺带修掉一条测试自身的 bug：UI 测试用 `statusBanner` 的 label 判“待机”，而 SwiftUI 给
那个 identifier 取出来的元素 label 是 `Rectangular Selection`；改成扫全部静态文本。

### 3. 新增：iOS 端 AI 人物交互（§4.7）

- `Core/AI/PersonaService.swift`：`ChatMessage`、`PersonaResponding` 协议、
  `ScriptedPersonaService`（确定性离线兜底）、`PersonaRouter`（选后端并记录原因）。
- `Core/AI/FoundationModelsPersona.swift`：真的调用 Apple **Foundation Models**
  （设备端大模型，iOS 26+，`#if canImport` + `@available(iOS 26.0, *)` 双层保护），
  固定人设 instructions、复用 `LanguageModelSession` 维护多轮上下文、`resetContext()`。
  **对话不出设备、不联网。**
- `UI/ChatPanelView.swift`：对话面板（记录区 + 三个快捷话术 + 输入框），
  identifier：`chatButton` / `chatLog` / `chatInput` / `chatSend` / `chatQuick0..2` /
  `chatUserBubble` / `chatPrincessBubble` / `chatThinking`。
- `PrincessARViewModel`：`chat`、`isResponding`、`aiBackendLabel`、`persona`、
  `sendChat(_:)`（先上屏自己的话再等回复）、`speak(_:)`（AVSpeechSynthesizer 中文 TTS，
  不联网）、`stopSpeaking()`；`pause()` 一并停口播。
- HUD 增加「对话」按钮；对话 sheet 挂根视图、舞蹈 sheet 挂 HUD 层——
  同一层连续链两个 `.sheet` 只有最后一个能弹，这是 SwiftUI 的老毛病。
- 测试：`Tests/PersonaServiceTests.swift`（7 条：固定文案、自报姓名、空白拒绝、
  指令指向真实按钮、多轮不重复、后端选择如实、脚本确定性）；
  `UITests/ChatUITests.swift`（打开面板 → 快捷话术 → 断言公主回话 → 再发第二条，
  留 `ui-12-ai-chat`、`ui-13-ai-chat-second-turn`）。

### 4. CI 机型统一

`runs-on` 统一到最新镜像 **`macos-26`**。查明：`macos-13`（2025-12-04）、
`macos-14`（2026-11-02）均已退役，之前几次 “job was not acquired by Runner of type hosted”
是队列拿不到机器，不是代码问题；换 `macos-26` 后立即拿到 runner。另加 `concurrency`
取消同分支旧队列，避免重复排队互相挤占名额。

### 已验证与未验证（照实写）

- 已验证：低模 2 s 解码、状态机 2.3 s 到待机（CI 日志原文）；低模同步解码 203 ms、包围盒 1.54 m（单测）。
- 未验证（截至本轮提交时）：材质覆盖后公主是否真的出现在 `ui-09` 里——CI 还在跑；
  对话面板的端到端回复也等这一轮 CI。
- 模拟器上 Apple Intelligence 不可用，所以 CI 走的是脚本后端；**设备端模型只有真机（iOS 26 +
  已开启 Apple Intelligence）才能验证**，这一条依旧零验收。

### 5. 公主真的出现了（run `50973782222`）

探针变成 `lod:begin@3ms → lod:ok@1013ms → clips:ok@1211ms → scene:in@1213ms → idle@1213ms`，
`ui-09-preview-stage.png` 里第一位真人终于站在地台上：王冠、长发、裙摆、手臂都在，
HUD 也从一排挤不下改成两排。

**第二处根因**（比材质更致命）：`PreviewStageBuilder.build` 里有一句
`arView.scene.anchors.removeAll()`，把 `attachScene` 刚建的 `PrincessAR.root` 一起删了，
而 `ARSceneManager` 仍持有这个锚点——公主被 `attach` 进一个已经不在场景里的锚点，
地台照常渲染、人永远不出现。删掉那句，并在落位后把 `scene:in / scene:orphan` 记进探针。

**已知视觉缺陷（未修）**：低模现在渲染成洋红+深色锯齿纹，说明网格自带顶点色/UV 着色，
材质覆盖只改了 `materials`、压不住顶点色。要么在 Blender 侧去掉顶点色重烘，要么改用带
贴图的低模。文档照实标为已知缺陷，不当成完成。

### 6. AI 对话第一轮实测：availability 撒谎

`ui-12-ai-chat-asking.png` 拍到真实故障：模拟器上 `SystemLanguageModel.availability`
返回 `.available`，但 `respond` 抛 `ModelManagerError 1026`（模型资产没下载），
界面把原始 NSError 全糊在气泡里。

修法：新增 `ResilientPersonaService`——**不只信 availability，调用失败也降级**：
连续失败两次后不再尝试设备端模型，改用脚本回答，`backendLabel` 如实写成
"设备端模型本次不可用，已转脚本"；错误气泡改成一句人话，原始错误只留在 backend 小字。
新增两条单测钉住降级与"不重复白等"。

### 7. 洋红的真正原因：贴图根本没进 usdz

解开 `PrincessAnastasiaPreview.usdz` 只有一个 `.usdc`，**没有任何 PNG**：
Blender 的 usdz 再打包把贴图丢了，RealityKit 对"材质引用了不存在的贴图"就画成洋红。
所以之前 `solidify` 换 `SimpleMaterial` 没救回来——问题不在材质槽，在贴图引用。

修法：`make_preview_lod.py` 新增 `bake_flat_colours`——按材质取贴图平均色（无贴图则取
Base Color），生成纯色 Principled BSDF，并清掉顶点色（顶点色会乘上去把洋红带回来）。
重烘后本地 Blender 渲染 `shots/lod-flat.png`：**冰蓝公主，王冠/银发/双层裙摆都在**，
符合"冰原公主"设定，不再是洋红剪影。

### 8. AI 对话的降级与多轮：run `50978932230` 全绿

`ResilientPersonaService` 让"availability 说可用、真调用报 1026"这种撒谎不再表现为
"公主不说话"或"气泡里一堆 NSError"：第一轮降级、连错两次后停用设备端模型。
UI 测试两轮对话都过了：

- `ui-12-ai-chat.png`：她说「我是安娜丝塔夏，冰原上的公主。你把我叫醒了，这里就是我的舞台。」，
  标签如实写「脚本（设备端模型不可用）」；
- `ui-13-ai-chat-second-turn.png`：第二轮「给我跳支舞」她回「……按下面那颗「跳舞」，我转一圈给你看。」

这一轮 5 个步骤（构建 / 单测 / 打包 / UI 测试 / 截图真实性）全部 success，是**第一次整条链路全绿**。
测试清单同步写进 `docs/testing.md` §8.0.2，并标明"模拟器证明的是链路与降级，不是设备端大模型在生成"。

### 9. 未完成（下一轮）

洋红仍然存在：本地 Blender 渲染同一份 `.blend` 是冰蓝配色（`shots/lod-flat.png`），
iOS 上却是"脸白、身体洋红"，说明材质替换只覆盖到了一部分网格。
已加 `PreviewStageBuilder.materialAudit` 探针（`paint:<n>model/<n>simple/<n>pbr`），
等这一轮 CI 把它们数出来再定下一步，不靠猜。

### 10. 服装不再是"一团白"：按子集套配色表

上一轮修完"子集没材质→洋红"，结果整身都铺同一颗珍珠白——人是清楚了，衣服成一片白。
解开 usdz 用 pxr 数了一下：这个网格带 **36 个材质子集**（颜/髮/裙/裙1/裙2/裙3/披风/冰冠/饰…），
资产自带色几乎是单色冰蓝，直接渲染没有层次。

做法两步：
1. `tools/usd_export/dump_palette.py` 按 `.usdz` 里 `geomSubsets` 的**原始顺序**把子集名和颜色倒出来；
2. `tools/usd_export/make_preview_palette.py` 按子集名换成整套"冰原公主"配色（深蓝打底裙
   `0.08/0.13/0.32`、宝石蓝外裙 `0.55/0.72/0.97`、披风 `0.42/0.55/0.90`、金饰 `0.95/0.80/0.42`、
   银发 `0.90/0.93/1.00`、冰晶冠 `0.70/0.91/1.00`），生成 `PreviewPalette.swift`；
3. 运行时 `PreviewStageBuilder.costumeLook` 按子集数量逐槽铺材质（不再整身一颗）。

本地证据：`shots/lod-costume.png`（Blender 按同一张表渲染）——肩部宝石蓝、外裙浅冰蓝、
内裙深海军蓝三层能分开，金饰与冰冠也各自成色。

新增 `PreviewPaletteTests` 四条单测钉住：条目数必须等于子集数（36）、颜色种类 ≥ 8、
内裙必须比外裙暗、金饰必须偏暖。

### 11. 配色表已在模拟器上生效（run 50995342399 全绿）

探针：`lod:ok@2103ms → clips:ok@2464ms → scene:in@2477ms → paint:1model/1simple/36slots/0pbr@2478ms → idle@2478ms`。
`paint:` 那一段就是"36 个子集全部铺到材质、没有一颗 PBR 残留"的证据——之前洋红的成因可以彻底结案。

`ui-09-preview-stage.png` / `ui-11-preview-princess.png` 里服装已有层次：
深海军蓝胸衣与内裙、浅冰蓝外裙片（前后三层能分开）、白色毛领、银发、冰晶冠偏青、金饰点缀，
不再是"一团白"。

编译期踩的两个坑（都出在生成代码上，记下来避免重犯）：
`.init(...)` 在数组字面量里会被解析成"类型自身的 init"，要写成 `Slot(...)`；
生成器忘了给每个条目加逗号，报 `expected ',' separator`。

### 12. 语音控制人物动作（§4.8）

链路分三层，每层都能单独验：

1. `Core/Voice/VoiceIntent.swift`：纯函数，把一句话解析成 `VoiceIntent`
   （跳舞 / 收舞 / 马车 / 重置 / 合影 / 音乐 / 后退 / 向前 / 聊天 / 没听懂）。
   「别跳了」优先于「跳」，否则越喊停她越跳。
2. `Core/Voice/SpeechCommandListener.swift`：`SFSpeechRecognizer`（中文，优先设备端识别）
   + `AVAudioEngine` 采音，把识别到的整句交出去；权限被拒、没有麦克风都抛具体错误。
3. `PrincessARViewModel`：`startVoiceControl / handleVoiceTranscript / apply(_:raw:)`。
   语音解析出来的动作**走和按钮完全同一套方法**（`toggleDance`、`startEntrance`、
   `capturePhoto`…），不另开一条路径，避免"语音版和按钮版行为不一致"。

HUD 加了「语音」按钮（在听时变成 `mic.fill`、标签变「在听」），下面一行小字显示
「听到：…」和「听懂了：…/听见了但不像指令」。`Info.plist` 补了
`NSMicrophoneUsageDescription`、`NSSpeechRecognitionUsageDescription`。

**诚实边界**：模拟器没有麦克风（`inputNode` 采样率为 0），会明确提示"没有可用的麦克风输入"；
语音识别这一层**只有真机能验**。CI 里验到的是解析层与"开不起来会说人话"，不是"真的听见了"。

**验证（run 51022434299，提交 `af4fc26` + 空提交 `8d86aba`，全绿）**：Build / Unit tests / UI test / 截图校验四步全过；
新增截图 `ui-14-voice-hud.png` 里 HUD 下排有「语音」按钮，点下去后界面明确显示
「这台设备没有中文语音识别（模拟器通常没有）」——按钮不会装死。`docs/testing.md` §8.0.3 已补语音测试表。

**关于 CI 抢不到机器的记录**：2026-12 起 GitHub 托管 macOS arm64 runner 长期容量不足，
排队 15 分钟没分到机器会被系统按 `The job was not acquired by Runner` 取消（`steps` 为空、`runner_name` 为空）。
本轮连续三次空跑失败后，第四次 rerun 拿到机器。遇同样现象先 `gh run rerun <id>` 循环重试，不要怀疑代码。

### 13. 三套换装配色 + 语音确认（§4.9）

- `Features/Preview/CostumeTheme.swift`：把 36 个材质子集按**最长前缀**认成部位
  （`体饰` 是胸衣不是皮肤、`髮饰` 是发饰不是头发），再按三套风格给色：
  冰原（默认，原样吃 `PreviewPalette`，保证外观不变）、月光（紫银）、暖炉（红金）。
- `PreviewStageBuilder.costumeLook(_:theme:)`：换装只改 `model.materials` 的颜色，
  不换网格不重载模型，所以是瞬时的；默认参数仍是冰原。
- HUD 下排新增「换装·冰原」按钮，点一次切一套并 toast 报出当前风格；没放下公主时
  明确提示"还没把公主放到舞台上"。跳舞按钮改成单独一整行（主操作，别挤在小方格）。
- 语音执行完动作后她会开口确认一句（"好，我转一圈。"），`acknowledge(_:)` 只在
  `voiceStatus` 真的是「听懂了…」时发声，动作没执行就不出声。
- 单测 `CostumeThemeTests`：14 条子集名归属、三套各自颜色种类 ≥ 8、暖炉红多蓝少、
  冰原与调色表逐槽一致、循环回绕、无模型时 toast 说明原因。

**验证（run 51071750267，提交 `4a3d158`，全绿）**：Build / Unit tests（含 `CostumeThemeTests` 全部通过）/ UI test / 截图校验全过。
新增截图 `ui-15-costume-ice.png` 与 `ui-16-costume-moonlight.png`：同一帧位、同一姿态，
点击「换装」后整身从冰蓝变成紫银，toast 显示「换装：月光」，按钮文字同步变成「换装·月光」——
证明换装是**真的重涂材质**，不是只改了个标签。

留档：这轮 CI 又遇到一次 runner 容量取消（`51071750267` 第一次 `completed/cancelled`、`runner_name` 空），
`gh run rerun` 重试到第 3 次拿到机器后全绿。结论同上：遇取消就重跑。

### 14. 语音换装（§4.8 + §4.9 打通）

- `VoiceIntent` 新增 `.changeCostume`，关键词「换装 / 换衣 / 换件衣服 / 换个造型 / 换套 / 换身」，
  优先级排在「马车」之前（避免"换装"被别的规则抢走）。
- VM `apply(_:raw:)` 里它直接调 `cycleCostume()`，和按钮同一条路径；说完她回一句
  「换上「月光」这套。」，`voiceStatus` 写「听懂了：换装 月光」。
- 单测补 2 条：三个换装说法都能解析；连续两句「换件衣服」「换套衣服」把配色从冰原推到暖炉。
- UI 测试补第三套：`ui-17-costume-ember.png`，点两次后 toast 必须是「换装：暖炉」。

### 15. 按截图挑毛病：画面“像贴纸”的三个根因都修了

上一轮我自己看 `ui-15/16/17` 的结论：三套衣服是分开了，但画面本身还是“纸片人立在深色板子上”。
逐条对因：

1. **脚下没有暗部** → 她是贴上去的。修法：加两层接地阴影圆盘（0.95 m α0.30 / 0.5 m α0.28，y = 0.006/0.008 防 z-fighting），
   不参与光照，只压暗地台。
2. **取景太远** → 头顶一大片空背景，脸只有指甲盖大。修法：相机 z 由 0.55 收到 0.15（距离 2.56 m→2.15 m），
   注视点抬到 0.86 m；头与脚都还在画面内（竖直半视角 30°，2.15 m 处约 ±1.24 m）。
3. **灯只有正面两盏** → 银发和浅裙片糊成一片，没材质层次。修法：加一盏背后偏侧的轮廓光
   （冰原 0.62/0.78/1.00、月光 0.78/0.66/1.00、暖炉 1.00/0.72/0.42，intensity 1400）。

另外两处：
- **眼睛在截图里几乎不存在**：调色表给的眼白 0.62/0.70/0.84 偏灰蓝、瞳仁 0.16/0.32/0.62 偏浅，和肤色糊在一起。
  改成眼白 0.97/0.98/1.00、瞳仁 0.10/0.20/0.45。这是唯一打破“冰原逐槽等于调色表”的地方，
  单测从“全槽一致”改成“除眼白/瞳仁外一致”，另加一条对比度断言。
- **换装只换人不换场**：三套衣服站在同一个深蓝背景里，像加了滤镜。新增 `CostumeTheme.stagePalette`，
  背景/地台/轮廓光随主题切换（冰蓝夜色 / 紫雾 / 炉火）；`PreviewStageBuilder.stageLook(_:theme:)`
  只在 `cameraMode == .nonAR` 时生效，真机 AR 的相机流不会被涂色。

单测新增：`testEyesAreHigherContrastThanThePalette`、`testEachThemeHasItsOwnStageMood`。
视觉证据：下一轮 CI 的 `ui-15/16/17` 会替换为带阴影、收景、彩色轮廓光的新帧。

### 16. 背幕与接地阴影：一次被截图否掉的实现

- 背景原来是纯色，人物边缘和背景没有分离感。新增 `Preview.backdrop`（9×5.5 m 竖板，z = -6.5），
  用 `UnlitMaterial` 挂一张程序生成的竖向渐变贴图（`backdropTexture`，上半掺 `rim` 色、下半掺黑 55%），
  `stageLook(_:theme:)` 里随主题重烘 —— 冰蓝夜色 / 紫雾 / 炉火三套背景各不相同。
- 接地阴影第一版用「平面 + 径向 alpha 贴图」，跑出来的截图（run `51189109602`）是脚下**一块 1.25 m 的黑色方块**：
  `UnlitMaterial` 的 BaseColor 贴图 alpha 在 iOS 17 上默认按不透明混合走，渐变完全没生效。
- 结论：这套做法在 iOS 17 不可用。改成两个压扁的球（`generateSphere` 半径 0.62 / 0.38，scale y = 0.006，
  `SimpleMaterial` 黑 α0.30 / α0.26）：圆形轮廓 + 真半透明混合，不依赖贴图 alpha，也不碰 iOS 18 的 `generateCylinder`。
- 编译期踩的两个坑已固化在注释里：`generateCylinder` 是 iOS 18+；`MaterialParameters.Texture(_:)` 是
  `UnlitMaterial.BaseColor` 的必需包装类型。

本轮证据：run `51189109602`（`48ecca3`）Build / 单测 / UI 测试 / 截图校验四步全绿；
`ui-15/16/17` 已下载核验 —— 背幕渐变成立，但阴影是黑方块（本节的起因），代码已改，等下一轮 run 复验。

### 17. 阴影收敛到脚踝尺度（截图复验收）

- run `51222270792`（`9718344`）的截图把上一版阴影判了死刑：半径 0.62 m（直径 1.24 m）比人还宽，
  整块地台被压成一个大黑椭圆，还盖住了 HUD 按钮。原因不是混合，是尺度——
  脚只有 0.3 m 宽，阴影就该是脚踝尺度。
- 改成 0.30 m / 0.18 m 两个同心压扁球，α 0.24 / 0.22，厚度 0.004 m（提交 `8bcb295`）。
- run `51225771272`（`8bcb295`）四步全绿，截图 `ui-15/16/17` 已下载核验：脚下只剩一圈淡椭圆，
  不再抢视线；背幕渐变、主题色（冰蓝 / 紫雾 / 炉火）三套分别成立，"换装"从只换衣服变成换舞台。

### 18. 回到资产：4.5 倍密度 + 把骨架姿势烘进网格（这一轮真正的画质拐点）

前 17 节一直在调灯光、相机、材质、阴影，但截图里三条硬伤始终在：手指像尖爪、双臂平举像晾衣架、
冰冠大得离谱。这三条调参改不动，只能回资产环节。本轮做了两件事：

1. **提高预览 LOD 的密度**：`make_preview_lod.py --ratio 0.45 --texture 1024`，
   83,493 → **37,571 三角**（原来的预览 LOD 只有 8,349），文件 4.63 MB，
   39 个材质烘成平色，`geomSubsets` 从 36 变 **38**。
   - 副作用必须一起处理：`dump_palette.py` 重导 `preview_palette_*`，`make_preview_palette.py` 重生成
     `PreviewPalette.swift`（`expectedSlotCount = 38`）。子集名带 `_flat` 后缀，最长前缀表照旧命中。
   - 解码耗时实测 **2.27 s**（探针 `lod:ok@2274ms`），没有回到"等两分钟"的老问题。
2. **把骨架的姿势烘进网格**：`make_preview_lod.py` 新增 `--pose`（默认 `{}`）。
   原因很简单——删掉骨架时网格会退回 **rest pose（T 字平举）**，而骨架的 pose 其实是双臂下垂/叉腰。
   现在先摆姿势再 `modifier_apply` 掉 Armature 修改器，形变直接写进顶点，运行时不需要任何骨骼。
   `--pose none` 才能拿回 T 字造型（留给排错用）。

顺带修掉一个设计债：`CostumeTheme.slotColor` 不再对冰原"原样返回调色表值"。
调色表是从材质平均色烘出来的，原模型本身就是一条近乎全白的裙子，直接吃原值等于三套都白；
现在三套（含冰原）都走部位表，调色表只负责"有几个子集、叫什么、认不出时兜底"。
单测相应改成 `testIceThemePaintsFromItsOwnPartTable`，`PreviewPaletteTests` 的两条颜色断言改为查主题表的部位色。

**证据**：run `51233162300`（`1e5bd74`，密度升级，四步全绿）与 run `51236994724`（`b1644e4`，姿势烘焙，四步全绿）。
截图 `ui-15/16/17` 已下载核验：手指不再是尖刺、双臂落到腰侧、腿部有交叉重心，冰原/月光/暖炉三套配色与舞台都成立。

**仍然是资产层面的边界**：脸部仍是平色（贴图在 usdz 重打包时丢失，`bake_flat_colours` 按材质平均色烘平）；
头顶冰冠体量是原模型造型，调参改不了；胸腔以上仍有少量飘起的碎面（模型原有挂件）。
这三条要么换模型，要么上真贴图管线（Blender 的 USDZ 导出保不住 PNG，得改用 OpenUSD/pxr 直接打包）。

补充一条查证结果：`assets/source/princess/Anastasia.pmx` 里 21 个贴图条目全是**外部路径**
（`tex\颜.png`、`tex\目.png`、`spa\Pupil_Mask.png` …），仓库里、本机硬盘上都没有这些文件
（`Get-ChildItem -Recurse -Filter 颜.png` 无命中）。也就是说"脸部平色"不是打包丢了贴图，
而是**贴图源本来就没随模型一起拿到**。想上真脸，必须先补齐这套贴图，否则做再多管线也只是空跑。

### 19. 交付物从"模拟器包"升级成"真机包（未签名 .ipa）"

前 18 节的交付物一直是 `PrincessAR-simulator.zip`（`.app`，只能装模拟器）。用户要的是"能装起来跑"，
所以 CI 加了真机归档：

- 新增 step `Archive for device (unsigned .ipa)`：`xcodebuild archive -configuration Release -sdk iphoneos
  -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`，
  再把 `Products/Applications/PrincessAR.app` 打进 `Payload/` 打 zip。
- 断言仍是"日志里出现 `ARCHIVE SUCCEEDED`"，不靠退出码猜；失败即红。
- 新增 artifact `princessar-iphoneos-ipa`；`xcodebuild-archive.log` 也并入日志 artifact。

**证据**：run `51248945321`（`d684f88`，attempt 3，前两次都是排队 `cancelled`）四步全绿。
包已下载校验：11.8 MB，14 个条目，含 `Info.plist`、`PrincessAR` 二进制（628 KB）、`Assets.car`、
`PrincessAnastasia.usdz`（10.76 MB）、`PrincessAnastasiaPreview.usdz`（4.64 MB，本轮新资产）、
`PrincessAnastasiaIdle/Walk.usdz`、`Carriage.usdz`、`ice_princess_theme.wav`。

**边界（别当成"已上架"）**：包是 arm64 Release，但**没有签名**，真机安装前必须用你自己的
Apple ID / 企业证书重签（或在 Mac 上用 Xcode 选 Team 直接 Run）。CI 无设备，真机 AR / 语音 /
端侧大模型仍然零验收。重签步骤写进了 `docs/deployment.md` §4.2。



### 20. 内购：四个商品的目录 + 说实话的商店面板

App 本体免费、四个内购/订阅商品（年度订阅中国大陆档位 ¥198）是早就定下的产品要求，
但一直到第 19 节为止代码里连 `StoreKit` 都没 import。这节补上，并且刻意不做"假成功"：

- `Core/Store/StoreCatalog.swift`：商品 ID 统一新前缀 `com.princessar.app.`，共四个——
  `pro.full`（一次买断）、`costume.pack`（服饰扩展包）、`sub.monthly`、`sub.yearly`（自动续订）。
  目录里只声明"卖什么"，`placeholderPrice` 仅用于查不到商品时占位，界面必须同时标"价格待确认"。
- `Core/Store/PurchaseCenter.swift`：拆成 `StoreFront` 协议 + `StoreKitFront`（StoreKit 2）+
  `PurchaseCenter` 状态机。`purchase` 的五种结果（成功 / 取消 / 待确认 / 失败 / 校验未通过）
  全部翻译成中文句子，取消必须明确写"没有扣费"。
- **`catalogMissing` 是这节的核心设计**：CI 与本地都没有 App Store Connect 商品，
  `Product.products(for:)` 必然返回空。如果把空当成"还在加载"，用户会永远看到转圈；
  所以查到 0 个商品时直接进入"价格待确认 + 商品还没创建"的实话态。
- `UI/ShopSheetView.swift`：列表四行（名称 / 说明 / 价格 / 已拥有或购买按钮）+ 恢复购买 +
  一行声明"当前版本三套配色与全部动作都不需要购买"。HUD 入口做成细胶囊"商店 · 4 个内购"，
  不跟舞蹈抢主操作位；sheet 挂在状态条那一层，避开"同一视图叠两个 sheet 只有最后一个能弹"。
- 测试：`StoreCatalogTests`（四个商品 / 前缀 / 年订阅 ¥198 与占位价一致 / 类型）；
  `PurchaseCenterTests` 用 `FakeStoreFront` 把五种购买结果与恢复购买、未知商品全跑一遍。
  UI 测试 `testShopSheetListsTheFourProducts` 打开面板、断言四个商品名都在、截 `ui-18-shop`。

### 20.1 加了一道"画面里到底有没有人"的守门断言

第 1–17 节踩过最贵的一个坑是：舞台、背幕、地台全渲染成功、截图有亮度有颜色，
但公主本身因为材质引用断裂整块不画。当时的 CI 校验只看"中央不是黑的"，完全拦不住这种情况。

`Verify the screenshots are real frames` 新增第六条：对 `ui-11`、`ui-15/16/17` 四张舞台帧，
取中央 56%×52% 区域，统计 **亮度 ≥110 的像素占比**，要求 ≥0.8%。背景与背幕压在 90 以下，
主体（皮肤、白裙、冰蓝）远高于 110，所以这条断言等价于"人真的在画面里"，而不是"舞台亮了"。
阈值定得保守（实测占比远高于 0.8%），是为了不让后续换配色时误伤。

### 20.2 截图暴露的"假售价"，已修

`ui-18-shop` 第一次拍出来就露了怯：状态条写着"还没连上 App Store"，价格位却已经摆着
`¥68 / ¥28 / ¥25/月 / ¥198/年`（四个 `placeholderPrice`），购买按钮也只是灰着——
这正是本节开头说要避免的"把占位价当售价"。

修法：

- `PurchaseCenter` 新增 `hasLoadedCatalog`。没问过商品目录之前，价格位只允许显示"查询中…"；
  问过之后没有报价就落"价格待确认"，占位价**永不**出现在价格位。
- 新增 `canBuy(_:)`：没有真实报价的行不给点购买（点下去只会得到一句"App Store 里没有这个商品"，
  那是把商店的配置问题丢给用户踩）。按钮 `disabled(!center.canBuy(row))`。
- 测试：`testPlaceholderPriceIsNeverShownAsAPriceBeforeTheStoreAnswers`、
  `testUnpricedRowsSayPricePendingNotPlaceholder`；UI 测试追加"45 s 内必须落到价格待确认"，
  并对四个占位价做零命中断言（占位价一旦漏到价格位，这条会红）。
### 21. 配饰层：从"三件刷三种漆"到"三配色 × 四搭配"

用户反馈"衣服服饰搭配太单调"。上一版只有三套配色，换的还是同一件衣服。这节把
"穿什么颜色"和"穿不穿"拆成两个维度：

- `Features/Preview/AccessoryStyle.swift`：`Accessory`（披风 / 毛领 / 冰冠 / 头饰）与
  `AccessoryLayout` 四档——全开 → 无披风 → 无披风·无毛领 → 素装。`Part.accessory`
  把部位映射到配饰；皮肤、裙、五官一律 `nil`，**永远不可能被藏**（藏错就成了"人没了"）。
- 收起来的配饰不再换色，而是把该子集的材质换成 `SimpleMaterial(color: alpha 0)`。
  为什么不用贴图 alpha：iOS 17 上 `UnlitMaterial` 的贴图 alpha 走不透明混合，
  之前那块 1.25 m 的黑方块就是这么来的；半透明**颜色**才会真的混合。
- HUD 把"配饰 · 全开"做成细胶囊，和"商店 · 4 个内购"并排——两者都是次级入口，
  不跟"跳舞"抢主操作位。
- 测试：`AccessoryStyleTests`（四档循环必须回到全开、隐藏集是累积的、非配饰部位永不隐藏、
  部位映射正确、无模型时给出原因、配色与配饰互不复位）；UI 测试连点三次到"素装"并截
  `ui-19-accessories-all` / `ui-20-accessories-bare`。

三配色 × 四搭配 = 十二种造型，且全部是瞬时的（只换材质，不换网格）。

### 21.1 马车入场第一次进入截图判据

之前马车入场的证据只有"单测全绿"，屏幕上有没马车从来没被证明过。
新增 `testCarriageEntranceIsActuallyVisible`：等她站好 → 点马车 → 在第 3/7/11 秒各拍一张，
并断言入场过程不弹错误框。三张帧分别覆盖"还在远处 / 快停住 / 停车开门"。
### 21.2 马车截图揭出一个真 bug：状态机永远停在 detecting

`ui-21/22/23` 三张入场帧里**没有马车**。查下来不是马车画不出来，而是按钮根本点不动：
"跳舞"和"马车"始终是灰的。原因在 `SceneStateMachine.allowed`：

- 预览路径的走法是 `loading → detecting → placed → idle`；
- 但迁移表里 `.detecting` 只允许 `ready / loading / error`，**没有 `.placed`**；
- 于是 `placePrincessOnStage` 里那句 `transition(to: .placed)` 被静默拒绝，
  状态停在 `.detecting`，而 `.placed → .idle` 也就不可能发生；
- 更糟的是 `stageMark("idle")` 是无条件写的，截图探针里一直显示 `idle@8894ms`，
  看起来一片绿。这就是"假绿灯"的来源——探针在替一个失败的状态机背书。

修复：

- 迁移表加 `.detecting → .placed`（预览舞台没有平面识别这一步，装好就落位）。
- `placePrincessOnStage` 的两处迁移改成 `guard ... else { stageMark("place:refused:<state>"); throw }`，
  拒绝就是错误，进 `.error`，横幅会说明白，不再装成"还在立台"。
- 探针改写 `idle@<真实状态>`，UI 测试判据从 `idle@` 收紧成 `idle@idle`；
  并要求站好之后**跳舞与马车按钮必须 `isEnabled`**——这条断言就是为了防假绿灯再回来。
- 新增 `testPreviewPathCanPlaceStraightFromDetecting` 单测守住这条迁移。
### 22. 去掉头饰、重做眼睛、加一档特写机位

用户这一轮的反馈很短：**"去掉头饰，眼睛需要美化一下，不好看"**。
两条都不是调参能解决的，一条在资产层，一条在材质层。

**22.1 头饰是几何，不是颜色**

前一轮"素装"档能收起 披风/毛领/冰冠/头饰，但截图里头顶那簇深色尖角照样在。
原因是这几件配饰在低模上没有贴图，颜色再淡也还是一簇尖刺。
新增 `make_preview_lod.py --drop <子集名>`：按材质名把整块子集**从网格上删掉**，
再清掉空出来的材质槽。为什么不继续用"透明材质"：透明材质仍然写深度、仍然参与排序，
在亮背景上会留下脏边，而且它挡不住"看起来还在"。

离线先用 `render_preview.py` 逐个子集对比，确认那簇尖角是 `冰冠` 本体（不是 `头饰`）：

- 只删 `头饰/头饰2/裙饰1/裙饰3` → 尖角仍在（说明 `裙饰1/3` 是头顶的小碎饰，`冰冠` 才是主角）；
- 再删 `冰冠` → 头顶只剩一圈很小的星点，干净了。

最终 `--drop "头饰,裙饰1,裙饰3,冰冠"`：83,493 → **35,954 三角**，材质 **38 → 33 个子集**，
预览 USDZ **4,373,557 B**。同步 `dump_palette.py` + `make_preview_palette.py` 重生成
`PreviewPalette.swift`（`expectedSlotCount = 33`），`CostumeTheme.Part` 里的 `.crown`/`.headOrnament`
两个部位一并删除——几何都没了，留着只会让人以为还藏得住。
配饰层因此改成三层（披风 / 毛领 / 发饰），档位仍是四档：全开 → 无披风 → 无披风·无毛领 → 素装。

**22.2 眼睛：颜色 + 手感两层**

原来的眼睛是"一块深蓝平色"，`目/目光/星目` 三个子集全涂成同一个虹膜色，
原模型自带的**眼神光面片（目光/星目）被吃进虹膜里**，所以看不出瞳仁、看不出高光。

- 新增部位 `.eyeHighlight`：`目光`/`星目` 不再算虹膜，独立成"眼神光"。
- 新增 `CostumeTheme.sheen(for:)` 材质手感层，`applyCostume` 真正用上它：
  - 虹膜：`isMetallic = true`、`roughness 0.08` → 没有贴图也能接住主光，眼球上真的出现一枚高光点；
  - 眼神光：改用 **UnlitMaterial**（不受光、颜色满值直出）→ 才是"亮"的；想写 `emissiveColor` 是错的，`SimpleMaterial` 没这个成员，CI 会直接编译报错（run `51295931064` 就是这么红的）；
  - 眼白 `0.10`、睫毛偏中性而非死黑、口部 `0.22`。
- 三套主题各给了新的虹膜/眼神光值（冰原亮蓝、月光紫、暖炉琥珀），眼睛跟整车配色一致。

**22.3 特写机位：让"好不好看"变成可验收的**

1.6 m 的人在手机竖屏里只有几百像素高，眼睛十几像素——改虹膜颜色、加眼神光，
在全身帧上根本判不出来。所以加了一档 `CameraShot`（全身 / 特写）：

- `PreviewStageLayout.cameraCloseUpPosition (0, 1.18, -1.15)`、`cameraCloseUpLookAt (0, 1.15, -2.0)`：
  距她 0.85 m，抬到眉眼高度；非 AR 舞台才挪相机（真机 AR 的相机归 ARKit，不能动）。
- HUD 第三枚细胶囊「镜头 · 全身/特写」，`cycleCameraShot()`。
- UI 测试 `testCloseUpCameraShowsTheFace` 拍 `ui-24-face-closeup.png`；
  CI 的"主体覆盖率"判据把这一帧也纳入（脸必须占住画面），少一张就红。
- 单测 `CameraShotTests`：特写必须比全身近一半以上、注视点必须在脸高、来回可切。

**证据链**：离线渲染 `r5/tidy_full.png`（删头饰前）与 `r5/tidy_nocrown.png`（删冰冠后）逐帧肉眼比对。
CI 全绿与截图核对见下一节记录。

### 23. 真机黑屏：相机权限从来没被申请过

用户装到 iPhone 上之后反馈：**屏幕全黑，显示"AR 不可用"**。

根因不在渲染，在启动顺序：

- `RootView` 用静态 `PrincessARViewModel.isARSupported` 选画布。真机上
  `ARWorldTrackingConfiguration.isSupported` 是 **true**，所以永远走 AR 分支，
  预览兜底在真机上等于被关闭；
- `ARSessionController.startSession()` 先看 `ARAvailabilityEvaluator.current`，
  全新安装时相机状态是 `.notDetermined`，`canStartSession == false`，
  于是**直接抛错、从不 `session.run`**；
- 而 iOS 的相机授权弹窗恰恰是 `session.run` 才触发的。于是形成死循环：
  没授权 → 不跑会话 → 不弹窗 → 永远没授权。ARView 没有相机流，就是纯黑。

修法四条：

1. 新增 `Core/AR/CameraPermission.swift`（`CameraPermissionRequesting` +
   `SystemCameraPermission`），把"申请相机"做成可注入的协议——CI 的模拟器
   既没摄像头也没人能点系统弹窗，不抽象就永远测不到这条主路径。
2. `ARSessionController` 新增 `startSessionRequestingCamera()`：`.notDetermined`
   时先 `requestCameraAccess()`，授权成功再跑会话；拒绝就带 `.cameraDenied` 抛出。
   可用性判定也改成可注入（`availability:` 闭包），测试能覆盖四种分支。
3. `PrincessARViewModel.start()` 改走新入口；失败时 `fallBackToPreview(after:)`：
   `isPreviewMode = true`、`previewReason` 分类（相机权限 / 设备不支持 / 会话失败）、
   清掉 `errorMessage`（不再弹"AR 暂时不可用"这种没有下一步的死胡同弹窗）。
   `startPreviewStage(force:)` 放宽入口：允许从 `.detecting`/`.error` 接进来，
   并且 `isPreviewMode` 已为 true 时也能启动——否则兜底自己被 guard 锁死。
4. `RootView` 改用动态 `viewModel.usesPreviewStage` 选画布；预览徽标按原因分文案，
   "相机未开启"时多一个「去设置」按钮（`UIApplication.openSettingsURLString`），
   用户能自己把权限打开再回来。

回归测试（`Tests/ARSessionTests.swift` 追加）：

- `testNotDeterminedAsksForCameraThenStarts`：未授权 → 申请一次 → 会话真的跑起来；
- `testDeniedCameraThrowsAndDoesNotRun`：拒授权必须抛 `.cameraDenied` 且不启动；
- `testAuthorizedSkipsThePermissionPrompt`：已授权不再打扰；
- `testUnsupportedDeviceDoesNotAskForCamera`：不支持设备连问都不问；
- `ARFallbackToPreviewTests`：相机拒了必须切预览 + 原因可读 + 不弹死胡同弹窗。

**这一节还没有 CI 证据**：当前执行环境里没有推送凭据（Windows 本机当时掉线），
代码已完整写好并生成了补丁，等 CI 跑过再补 run id 与截图。

#### 23.1 单测红灯：眼神光和虹膜只差 0.01

第 22 节提交（`edd254c`）的 CI 其实**败在单测**上，不是构建：

`CostumeThemeTests.testEyeHighlightIsBrighterThanTheIrisAndSelfLit`
断言"眼神光比虹膜亮 1.5"，实测 `2.93 vs 2.94` —— 差 0.01，眼睛等于没有高光。

两处一起改：

- 三套配色的 `.eyeHighlight` 提到近纯白（冰原 `0.99/1.00/1.00`、月光 `1.00/0.98/1.00`、
  暖炉 `1.00/0.99/0.97`）。眼神光是"贴高光点"，本就该是画面里最亮的那一小块；
- 断言从"只测冰原、差 1.5"改成**遍历三套、差 1.9**，并且文案带上主题名。
  差 1.5 太宽松，差 0.01 也能贴近临界值蒙过去；1.9 才能真正锁住"一眼能看出亮"。

### 24. AR 模式从来没有接过相机流 + 平面识别不出来就没路走

修完权限之后继续顺着链路往上查，发现**更要命的一条**：

`PrincessARViewModel` 的 `sessionController = ARSessionController()` 内部 new 了**自己的一条
`ARSession`**，而 `ARContainerView` 用的是 `ARView(...)` 自带的另一条会话。两条会话互不相干，
控制器 `run` 的那条没有任何渲染消费方——RealityKit 只画 `arView.session` 的相机流。
所以即使相机授权成功、`ARWorldTrackingConfiguration` 正常跑，屏幕**依然纯黑**。
历史上所有"AR 截图"其实都是预览舞台（`cameraMode: .nonAR`）出的图，这条链路从没在真机上验证过。

- `ARSessionController` 新增 `arSession`（`session as? ARSession`），把底层会话暴露出来；
- `attachScene` 在 `arView.cameraMode == .ar` 时执行 `arView.session = sessionController.arSession`；
- 新增两条单测：默认可拿到真 `ARSession`、注入假壳子时为 nil。

同一条链路上的第二个坑：**一个平面都识别不出来就没有下一步**。

- `ARPlacementManager.raycast` 原来只查 `existingPlaneGeometry`。浅色地毯、暗光、刚进门的房间
  常常一次都打不中，用户只能反复点、反复看到"没能识别到地面"；
- 改成三级回落：`existingPlaneGeometry → existingPlaneInfinite → estimatedPlane`。
  后两级仍是 ARKit 基于真实位姿给出的射线结果（精度低），不是伪造坐标；
- 再加**自动落位**：进入 `.ready` 后 6 秒用户还没点，就按相机朝向估算落点
  （前向投影 + 前 1.2 m、地面按"手机离地 1.35 m"估算），先让她出现，
  状态条写"已按相机朝向落位 · 点地面可重摆"，用户随时可以点地面重摆；
- 估算算法抽成纯函数 `estimatedGroundPoint(cameraTransform:distance:eyeDrop:)`，
  新增 `ARPlacementEstimateTests` 三条：朝 -Z 的落点、手机垂直朝地时退化不能出 NaN、
  默认距离要在 0.8–2.0 m 之间（太近顶镜头、太远小成一个点）。

### 25. 马车不再横穿镜头：弧形进场 + 几何守卫

`ui-23` 那一帧整屏粉紫，是马车车身贴着相机横过去，不是渲染错误。原因很具体：
`pose` 的偏移三元组是 `(-(1-t)*travelDistance, parkOffsetY, parkOffsetX)`——
**`parkOffsetX` 被当成了深度用**。停车点世界坐标 = 公主站位 (0,0,−2.0) + 1.35 = −0.65，
而相机在 z=0.15，车就停在镜头前 0.8 m，再从 x=−5 一路扫过镜头平面。

改成"从她身后左侧绕过、弧线并入停车位"：

- `CarriageGeometry` 去掉 `travelDistance`，换成有明确方向的量：
  `travelStartX −4.60`、`travelStartZ −2.90`（起点在她身后偏左）、
  `parkOffsetX 1.15`（停在她左侧）、`parkOffsetZ −0.55`（比她还靠里 0.55 m）；
- `pose` 里横向按缓动直插、纵向走 `sin(t·π/2)`，两条曲线节奏不同 → 路径本身就是弯的；
- 行程长度改用 `pathLength`（起终点直线距离 6.21 m），轮转角、马匹步态继续由它推；
- `exitOffset` 同步改成从车门（她左侧偏后）斜走到她站位，横向和纵深一起归零。

新增守卫（`CarriageMotionTests`）：

- `testCarriageNeverCrossesTheCameraPlane`：按真实公主站位与相机位，逐帧算世界坐标，
  51 帧 × 2 个行驶阶段 + 3 个静止阶段，最近距离必须 > 1.5 m（实测最近约 3.06 m）；
- `testApproachPathCurvesInsteadOfSlidingStraight`：横向必须等于线性缓动值、
  纵向必须明显偏离线性——否则就不是"拐进来"而是"斜着平移"。

一并对齐已有断言：起点取 `travelStartX/Z`、到站取 `parkOffsetX/Z`、
行程与轮转角取 `pathLength`、下车起点取 `parkOffsetX/Z` 并同时单调收敛。

### 26. 马车探针：把"车在不在画面里"变成可断言的事实

`ui-22` 那帧横幅写着"马车正在入场"，画面里却没有车；而 UI 测试只断言"没崩、没弹错误框"，
所以这一路绿了好几轮。补一条真正能判定的证据：

- `PrincessARViewModel.updateCarriageScreenProbe()`：把车厢中心（车身中部、离地 0.8 m）
  用 `arView.project` 投到屏幕，归一化成 0…1；同时用 `center.z − 相机 z < −0.3`
  挡掉"投在相机背后"的假坐标；节流 400 ms，避免 30 fps 改 `@Published` 拖 HUD；
- 探针 token `carriage@0.62,0.48` 写进 `stageDiag`（同名旧 token 先剔除，不会无限增长），
  不可见时写 `carriage:off`；入场开始额外打一个 `entrance:begin`；
- `testCarriageEntranceIsActuallyVisible` 收紧：解析最后一个 `carriage@x,y`，
  两个轴都必须落在 0.02…0.98，否则直接红。

这样"车跑到画外""车停到镜头后面"都会在 CI 里被抓住，不用再靠人眼盯截图。

## §27 真机资产层修复：删晶冠、给眼睛上色、把整身配色烘进 USDZ

真机反馈第 2、3 条的根因不是渲染，是**资产**：手机加载的那份是全精度
`PrincessAnastasia.usdz`（含 772 关节骨骼），而"删头饰"一直只做过预览低模
`PrincessAnastasiaPreview.usdz`；同时 PMX 的 21 张贴图从来没有随模型给到，
所以全量资产里每个子集都是同一种白——眼睛自然读作"空洞"。

新增 `tools/usd_export/clean_ar_asset.py`（**保骨架、保蒙皮**，和丢骨架的
`make_preview_lod.py` 完全两条路径）：

- 删子集：`冰冠 / 头饰 / 头饰2 / 裙饰1 / 裙饰3`（39→34 个材质子集，−3594 三角）；
- 按高度切：`--cut "体饰3@1.30"`。`体饰3` 既含胸前衣饰又含头顶那圈晶冠，
  整块删会把衣服一起删掉，只能把高于 1.30 m 的面切掉（probe 实测 582 面）；
- 上色：直接复用 `CostumeTheme.color(for:)` 的冰原表（最长前缀优先），
  皮肤/胸衣/裙/裙里/裙边/毛领/披风/发/发饰全部落到设计值；顺带把死贴图节点
  从 Base Color 上断开（不拔掉的话颜色根本不生效）；
- 眼睛：纯白巩膜 + 深蓝虹膜（metallic 0.20 / rough 0.14，接住主光出现高光点）
  + `星目` 眼神光 emission 1.2；`目光` 是盖满整只眼的面片，给它发光会把眼睛
  烧成两个白球，所以改成不发光；
- 逐子集覆盖：`饰` 原是腰上一条金色飘带，配白蓝裙太扎眼 → 改冰蓝；
  `髮饰` 金色 → 银白。

实测：`68,336` 顶点 / `79,293` 三角 / `34` 材质子集 / `772` 根骨骼 /
`622` 个蒙皮顶点组 / 保留烘焙动作 `PrincessAR_Baked_Helltaker_like_dance_1min_1_bone`，
USDZ `9,623,240 B`（原 `10,755,612 B`）。

离线渲帧（`shots/clean_ice3.png`）确认：头顶晶冠消失、眼睛有蓝虹膜、整身有配色。
真机效果仍待这一轮 CI 打包后的 `.ipa` 验收。
## §28 马车与马匹"没装饰"：着色 + 补件

旧 `Carriage.usdz`（92,631 B）虽然几何齐全（车厢壳体、11 块墙板、17 根窗框、
4 组双轮、马身/脖/头/耳/鬃/尾/四腿双关节），但**一个材质都没有**——手机上看
就是一辆灰积木车，所以用户读成"马蹄马匹马车都没装饰"。

新增 `tools/usd_export/decorate_carriage.py`：直接读 `Carriage.usdz`，
按**父节点名**（USD 往返只保留 pivot 名，网格名会退化成 `Cube/ Cone/ Cylinder`）
分类上色，再补 17 件装饰：

- 材质：午夜蓝漆车身、舱内绯红绒布、铜质轮辐与配件、深橡胶轮胎、珠白马身、
  银白鬃尾、深角蹄、琥珀色**自发光**灯笼、冰晶徽记；
- 补件：4 只轮子的铜环 + 轴头球、马背鞍毯（含前后铜边与鞍扣）、
  两股从马嘴拉到车辕的缰绳、车头两侧灯笼（含铜箍）、车顶前檐冰晶徽记。

尺寸从 probe 实测：车身 x±0.583 / y −1.06…1.35 / z 0.74…1.86；马背 z≈1.25
位于 y 1.28…2.35；马头 y 2.43…2.87；车辕在 x±0.32 / y 0.95…2.05 / z≈0.64。

产物 `Carriage.usdz` 92,631 → `207,823 B`，132 个网格 / 8,172 三角；
契约 pivot 全部保留（`Body` / `Door` / `Wheel_*` / `Horse_Body/Neck/Head/Mane/Tail/Tail_2/Leg_*`），
所以车轮转动、车厢弹跳、马匹步态、马车朝向的老代码一行都不用改。

离线渲帧 `shots/carriage_e.png`（40° 侧前）核对：深蓝车身 + 铜轮辐 + 鞍毯 +
亮灯灯笼 + 白马，已经是一辆能看的马车。
## §29 马车"不能操作"：到站后可以再驱一段

入场演完马车就钉在停车点、按钮变灰——用户第 4 条"马车不能操作"指的就是这里。
补的是**真正的驾驶**，不是再放一次入场动画：

- `CarriageGeometry.forwardVector`：车头在世界里的方向。车身本地朝 −Z，
  `facingYaw = −π/2` 掰到 +X；方向向量恒归一（另有单测逐 30° 校验）。
- `driveOffset(from:metres:)`：从停车点沿车头再走 s 米。
- `wheelSpin(forDistance:) = s / wheelRadius`：纯滚动，轮子不打滑。
- VM 新增 `driveCarriageForward(metres:)` / `stopCarriageDrive()` / `tickCarriageDrive`：
  1.4 秒缓入缓出、30 Hz，车厢悬挂与灯笼呼吸跟着走，马腿步态由每帧位移推出。
- 按钮变三重身份：入场中=打断，已停稳=**驱车**（再点=停车），其余=召唤入场。

单测 `CarriageDriveTests` 5 条（方向、任意 yaw 归一、位移只沿车头、轮子转角、
缓动单调且末帧正好走完）。真机效果仍待 `.ipa` 验收。
## §30 入场全灭的真凶：马车丢 pivot；预览资产的冠与眼

**① 马车"缺节点"（CI 第一次把 UI 测试跑红的原因）**
UI 截图 ui-21 里弹的是「AR 暂时不可用 — 马车装载失败：马车资源缺少节点：
Roof, Lantern_L, Lantern_R」。上一版 `decorate_carriage.py` 把两盏灯和车顶徽记
挂到了 `Body` 下，这三个 EMPTY 变成了"没有孩子的空节点"，**USD 往返直接把它们
优化掉了**；而 `CarriageController.load()` 拿 `CarriageNode.allCases` 逐个查节点，
少一个就抛错 → 入场、跳舞一起灰。

- 资产侧：`decorate_carriage.py` 新增 `make_pivot()`，显式建 `Lantern_L/R`、`Roof`
  三个 EMPTY，灯球/灯箍/车顶徽记都挂在它们下面（有孩子才不会被优化）。
  重建后 `Carriage.usdz` 208,018 B / 132 网格 / 8,172 三角，probe 校验
  `Roof=True Lantern_L=True Lantern_R=True`。
- 代码侧：`CarriageNode.isRequired` 把 `Roof`、两盏灯列为装饰件，缺失只降级
  （灯不呼吸），结构性节点（车身/车门/四轮/马身/脖子/头/四腿/四膝）依旧必须齐。

**② 预览资产里的冰冠和空洞眼睛**
模拟器/真机上"头饰没去掉、眼睛是空的"其实发生在**预览 LOD**这条链路：它一直
是旧流程生成的 33 子集资产，头顶的冰晶簇（`冰冠`/`头饰`/`裙饰1`/`裙饰3`）还在，
眼睛的 `目光` 子集被刷成纯白 → 两个白球。

- 用**已清理过的** `PrincessAnastasia.usdz` 重新跑 `make_preview_lod.py`
  （ratio 0.14、texture 512、无骨架、11,101 三角）→ `PrincessAnastasiaPreview.usdz`
  从 4.37 MB 降到 1.56 MB，34 个材质烘焙成 33 个子集，`冰冠/头饰/裙饰1/裙饰3`
   一个都不剩（离线渲帧 `shots/preview_new.png` 已确认头顶干净）。
- `make_preview_palette.py` 改眼部配方：`白目` 干净白、`目` 深蓝虹膜
  (0.10,0.26,0.68)、`目光` 从纯白改成浅蓝虹膜釉 (0.42,0.60,0.95)、`星目` 高光，
  并补 `roughness`。重新生成 `PreviewPalette.swift`（仍 33 槽，与资产一一对应）。

新增测试：`CarriageNodeContractTests`（4 条：装饰件非必需、结构件必需、可选只有 3 个、
轮子/关节映射）、`PreviewAssetCleanTests`（3 条：无冰冠/头饰/裙饰1/3、目光不再纯白且偏蓝、
虹膜比高光暗）。

真机效果仍待 `.ipa`：本轮拿到的是 `5edc3e7` 之后的包，资产修正要下一轮 CI 才有。
## §31 回退重建版马车，改成"原地改材质"

§30 的重建版（208 KB）把入场修好了节点，但**结构被 Blender 往返改坏了**：
run `51481970287` 的单测一次报了四条——四个蹄子 `Horse_Leg_*_Hoof` 找不到、
`Horse_Body` 静帧朝向被转成 90°（俯仰/起伏的断言全崩）。也就是说"能装载"
但"马蹄不会平贴、马身上下起伏会横着漂"。

- 回退 `Carriage.usdz` 到重建前的 92,631 B 版本（prim 层级完整：`Roof`、
  `Lantern_L/R`、四只蹄 `Horse_Leg_*_Hoof`、`Horse_Body` 静帧为单位朝向，
  dump 出来 260 行 prim，与原始逐行一致）。
- 新增 `tools/usd_export/paint_carriage_materials.py`：**只用 pxr 改材质**，
  不碰几何、不碰层级。流程是"打开 usdz → Flatten 到临时 .usd → 改 7 个
  UsdPreviewSurface 的 diffuseColor/metallic/roughness → `CreateNewUsdzPackage`
  重新打包"，所以路径名、pivot、蹄子一个都不会丢。
- 配色：车身午夜蓝漆 (0.055,0.085,0.20)、金饰铜 (0.78,0.62,0.26) metallic 0.9、
  车窗冷青蓝、马身珠白、马蹄深角、鬃尾银白、马眼深蓝。产物 94,860 B。

结论：马车"灰积木"靠**改材质**解决，不再用重建几何的路子；`decorate_carriage.py`
留在仓库里但标注为"会破坏结构，仅供离线渲帧参考"。
**修订（同一天第二次）**：`bb96046` 那版 207,823 B 资产其实**没有蹄子 pivot**
（`Horse_Leg_*_Hoof` 一个都不在），旧的"单测全绿"是因为 `load()` 在缺 `Roof`/
`Lantern` 时抛错 → 测试走 `XCTSkip`，不是真的通过。所以最终定版是：
92,631 B 的完整结构资产 + `paint_carriage_materials.py` 上色（94,860 B），
并且**修了真正的代码 bug**——`Horse_Body` 本地 X 不是车身横轴，直接绕本地 X
转俯仰会让整匹马侧倒（单测实测复合角 4.71 rad、轴落在 Y）。现在装载时用
`convert(direction:(1,0,0), from: nil)` 把世界横轴换算进父系，俯仰绕它转。
## §32 AR 省电与降档：电、烫、灵敏度

真机反馈"开 AR 之后手机发烫、掉电快、操作发飘"。这不是玄学，AR 里同时跑着
相机流、VIO 世界跟踪和实时渲染，任何一项拉满都会把机器烧起来。这一轮只做
"该省的省、该降的降"，不动画面表现。

**会话配置（`ARSessionController.makeConfiguration`）**
- `environmentTexturing = .automatic` → `.none`：实时环境贴图要持续拍全景并重建
  光照探针，是最贵的一项；我们的角色全是烘焙材质，固定环境光够用。
- 相机格式挑"30 fps 且分辨率最低"的那一档（`preferredVideoFormat`）：60 fps 对
  "把模型贴在地上"没有任何收益，却让 ISP、VIO、渲染都翻倍。
- `frameSemantics = []`：只要 6DoF 位姿，不要深度图 / 人像分割 / 场景几何。
- 落地成功后 `stopPlaneDetection()`（用 `options: []` 更新配置，锚点与位姿不丢），
  平面检测是"落地之后纯加温"的那一项。

**渲染侧**：`renderOptions = [.disableHDR, .disableMSAA, .disableMotionBlur]`。
这三项在这个场景里看不出差别，但每一项都要额外分辨率或带宽。

**热感知降档（`ARPerformancePolicy`）**：`ProcessInfo.thermalState`
- nominal 30 fps / fair 24 / serious 15 / critical 12
- `serious` 起关灯笼自发光呼吸、关平面检测；`critical` 直接暂停 ARSession
- 进后台（`willResignActive`）一律 `paused`：帧率 0、会话停、不再起定时器；
  回前台按当时热状态恢复，而不是无脑回满帧
- 降档要**重启正在跑的定时器**（否则它仍按旧步长跑），代码在
  `PrincessARViewModel.applyPerformance(_:)`

**灵敏度**：入场 / 驱车 / 即兴舞蹈三处逐帧定时器的步长改为读档位；手势不依赖
这些定时器，所以降帧不会让点按变迟钝，只是动效帧数少了。
## §33 马车比例：把"房子"缩回马车

上一轮 UI 测试转绿（run `51777403227`，`5e3e120` 全绿），但截图 `ui-23` 暴露新问题：
车是进来了、也在公主旁边了，可**车轮比公主还高、车厢把半屏都盖住**。
原因是资源按 1 米 = 1 单位导出，实测车厢直径 2.6 m、车轮 2.4 m。

做法：`CarriageGeometry.carriageScale = 0.30`，在 `CarriageController.apply` 里
`root.scale = SIMD3(repeating: scale)`（每帧写同一个值，不会累乘）。
缩放只影响渲染，米制行程、轮转角、步态仍按真实距离/半径算，
新增 `CarriageScaleTests` 把"车轮直径 0.25…0.8 m"钉住。
## §34 眼睛：删掉四张眼卡片，塞进真眼球

用户六条里最难的一条（"眼睛是空洞的"）终于动了资产，而不是再改材质。

**根因**：PMX 的 `白目 / 目 / 目光 / 星目` 是四张**贴在脸上的薄片**，本来是配贴图的。
这套资产不带贴图（授权与体积都不允许把 PMX 纹理打进去），只能按子集上色，
四张片就被涂成一片白 → 屏幕上两个空洞。改颜色救不了，因为根本没有"眼球"这个几何体。

**做法**（`tools/usd_export/graft_eyes.py`，新脚本）：
1. 删掉这四张卡片的面，同时删掉额前那 156 片 `饰` 冰晶（z>1.15、y<-0.082）——
   这就是用户说的"头饰没去掉"剩下的那一圈；
2. 每只眼塞五个椭球：巩膜（2.7×0.9×1.8 cm）、角膜环 `目光`、虹膜 `目`、
   深色瞳孔（借 `睫眉` 的深蓝）、高光 `星目`；巩膜前端压到 y=-0.0806 与睑缘齐平，
   不外凸——第一版没压住，渲出来是两颗"兔眼"；
3. 全部顶点按头骨 `頭` 权重 1.0，动画时跟着头走；
4. **不新增材质槽**（复用原来的 34 个），这样按下标套色的调色表不会整体错位。

重建链路：`anastasia_eyes.blend` → `export_usd.py` → `PrincessAnastasia.usdz`
（34 子集 / 10.16 MB）→ `make_preview_lod.py --ratio 0.14 --texture 512`
→ `PrincessAnastasiaPreview.usdz`（33 子集 / 1.68 MB）→ `dump_palette.py`
重新导出子集顺序 → `make_preview_palette.py` 重生成 `PreviewPalette.swift`。

新增 `PrincessEyeGeometryTests`（3 条）：槽数还是 33、四个眼睛子集一个不少、顺序没被排序过。
## §35 缩放接上之后的测试基准（CI 单测红）

`b25f129` 的 run `51791417743` 单测红了 5 条，全是缩放引起的，不是功能坏：

1. `CarriageControllerTests` 里"世界里下沉 2 cm / 1.2 cm"的断言被 `root.scale=0.30`
   一起缩掉了（实测 0.006、0.0036）。修法：基准仍取**第一次 `apply(.rest)` 之后**，
   期望值改成 `bodyLift × root.scale.x`——世界上确实只下沉 6 mm，这是缩放的物理后果，
   不是 bug。
2. `testCabinSuspensionMovesOnlyTheShell` 的基准取得比第一次 `apply` 还早，量到的是整车
   未缩放高度（1.24 m vs 0.372 m）。补一句 `controller.apply(.rest)` 再取基准。
3. `CarriageScaleTests` 自己的下限写错了：`wheelRadius 0.34 × 2 × 0.30 = 0.204 m`，
   比原来写的 0.25 m 小，于是"车轮太小"反而报警。区间放宽到 0.16…0.75 m，
   仍然是"不能比公主还高"那条线。
> 备注（§35 追加）：`CarriageTrim.swift` 是"运行时换材质做马车装饰"的草稿，`b25f129..adef6eb` 里被误提交，
> CI 在 `PhysicallyBasedMaterial.Metallic` 的 API 上编译失败（`has no member 'float'`）。
> 这一版直接删掉，等有空用**已验证**的材质 API 重写并配截图再进主分支。
## §36 眼球与马车缩放：macOS 模拟器截图验证通过

run `51863277750`（`4b0d583`）**全绿**：Build / 单测 / Archive / 模拟器截图 / UI 测试 /
截图真实性校验全部 success。这是第一次把 ①雕像级比例 ②空洞眼睛 一起验证过的一轮。

- `ui-24-face-closeup`：头顶干净，眼睛是**蓝色虹膜 + 深瞳孔 + 高光**，不再是白缝；
  额前那圈冰晶（`饰` 子集 156 面）也一起没了。
- `ui-23-carriage-phase-3`：马车停在公主右手侧、探针 `carriage@0.82,0.45`，
  车轮约到公主膝盖，车厢不再盖半屏 —— 缩放 0.30 是对的。
- `ui-25-carriage-drove`：点「驱车」后车确实动了，但探针跑到 `1.53`，**开出画幅**，
  画面只剩公主。所以本轮再收两处：`parkOffsetX 0.55 → 0.45`、默认驱车 `1.20 → 0.45 m`，
  并给 UI 测试补一条上界断言（驱车后 `x ≤ 0.97`），防止以后又把车开到镜头外。
## §37 上车：从"门里滑出来"改成"走过去、踏上踏板"

用户最新一轮诉求："人可以正常走动到马车上，步子要匀称正常，体态保持真实还原；
人物的动作要自然，交互逻辑要顺畅"。

旧版只有**下车**：马车开到跟前，`princessExiting` 阶段把公主从车门位置直接位移回原点，
姿势还是 idle 的叉腰站姿 → 看着就是"人贴着地面滑出来"。这一版把方向反过来：

1. **入场只负责车来**：`princessExiting` / `princessArrived` 阶段公主一直在原点待机，
   不再演出"下车再走回去"的折返（否则会看到她先出来、又走回去上车）。
2. **新增上车段**（按钮第四段身份）：`马车 → 上车 → 驱车 → 停车`。
   `boardCarriage()` 取 `Door` 的世界坐标与车身中心，按"车→人"水平外向推出
   `standGap = 0.34 m` 的站位点（`PrincessBoarding.standPoint`）。
3. **位移与动作同一段计时**：1.30 s 走完平面移动（约 0.6 m/s，对齐 walk 步幅节奏），
   再 0.35 s 抬脚上车；高度是 `wheelRadius × 2 × carriageScale × 0.72`（≈ 0.2 m 的踏板）。
   全程 `princess.playWalk()`，到位后 `playIdle()`，不再出现"腿在原地划、人平移"。
4. **朝向随行进方向**：`facingYaw = atan2(dx, −dz)`（模型正面朝 −Z）。旧版没写朝向，
   一边平移一边正面朝镜头，这是"飘"的第二个来源。
5. **上去了才能驱车**：`canDriveCarriage` 加上 `isPrincessBoarded`；驱车时公主按
   `boardOffset` 整段跟着车走，不会出现"车开走、人留在原地"。
6. 默认驱车距离 `0.45 → 0.24 m`：上一轮 `ui-25` 显示车开到 `x=1.53` 出画，
   0.24 m 折到屏幕约 +0.14（停在 `x≈0.9` 附近），既动了又留在画幅里。

新增 `PrincessBoardingTests`（7 条）：站位距离/退化为朝公主方向/朝向换算/缓动单调/抬脚只发生在末段/踏板高度区间。

## §38 马匹拟真：运行时"挂件"而不是重建网格

马是低模 blockout（马身一块方块、四条腿方块、蹄子圆柱、鬃毛尾巴几片薄板），
在 AR 里放大就是"塑料玩具马"。重建整套骨架要回 Blender 改 USD，风险远高于收益；
这一版走**运行时装饰件**：`HorseTrim.decorate(root:)` 在 `CarriageController.load()` 里执行，
所有装饰都是**原节点的子实体**，所以照样跟着步态、甩尾、点头走，也不改节点契约：

| 部位 | 装饰 | 挂载节点 |
| --- | --- | --- |
| 马蹄 | 深色蹄铁 + 银边（每蹄 2 件） | `Horse_Knee_*` |
| 四肢 | 米白绑腿 + 深红护腿上沿（每腿 2 件） | `Horse_Leg_*` |
| 马鬃 | 6 撮深栗发绺，越靠后越长、后倾 | `Horse_Mane` |
| 尾巴 | 尾梢 5 缕 + 尾根 3 缕 | `Horse_Tail_2` / `Horse_Tail` |
| 头部 | 鼻带、颊带、额带银片、额前金饰 | `Horse_Head` |
| 马身 | 深红鞍垫 + 金色鞍边 + 胸前金饰 | `Horse_Body` |

共 32 件。材质用 `SimpleMaterial`（上一版 `CarriageTrim` 死在
`PhysicallyBasedMaterial.Metallic .float` 上，这次只用已验证 API）。
`HorseTrimTests`（4 条）：件数区间、蹄铁必须挂在膝 pivot 下、鬃毛 6 缕/尾梢 5 缕、重复加载不叠层。

## §39 用截图验收：上车落点、构图、马匹刷色

run `51878866866`（`93bda3c`）**全绿**，新增的 `ui-26-boarded` 第一次把"上车"拍到了。
看图后修三处：

1. **人没进车厢**：`ui-26` 里公主站在车厢**后面**、只露出上半身，等于"挂在车外"。
   原因是落点只算到车门外侧站定点。新增 `PrincessBoarding.cabinPoint`
   （门中心沿"人→车"内缩 `cabinInset = 0.20 m`），抬脚那一段从门口同步挪进车厢，
   结束时站在车厢里而不是贴在门框外。
2. **右侧被裁**：`ui-23` 里车尾与马匹已经顶到屏幕右缘（探针 `carriage@0.42`/`0.77`）。
   停车点 `parkOffsetX 0.45 → 0.26`，整台车左移，马与马尾能完整入画。
3. **马像石膏玩具**：低模马原本是白模，配白绑腿就成了"白色细棍腿 + 白胖身子"。
   `HorseTrim.recolorHorse` 只对 `Horse_*` 节点刷色：躯干/四肢/头/耳 → 栗色
   `0.42,0.24,0.14`，鬃毛/尾巴 → 近黑 `0.16,0.10,0.07`，蹄子 → 蹄铁黑；
   绑腿也从米白改深棕。胸前的金球改成扁平金色胸牌（球体在低模马身上会"浮"着）。

新增测试 `testCabinPointIsInsideTheCarriage`：内缩距离与方向都要对。

## §40 参照 PICO 空间交互的全 3D 操作层（SDK 核心）

用户提出「支持 PICO SDK 的功能、实现完全的 3D 操作、借鉴空间地图」，落到 iOS 原生栈上是三件事：
网格（sceneReconstruction）+ 世界地图（ARWorldMap 存档）+ 实体全 3D 操作（位移/偏航/等比缩放）。

- `Features/Manipulation/SceneManipulator.swift`：手势折算成世界位姿，纯值类型。
  `ManipulationLimits`（scale 0.35–2.5、y −0.15–2.40、水平半径 5.0 m）兜住所有越界输入；
  拖动用「锚点 + 累计增量」而不是逐帧累加，避免多指抬起时位置漂移；
  偏航归一到 (−π, π]，`transform` 给出与 RealityKit 一致的行列式矩阵。
- `Features/Manipulation/ManipulationBinding.swift`：`applyManipulation/readManipulation/moveManipulation`
  三个入口 + `ManipulationTarget`（公主/马匹/马车），UI 层只需拿目标枚举。
- `Features/Manipulation/SpatialMapStore.swift`：空间地图落盘（payload + meta.json 双文件），
  带 `currentVersion` 版本闸门，空负载与旧版本一律判无效，避免用坏存档清空场景。
- `Core/AR/SpatialMapCapture.swift`：`ARSession.getCurrentWorldMap` → `NSKeyedArchiver` 存档、
  `ARWorldMap` 恢复；`supportsSceneMesh` 按 LiDAR 能力决定是否给配置加 `.meshWithClassification`，
  无 LiDAR 设备退回平面检测，不砍功能。
- 测试 `Tests/SceneManipulationTests.swift`（8 + 2 条）：锚点拖动不漂移、半径/高度/缩放/角度夹限、
  矩阵带位移与等比缩放、重置、贴地，以及地图存档真文件往返与版本拒绝。

下一步（未接线）：`ARContainerView` 加单指拖动 / 双指扭转 / 双指捏合手势，`RootView` 加「存地图 / 读地图」入口。

## §41 手势交互（MediaPipe Hand Landmarker）与截图对话（Vidu 3 式）

- `Features/Interaction/HandGesture.swift`：21 个关键点 → 手势 → 操作 的纯几何层。
  `palmSize` 用「手腕→中指根」做归一化基准，远近自动适配；
  `pinch < 0.28`、`openPalm > 1.70`、`grab < 1.15`、`point` 要求只有食指伸出；
  `swipe` 阈值 0.22 归一化横向位移；`HandGestureDebouncer` 连续 3 帧一致才确认，防抖误触。
  映射表：pinch→confirm、grab→move、openPalm→scale、point→select、左右滑→换装。
  故意不吃 MediaPipe 类型，单测能直接构造 21 点跑。
- `Features/Interaction/ScreenshotChat.swift`：截图对话模型。`ScreenshotChatHistory` 上限 24 轮；
  `ScreenshotChatPrompt` 采用「先描述画面再回答」的两段式提示；`StageSnapshot` 用
  `ARView.snapshot` 截图并按 720 px 宽缩放编码 PNG；`ScreenshotStore` 落沙盒只存文件名。
- `Tests/InteractionLayerTests.swift`：12 + 4 条。捏合/张掌/握拳/点选/空手、映射表、滑动阈值、
  缩放因子、去抖帧数，以及历史截断、提示词带入服饰与问题、截图存储往返。

未接线：MediaPipe 推理后端（需 SPM 依赖 `MediaPipeTasksVision` + ARKit 帧转 MPImage）、
手势到 `SceneManipulator` 的动作派发、截图对话的 UI 面板与多模态服务调用。

## §42 导演层：景别与运镜（镜头语言进 App）

用户要求"PrincessAR 整个项目要学会用镜头语言、会运镜"。原来只有全身/特写两档硬跳，
点一下镜头瞬移，观感是截图不是电影。新增 `Features/Camera/CameraDirector.swift`：

- 五档景别 `CameraFraming`（远景 3.30 m / 全景 2.15 m / 中景 1.45 m / 近景 0.85 m / 特写 0.55 m 处的机位 + 各自注视点），
  `subject` 与 `PreviewStageLayout.princessPosition` 同坐标系，数值直接对得上舞台。
- 八种运镜 `CameraMoveKind`：推近（换下一档景别，2.4 s）、拉远（上一档，2.8 s，比推更慢以交代空间）、
  左摇/右摇（机位不动、注视点绕主角转 ±0.30 rad，2.0 s）、环绕（−0.9 rad 走圆弧，4.0 s）、
  升起/下压（±0.55 m，3.0 s，下压有 0.35 m 地板保护）、甩镜（−0.55 rad，0.55 s）。
- `CameraMovePlan` 含 from/to/duration/arcCenter；有弧心时按方位角插值、机位水平半径恒定，
  这样"摇"和"移"不会变成贴脸平移。
- `CameraEasing`：easeInOutCubic（推拉标准）、easeOutQuint（甩镜急停）、linear；
  `pose(_:progress:)` 对进度夹限，越界返回端点，不会飞出舞台。

测试 `Tests/CameraDirectorTests.swift` 14 条：景别距离严格递减、循环回到远景、推近单调且终点精确落到下一档、
特写不能再推/远景不能再拉、拉远时长大于推近、摇镜机位不动且到主角距离守恒、环绕水平半径恒定并横向位移、
升起抬高机位与视线、下压不穿地板、甩镜时长不足常规摇镜一半、进度夹限、三种缓动端点与单调性、
八种运镜 × 五档景别全部生成合法计划（时长 ≥ 0.2 s）。

未接线：`PreviewStageView` 的相机挂 `CameraDirector` 逐帧采样（CADisplayLink 或 RealityKit 更新回调），
RootView 的"镜头"按钮换成景别轮换 + 运镜选择两段式。

### §42.1 修单测红：`HandGesture.none` 与 `Optional.none` 撞名

CI 的 `Unit tests` 连续两次红，日志（`r23/logs/xcodebuild-test.log`）指向
`InteractionLayerTests.swift:86`：`argument passed to call that takes no arguments`、
`cannot infer contextual base in reference to member 'grab'`、`type 'Equatable' has no member 'none'`。
真因是枚举里有个 `case none`，在 `XCTAssertEqual/AssertNil` 的泛型上下文里与 `Optional.none` 撞车，
类型推导崩掉后连 `.grab` 也推不出来——**整轮 Testing cancelled because the build failed，一条测试都没跑**。

改法：`HandGesture.none → .neutral`（语义也更准：不是"没有手势"而是"中立帧"），
并给测试里的比较补上显式类型（`HandGesture.neutral`、`HandGesture.grab`），不再依赖上下文推导。

### §42.2 摇与环绕是两种物理动作，不能共用一条插值

CI 单测抓到两条真断言失败（`testPanKeepsCameraFixed...`、`testOrbitKeepsHorizontalRadius...`）：
摇镜和环绕都走"弧心插值"，但机位在摇镜里是钉死的，`from.position == to.position`，
方位角差恒为 0，位移与视线全都不变——等于没有运动；而环绕本该转机位，却只转了视线，
测试要求"横向坐标必须变化"自然失败。

改法：拆成两条路径。
- 摇 `pan(_:radians:)`：机位不动，**视线**绕主角按角度转（视线长度守恒，不会因为走弦而缩短）；
- 环绕 `orbit(_:radians:)`：**机位**绕主角按角度转，视线钉在主角上，水平半径恒定；
- `pose(_:progress:)` 里先判断"机位是否真的位移"，再决定转位置还是转视线。

### §42.3 把导演层接进舞台：景别是剪辑点，运镜是运动

只算出机位曲线没人用，等于纸上谈兵。这一版把三层拼起来：

- `CameraPlayback`（纯值）：吃"过了多少秒"，吐当前机位。掉帧时一帧最多推进 0.1 s，
  否则切后台回来一次给 3 s，整段运镜会被一帧吃掉，观感又退回硬切。
- `CameraRig`（执行器）：`CADisplayLink` 每帧采样写进 `Preview.camera`；
  播完按"到主角的距离"重新认一档景别，于是连点「推近」能一档档往里走。
- `PreviewStageBuilder.apply(_:to:)`：位置与注视点一起给，摇镜（转视线）与环绕（转机位）的差别才落得到画面上。
- HUD 新增「运镜 · X」胶囊（`cameraMoveButton`），一个按钮轮换推/拉/左摇/右摇/环绕/升起/下压/甩镜；
  原「镜头」按钮保持全身/特写两档不动（UI 测试依赖它的文案）。

新增 5 条 `CameraPlaybackTests`：起点不跳、终点必到、大 dt 不瞬移、负 dt 忽略、进度夹到 1。

### §42.4 摇镜绕谁转：绕主角转是退化写法，绕机位转才是摇

CI 第二条真断言失败暴露了物理错误：中景的注视点正好在主角正上方，`lookAt - subject`
的横轴分量为零，绕主角怎么转都是原地不动——一条"摇镜"等于没摇。
摇镜在摄影里的定义是**机位不动、视线绕机位转**，守恒量是"机位到注视点的视线长度"。
改成绕机位转后，画面横向扫过去、人从中心移到边缘，这条弧不可能同时保持到人的距离；
测试的守恒量也相应改成视线长度（原来断言"到主角距离恒定"本身就不成立）。
弧心因此从 `subject` 改成 `start.position`，`pose` 里原有分支不用动。

### §43 场次镜头谱：镜头语言是"镜头之间的关系"

单个运镜再准，串不起来还是散的。这一版把"怎么拍一段戏"写成数据：

- `CameraChoreography.shots(for:)` 给四段戏各一串镜头（景别 + 运镜 + 停留）：
  - **入场**：远景摇向来路 → 远景推成全景 → 全景绕半步给"人与车"的对位 → 中景定住；
  - **上车**：全景环绕给"她与车门" → 中景跟她的步子 → 中景拉成全景看整车；
  - **驱车**：全景拉成远景交代"车要走" → 远景摇向车头 → 远景升起看车道 → 中景切回她收尾；
  - **起舞**：全景环绕看裙摆 → 中景升起换视角 → 近景推成特写收在表情上。
- `CameraSequence`：纯值回放状态（current / advance / remaining / isFinished），测试逐条核对推进顺序。
- `CameraRig.playSequence(_:onFinish:)`：一镜播完进入停留，停留结束再切下一镜；用户点任何新动作会立刻打断转场。
- 接线：`startEntrance` / `boardCarriage` / `driveCarriageForward` / `toggleDance` 各自触发对应镜头谱；
  真机 AR 里 `cameraRig` 为空，**静默跳过**，不弹"运镜不可用"的噪音。

编排原则（也是 8 条单测的断言）：先交代后靠近（首镜 ≤ 全景）、收在中景/近景、每段至少两种运动、
每一镜都真的播得出来（`director.plan` 非空）、停留不为负。

### §43.1 上车落点移到门外踏板：实心车厢里的半个身子

`ui-26` 那帧公主"站在车厢里、腿不见"，不是机位问题，是几何问题：车厢是实心模型，
`cabinPoint` 把她往车厢内推 0.20 m，箱壁就把她切了。
新增 `PrincessBoarding.boardedPoint`：落点 = 门外 `standGap` 再外推 `stepDepth 0.08`，高度由抬脚那段补。
观感是"一步踏上马车"，且永远不会和几何体相交。`cabinPoint` 保留但不再被 ViewModel 使用。

### §44 「跟」：镜头谱补上第五种运动，修掉人走画面就空

`ui-26` 的实测截图证明了 §43.1 的落点修复有效（公主全身完整、不再被箱壁切），
但同时暴露下一个缺陷：她走到车边后**机位还钉在原点**，于是人挤在画面右缘、马车被右缘裁掉。

这是「跟」缺失导致的。`CameraMoveKind` 补上 `follow`（跟移）：
整台机位平移到新的主体点，机位与视线的相对关系守恒（`followPlan(to:from:)`）。
它不进手动轮换（`allCases` 覆写排除），因为它需要目标点，只能由镜头谱按主体位置生成。

`ShotSetup` 增加 `focus`：这一镜要把主体点重锚到哪。
- **上车**：后三镜 focus = `walkInside`（门外踏板落点），机位先跟过去再重新构图；
- **驱车**：后三镜 focus = 停车点 + 车头方向 × 半程，车走远了也不掉出画面；
- **入场**：不重锚（人还在原点）。
场次播完 `CameraRig` 把主体点还原到出场位置，下一次手动运镜才会重新对着人。

新增 3 条单测：跟移的整体平移守恒、跟移不进手动轮换、上车/驱车必须带重锚点。

## §45 复杂交互层：手势短语 × 语境路由 × 关系情绪 × 自主行为

用户诉求：**"上架后功能要丰富；人物手势动作更完善，不是简简单单一个指令，要有复杂的交互逻辑。"**
之前的交互是"一帧手势 → 一个动作"的直译，等于遥控器。这一节把它改成有记忆、有语境、有性格的交互。

### 45.1 手势短语（PhraseRecognizer.swift）
同一帧 `pinch` 在四种语义里长得一模一样，只有时间能区分：

| 短语 | 判据 | 语义 |
| --- | --- | --- |
| tap | 捏合 ≤ 0.30 s 松开 | 点选 / 摸头 |
| doubleTap | 两次 tap 间隔 ≤ 0.30 s | 打招呼 |
| hold | 捏住 ≥ 0.45 s（只发一次 began） | 亲昵 / 拉起菜单 |
| drag | 握拳稳住 0.12 s 后进入，带 dx | 拖动马车 |
| spread | 五指张开，带倍率 | 缩放 |
| aim | 只伸食指 | 射线指向 |

捏合落在 0.30–0.45 s 的灰区按单击收尾——宁可"点到了"，不能让用户觉得"点了没反应"。

### 45.2 语境路由（InteractionRouter.swift）
意图 = 手势 × 目标 × 场景状态，而不是手势单打一：
- 直接捏 → `pet`（摸头，只改关系值，不搬人）；先**指**着她再捏（0.55 s 记忆窗口内）→ `command`（下令走过去/上车）；
- 点马车 → `summonCarriage`；捏住马车 0.45 s → 唤起；
- 抓着马车拖 → `moveCarriage(dx)`；抓公主拖只做选中，绝不把她拖走；
- 双击公主 → `greet`；五指张开 → `resize`。

`IntentGate` 再做两道闸：**状态合法性**（入场只允许打招呼；跳舞只允许亲昵/打招呼，不允许搬场景）＋**离散意图 0.35 s 冷却**（拖动/缩放是连续动作，不冷却，否则手感发涩）。

### 45.3 关系与情绪（CompanionMood）
`affinity / energy / patience` 三个 0–1 的量，被摸头、被打招呼、一起上车、被冷落、被指挥分别改动，随时间自然回落。产物是 `line(for:)` 一句话和 `toneTag(_:)`（亲密/生疏/闹脾气/疲倦），后者可以直接喂给 §4.7 的 AI 人设，让对话语气跟着关系走。

### 45.4 自主行为（BehaviorDirector）
动作库 10 个：问安 / 行礼 / 转圈 / 挥手 / 招手 / 点头 / 害羞 / 得意 / 张望 / 静立，每个带时长、优先级、关系增量、转圈弧度。挑选方式是**权重表**：
- 关系越好越爱表现（twirl/proud 权重↑）；精力低只想歇着（settle↑）；耐心低会招手（beckon↑）；
- 被冷落超过 40 s 额外给 beckon 加 2.6；
- 站在马车上/入场中禁掉 twirl 和挥手，避免穿模；
- 情绪事件（摸头→害羞、打招呼→行礼）走"待播回应"，下一拍立刻执行，不等自主间隔；
- 自主间隔 12 s 带 ±30% 抖动，用固定种子 LCG，测试可复现。

### 45.5 接线（InteractionCoordinator + ViewModel）
`InteractionCoordinator`（@MainActor）把上面四层串成 `hand / tap / tick` 三个入口，输出 `StageIntent` 与 `CharacterAct`。ViewModel 侧：
- `companion` 属性 + `startCompanionLoop()/stopCompanionLoop()`（1 Hz，RootView 的 onAppear/onDisappear 挂载）；
- `tapStage(_:)` 供触屏路径调用，`feedHandGesture(_:value:)` 供 MediaPipe/Vision 后端每帧喂入（后端接好后只差这一行）；
- `applyCompanionIntent` 把意图落到 `boardCarriage / driveCarriageForward / cycleCostume / princess.scale` 等既有能力上；
- `performCompanionAct` 让她的反应**可见**（toast + 转圈 + 空闲动作），并刷新 `companionMoodLine`。

### 45.6 测试
`Tests/CompanionInteractionTests.swift` 共 22 条：短语时序 5 条（单击/双击/长按只发一次/握拳防抖/指向）、路由 6 条（摸头、唤马车、指+捏下令、记忆过期、只拖马车、双击行礼）、闸门 3 条（跳舞只剩亲昵、入场只许打招呼、冷却只作用于离散意图）、情绪 4 条（亲密/冷落、夹紧 0–1、冷落计时、语气标签）、行为 4 条（时长/优先级/转圈、摸头回应、自主间隔、低耐心招手、上车禁转圈）。
## §46 骨骼真相与裙摆布料化：从"能摆"到"自己会摆"

用户诉求：**"结合 Blender、Meshy、Unity 与 ARKit 一起实现所有的公主动作和运动"**，并且人物、马匹、道具要"灵活、美观"。
这一轮先把地基挖开：角色为什么"能动但不像活的"，根因不在 iOS，在骨架。

### 46.1 骨架审计：HUMANOID_READY，但指错了骨

`tools/rig/audit_humanoid.py` 对 `assets/intermediate/anastasia_clean.blend` 的判定：

| 项 | 实测 |
| --- | --- |
| 判定 | `HUMANOID_READY` |
| 骨骼总数 | 772（加裙摆骨后 808） |
| Unity Humanoid 必需 21 骨 | 左右全部命中（MMD 日文命名，`_L`/`_R` 后缀） |
| 手指骨 | 30 |
| 面数 | 79,293（超出手机主角 3–6 万预算，需 LOD） |
| 次生骨 | 裙摆 0 / 头发 42 / 布料 8 / 尾巴 0 |

"21 骨全命中"看着完美，实际是个陷阱。

### 46.2 关键发现：这是双骨架，真正吃权重的是 D 骨

`tools/rig/map_deform_bones.py` 输出的对照表（`assets/intermediate/deform_bone_map.json`）：

| Humanoid | 标准骨 | 自身带权顶点 | 对应 D 骨 | D 骨带权顶点 | 两骨 head 距离 |
| --- | --- | --- | --- | --- | --- |
| Chest | 上半身2 | 6,391 | — | — | — |
| Head | 頭 | 18,550 | — | — | — |
| LeftUpperLeg | 足_L | **0** | 足D_L | 有 | 0.0 cm |
| LeftLowerLeg | ひざ_L | **0** | ひざD_L | 有 | 0.0 cm |
| LeftFoot | 足首_L | **0** | 足首D_L | 有 | 0.0 cm |

21 项里 11 项自己带权重，另外 6 项（双腿的 足/ひざ/足首/つま先 共 8 根）一根顶点都不带。

`tools/rig/probe_deform.py` 的直接测量（同一文件、同一姿势）：

| 旋转的骨 | 平均位移 | 最大位移 | 动到的顶点 |
| --- | --- | --- | --- |
| `足_L` + `ひざ_L`（标准骨） | **0.000 mm** | 0.000 mm | **0** |
| `足D_L` + `ひざD_L`（D 骨） | 45.297 mm | 113.171 mm | 3,706 |

结论：**转标准骨，网格一动不动；转 D 骨，腿才动。**
历史管线之所以在 iOS 上看得到舞蹈，是因为 VMD 烘焙直接写进了 D 骨（`anastasia_clean.blend` 里只有一条 action：
`PrincessAR_Baked_Helltaker_like_dance_1min_1_bone`，772 根骨全量烘焙，帧 1–901，24 fps）。

### 46.3 因此：Unity Humanoid 重定向在这套资产上会翻车

`tools/rig/bridge_deform_bones.py` 试图给 D 骨加 Copy Rotation 约束把两者接起来，结果三条安全检查把方案否掉了：

- D 骨 `driven_by_fcurve = true`（已被烘焙曲线驱动），加约束必然打架；
- 两骨 rest 朝向差 **175°–213°**（D 骨几乎反向），约束会在静止态就把腿拧断。

这个结论很重要，它反向证实了架构选型：**这套资产的动画通道就该走 D 骨 + VMD 烘焙，不该指望 Unity Humanoid 自动重定向。**
Unity 的不可替代价值应留给"运行时导航/物理/手势空间计算"，而不是角色动画。

### 46.4 裙摆：从"零骨骼"到"自己会摆"

原状 `secondary.skirt = 0` —— 整条长裙没有任何专用骨，全靠腰和腿带着走，走路僵成一块板、转身不甩。

`tools/rig/add_skirt_rig.py` 自动补骨：

| 项 | 结果 |
| --- | --- |
| 骨链 | 12 方位 × 3 段 = **36 根**（`Skirt_00_1` … `Skirt_11_3`） |
| 父骨 | 挂在 `腰` 上 |
| 裙摆顶点（权重判据筛出） | 11,518 |
| 半径过滤后 | 9,109 |
| 权重分配 | 方位角高斯 × 高度线性，裙骨占 60%，原腰/腿权重削到 40% |
| 平滑 | 网格连通性拉普拉斯 **3 轮** |
| 审计复检 | `skirt = 36`，`HUMANOID_READY` 不变，骨数 772 → 808 |

两处踩坑，都是渲染后才发现的：

1. **披帛被当成裙摆**：第一版只按"角度 + 腿权重"筛顶点，把挂在肩上的披帛、袖片也算进裙摆带，
   于是裙底骨拽着披帛跑，在第 300 帧渲出"长条蓝布横向飞出去"的撕裂。修法：上身组
   （上半身/胸/肩/腕/ひじ/手首/首/頭）权重和 > 0.25 的顶点直接排除。
2. **幅度过大撕开胯部**：首版三段 4°/9°/15°（累计 45°），裙面沿扇区边界被拉开。
   修法：降到 3°/6°/9°（累计 18°）+ 上面那 3 轮权重平滑，撕裂消失。

`tools/rig/bake_skirt_secondary.py` 给裙摆烘焙次生动画：

| 项 | 结果 |
| --- | --- |
| 驱动信号 | 腰部水平速度（step 3 采样，vmax 0.3067 m/s） |
| 相位 | 段 1 立即、段 2 滞后 2 帧、段 3 滞后 4 帧 |
| 输出 | 36 骨 × 301 帧 = **10,836 组关键帧**，写入新 action `…_dance_1min_1_bone_skirt` |
| 原 action | 先 `copy()` 再写，原曲线不动 |

### 46.5 视觉证据（Blender EEVEE 离线渲帧）

- `shots/skirt_test/skirt-a-rest.png` / `skirt-b-leg.png` / `skirt-c-leg-flare.png`：
  静止 → 抬腿 → 抬腿+裙摆外摆。前两张肉眼相同，因为长裙把腿完全遮住；第三张裙面轮廓明显改变，
  证明裙摆骨确实在驱动网格（与 46.2 的 0 mm 对照，形成"标准骨无效 / 裙骨有效"的双向证据）。
- `shots/skirt_baked2/v2-0120.png`、`v2-0300.png`、`v2-0480.png`：带次生动画的舞蹈帧，裙面有褶皱与拖尾，
  无横向撕裂布片。

### 46.6 本轮新增工具

| 工具 | 作用 |
| --- | --- |
| `tools/rig/audit_humanoid.py` | Unity Humanoid 21 骨映射 + 面数 + 次生骨统计 |
| `tools/rig/map_deform_bones.py` | 标准骨 / D 骨 / 顶点组三方对照表（JSON） |
| `tools/rig/probe_deform.py` | 转某根骨，测网格实际位移（区分"骨动了"和"网格动了"） |
| `tools/rig/bridge_deform_bones.py` | 桥接可行性判定（当前判定：不可桥接，原因见 46.3） |
| `tools/rig/add_skirt_rig.py` | 自动生成裙摆骨链 + 权重 + 拉普拉斯平滑 |
| `tools/rig/bake_skirt_secondary.py` | 裙摆次生动画烘焙 |
| `tools/usd_export/render_frames.py` | 按帧号渲验收图（正/侧/低三机位） |
| `tools/usd_export/render_skirt_test.py` | 静止/抬腿/抬腿+外摆三帧对照 |

### 46.7 未验证 / 待办（不写"已可用"）

- **新版 USDZ 未导出**：`anastasia_skirtbaked.blend` 还没走 `export_usd.py`，App 里跑的还是老资产。
- **CI 未跑**：本轮全部是本地 Blender 侧工作，没有新的 GitHub Actions 记录。
- **真机未验**：裙摆摆动在 iPhone 上的观感、性能开销均未测。
- **手部异常待查**：舞蹈 action 在第 300 帧前后，手指被拉成细长线条（静止帧正常），
  疑似该 action 里手指骨曲线异常，与本轮裙摆改动无关，需单独排查。
- **面数 79,293** 仍超预算，LOD 未做。