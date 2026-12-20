# 测试策略与执行记录

## 1. 分层

| 层 | 工具 | 位置 | Windows 可跑 |
| --- | --- | --- | --- |
| 解析单元 | pytest | `tests/python/` | ✅ |
| 授权/清单门禁 | pytest + `validate_assets.py` | `tests/python/test_license_registry.py` | ✅ |
| 流水线集成 | `scripts/convert_assets.py`（真实 Blender 无头） | 报告 `assets/intermediate/reports/` | ✅ |
| iOS 单元 | XCTest | `ios/PrincessAR/Tests/` | ❌ 需 macOS |
| 真机验收 | 手工清单 + 日志 | `docs/testing.md` 第 5 节 | ❌ 需 iPhone |

## 2. Python 测试（当前 45 项全绿）

```powershell
e:\ProgramData\miniconda3\python.exe -m pytest tests\python -q
```

覆盖：

- `test_mmdfile_pmx.py`：PMX 头（版本/编码/第 9 字节 0x08）、顶点 20 / 三角 16 / 骨骼 3、骨骼名非空、材质引用贴图且**真实落盘**、非法文件抛 `ParseError`。
- `test_mmdfile_vmd.py`：VMD 签名与模型名、帧区间与时长（1801 帧 ≈ 60 s @30 fps）、完整舞蹈≥40 轨 / ≥15 根标准人形骨骼 / 含 `グルーブ` / 含 `ＩＫ` 骨、匹配率语义（气球 vs 舞蹈必须 <0.2，不允许"假匹配"）、非法文件抛错。
- `test_license_registry.py`：每条记录有来源与许可、权限是三态布尔、已下载素材文件存在且 sha256 一致、未下载素材不得声明文件、发布门禁会拒绝非商用素材、manifest 与记录一一对应、16 份流水线报告全绿且无 failed_checks、USDZ 是 zip 容器、**导出目录里禁止出现任何预渲染视频**。
- 真实公主的两道新闸门（轮次 4 加）：`usd_validate_anastasia_palette.json` 的 SkelAnimation 采样必须 ≥900（上色后重导出不能把舞蹈弄丢）；`flat_palette.json` 每个 hex 都合法且覆盖 ≥35 个材质，同时校验 USDZ 里真有 ≥35 个材质且网格绑定了材质（否则模型会静默变成灰模）。

## 3. 流水线集成测试（真素材、真 Blender）

```powershell
e:\ProgramData\miniconda3\python.exe scripts\convert_assets.py `
  --pmx "assets\source\motions\Helltaker_CC0\Balloon\Balloon.pmx" `
  --vmd "assets\source\motions\Helltaker_CC0\Balloon\Balloon_shake.vmd" `
  --name balloon --out-dir "assets\export\samples"
