# PrincessAR — AI 自动化开发任务书

> 本文件是项目的需求基线（single source of truth）。来源：用户在 2026-12-20 提供的 ChatGPT 分享对话
> <https://chatgpt.com/share/6b27aad1-5d00-83ee-8995-ee764476a8ae> 中"给我一个方案，我直接让AI来做"那一轮的完整任务书，
> 已整理为仓库内可版本管理的文本。**任何与本文件冲突的实现，以本文件为准；任何无法满足的条目必须写进
> `docs/reference_alignment.md` 的缺口表，不允许默默跳过。**

## 1. 项目定位

项目名称：PrincessAR

项目类型：iOS 原生 AR 二次元公主互动应用。

核心目标：使用 iPhone 摄像头和 ARKit，将二次元 3D 公主放置到现实空间，实现马车入场、公主下车、360° 观察、舞蹈互动等功能。

开发原则：

1. 优先使用免费、可合法使用的现成 3D 模型和动画。
2. 优先使用开源工具，不重复开发已有能力。
3. 采用 iOS 原生技术，不引入 Unity、Unreal 等大型游戏引擎。
4. Windows 作为主要开发环境。
5. macOS 作为独立构建和签名环境。
6. 所有资源转换必须自动化、可重复执行。
7. 每个阶段必须通过测试和验收，禁止只生成代码而不验证。
8. 不能用预渲染视频代替真正的 AR 3D 互动。

## 2. 技术栈

### iOS

- Swift
- SwiftUI
- ARKit
- RealityKit
- AVFoundation
- XCTest

### 3D 资源

- Blender 4.2+
- MMD Tools
- Python
- PMX
- VMD
- FBX
- USD
- USDZ

### 工程和自动化

- Git
- GitHub Actions
- macOS Runner
- Python 自动化脚本
- Markdown 技术文档

## 3. 项目目录

```text
PrincessAR/
├── ios/
│   └── PrincessAR/
│       ├── App/
│       ├── Core/
│       │   ├── AR/
│       │   ├── Animation/
│       │   ├── Audio/
│       │   └── Scene/
│       ├── Features/
│       │   ├── Princess/
│       │   ├── Carriage/
│       │   └── Dance/
│       ├── UI/
│       ├── Resources/
│       └── Tests/
│
├── assets/
│   ├── source/
│   │   ├── princess/
│   │   ├── horse/
│   │   ├── carriage/
│   │   ├── motions/
│   │   └── audio/
│   ├── blender/
│   ├── intermediate/
│   ├── export/
│   └── licenses/
│
├── tools/
│   ├── setup/
│   ├── asset_discovery/
│   ├── mmd_import/
│   ├── motion_conversion/
│   ├── usd_export/
│   └── validation/
│
├── scripts/
│   ├── setup_windows.ps1
│   ├── validate_assets.py
│   ├── convert_assets.py
│   └── build_ios.sh
│
├── docs/
│   ├── architecture.md
│   ├── requirements.md
│   ├── asset_spec.md
│   ├── conversion_guide.md
│   ├── testing.md
│   ├── deployment.md
│   └── progress.md
│
├── .github/
│   └── workflows/
│       ├── validate.yml
│       └── ios-build.yml
│
├── .gitignore
├── README.md
└── AGENTS.md
```

## 4. 核心功能需求

### 4.1 AR 场景

使用 ARKit World Tracking。

要求：

- 打开 App 自动进入摄像头 AR 场景。
- 检测水平平面。
- 显示平面识别提示。
- 点击地面放置公主。
- 公主固定在现实空间中。
- 支持重新放置。
- 支持场景重置。
- 支持 AR 会话异常恢复。
- 支持相机权限和设备能力检测。

禁止将 3D 公主固定在屏幕坐标上代替真实 AR 定位。

### 4.2 公主模型

要求：

