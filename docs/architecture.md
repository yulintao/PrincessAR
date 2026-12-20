# 架构设计

> 状态：P1 已完成时的设计基线。iOS 侧代码自 P2 开始落地，本文先固定职责边界，避免后续边写边改。

## 1. 分层

```
┌───────────────────────────── 表现层 ─────────────────────────────┐
│ SwiftUI Views (UI/)  ·  ARView 容器  ·  HUD 不遮挡公主主体         │
└───────────────▲──────────────────────────────────────────────────┘
                │ @Published state / intent
┌───────────────┴──── 应用层（MVVM + Controller）───────────────────┐
│ PrincessARViewModel  ·  ARSessionController  ·  ARGestureController│
└───────────────▲──────────────────────────────────────────────────┘
                │ domain events
┌───────────────┴──── 领域服务层（Manager）─────────────────────────┐
│ ARSceneManager · ARPlacementManager · PrincessController           │
│ AnimationManager · AudioManager · CarriageCueController(P3)        │
└───────────────▲──────────────────────────────────────────────────┘
                │
┌───────────────┴──── 基础设施层 ───────────────────────────────────┐
│ SceneStateMachine · AssetBundleLoader · 资源(USDZ/音频) · 日志/度量 │
└───────────────────────────────────────────────────────────────────┘
```

约束：**只有 `SceneStateMachine` 拥有"场景处于什么状态"的判断权**；其他模块只上报事件，不自行切状态，避免两套动画同时驱动同一骨骼。

## 2. 模块职责与接口契约

| 模块 | 职责 | 关键接口 | 不做什么 |
| --- | --- | --- | --- |
| `ARSessionController` | 会话生命周期、相机授权、设备能力、错误恢复 | `startSession() / pauseSession() / resumeSession() / resetSession() / handleSessionError(_:)` | 不碰模型、不碰 UI |
| `ARSceneManager` | 建场景、加/删锚点、重置 | `createScene() / addAnchor(_:) / removeAnchor(_:) / resetScene()` | 不做射线检测 |
| `ARPlacementManager` | 平面检测提示、射线检测、放置/移除公主 | `detectPlane() / raycast(from:) / placePrincess(at:) / removePrincess()` | 不驱动动画 |
| `ARGestureController` | 手势仲裁（旋转/缩放/放置互斥） | `handleRotation(_:) / handleScale(_:) / handlePlacement(_:)` | 不直接改模型 transform，转给 `PrincessController` |
| `PrincessController` | 模型装载/卸载、动作切换、旋转/缩放/位移 | `loadModel() / unloadModel() / playIdle() / playWalk() / playDance(_:) / stopDance() / rotate(by:) / scale(to:)` | 不做音频、不做状态决策 |
| `AnimationManager` | 动作资源装载、播放、停止、过渡、可用列表 | `loadAnimation(_:) / playAnimation(_:) / stopAnimation() / transitionAnimation(to:) / getAvailableAnimations()` | 不持有 UI 状态 |
| `AudioManager` | 音乐播放/暂停/恢复/停止与动画时间轴同步 | `playMusic(_:) / pauseMusic() / resumeMusic() / stopMusic() / synchronizeAudio(with:)` | 不切场景状态 |
| `SceneStateMachine` | 状态迁移唯一入口 | 状态：`loading/detecting/ready/placed/idle/dancing/entering/error`；`transition(to:reason:)` | 不执行 I/O |

### 状态机（P2 必须实现的最小集）

```
loading ──▶ detecting ──▶ ready ──▶ placed ──▶ idle ⇄ dancing
                        │              │
                        └──▶ error ◀───┘        entering(P3) ──▶ idle
```

每次迁移写一条日志（`from / to / reason / timestamp`），便于复盘"动画打架"。

## 3. 资源与动画的组织

- 公主模型与动作**物理分离**：`Princess.usdz`（网格 + 蒙皮 + 骨骼）、`<Dance>.usdz`（只含动画）、音频单独放。
- 动作以 RealityKit `AnimationResource` 装载，命名规则 `<组>/<动作名>`，例如 `dance/helltaker_like`、`locomotion/idle`。
- 动画结束回调（`AnimationEvents.End` / `notification`）→ 交给状态机决定是否回 `idle`，**不在动画模块里自己递归播放**。
- 手势与动画的互斥由状态机裁定：`dancing` 状态下只允许旋转/缩放，禁止重新放置。

## 4. 马车入场（P3 预留）

`CarriageCueController` + 独立子状态机：
`approach(远→近, 匀速→减速) → halt → doorOpen → princessDismount → princessWalk(to:) → carriageIdle`。
马车整体用一个锚点（避免不同锚点漂移导致"马和车分家"），马匹奔跑/车轮旋转用独立 animation clip 叠加在子节点上。

## 5. 与资源工具链的接缝

`tools/` 产生的 USDZ 是 iOS 侧唯一素材来源，通过 `assets/manifest.json` 关联授权信息：

```
tools/convert_assets.py → assets/export/*.usdz → (手工/脚本) 拷入 ios/PrincessAR/Resources/
assets/manifest.json    → 发布前 --for-release 门禁检查
```

iOS 工程不直接引用 `assets/source/` 的原始 PMX/VMD：App 包只装 USDZ + 音频。

## 6. 度量与可观测性

- `ARSceneManager` 记录平面检测耗时、放置成功率、提帧率（`ARSession.currentFrameDuration`）。
- 长时运行（≥10 分钟）必须记录内存与掉帧，作为 P4 性能基线。
- 任何"看起来能跑"的结论都必须有报告或日志支撑（见 AGENTS.md 第 3 节）。
