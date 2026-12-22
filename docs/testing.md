# 测试策略与执行记录

## 1. 分层

| 层 | 工具 | 位置 | Windows 可跑 |
| --- | --- | --- | --- |
| 解析单元 | pytest | `tests/python/` | ✅ |
| 授权/清单门禁 | pytest + `validate_assets.py` | `tests/python/test_license_registry.py` | ✅ |
| 流水线集成 | `scripts/convert_assets.py`（真实 Blender 无头） | 报告 `assets/intermediate/reports/` | ✅ |
| iOS 单元 | XCTest | `ios/PrincessAR/Tests/` | ✅ GitHub Actions macos runner（137 条，1 条真机用例 skip） |
| iOS 模拟器实跑 | simctl 截图 | `.github/workflows/ios-build.yml` | ⚠️ 能在 runner 上装包启动并截三帧；但只证明兜底 UI，不等于 AR |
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
| `Tests/AudioManagerTests.swift` | play/pause/resume/stop（含 `playMusic` 会先 `stop()` 掉上一个 backend 的前置行为）、缺文件/缺后端/未播先续、`synchronizeAudio` 偏差 >100 ms 才纠偏、包内 60 s 舞蹈音乐能被 AVFoundation 打开且声道/采样率合法 | 8 |
| `Tests/PrincessControllerTests.swift` | 未装载时播动作报错、缩放夹紧 0.5–2.0、绕 Y 轴旋转累加、reset、舞蹈过渡、卸载清状态 | 7 |
| `Tests/ARSessionTests.swift` | `ARAvailabilityEvaluator` 五态矩阵、不可用时 `startSession` 抛错、pause 幂等、错误广播、配置含 horizontal | 8（含 1 条真机 skip） |
| `Tests/CarriageMotionTests.swift` | 马车运动学纯函数：行程比例单调且 approach 恰好吃 75%、缓出使末段推进变小（不硬刹）、到站位移归零且 `isParked`、车轮转角 = 行程/半径、车门只在 doorOpening 之后开且打断即关门、下车位移起于车门止于站位（结束归零）；悬挂：静止时 lift/roll 为 0、行驶中 lift 只向下且有界、roll 有界且在摆、半速幅度更小、`pose(speed:)` 与 `suspension(...)` 相位一致 | 8 |
| `Tests/CarriageControllerTests.swift` | 马车资源契约：29 个节点（Body/Roof/Wheel_FL..RR/Door/**Horse_Body**/**Horse_Mane**/Horse_Neck/Head/Leg_FL..RR/**Knee_FL..RR**/Tail/**Horse_Tail_2**/**Horse_Ear_L/R**/**Lantern_L/R**）必须都在；拿公主模型冒充马车必须报 `nodesMissing` 而不是静默通过；apply 后车轮/车门真的被旋转、`.rest` 能回零；`setHidden` 与 `unload` 生效；给马写入 HorsePose 后马腿与尾巴真的转到对应角度、回静止姿势归零；`Horse_Body` 按 `bodyLift` 在**世界竖直方向**下沉 0.02 m、水平零漂移、腿不动、重复应用不累加；俯仰不叠加、轴水平、腿不动、复位；鬃毛 pivot 存在、挂脖子、摆动、归零；尾梢 pivot 存在、挂在尾巴下、能单独左右甩与抬角、归零；车厢悬挂只动车壳——`Body` 在世界里竖直下沉、水平零漂移、车轮不动、侧倾写进朝向、重复应用不累加、`.rest` 回位回正；两只耳朵是挂在头下的 pivot、自带外张角、抽动叠加而不覆盖、右耳不跟左耳、`.rest` 回外张角；两只灯笼会呼吸缩放、左右相位错开、`.rest` 回原尺寸 | 14 |
| `Tests/PrincessARViewModelTests.swift` | 入场进入条件（loading/detecting/ready 都不许叫马车，放置并待机后才可以）、入场进行中拒绝二次启动、音量被后端记住且夹到 0…1、8 个状态都有可读文案 | 4 |
| `Tests/HorseGaitTests.swift` | 马匹步态纯函数：速度为 0 时四条腿回零（不许原地踏步）、摆幅随速度线性增长并在额定速度封顶、小跑为对角步（左前≈右后、右前≈左后、前后反相）、走满一个步幅相位闭合、同一距离下快慢速相位比例一致、速度切档（0 = 站 / 慢 / 跑）、慢步四拍四条腿相位两两不同、只有前摆半圈折膝且角度落在 [−kneeAmplitude, 0]；蹄角抵消腿+膝旋转；点头 2 拍/步幅；马身起伏 2 拍/步幅、只向下沉、静止为 0、随速度缩放；速度平滑器单调收敛/4τ 收净/急刹不抖腿；马身俯仰随速度低头、半步幅处等于 −0.06、慢速更小；鬃毛比脖子晚到峰值、幅度受限、随速度缩放；尾梢比根段晚到峰值、`tailDroop` 逐点等于 `−bodyPitch × 1.5` 且低头时向上；耳朵窄脉冲（脉宽中点满幅、一个周期内活动占比 <15%、周期严格重复）、两只不同时抽、站住也抽 | 25 |
| `Tests/AudioFadeTests.swift` | 淡变曲线：两端到 0/1、单调、中点 0.5、四分之一处低于线性（smoothstep 才听得出渐入渐出）、越界进度夹紧不出负音量 | 2 |
| `Tests/AudioManagerTests.swift` | 淡入从静音起播、跑到一半不对、跑完到目标音量；`fadeOutAndStop` 在淡出完成前**不停后端**、完成后才 stop 并清 `currentTrack`；滑杆 `setVolume` 取消淡变后不再被改写；同时覆盖原有播放 / 暂停 / 同步 / 包内音乐 | 12 |
| `Tests/PrincessAnimatorTests.swift` | 独立动作 USDZ 的 `file:` 令牌：`file:xxx` 解析成资源名、`file:`/空串/裸名各自返回 nil、`preloadExternalClips` 能把 idle+walk 都解析出动画、把动作资源 `playAnimation` 到**模型实体**上请求被接受、空令牌等价回静止姿态（不用动画名断言，理由同下） | 4 |
| `Tests/PrincessAssetTests.swift` | 真装载包内 `PrincessAnastasia.usdz`：①有动画（**不按名字断言**——RealityKit 实测只给 `global scene animation` / `default subtree animation` 这类通用名，且 iOS 17 SDK 的 `AnimationResource` 没有 `duration` 可读），改为 `playAnimation` 建出 controller 且 `availableAnimations` 非空 ②包围盒高度 1.3–2.0 m（0.06 缩放是否真的变成米制真人比例）③包内动作文件 `PrincessAnastasiaIdle/Walk.usdz` 的 `availableAnimations` 非空（**这条是回归门禁**：动作文件一旦丢掉“被骨架形变的占位蒙皮网格”，RealityKit 就静默读不到动画，见 §8 的实测表）。模拟器可跑，但**不能当作真机验收** | 4 |
| `Tests/CarriageEntranceTests.swift` | P3 入场状态机：顺序走完 6 阶段、掉帧大 delta 不吞阶段、阶段时长与时间轴一致、重复 start 拒绝、演出中 abort、abort 幂等、reset 仅终态可用、禁止跳到 arrived、history 时间戳、与 `SceneStateMachine` 的 `.entering → .idle` 联动契约 | 11 |
| `Tests/PhotoCaptureTests.swift` | 合影流程：没画面不写相册只提示、快照返回 nil 也提示、成功后写入并 toast「已保存到相册」、失败原因进 toast、新 toast 顶掉旧计时器 | 5 |
| `Tests/OnboardingTipsTests.swift` | 首次引导：以前没看过才显示、markSeen 后不再弹、reset 后可重看、三条步骤与已实现手势一一对应 | 2 |

设计约束：可测逻辑（状态机、手势仲裁、动画账本、音频、清单）一律走协议/闭包注入，不 import RealityKit 的重逻辑不进单测；`RealityKitPrincessAnimator` 通过 `entity` 注入让 `PrincessController` 能用空 `Entity` 测变换。

**边界（必须如实写）**：模拟器上 `ARWorldTrackingConfiguration.isSupported == false`，所以 `startSession()` 在 CI 里走的是"拒绝启动并报错"分支，这验证的是**兜底逻辑**，不是 AR 跟踪本身。真机 AR 只能按第 5 节人工清单执行。



## 8. GitHub Actions 上的真实构建与测试（CI）

Windows 没有 Xcode，所以 iOS 侧的编译与 XCTest 全部在 GitHub Actions 的 macOS runner 上执行，而不是"本机跑不了所以不验证"。

- `.github/workflows/ios-build.yml`：`brew install xcodegen` → `xcodegen generate` → 动态解析可用 simulator 的 UDID（写进 `steps.sim.outputs.udid`）→ `xcodebuild build` → `xcodebuild test`。
- 判定方式：日志里必须出现 `BUILD SUCCEEDED` 与 `TEST SUCCEEDED`，两步分别 `grep -q`，缺一个就算失败——不靠退出码单独兜底。
- 日志以 artifact `princessar-xcode-logs`（`xcodebuild-build.log`、`xcodebuild-test.log`）上传；本地取日志：`gh run download <run-id> -n princessar-xcode-logs -D ci-logs`（`ci-logs/` 已 gitignore，取之前先删旧目录）。
- `.github/workflows/validate.yml`：Linux + Python 3.12，跑 `validate_assets.py` 与 `pytest tests/python`。

**最新一轮单测结果（run 50771451430，提交 `196dae5`）**：`BUILD SUCCEEDED` + `TEST SUCCEEDED`，`Executed 137 tests, with 1 test skipped and 0 failures`。被 skip 的是 `ARSessionControllerTests.testPauseBroadcastsEventWhenRunning`（原因写明：requires real device with AR capabilities）。

**CI 的覆盖边界（必须如实写）**：

1. 模拟器没有 AR 追踪能力，AR 相关断言验证的是兜底分支，不是真机行为。
2. `assets/intermediate/` 被 gitignore，所以依赖 `assets/intermediate/reports/*.json` 的 pytest 用例在 CI 的干净 clone 里会 skip；CI 的 Python 覆盖只等价于 schema / parser / licence 这类用例，**不等于本机 45 passed 的覆盖面**。
3. CI 绿 ≠ 真机可交付；第 5 节的人工清单一条都没被替代。


### 8.0 在 CI 里真的把 App 跑起来并截图（simctl）

单测只能证明"值算对了"，证明不了"界面画出来了"。所以 `ios-build.yml` 在 test 之后加了三步，把构建产物装进模拟器真跑一遍：

1. `Launch in simulator and capture screenshots`：`simctl boot` + `bootstatus -b` → `status_bar override --time 9:41 --batteryState charged --wifiBars 3`（把状态栏钉死，画面才可比较）→ `simctl install` → `simctl launch com.princessar.app` → 3 s 截 `01-launch.png` → 再 5 s 截 `02-settled.png` → `terminate` 后冷启动 → 6 s 截 `03-relaunch.png`。
2. `Verify the screenshots are real frames`：拿到的 PNG 必须满足"尺寸像手机 + 唯一颜色数够多 + 存在亮点像素"，全黑/纯色直接判失败。
3. `Upload screenshots`：artifact `princessar-screenshots`（三张 1080×2400，各约 660 KB）。

**实测结论（run 50799133228，提交 `15fcd5a`，整条流水线 15m39s 全绿）**：App 在模拟器里**能装、能启动、不白屏不崩**。三帧画面上是引导浮层「公主 AR 怎么玩 / 点地面放置公主」+ 底部 HUD 四键（重置/音乐/合影/舞蹈）+ 一句 toast「AR 出了点问题」，中间弹出 `AR 暂时不可用：AR unavailable: unsupportedDevice` 与「知道了 / 重试」。也就是说，模拟器没有 ARKit 时走的是**兜底分支并把原因显示给用户**，这条路径第一次有了画面证据。
校验步骤自己的输出：三张 `1206×2622`、`unique=4760`、`brightest=255`，`screenshots look like real frames`。

**必须说清的两点**：

- 截图里 AR 相机流是黑的，这**是正常的**（模拟器没有摄像头）。因此"用平均亮度/方差判断是不是平图"是错误判据，会把真实画面误杀；现行判据只保留三条硬事实：尺寸像手机、唯一颜色数 ≥ 40、存在亮点像素（亮度 ≥ 80）。另外 runner 的 Homebrew Python 是 PEP 668 externally-managed，`pip install` 会被拒，所以校验脚本跑在一次性 venv 里。
- 三张图**字节完全相同**（同一个 SHA-256）。原因是兜底 UI 本身是静态的、状态栏又被钉成 9:41，3 s / 8 s / 冷启动三次截到的就是同一帧。这说明"截图流水线能跑、画面对"，但**证明不了交互态**——所以下面加了 XCUITest。
- 这条流水线只能证明"兜底 UI 能显示"，**不能**当作 AR 验收：平面检测、0.6 比例、漂移、手势、入场观感、音频、相册写入仍全部只有模拟器/断言证据，真机清单第 5 节一条都没被替代。

### 8.0.1 XCUITest：真的点一下再截图（run 50807253191 绿，8m31s）

`ios/PrincessAR/UITests/OnboardingScreenshotTests.swift`（target `PrincessAR-UITests`，`bundle.ui-testing`）：

1. `app.launch()` → 截 `ui-01-launch`（弹窗还在）。
2. 找到 label 含「知道了」的按钮并 `tap()`（找不到时把当时所有按钮 label 打出来，区分"没弹窗"和"没找到"）。
3. 找到含「开始」的按钮并点掉，等 2 s 让动画收敛 → 截 `ui-02-after-dismiss`；断言此刻按钮数 ≥ 3（"能交互"不能是空话）。
4. 点「重置」→ 截 `ui-03-after-reset`；最后断言 `app.state == .runningForeground`（点完没崩）。

CI 侧：`xcodebuild test -only-testing:PrincessAR-UITests -resultBundlePath ui.xcresult`，再用
`xcrun xcresulttool export attachments --path ui.xcresult --output-path screenshots-ui` 把附件导成 PNG，
并按 attachment 名字重命名（`manifest.json` 里的 `suggestedHumanReadableName`）。

**实测（run 50807253191，提交 `9c840cd`）**：整条流水线 8m31s 全绿，`distinct frames = 4 / 6`。

| 图 | 尺寸 | unique | sha 前缀 | 画面上是什么 |
| --- | --- | --- | --- | --- |
| `screenshots/01..03` | 1206×2622 | 4760 | `3525729fc70e`（三张同一帧） | 启动即兜底：引导浮层 + `AR 暂时不可用 / unsupportedDevice` |
| `screenshots-ui/ui-01-launch.png` | 1206×2622 | 4754 | `746f8f22ad26` | 同上（XCUITest 视角，状态栏略不同） |
| `screenshots-ui/ui-02-after-dismiss.png` | 1206×2622 | 1555 | `f9102a5eec73` | **弹窗与引导都点掉了**：只剩黑 AR 画布 + toast「AR 出了点问题」+ HUD 四键（重置/音乐/合影/舞蹈） |
| `screenshots-ui/ui-03-after-reset.png` | 1206×2622 | 1592 | `9f0c527929af` | **点过「重置」之后**：toast 变成「点击地面放置公主」，说明状态机真的回退到放置态 |

这张表的意义：unique 从 4760 掉到 1555，是"浮层真的消失了"的量化证据；三张 UI 帧 sha 全不同，
证明是三个不同状态，而不是同一帧拷三份。

**新加的判据**：整批截图里出现过的 sha 必须 ≥ 2 种，否则直接判失败——"截了三次全是同一帧"不算验证。

**仍然不能证明**：点掉弹窗之后进的是黑画布（模拟器没有相机），所以"AR 视图里公主有没有出现"
依旧完全没有证据；真机清单第 5 节一条都没被替代。

**踩过的坑**：`-only-testing:PrincessAR-UITests` 报
`Tests in the target "PrincessAR-UITests" can't be run because it isn't a member of the specified test plan or scheme`
——UI test target 必须写进 scheme 的 test action；同时单测那一步要显式
`-only-testing:PrincessAR-Tests`，否则会顺带把 UI 测试也跑一遍。

### 8.0.2 预览舞台 + AI 对话的端到端证据（run 50978932230 全绿）

这一轮加了三块测试，各自钉一个**之前只能靠肉眼猜**的结论：

| 测试 | 钉住的事实 |
| --- | --- |
| `PreviewModelLoadTests`（单测） | 预览低模能在主线程之外 200 ms 级解码完（实测 203 ms），包围盒 `1.54×0.98×0.55`；"模拟器太慢所以不显示"这个假设被数据否掉 |
| `PreviewStageLayoutTests`（单测） | 地台尺寸、公主落位、相机朝向这些常量不会被随手改掉 |
| `PersonaServiceTests`（单测，7+2 条） | 脚本后端确定性；`ResilientPersonaService` 在主后端抛错时降级、连错两次后不再白等 |
| `PreviewStageUITests`（XCUITest） | 判据改读探针：`stageDiag` 必须出现 `idle@` **且**出现 `scene:in`，即"她真的在场景图里 + 状态机真的到待机"；用 `statusBanner` 文案判会被 `Rectangular Selection` 这种系统文案带偏 |
| `ChatUITests`（XCUITest） | 打开对话面板 → 点快捷话术 → 断言公主气泡里出现「安娜丝塔夏」→ 再问一句断言出现「跳舞」，两轮都截图 |

**实测结果（run 50978932230，提交 `d4817e9`，全绿）**：

| 图 | 内容 |
| --- | --- |
| `ui-09-preview-stage.png` / `ui-11-preview-princess.png` | 公主站在地台上，探针 `lod:begin@2ms → lod:ok@2038ms → clips:ok@2392ms → scene:in@2394ms → idle@2395ms` |
| `ui-12-ai-chat-asking.png` | 用户气泡「你是谁？」已上屏（发出后 2 s 的中间帧） |
| `ui-12-ai-chat.png` | 公主回「我是安娜丝塔夏，冰原上的公主。你把我叫醒了，这里就是我的舞台。」，后端标签「脚本（设备端模型不可用）」 |
| `ui-13-ai-chat-second-turn.png` | 第二轮「给我跳支舞」→ 公主回「想看我跳舞？按下面那颗「跳舞」，我转一圈给你看。」，证明是多轮而不是回放 |

**诚实边界**：模拟器上 Apple 设备端模型**生成必失败**（`ModelManagerError 1026`，模型资产不随模拟器下发），
所以"AI 人物交互"在模拟器上的证据是"链路通 + 降级说实话"，**不是**"设备端大模型真的在生成"。
真机（iOS 26 + 已下载模型）这一栏仍是 0 证据。

### 8.0.3 语音控制（run 51009607860 全绿）

| 测试 | 钉住的事实 |
| --- | --- |
| `VoiceIntentParserTests`（单测，10 条） | "跳支舞"/"别跳了"/"马车"/"重来"/"合影"/"音乐"/"后退"/"前进"/"你是谁？"→ chat/"今天天气不错"→ unrecognised；**"别跳了"必须优先于"跳"** |
| 同上（单测，3 条 VM 侧） | `handleVoiceTranscript` 走的是与按钮同一套动作；未知短语给出"听见了但不像指令"；`FailingListener` 抛错时 `isListening == false` 且 `voiceStatus` 非空 |
| `PreviewStageUITests.testVoiceButtonExplainsItselfOnASimulator`（XCUITest） | HUD 上存在「语音」按钮；点下去后 25 s 内**必须**出现 `voiceStatus` 或 `voiceTranscript`（在听 → 听到：…；开不起来 → 一句原因），不许静默 |

**诚实边界**：模拟器 `AVAudioEngine` 的输入节点采样率为 0，语音链路在 CI 里走的是"抛 `noAudioInput` 并提示"的分支。
所以 CI 只能证明**解析层正确 + 按钮不会装死**；`SFSpeechRecognizer` 真的听到中文并让她起舞，只有真机（麦克风 + 语音权限）能验。
真机这一栏仍是 0 证据，第 5 节人工清单需要加一条"语音说『跳支舞』→ 她真的开始跳"。



让 idle/walk 这类“独立动作文件”（模型与动画分离，PROJECT_SPEC §4.2）在 RealityKit 里真的可播，踩了四遍坑。结论按顺序记，避免重试：

| 尝试 | 文件内容 | `availableAnimations` | 原因 |
| --- | --- | --- | --- |
| 删掉全部网格 | 骨架 + `SkelAnimation` | 空 | Blender 没有“被骨架形变的网格”时不写 `UsdSkelRoot` |
| pxr 手工把骨架父 prim 改型为 `SkelRoot` 后重打包（`tools/usd_export/add_skelroot.py`） | 同上 + `SkelRoot` | 空 | 有 SkelRoot 但没有蒙皮图元，骨架不实例化 |
| 保留一个网格但 `export_meshes=False` | 有 `SkelRoot`、有 `Skeleton`、**0 个 Mesh** | 空 | 同样没有蒙皮图元 |
| 4 顶点占位网格 `PrincessAR_ClipStub`，真绑到 `センター`（`export_usd.py --animation-only`） | `SkelRoot` + `Skeleton` + 1 个 4 顶点蒙皮 Mesh + 1 条动画 | **1 条** | ✅ 可用 |

**门禁**：`tests` 里的 `testExternalClipFilesCarryAnimations` 就是这个回归线——动作文件一旦丢掉“被骨架形变的占位蒙皮网格”，它会立刻红，而不是等到真机上才发现“点了按钮没反应”。

**同时确认不可行**：Blender 5.3 `wm.usd_export` 只有 `export_animation` 布尔，没有 `export_animation_mode` 之类枚举；把多条动作堆 NLA 轨道导出后 `UsdSkel.Animation` 计数恒为 1——一个物体只导出一条动画。

**仍然不可在模拟器验证**：772 根关节是否按名字真的对齐（模型只暴露 6 个节点）。`validate_usd.py --joints-from` 在离线侧逐个比对关节路径，但“画面不炸”这件事只有真机能定论。

### 8.2 可运行产物（模拟器 .app）

`ios-build` 用 `-derivedDataPath build` 构建，因此产物路径可预期：

```
build/Build/Products/Debug-iphonesimulator/PrincessAR.app
```

CI 用 `ditto -c -k --sequesterRsrc --keepParent` 打成 `PrincessAR-simulator.zip`，作为 artifact `princessar-simulator-app` 上传（当前 13.9 MB）。

这**不是**签名的 .ipa：模拟器包只能在 macOS 的 Simulator 里跑（`xcrun simctl install/launch`，或直接拖进 Simulator）。装真机需要开发者签名，只能在有 Xcode 的机器上完成。

### 8.0.4 换装的端到端证据（run 51071750267 全绿）

| 测试 | 钉住的事实 |
| --- | --- |
| `CostumeThemeTests`（单测，6 组） | 36 个子集名按最长前缀认部位（`体饰`≠皮肤、`髮饰`≠头发）；三套各自颜色种类 ≥ 8；暖炉红多蓝少、冰原蓝多红少；**冰原逐槽等于原调色表**（加换装没有偷偷改默认外观）；`next` 三值回绕；没有模型时 toast 说明原因 |
| `PreviewStageUITests.testCostumeSwitchRepaintsThePrincess`（XCUITest） | 等探针 `idle@` + `scene:in` 后点「换装」→ 必须出现 toast「换装：月光」→ 前后两张截图（`ui-15`/`ui-16`）画面确实不同 |

**实测**：`ui-15-costume-ice.png`（冰蓝）→ 点击 → `ui-16-costume-moonlight.png`（紫银），
同一机位同一姿态，胸衣/裙片/披风/发饰的颜色整体位移，`paint:1model/1simple/36slots/0pbr` 不变（仍是 36 槽）。

**三套齐全（run 51084719682，提交 `f161a92`，全绿）**：同一次 UI 测试里连点两次换装，
`ui-15`（冰原）→ `ui-16`（月光）→ `ui-17`（暖炉：红金胸衣与裙片、金色冰冠、淡金发）。
同时把语音打通：说「换件衣服」/「换套衣服」走的就是 `cycleCostume()`，与按钮同一条路径，
单测断言连说两句能把冰原推到暖炉。