- 加载本地 USDZ 模型。
- 支持完整骨骼。
- 支持 Idle 待机动作。
- 支持 Walk 行走动作。
- 支持 Dance 舞蹈动作。
- 支持模型旋转。
- 支持模型缩放。
- 支持模型位置调整。
- 支持动画切换。
- 动画结束后自动恢复待机状态。

模型资源和动画资源必须分离管理。

### 4.3 手势

实现：

- 单指水平拖动：公主绕自身 Y 轴旋转。
- 双指缩放：调整公主大小。
- 单指放置：选择 AR 平面上的位置。
- 重置按钮：恢复初始状态。

手势之间不能发生冲突。

### 4.4 舞蹈

实现：

- 舞蹈列表。
- 舞蹈播放。
- 舞蹈暂停。
- 舞蹈恢复。
- 舞蹈停止。
- 舞蹈结束后返回 Idle。
- 舞蹈音乐同步。
- 多个舞蹈动作可以动态扩展。

动画播放采用统一 AnimationManager 管理。

### 4.5 马车入场

第二阶段实现：

- 两匹马拉动马车。
- 马匹奔跑。
- 车轮旋转。
- 马车沿路径由远及近移动。
- 马车平滑减速。
- 马车停止。
- 车门打开。
- 公主走下马车。
- 公主到达指定位置。
- 马车和马匹进入待机状态。

入场流程采用状态机管理。

### 4.6 UI

采用简洁、优雅的二次元童话风格。

主要界面：

- AR 主场景。
- 放置公主提示。
- 跳舞按钮。
- 舞蹈选择。
- 音乐控制。
- 场景重置。
- 模型加载状态。
- AR 错误提示。

UI 不得遮挡公主主体。

### 4.7 非 AR 兜底预览

在没有 ARKit（模拟器、无 LiDAR 的旧机型、相机权限被拒）时，不得只留一块黑板加一句错误提示，
必须提供同样能看到公主的预览舞台：

- 使用 `ARView(cameraMode: .nonAR)`，自建透视相机、地台、背幕、主光/补光/轮廓光。
- 舞台几何与取景参数集中在一处声明（位置、朝向、地台尺寸、灯光强度）。
- 必须在不支持 AR 的设备上给出"这是预览、不是 AR"的明确标识。
- 预览舞台与真机 AR 共用同一套模型装载、落位与动作状态机，避免两条链路行为分叉。

### 4.8 语音控制

- 识别语言中文（`zh-CN`），设备支持时优先端侧识别（不联网）。
- 口令至少覆盖：跳舞、停止跳舞、马车入场、重置、合影、音乐开关、前进/后退、换装、闲聊。
- 命令解析与识别分离：解析器是纯函数，可单测；识别器只负责产出文本。
- 无法识别时必须说明原因（无麦克风 / 无权限 / 识别器不可用），不得静默。
- 真机验收要求：断网状态下常用口令仍可用（端侧识别）。

### 4.9 AI 人物交互

- 对话入口常驻；后端按可用性降级：设备端模型 → 脚本应答。
- 降级时必须如实标注当前后端，不得把脚本回复伪装成模型回复。
- 回复长度与口吻符合"公主陪聊"设定，不输出与角色无关的技术内容。

### 4.10 换装与舞台视觉

- 提供至少三套配色主题（冰原 / 月光 / 暖炉），按材质子集语义分配部位颜色。
- 部位识别使用最长前缀匹配，避免"体饰"被认成皮肤、"髮饰"被认成头发。
- 主题同时影响角色与舞台（背景、地台、轮廓光），不接受"只换角色不换环境"。
- 预览模型的姿势必须烘进网格（不依赖骨骼），否则删骨架后模型会退回 T 字平举。

### 4.11 内购与商店

- App 本体免费，共四个商品：一次买断、服饰扩展包、月订阅、年订阅（中国大陆档位 ¥198）。
- 商品 ID 统一使用 `com.princessar.app.` 新前缀。
- 价格与可用性只能来自 App Store；查不到商品时界面必须显示"价格待确认/商品未创建"，
  不得显示加载中转圈，也不得把占位价当作真实售价。