```

判定标准：四段全部 `ok`，`convert_balloon.json.status ∈ {passed, passed_with_warnings}`，且 `usd_validate` 报告的 `animation_present`、`frame_span_matches` 均为 `true`（否则说明动画没真导出去）。

## 4. iOS 单元测试（P2 起，XCTest）

| 用例 | 断言 |
| --- | --- |
| AR 会话初始化 | `ARSessionController.startSession()` 后 state 进入 `detecting`，配置为 world tracking + horizontal plane |
| 模型装载 | `PrincessController.loadModel()` 成功后实体存在且关节数 > 0；资源缺失时抛明确错误 |
| 动画装载 | `AnimationManager.getAvailableAnimations()` 含 idle/dance；装载失败不静默 |
| 状态迁移 | `loading→detecting→ready→placed→idle→dancing→idle` 合法；`dancing→placed` 非法时被拒绝并记日志 |
| 手势仲裁 | 拖动不改尺寸、捏合不改朝向；`dancing` 下放置手势被忽略 |
| 音频控制 | play/pause/resume/stop 与动画时间轴对齐（偏移 < 100 ms） |
| 场景重置 | 重置后锚点清空、公主移除、状态回 `detecting` |

在模拟器只能验证"逻辑与状态机"，AR 跟踪相关断言必须真机。

## 5. 真机验收清单（必须逐条打勾并留日志）

1. 冷启动 → 进入 AR，平面检测提示出现 → 检出平面
2. 点击放置：公主落在地面，比例接近真人（1.5 m 量级），无浮空/陷地
3. 绕手机走一圈：公主保持世界位置，漂移 < 一个公主身宽的 1/10
4. 单指旋转：绕自身 Y 轴，360° 无跳变
5. 双指缩放：等比，最小/最大有夹紧
6. 播放舞蹈：动作连贯无抖动，音乐同步，结束自动回 idle
7. 连播 10 分钟 + 反复放置/重置：无崩溃、无内存暴涨、无追踪崩溃
8. 遮挡场景走查：走近/走远、快速移动、光照变化下播放稳定性

每条必须记录：设备型号 / iOS 版本 / 是否发热掉帧 / 观察到的具体现象。**未执行=未验证，不得写"通过"。**

## 6. 失败与阻塞的写法

不允许"大概能跑"。一律按：`现象 → 复现步骤 → 报告路径 → 已排除的原因 → 下一步`。

## 7. iOS 单测与实现的对应关系（P2 实际落地）

工程由 `ios/project.yml`（XcodeGen）生成，`xcodegen generate` → `xcodebuild test -scheme PrincessAR`。
测试文件与第 4 节用例的映射：

| 测试文件 | 覆盖（对应第 4 节） | 数量 |
| --- | --- | --- |
| `Tests/SceneStateMachineTests.swift` | 状态迁移、非法迁移拒绝、error/recover、观察者事件、reset | 10 |
| `Tests/GestureArbiterTests.swift` | 手势仲裁：各状态允许的意图、dancing 下禁放置、并发手势互斥、夹紧 | 6 |
| `Tests/AnimationManagerTests.swift` | 动画装载/播放/暂停/过渡/停止、重复播放拒绝、hook 失败上报、结束回调只对非循环生效 | 10 |
| `Tests/DanceCatalogTests.swift` | 舞蹈清单校验（空/重复 id/非法字段）、内建清单只列真正烘焙进去的那一条（当前 1 条 `helltaker_like_1`） | 5 |
| `Tests/AudioManagerTests.swift` | play/pause/resume/stop（含 `playMusic` 会先 `stop()` 掉上一个 backend 的前置行为）、缺文件/缺后端/未播先续、`synchronizeAudio` 偏差 >100 ms 才纠偏 | 6 |
| `Tests/PrincessControllerTests.swift` | 未装载时播动作报错、缩放夹紧 0.5–2.0、绕 Y 轴旋转累加、reset、舞蹈过渡、卸载清状态 | 7 |
| `Tests/ARSessionTests.swift` | `ARAvailabilityEvaluator` 五态矩阵、不可用时 `startSession` 抛错、pause 幂等、错误广播、配置含 horizontal | 8（含 1 条真机 skip） |
| `Tests/PrincessAssetTests.swift` | 真装载包内 `PrincessAnastasia.usdz`：①有动画（**不按名字断言**——RealityKit 实测只给 `global scene animation` / `default subtree animation` 这类通用名，且 iOS 17 SDK 的 `AnimationResource` 没有 `duration` 可读），改为 `playAnimation` 建出 controller 且 `availableAnimations` 非空 ②包围盒高度 1.3–2.0 m（0.06 缩放是否真的变成米制真人比例）。模拟器可跑，但**不能当作真机验收** | 2 |
| `Tests/CarriageEntranceTests.swift` | P3 入场状态机：顺序走完 6 阶段、掉帧大 delta 不吞阶段、阶段时长与时间轴一致、重复 start 拒绝、演出中 abort、abort 幂等、reset 仅终态可用、禁止跳到 arrived、history 时间戳、与 `SceneStateMachine` 的 `.entering → .idle` 联动契约 | 11 |

设计约束：可测逻辑（状态机、手势仲裁、动画账本、音频、清单）一律走协议/闭包注入，不 import RealityKit 的重逻辑不进单测；`RealityKitPrincessAnimator` 通过 `entity` 注入让 `PrincessController` 能用空 `Entity` 测变换。

**边界（必须如实写）**：模拟器上 `ARWorldTrackingConfiguration.isSupported == false`，所以 `startSession()` 在 CI 里走的是"拒绝启动并报错"分支，这验证的是**兜底逻辑**，不是 AR 跟踪本身。真机 AR 只能按第 5 节人工清单执行。



## 8. GitHub Actions 上的真实构建与测试（CI）

Windows 没有 Xcode，所以 iOS 侧的编译与 XCTest 全部在 GitHub Actions 的 macOS runner 上执行，而不是"本机跑不了所以不验证"。

- `.github/workflows/ios-build.yml`：`brew install xcodegen` → `xcodegen generate` → 动态解析可用 simulator 的 UDID（写进 `steps.sim.outputs.udid`）→ `xcodebuild build` → `xcodebuild test`。
- 判定方式：日志里必须出现 `BUILD SUCCEEDED` 与 `TEST SUCCEEDED`，两步分别 `grep -q`，缺一个就算失败——不靠退出码单独兜底。
- 日志以 artifact `princessar-xcode-logs`（`xcodebuild-build.log`、`xcodebuild-test.log`）上传；本地取日志：`gh run download <run-id> -n princessar-xcode-logs -D ci-logs`（`ci-logs/` 已 gitignore，取之前先删旧目录）。
- `.github/workflows/validate.yml`：Linux + Python 3.12，跑 `validate_assets.py` 与 `pytest tests/python`。

**最新一轮结果**：`BUILD SUCCEEDED` + `TEST SUCCEEDED`，`Executed 64 tests, with 1 test skipped and 0 failures`。被 skip 的是 `ARSessionControllerTests.testPauseBroadcastsEventWhenRunning`（原因写明：requires real device with AR capabilities）。

**CI 的覆盖边界（必须如实写）**：

1. 模拟器没有 AR 追踪能力，AR 相关断言验证的是兜底分支，不是真机行为。
2. `assets/intermediate/` 被 gitignore，所以依赖 `assets/intermediate/reports/*.json` 的 pytest 用例在 CI 的干净 clone 里会 skip；CI 的 Python 覆盖只等价于 schema / parser / licence 这类用例，**不等于本机 45 passed 的覆盖面**。
3. CI 绿 ≠ 真机可交付；第 5 节的人工清单一条都没被替代。