- 五种购买结果（成功 / 取消 / 待确认 / 失败 / 校验未通过）都要有明确文案；取消必须写"没有扣费"。
- 需要"恢复购买"入口。
- 当前版本不得对已有内容做付费墙：三套配色与全部动作保持免费。

## 5. 3D 资源自动化处理

这是独立子系统，必须优先实现。

### 5.1 资源获取

自动搜索以下资源：

- 免费 PMX 公主模型。
- 免费 VMD 舞蹈动作。
- 免费马匹模型。
- 免费马车模型。
- 免费音效和音乐。

优先搜索：Aplaybox、BowlRoll、Sketchfab、VRoid Hub、Mixamo、Freesound。

注意：

- 禁止未经授权自动下载、破解、绕过登录或绕过访问限制。
- 每个素材必须生成资源记录：

```json
{
  "name": "PrincessModel",
  "type": "character",
  "source_url": "",
  "author": "",
  "license": "",
  "commercial_use": false,
  "modification_allowed": false,
  "redistribution_allowed": false,
  "download_status": "pending"
}
```

- 授权不明确的素材不得进入正式发布资源。

### 5.2 PMX 转换

实现 Blender 自动化脚本：

1. 启动 Blender。
2. 加载 MMD Tools。
3. 导入 PMX。
4. 检查模型骨骼。
5. 检查贴图。
6. 检查材质。
7. 检查模型比例。
8. 保存 BLEND 工程。
9. 输出转换报告。

### 5.3 VMD 转换

实现：

1. 导入 VMD。
2. 检查动作骨骼名称。
3. 检查骨骼匹配率。
4. 烘焙动画到 Blender 骨骼。
5. 转换为 USD 动画。
6. 检查动画时长。
7. 检查动画帧数。
8. 检查骨骼动画数据。
9. 输出转换报告。

不得假定 VMD 与 USD 骨骼动画完全兼容。

必须处理：骨骼映射、坐标系、动作比例、帧率、四元数旋转、根骨骼位移、动画曲线、动作烘焙。

### 5.4 USD/USDZ 验证

导出后必须检查：

- USD 文件可正常解析。
- 模型几何数据完整。
- 骨骼数据存在。
- 动画数据存在。
- 材质和贴图路径有效。
- 文件可以在苹果 USD 工具链中正常加载。

不能仅通过文件扩展名判断转换成功。

RealityKit 真机播放测试作为最终验收标准。

## 6. 代码架构

采用 MVVM + Controller + Manager。

核心模块：

- **ARSessionController**：`startSession()` / `pauseSession()` / `resetSession()` / `handleSessionError()`
- **ARSceneManager**：`createScene()` / `addAnchor()` / `removeAnchor()` / `resetScene()`
- **ARPlacementManager**：`detectPlane()` / `raycast()` / `placePrincess()` / `removePrincess()`
- **ARGestureController**：`handleRotation()` / `handleScale()` / `handlePlacement()`
- **PrincessController**：`loadModel()` / `unloadModel()` / `playIdle()` / `playWalk()` / `playDance()` / `stopDance()` / `rotate()` / `scale()`
- **AnimationManager**：`loadAnimation()` / `playAnimation()` / `stopAnimation()` / `transitionAnimation()` / `getAvailableAnimations()`
- **AudioManager**：`playMusic()` / `pauseMusic()` / `resumeMusic()` / `stopMusic()` / `synchronizeAudio()`
- **SceneStateMachine**：`loading` / `detecting` / `ready` / `placed` / `idle` / `dancing` / `entering` / `error`

所有状态切换必须可追踪，避免多个动画同时操作同一套骨骼。

## 7. 开发阶段和任务分解

### P0：环境检查

AI 首先检查：Windows 版本、Python 版本、Blender 版本、MMD Tools 是否可用、Git、VS Code、GitHub 仓库、是否具备 macOS 构建环境。

生成环境检查报告。不能因为缺少 Mac 就停止所有开发工作。

### P1：资源转换工具

交付：PMX 自动导入脚本、VMD 自动导入脚本、骨骼检查脚本、USD 导出脚本、资源验证脚本、转换报告。

验收：至少成功转换一个完整 PMX 模型，并完成一个 VMD 动画的烘焙和导出验证。

### P2：iOS AR MVP

实现：SwiftUI 主界面、ARKit 会话、水平平面检测、公主模型放置、360° 旋转、双指缩放、Idle 动画、Dance 动画、音乐播放、场景重置。

验收：在真实 iPhone 上可以放置和互动操作公主。

### P3：马车入场

实现：马匹和马车资源导入、马匹奔跑、车轮旋转、马车运动、马车停车、车门打开、公主下车、入场状态机。

验收：完整播放一次马车入场过程，动画之间没有明显断裂。

### P4：产品完善

多舞蹈选择、多音乐选择、粒子特效、动画切换、资源加载优化、AR 场景恢复、异常处理、性能优化。

### P5：发布准备

自动构建、签名配置、TestFlight、App Store 资源准备、隐私说明、素材授权清单、发布文档。

## 8. 自动化测试

必须包含：

- **Python 测试**：PMX 文件解析、VMD 文件解析、模型资源完整性、贴图路径检查、骨骼映射、动画帧数、USD 文件解析、资源授权信息检查。
- **iOS 测试**：AR 场景初始化、模型加载、动画资源加载、状态切换、手势控制、音乐播放控制、场景重置。
- **真机测试**：AR 平面检测、模型实际比例、模型定位稳定性、旋转效果、缩放效果、舞蹈效果、运行流畅度、长时间运行稳定性。

不能把无法在 Windows 或模拟器中验证的功能标记为已通过。

## 9. AI Agent 工作规范

1. 先检查环境，再安装工具。
2. 先设计架构，再生成代码。
3. 先完成 P0，再执行 P1。
4. 每个阶段必须有明确交付物。
5. 每个模块必须有对应测试。
6. 每次修改必须保持项目可以构建。
7. 不允许生成不存在的第三方 API。
8. 不允许虚构素材下载成功。
9. 不允许虚构版权授权。
10. 不允许把预渲染视频当成 AR 实现。
11. 不允许将未验证的 USDZ 标记为可用。
12. 不允许将模拟器结果标记为真机验收结果。
13. 所有依赖必须记录版本。
14. 所有资源必须记录来源。
15. 所有阶段结果必须更新 `docs/progress.md`。

遇到外部环境阻塞时：记录阻塞原因、给出可执行的替代方案、继续执行不依赖该环境的任务、不得伪造成功结果。

## 10. 交付标准

每个阶段必须输出：完整源代码、目录结构、安装和运行说明、自动化脚本、测试报告、已知问题、下一阶段任务清单。

最终交付：可运行的 iOS 工程、可复用的公主 USD 资源、多个可播放舞蹈动画、马车和马匹资源、完整 AR 入场场景、自动化资源转换工具、自动化测试、CI 构建流程、完整技术文档。

## 11. 当前立即执行的任务

不要直接开始实现全部功能。第一轮只执行 P0 和 P1 的准备工作：

1. 检查当前 Windows 环境。
2. 检查 Blender 和 Python。
3. 检查 MMD Tools。
4. 创建 PrincessAR 工程目录。
5. 创建 AGENTS.md。
6. 创建资源转换工具框架。
7. 搜索并整理可合法使用的免费公主 PMX 模型。
8. 搜索并整理可合法使用的免费 VMD 舞蹈动作。
9. 建立素材授权清单。
10. 选定一个公主模型和一个舞蹈动作作为测试样本。
11. 完成 PMX 导入和 VMD 动作烘焙的可行性验证。
12. 生成 P0/P1 阶段验收报告。

第一轮结束后，等待用户确认素材选择和转换结果，再进入 iOS AR MVP 开发。

**最终目标：不是生成一个看起来像 AR 的演示，而是交付真正可以在 iPhone 现实空间中运行的 3D 公主互动应用。**
