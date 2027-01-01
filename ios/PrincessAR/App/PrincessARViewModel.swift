//
//  PrincessARViewModel.swift
//  PrincessAR
//
//  MVVM 的应用层：把 UI 意图翻译成对 Manager 的调用，并把状态同步给视图。
//  所有状态迁移都走 SceneStateMachine，视图只读 @Published 结果。
//

import ARKit
import AVFoundation
import Combine
import Foundation
import RealityKit
import SwiftUI
import UIKit

@MainActor
public final class PrincessARViewModel: ObservableObject {

    @Published public private(set) var state: SceneState = .loading
    @Published public private(set) var statusMessage: String = "正在加载资源…"
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var isPrincessLoaded = false
    @Published public private(set) var detectedPlanes = 0
    @Published public var selectedDanceID: String?
    @Published public private(set) var isMusicEnabled = false
    /// 0…1，UI 滑杆直接读写；写入时同步给音频后端。
    @Published public var musicVolume: Float = 1.0 {
        didSet { audioManager.setVolume(musicVolume) }
    }
    /// 马车入场当前阶段（§4.5）。
    @Published public private(set) var entrancePhase: EntrancePhase = .waiting
    /// HUD 上短暂出现的一句话（"已保存到相册"等）。
    @Published public private(set) var toast: String?
    @Published public private(set) var isSavingPhoto = false
    /// 这台设备跑不了 AR（模拟器、无 ARKit 机型）时，改走非 AR 预览舞台。
    @Published public private(set) var isPreviewMode = false
    /// 预览舞台的装载探针：每一步都带时间戳，直接显示在界面上。
    /// CI 里"舞台空着"的时候，这一行就是唯一能告诉我们卡在第几步的证据
    /// （截图看不出线程状态，日志也拿不到 App 的 stdout）。
    @Published public private(set) var stageDiag: String = ""

    // MARK: - AI 人物交互（§4.7）

    /// 和公主的对话记录。用户说的话、公主回的话都在这里，界面只读。
    @Published public private(set) var chat: [ChatMessage] = []
    /// 公主正在“想”——按钮据此禁用，避免连点出一堆回复。
    @Published public private(set) var isResponding = false
    /// 这一轮回复到底是谁生成的（设备端模型 / 脚本）。界面上如实显示，不冒充 AI。
    @Published public private(set) var aiBackendLabel: String = PersonaRouter.lastResolutionNote

    // MARK: - 语音控制（§4.8）

    /// 正在听。麦克风真的开起来了才是 true——不是"点了按钮"就算。
    @Published public private(set) var isListening = false
    /// 最近一次听到的话。让用户知道是"没听见"还是"听见了但没听懂"。
    @Published public private(set) var voiceTranscript = ""
    /// 语音链路自己的状态（权限、模拟器没麦克风等），失败就说清楚。
    @Published public private(set) var voiceStatus: String = ""

    /// 可替换：真机用系统语音识别，测试里塞假实现。
    lazy var voiceListener: VoiceCommandListening = SpeechVoiceCommandListener()

    // MARK: - 换装（§4.9）

    /// 当前配色。三套都不换模型，只换材质颜色，所以"换装"是瞬时的。
    @Published public private(set) var costumeTheme: CostumeTheme = .iceRealm

    /// 轮流切换冰原 / 月光 / 暖炉。还没放下公主时说清楚为什么没反应。
    public func cycleCostume() {
        costumeTheme = costumeTheme.next
        guard let entity = princess.entity else {
            toast = "还没把公主放到舞台上，先点一下地面/等她出现"
            return
        }
        PreviewStageBuilder.costumeLook(entity, theme: costumeTheme, layout: accessoryLayout)
        if let arView { PreviewStageBuilder.stageLook(arView, theme: costumeTheme) }
        toast = "换装：\(costumeTheme.displayName)"
    }

    // MARK: - 配饰（§4.10）

    /// 披风 / 毛领 / 冰冠 / 头饰的取舍。四档：全开 → 无披风 → 无披风·无毛领 → 素装。
    /// 和配色是两个维度：三套配色 × 四档配饰 = 十二种搭配。
    @Published public private(set) var accessoryLayout: AccessoryLayout = .all

    public func cycleAccessories() {
        accessoryLayout = accessoryLayout.next
        guard let entity = princess.entity else {
            toast = "还没把公主放到舞台上，先点一下地面/等她出现"
            return
        }
        PreviewStageBuilder.costumeLook(entity, theme: costumeTheme, layout: accessoryLayout)
        toast = "配饰：\(accessoryLayout.title)"
    }

    // MARK: - 镜头（全身 / 特写）

    /// 全身机位看身段，特写机位看脸。眼睛到底改没改好，只有特写帧判得出来。
    @Published public private(set) var cameraShot: CameraShot = .fullBody

    public func cycleCameraShot() {
        cameraShot = cameraShot.next
        // 景别同步给机位执行器：切到特写后，用户再点「运镜」要从特写这一档起算。
        cameraRig?.setFraming(cameraShot == .closeUp ? .closeUp : .full)
        toast = "镜头：\(cameraShot.displayName)"
    }

    // MARK: - 运镜（推 / 拉 / 摇 / 移 / 升降 / 甩）

    /// 机位执行器。第一次用镜头时才建：真机 AR 的相机归 ARKit 管，不参与这里。
    private var cameraRigStore: CameraRig?
    var cameraRig: CameraRig? {
        guard let arView else { return nil }
        if let cameraRigStore { return cameraRigStore }
        let rig = CameraRig(arView: arView)
        cameraRigStore = rig
        return rig
    }

    /// 上一段运镜的名字，给 HUD 的胶囊按钮当标签。
    @Published public private(set) var cameraMoveName: String = CameraMoveKind.pushIn.displayName
    /// 当前运镜的种类本身（HUD 只存中文名，轮换得靠它定位）。
    private var cameraMoveKind: CameraMoveKind = .pushIn

    /// 播一段运镜。景别与运镜是两件事：景别决定"看多近"，运镜决定"怎么过去"。
    func playCameraMove(_ kind: CameraMoveKind) {
        cameraMoveKind = kind
        cameraMoveName = kind.displayName
        guard let rig = cameraRig else {
            toast = "运镜只在预览舞台上生效"
            return
        }
        let started = rig.play(kind)
        toast = started ? "运镜：\(kind.displayName)" : "\(kind.displayName)：这一档已经到头了"
    }

    /// 场次镜头谱：入场 / 上车 / 驱车 / 跳舞各有一串镜头，由导演层自动走完。
    ///
    /// 为什么不给提示：真机 AR 的相机归 ARKit 管，本来就不该被脚本搬动；
    /// 每次入场都弹一句"运镜不可用"只会变成噪音。预览舞台上则自动成片。
    func playChoreography(_ beat: CameraBeat, focus: SIMD3<Float>? = nil) {
        guard let rig = cameraRig else { return }
        rig.playSequence(CameraChoreography.shots(for: beat, focus: focus))
    }
    // MARK: - 复杂交互：手势短语 / 语境路由 / 关系情绪（§45）

    /// 手势 → 意图 → 情绪 → 行为的调度器。手势后端（MediaPipe / Vision）接好后
    /// 只要把每帧识别结果喂给 `feedHandGesture`，整条链就通了。
    let companion = InteractionCoordinator()
    /// 她此刻的心情描述，可显示在 HUD 上。
    @Published public private(set) var companionMoodLine: String = ""
    /// 手势层当前选中的目标（公主 / 白马 / 马车）。
    @Published private(set) var companionSelection: StageTarget?
    private var companionTimer: Timer?

    /// 进入舞台后开启"她"的自主行为（1 Hz）。她不是待机模型，会自己找事做。
    func startCompanionLoop() {
        wireCompanionIfNeeded()
        guard !usesPreviewStage else { return }
        if companionMoodLine != CompanionMood.line(for: companion.mood) {
            companionMoodLine = CompanionMood.line(for: companion.mood)
        }
        guard companionTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.companionTick() }
        }
        timer.tolerance = 0.2
        companionTimer = timer
    }

    func stopCompanionLoop() {
        companionTimer?.invalidate()
        companionTimer = nil
    }

    private func wireCompanionIfNeeded() {
        companion.onIntent = { [weak self] intent in
            Task { @MainActor [weak self] in self?.applyCompanionIntent(intent) }
        }
        companion.onAct = { [weak self] act, reason, spontaneous in
            Task { @MainActor [weak self] in
                self?.performCompanionAct(act, reason: reason, spontaneous: spontaneous)
            }
        }
    }

    private var companionContext: StageContext {
        StageContext(state: state, aiming: nil, selected: companion.selected, isBoarding: isPrincessBoarded)
    }

    private func companionTick() {
        _ = companion.tick(at: Date().timeIntervalSinceReferenceDate, context: companionContext)
        // 只在真的变了才写 @Published：每秒无脑赋值会让 SwiftUI 每秒重排一次 HUD，
        // UI 测试等不到"应用空闲"，手感也会发涩。
        if companionSelection != companion.selected { companionSelection = companion.selected }
        let line = CompanionMood.line(for: companion.mood)
        if line != companionMoodLine { companionMoodLine = line }
    }

    /// 每帧手部识别结果喂进来（21 点关键点 → 短语 → 意图）。
    func feedHandGesture(_ gesture: HandGesture, value: Float = 0) {
        wireCompanionIfNeeded()
        companion.hand(gesture, at: Date().timeIntervalSinceReferenceDate, value: value, context: companionContext)
        if companionSelection != companion.selected { companionSelection = companion.selected }
        let line = CompanionMood.line(for: companion.mood)
        if line != companionMoodLine { companionMoodLine = line }
    }

    /// 点选舞台上的东西：摸头、打招呼、唤马车、指着她下令，全走同一条语境链路。
    func tapStage(_ target: StageTarget) {
        wireCompanionIfNeeded()
        let now = Date().timeIntervalSinceReferenceDate
        companion.tap(on: target, at: now, context: companionContext)
        if companionSelection != companion.selected { companionSelection = companion.selected }
        let line = CompanionMood.line(for: companion.mood)
        if line != companionMoodLine { companionMoodLine = line }
    }

    /// 把高层意图落到场景上。
    private func applyCompanionIntent(_ intent: StageIntent) {
        switch intent {
        case let .select(target):
            companionSelection = target
            showToast("选中：\(target.displayName)")
        case let .command(target):
            switch target {
            case .carriage:
                if canBoardCarriage {
                    boardCarriage()
                    showToast("她朝马车走去")
                } else {
                    showToast("马车还没停稳，先等它入场")
                }
            case .princess:
                performCompanionAct(.nod, reason: "听见你的指令")
            case .horse:
                showToast("白马打了个响鼻")
            case .ground:
                showToast("她等你在空中指个方向")
            }
        case let .pet(target):
            showToast("你摸了摸\(target.displayName)的头")
        case .greet:
            performCompanionAct(.curtsy, reason: "回你的礼")
        case .summonCarriage:
            performCompanionAct(.beckon, reason: "唤马车过来")
        case let .moveCarriage(dx):
            if canDriveCarriage {
                let metres = max(-0.35, min(0.35, dx * 0.6))
                driveCarriageForward(metres: metres)
            }
        case let .resize(factor):
            princess.scale(to: max(0.6, min(1.6, factor)))
        case .nextCostume, .previousCostume:
            cycleCostume()
        }
    }

    /// 她做了一件事：能播动作就播，播不了也必须让用户看见她的反应。
    private func performCompanionAct(_ act: CharacterAct, reason: String, spontaneous: Bool = false) {
        let line = CompanionMood.line(for: companion.mood)
        if line != companionMoodLine { companionMoodLine = line }

        if spontaneous {
            // 她自己找的事：只在真正站着、没上车、没驱车时做，且不打字幕。
            // 走位/跳舞/入场期间绝不插手，否则会打断刚修好的那段流程。
            guard state == .idle || state == .placed else { return }
            guard !isPrincessWalking, !isCarriageDriving, !isPrincessBoarded else { return }
        }

        if act.clip != nil, princess.entity != nil {
            _ = try? princess.playIdle()
        }
        if act.spin != 0 {
            princess.rotate(by: act.spin * 0.5)
        }
        if !spontaneous {
            showToast("她\(act.displayName) · \(reason)")
        }
    }
    /// 按顺序轮换运镜，一个按钮走完八种镜头语法。
    func cycleCameraMove() {
        let all = CameraMoveKind.allCases
        let index = all.firstIndex(of: cameraMoveKind) ?? 0
        playCameraMove(all[(index + 1) % all.count])
    }
    /// 对话后端：能用 iOS 26 的设备端模型就用，否则退回确定性脚本。
    public lazy var persona: PersonaResponding = PersonaRouter.makeDefault()
    /// 让公主“出声”。设备端 TTS，不联网。
    private let speech = AVSpeechSynthesizer()

    /// ARKit 的世界跟踪在这台设备上到底能不能用。模拟器上恒为 false。
    public static var isARSupported: Bool { ARWorldTrackingConfiguration.isSupported }

    public let dances: [Dance]
    public let stateMachine: SceneStateMachine

    let sessionController: ARSessionController
    let sceneManager: ARSceneManager
    let placementManager: ARPlacementManager
    let animationManager: AnimationManager
    let audioManager: AudioManager
    let princess: PrincessController
    let arbiter = GestureArbiter()
    let entranceMachine: CarriageEntranceStateMachine
    let carriage: CarriageController
    let horseGeometry: HorseGeometry

    private weak var arView: ARView?
    private var activeGesture: GestureIntent?
    /// 预览舞台探针的起点（第一次 stageMark 时打点）。
    private var stageClockStart: Date?
    private var entranceTimer: Timer?
    private var toastTimer: Timer?
    /// 当前的省电档位。热状态、前后台变化都会改它，所有定时器都读它取帧率。
    @Published public private(set) var performance: ARPerformancePolicy = .nominal
    /// 热状态 / 前后台通知的观察者（不持有 self，弱引用）。
    private var performanceObservers: [NSObjectProtocol] = []
    /// 由 ARContainerView 在挂载 ARView 时注入；测试里可以塞一个假的返回图。
    var snapshotProvider: ((@escaping (UIImage?) -> Void) -> Void)?
    /// 写相册的真实实现在真机才可用，测试里换成假 writer。
    var photoSaver: PhotoLibrarySaving = PhotoLibrarySaver()
    private var princessHomePosition: SIMD3<Float> = .zero
    private var isCarriageLoaded = false
    /// 上一帧的行程（米），用来推这一帧的马速。
    private var lastEntranceDistance: Float = 0
    /// 马速的一阶平滑器：到站那一帧瞬时速度会骤降，需要它把腿"收"下来。
    var horseSmoother = HorseSpeedSmoother()

    public init(stateMachine: SceneStateMachine = SceneStateMachine(),
                sessionController: ARSessionController = ARSessionController(),
                sceneManager: ARSceneManager = ARSceneManager(),
                dances: [Dance]? = nil,
                entranceTimeline: EntranceTimeline = EntranceTimeline(),
                carriageGeometry: CarriageGeometry = .blockout,
                horseGeometry: HorseGeometry = .blockout) {
        self.stateMachine = stateMachine
        self.sessionController = sessionController
        self.sceneManager = sceneManager
        self.placementManager = ARPlacementManager(sceneManager: sceneManager)
        self.entranceMachine = CarriageEntranceStateMachine(timeline: entranceTimeline)
        self.carriage = CarriageController(geometry: carriageGeometry)
        self.horseGeometry = horseGeometry

        let resolvedDances = dances ?? ((try? DanceCatalog.bundled().dances) ?? [])
        self.dances = resolvedDances

        // RealityKit 的实际播放延后到实体装载完成后（animator 持有 entity）。
        let animator = RealityKitPrincessAnimator()
        self.animationManager = AnimationManager(
            playHook: { assetName, loops in animator.play(assetName: assetName, loops: loops) },
            stopHook: { assetName in animator.stop(assetName: assetName) }
        )
        self.audioManager = AudioManager.live()
        self.princess = PrincessController(modelName: PrincessAssets.modelName,
                                           animationManager: animationManager,
                                           animator: animator)

        // 状态机的观察者来自任意线程（AR 会话回调），统一跳回主线程再改 @Published。
        stateMachine.addObserver { [weak self] transition in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.state = transition.to
                // 预览舞台上没有"扫地面"这回事，别拿 AR 的文案骗人。
                self.statusMessage = self.isPreviewMode
                    ? Self.previewMessage(for: transition.to)
                    : Self.message(for: transition.to)
                if transition.to == .error {
                    self.errorMessage = transition.reason
                }
            }
        }
        sessionController.addObserver { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch event {
                case let .failed(reason), let .interrupted(reason):
                    self.stateMachine.fail(reason)
                case .recovered:
                    if self.stateMachine.state == .error { self.stateMachine.recover() }
                default:
                    break
                }
            }
        }
        entranceMachine.addObserver { [weak self] transition in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.entrancePhase = transition.to
                self.applyEntranceSideEffects(for: transition.to)
            }
        }
    }

    static func message(for state: SceneState) -> String {        switch state {
        case .loading: return "正在加载公主模型…"
        case .detecting: return "缓慢移动手机，扫描地面"
        case .ready: return "点击地面放置公主"
        case .placed: return "已放置"
        case .idle: return "公主正在待机"
        case .dancing: return "公主正在跳舞"
        case .entering: return "马车正在入场"
        case .error: return "AR 出了点问题"
        }
    }

    /// 预览模式（非 AR）的文案。措辞上必须区分清楚，不能让人以为 AR 跑起来了。
    static func previewMessage(for state: SceneState) -> String {
        switch state {
        case .loading: return "正在加载资源…"
        case .detecting: return "正在把公主立到舞台上…"
        case .ready: return "公主已就位"
        case .placed: return "公主已就位"
        case .idle: return "公主正在待机"
        case .dancing: return "公主正在跳舞"
        case .entering: return "马车正在入场"
        case .error: return "舞台出了点问题"
        }
    }

    // MARK: - 生命周期

    public func attachScene(_ arView: ARView) {
        self.arView = arView
        // 会话必须由控制器那条接管：RealityKit 只画 `arView.session` 的相机流。
        // 之前控制器跑的是自己 new 的 ARSession，ARView 那条从没启动过，
        // 相机授权给了、平面也识别不到——因为管线里根本没有一帧画面。
        if arView.cameraMode == .ar, let arSession = sessionController.arSession {
            arView.session = arSession
        }
        sceneManager.createScene(in: arView)
        // 渲染侧的省电项：HDR 与运动模糊在这个场景里看不出差别，但 HDR 要额外
        // 一遍色调映射、运动模糊要多一次全屏采样；关掉先把 GPU 预算降下来。
        // （MSAA 不在 `ARView.RenderOptions` 里，RealityKit 自己按设备能力选。）
        arView.renderOptions = [.disableHDR, .disableMotionBlur]
        observePerformance(arView)
        // 合影用：把当前画面（含 AR 内容）拍成 UIImage。
        // iOS 17 的 ARView 只有异步快照 `snapshot(saveToHDR:completion:)`，
        // 没有同步版本，所以这里包一层改成回调形式。
        snapshotProvider = { [weak arView] completion in
            guard let arView else {
                completion(nil)
                return
            }
            arView.snapshot(saveToHDR: false) { image in
                completion(image)
            }
        }
    }

    // MARK: - 省电与降档

    /// 订阅热状态和前后台：这两个信号决定了"继续跑 30 fps"还是"该停下来凉一凉"。
    private func observePerformance(_ arView: ARView) {
        performanceObservers.forEach { NotificationCenter.default.removeObserver($0) }
        performanceObservers.removeAll()

        let thermal = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applyPerformance(.forThermalState(ProcessInfo.processInfo.thermalState))
            }
        }
        let resign = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.applyPerformance(.paused) }
        }
        let active = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.applyPerformance(.forThermalState(ProcessInfo.processInfo.thermalState))
            }
        }
        performanceObservers = [thermal, resign, active]
    }

    /// 把档位真正落地：改帧率要重启正在跑的定时器（否则它会一直按旧步长跑），
    /// 停档要暂停相机流（后台继续跑 ARSession 就是纯烧电）。
    public func applyPerformance(_ policy: ARPerformancePolicy) {
        guard policy != performance else { return }
        let wasPaused = performance.prefersPausedSession
        performance = policy

        if policy.prefersPausedSession {
            if !wasPaused { sessionController.pauseSession() }
        } else if wasPaused {
            try? sessionController.resumeSession()
        }
        sessionController.setPlaneDetection(enabled: policy.allowsPlaneDetection)

        // 正在跑的逐帧动效换成新步长；停档就直接收掉。
        if improvTimer != nil {
            let wasDancing = stateMachine.state == .dancing
            stopImprovDance(restore: false)
            if wasDancing, let step = policy.tickStep {
                improvTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.tickImprovDance() }
                }
            }
        }
        if entranceTimer != nil {
            if let step = policy.tickStep {
                startEntranceTimer()
            } else {
                stopEntranceTimer()
            }
        }
        if driveTimer != nil {
            if let step = policy.tickStep {
                startDriveTimer()
            } else {
                stopCarriageDrive()
            }
        }
    }

    // MARK: - 合影

    /// 抓当前 AR 画面并存进相册。失败原因都落到 toast，不让 UI 静默。
    public func capturePhoto() {
        guard let provider = snapshotProvider else {
            showToast("画面还没准备好，稍后再试")
            return
        }
        isSavingPhoto = true
        provider { [weak self] image in
            // 快照回调可能来自渲染线程，统一收回主线程。
            let apply = { [weak self] in
                guard let self else { return }
                guard let image else {
                    self.isSavingPhoto = false
                    self.showToast("画面还没准备好，稍后再试")
                    return
                }
                self.photoSaver.save(image) { [weak self] result in
                    // 真实实现（PhotoLibrarySaver）在后台队列回调，
                    // 假实现在主线程同步回调，两条路都收敛到 finishPhoto。
                    guard let self else { return }
                    if Thread.isMainThread {
                        MainActor.assumeIsolated { self.finishPhoto(result) }
                    } else {
                        Task { @MainActor in self.finishPhoto(result) }
                    }
                }
            }
            if Thread.isMainThread {
                MainActor.assumeIsolated { apply() }
            } else {
                Task { @MainActor in apply() }
            }
        }
    }

    private func finishPhoto(_ result: Result<Void, Error>) {
        isSavingPhoto = false
        switch result {
        case .success:
            showToast("已保存到相册")
        case let .failure(error):
            showToast("保存失败：\(error)")
        }
    }

    /// Toast 只是 HUD 上的一句话，2 秒后自己消失。
    public func showToast(_ text: String) {
        toast = text
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in self?.toast = nil }
        }
    }

    /// 启动：申请相机权限 → 启动 AR 会话 → 装载模型。
    ///
    /// 顺序很重要：以前是先判可用性再启动，而"未授权"这一档直接被判成不可用，
    /// 于是授权弹窗永远不会出现——真机首次启动就是一块黑板加一句"AR 不可用"。
    public func start() async {
        guard stateMachine.state == .loading else { return }
        stateMachine.transition(to: .detecting, reason: "app start")

        do {
            let configuration = try await sessionController.startSessionRequestingCamera()
            _ = configuration
        } catch {
            // 起不来也不能留一块黑板：直接把预览舞台接管过来，把原因写清楚。
            await fallBackToPreview(after: error)
            return
        }

        do {
            let entity = try await princess.loadModel()
            entity.isEnabled = false // 放置前不可见，避免"贴在相机上"的伪 AR 观感
            registerBuiltInClips()
            isPrincessLoaded = true
            stateMachine.transition(to: .ready, reason: "model loaded")
            // 平面识别不出来时也要有出路：给她一个"自动落位"。
            scheduleAutoPlacement()
        } catch {
            stateMachine.fail("模型装载失败：\(error)")
        }
    }

    // MARK: - 马车在不在画面里

    /// 车厢中心在屏幕上的投影（0…1 归一化）。nil = 不在视野内（还在画外、或在相机背后）。
    @Published public private(set) var carriageScreenPoint: CGPoint?
    private var carriageProbeStamp: Date = .distantPast
    private var princessProbeStamp = Date.distantPast

    /// 为什么要有这个探针：`ui-22` 那张"马车正在入场"的截图里根本看不到车，
    /// 测试却只断言"没崩、没弹错误框"，一路绿灯。移到画外、穿到镜头后面都测不出来。
    /// 这里把车厢中心真的投到屏幕上，UI 测试据此断言"车在画面内"，不再靠肉眼。
    func updateCarriageScreenProbe(force: Bool = false) {
        let now = Date()
        if !force, now.timeIntervalSince(carriageProbeStamp) < 0.4 { return }
        carriageProbeStamp = now

        guard let arView, let root = carriage.root, root.isEnabled else {
            carriageScreenPoint = nil
            replaceCarriageToken("carriage:off")
            return
        }
        // 车厢中心：车身中部、离地约 0.8 m（车轮半径 0.34，车身再高一点）。
        let center = root.position(relativeTo: nil) + SIMD3<Float>(0, 0.8, 0)
        let size = arView.bounds.size
        let depth = center.z - arView.cameraTransform.translation.z // 负数 = 镜头前方
        guard size.width > 1, size.height > 1, depth < -0.3,
              let screen = arView.project(center) else {
            carriageScreenPoint = nil
            replaceCarriageToken("carriage:off")
            return
        }
        let normalized = CGPoint(x: screen.x / size.width, y: screen.y / size.height)
        let inside = normalized.x > -0.1 && normalized.x < 1.1
            && normalized.y > -0.1 && normalized.y < 1.1
        carriageScreenPoint = inside ? normalized : nil
        // 屏幕坐标会被运镜带着走：驱车时会切到 .drive 镜头谱，同一个世界位置
        // 在切换前后投到屏幕上的 x 完全不同（实测 0.70 → 0.45）。所以"车有没有
        // 真的往前走"只能看世界坐标，屏幕坐标只能用来判断"在不在画幅里"。
        let worldX = center.x - princessHomePosition.x
        replaceCarriageToken(String(format: "carriage@%.2f,%.2f", normalized.x, normalized.y),
                             worldX: worldX)
    }

    /// 公主的屏幕探针：UI 测试靠它断言"她确实朝马车走了、站上去了"。
    func updatePrincessScreenProbe(force: Bool = false) {
        let now = Date()
        if !force, now.timeIntervalSince(princessProbeStamp) < 0.4 { return }
        princessProbeStamp = now
        guard let arView, let entity = princess.entity, entity.isEnabled,
              arView.bounds.width > 1, arView.bounds.height > 1 else {
            replacePrincessToken("princess:off")
            return
        }
        let head = entity.position(relativeTo: nil) + SIMD3<Float>(0, 1.0, 0)
        let depth = head.z - arView.cameraTransform.translation.z
        guard depth < -0.3, let screen = arView.project(head) else {
            replacePrincessToken("princess:off")
            return
        }
        let size = arView.bounds.size
        let nx = screen.x / size.width
        let ny = screen.y / size.height
        replacePrincessToken(String(format: "princess@%.2f,%.2f", nx, ny))
    }

    private func replacePrincessToken(_ token: String) {
        var parts = stageDiag.components(separatedBy: " → ")
        parts.removeAll { $0.hasPrefix("princess@") || $0 == "princess:off" }
        parts.append(token)
        stageDiag = parts.joined(separator: " → ")
    }
    /// 探针 token 每帧刷新，但不能让 stageDiag 无限增长：同名前缀的旧 token 先剔掉。
    private func replaceCarriageToken(_ token: String, worldX: Float? = nil) {
        var parts = stageDiag.components(separatedBy: " → ")
        // 前缀用 "carriage" 而不是 "carriage@"：世界坐标 token 也要一起清掉，
        // 否则每帧追加一条，stageDiag 会长到把界面顶飞。
        parts.removeAll { $0.hasPrefix("carriage") || $0 == "carriage:off" }
        parts.append(token)
        if let worldX {
            parts.append(String(format: "carriageWorld@%.2f", worldX))
        }
        stageDiag = parts.joined(separator: " → ")
    }

    // MARK: - 自动落位
    /// 平面迟迟识别不出来时不能让人对着空房间干等：6 秒还没点屏幕，
    /// 就按相机朝向估算一个正前方落点，先让她出现；之后点地面仍可重摆。
    private var autoPlaceTask: Task<Void, Never>?

    func scheduleAutoPlacement(after seconds: Double = 6.0) {
        autoPlaceTask?.cancel()
        guard !usesPreviewStage else { return }
        autoPlaceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.autoPlaceIfStillWaiting()
        }
    }

    @MainActor
    func autoPlaceIfStillWaiting() async {
        guard stateMachine.state == .ready,
              !usesPreviewStage,
              let arView,
              let frame = arView.session.currentFrame,
              let entity = princess.entity else { return }
        let world = ARPlacementManager.estimatedGroundPoint(cameraTransform: frame.camera.transform)
        do {
            entity.isEnabled = true
            try placementManager.placePrincess(entity, at: world, in: arView)
            stateMachine.transition(to: .placed, reason: "auto placed")
            _ = try? princess.playIdle()
            stateMachine.transition(to: .idle, reason: "idle started")
            statusMessage = "已按相机朝向落位 · 点地面可重摆"
        } catch {
            stateMachine.fail("自动落位失败：\(error)")
        }
    }

    // MARK: - AR 兜底
    /// 预览兜底的原因。界面据此换文案：是"设备不支持"，还是"相机没开"。
    @Published public private(set) var previewReason: String = ""

    /// 该用哪块画布。设备不支持 AR、或者 AR 起不来（多为相机权限）都走预览舞台。
    public var usesPreviewStage: Bool { isPreviewMode || !Self.isARSupported }

    /// AR 起不来时的兜底：切到预览舞台，并把原因说成人话。
    /// 绝不允许"停在一个黑 ARView 上报错"——那就是用户装到 iPhone 上看到的东西。
    func fallBackToPreview(after error: Error) async {
        if case let ARSessionController.SessionError.notAvailable(availability) = error {
            switch availability {
            case .cameraDenied, .cameraRestricted, .cameraNotDetermined:
                previewReason = "相机权限未开启"
            case .unsupportedDevice:
                previewReason = "此设备不支持 AR"
            case .available:
                previewReason = "AR 会话未能启动"
            }
        } else {
            previewReason = "AR 会话未能启动"
        }
        errorMessage = nil            // 不弹「AR 暂时不可用」这种死胡同弹窗
        isPreviewMode = true
        statusMessage = "\(previewReason) · 已切到预览舞台"
    }

    /// 预览舞台的启动路径：不碰 ARSession，直接把公主立到台上。
    ///
    /// 和 `start()` 的区别只有"不启动 AR 会话、不做射线放置"，
    /// 装载、动作注册、状态机迁移全部复用，避免出现两套互不相干的逻辑。
    /// - Parameter force: AR 已经起不来（没相机权限、会话报错）时为 true：
    ///   这时 `isARSupported` 仍是 true，不 force 的话预览根本不会启动，屏幕继续黑。
    public func startPreviewStage(force: Bool = false) async {
        // isPreviewMode 已经为 true 说明是 AR 失败后的兜底，这时 isARSupported 仍是 true。
        guard force || isPreviewMode || !Self.isARSupported else { return }
        isPreviewMode = true
        // 允许从 detecting / error 接进来：AR 失败时状态机就停在那两档，
        // 只认 loading 等于把兜底路径自己锁死。
        guard [SceneState.loading, .detecting, .error].contains(stateMachine.state) else { return }
        stageClockStart = Date()
        stageDiag = ""
        if stateMachine.state != .detecting {
            stateMachine.transition(to: .detecting, reason: "preview stage")
        }

        // 解码放在它自己的任务里，本体每秒检查一次。
        // 这样"到底等了几秒"是可见的（stageDiag），而不是一个看不见的 await 黑洞。
        stageMark("lod:begin")
        let box = StageLoadBox()
        let loadTask: Task<Entity?, Never> = Task { @MainActor in
            do {
                let loaded = try await self.princess.loadModelAsync(named: PrincessAssets.previewModelName)
                box.entity = loaded
                box.finished = true
                return loaded
            } catch {
                box.failure = error
                box.finished = true
                return nil
            }
        }

        var seconds = 0
        while !box.finished && seconds < 150 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            seconds += 1
            if seconds % 5 == 0 { stageMark("lod:waiting\(seconds)s") }
        }

        if let entity = box.entity {
            stageMark("lod:ok")
            registerBuiltInClips()
            stageMark("clips:ok")
            do {
                try placePrincessOnStage(entity)
                isPrincessLoaded = true
                // 状态机的回调是异步派发的，预览模式下再显式写一次文案，
                // 免得截图里"人已经站好了，横幅还写着正在立台"。
                statusMessage = Self.previewMessage(for: stateMachine.state)
                // 探针必须带上真实状态：之前这里无条件写 "idle"，
                // 状态机其实停在 detecting，截图里却是一排绿灯，把"按钮全灰"的 bug 藏了好几轮。
                stageMark("idle@\(stateMachine.state)")
            } catch {
                stageMark("place:fail")
                stateMachine.fail("舞台落位失败：\(error)")
            }
            return
        }

        if box.finished {
            stageMark("lod:fail")
            let reason = box.failure.map { String(describing: $0) } ?? "unknown"
            stateMachine.fail("模型装载失败：\(reason)")
            return
        }

        // 150 s 还没回来：如实报错，但解码任务不掐——它要是后来回来了，也把人立上台。
        stageMark("lod:timeout150s")
        stateMachine.fail("低模解码超过 150 s（模拟器 Metal）")
        Task { @MainActor in
            if let entity = await loadTask.value {
                self.isPrincessLoaded = true
                self.stageMark("late:lod:ok")
                self.registerBuiltInClips()
                try? self.placePrincessOnStage(entity)
            }
        }
    }

    /// 装载探针：记录"第几步、起点后多少毫秒"。
    private func stageMark(_ step: String) {
        if stageClockStart == nil { stageClockStart = Date() }
        let ms = Int(Date().timeIntervalSince(stageClockStart ?? Date()) * 1000)
        stageDiag = stageDiag.isEmpty ? "\(step)@\(ms)ms" : stageDiag + " → \(step)@\(ms)ms"
    }

    /// 预览舞台上的落位：用 `PreviewStageLayout.princessPosition` 这个确定的坐标，
    /// 不伪造 ARRaycastResult（射线结果必须来自真实平面）。
    private func placePrincessOnStage(_ entity: Entity) throws {
        guard let arView else { throw ARPlacementManager.PlacementError.entityMissing }
        entity.isEnabled = true
        try placementManager.placePrincess(entity, at: PreviewStageLayout.princessPosition, in: arView)
        // 低模没有贴图，材质引用是断的——RealityKit 会整块不画。按子集套配色表：
        // 深蓝打底 / 冰蓝外裙 / 金饰 / 银发 / 冰晶冠，而不是整身一团白。
        PreviewStageBuilder.costumeLook(entity, theme: costumeTheme, layout: accessoryLayout)
        PreviewStageBuilder.stageLook(arView, theme: costumeTheme)
        // 直接把“她到底在不在场景里”记进探针：`scene == nil` 说明被挂到了已移除的锚点上，
        // 那种情况下截图永远等不到人，光看状态机是看不出来的。
        stageMark(entity.scene == nil ? "scene:orphan" : "scene:in")
        // 迁移被拒时必须报错：静默失败会让 UI 停在"正在立台"，而所有按钮都灰着，
        // 用户只会觉得"点了没反应"。这里把拒绝原因带进探针并抛出去。
        guard stateMachine.transition(to: .placed, reason: "preview placement") else {
            stageMark("place:refused:\(stateMachine.state)")
            throw PreviewStageError.transitionRefused(from: stateMachine.state, to: .placed)
        }
        _ = try? princess.playIdle()
        // 动作挂上之后再核对一次材质：播放动作会替换子实体，早查会漏。
        stageMark(PreviewStageBuilder.materialAudit(entity))
        guard stateMachine.transition(to: .idle, reason: "idle started") else {
            stageMark("idle:refused:\(stateMachine.state)")
            throw PreviewStageError.transitionRefused(from: stateMachine.state, to: .idle)
        }
    }

    private func registerBuiltInClips() {        // 内建动作走独立的动作 USDZ（模型与动画分离，PROJECT_SPEC §4.2）：
        // idle 是 2 s 的呼吸循环，walk 是 1 s 的步态循环，都由
        // tools/motion_conversion/make_procedural_motions.py 生成。
        animationManager.register(AnimationClip(name: "idle",
                                                assetName: "file:\(PrincessAssets.idleClip)",
                                                loops: true,
                                                duration: PrincessAssets.idleDuration))
        animationManager.register(AnimationClip(name: "walk",
                                                assetName: "file:\(PrincessAssets.walkClip)",
                                                loops: true,
                                                duration: PrincessAssets.walkDuration))
        for dance in dances {
            animationManager.register(AnimationClip(name: dance.id,
                                                    assetName: dance.motionName,
                                                    loops: dance.loops,
                                                    duration: dance.duration))
        }
        selectedDanceID = dances.first?.id

        // 预装载动作文件：第一次切 idle 就在 AR 画面里 Entity.load 会掉帧。
        let missing = princess.preloadExternalClips()
        if !missing.isEmpty {
            statusMessage = "动作资源缺失：\(missing.joined(separator: ", "))"
        }
    }

    /// 发一句话给公主，等她回答。
    ///
    /// 注意顺序：先把自己的话进列表，再等后端——这样 UI 上“我说了、她还在想”
    /// 是可见的，而不是点完按钮一片死寂。
    public func sendChat(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isResponding else { return }

        isResponding = true
        chat.append(ChatMessage(speaker: .user, text: text))

        do {
            let reply = try await persona.reply(to: text, history: chat)
            chat.append(ChatMessage(speaker: .princess, text: reply, backend: persona.backendLabel))
            aiBackendLabel = persona.backendLabel
            speak(reply)
            // 说话时别僵成雕像：待机动作在跑，她才像个活人。
            if stateMachine.state == .idle { _ = try? princess.playIdle() }
        } catch {
            // 不要把原始错误糊到用户脸上：她只是"这次没开口"。
            chat.append(ChatMessage(speaker: .princess,
                                    text: "……（她这次没能开口，稍后再试试）",
                                    backend: "错误：\(error.localizedDescription)"))
        }

        isResponding = false
    }

    /// 设备端 TTS 朗读。失败就安静地失败——声音不是这条功能的前提。
    public func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.48
        utterance.pitchMultiplier = 1.12
        speech.speak(utterance)
    }

    public func stopSpeaking() {
        speech.stopSpeaking(at: .immediate)
    }

    // MARK: - 语音控制

    /// 按住/点一下说话。第一次会申请权限；失败原因直接写进 `voiceStatus`。
    public func startVoiceControl() {
        guard !isListening else {
            stopVoiceControl()
            return
        }
        voiceStatus = "正在请求麦克风与语音识别权限…"
        Task { @MainActor in
            let granted = await SpeechVoiceCommandListener.requestPermission()
            guard granted else {
                voiceStatus = "没有麦克风或语音识别权限，语音控制不可用"
                return
            }
            self.beginListening()
        }
    }

    @MainActor
    func beginListening() {
        do {
            try voiceListener.start(
                onTranscript: { [weak self] text in self?.handleVoiceTranscript(text) },
                onFailure: { [weak self] reason in
                    self?.voiceStatus = reason
                    self?.isListening = false
                })
            isListening = true
            voiceStatus = "在听：可以说「跳支舞」「后退」「来马车」"
        } catch {
            isListening = false
            voiceStatus = error.localizedDescription
        }
    }

    public func stopVoiceControl() {
        voiceListener.stop()
        isListening = false
        voiceStatus = "已停止收听"
    }

    /// 识别到一句话：先显示出来，再解析成动作，最后真的执行。
    public func handleVoiceTranscript(_ raw: String) {
        voiceTranscript = raw
        apply(VoiceIntentParser.parse(raw), raw: raw)
    }

    /// 语音意图 → 真实动作。和按钮走同一套方法，不另开一条路径。
    public func apply(_ intent: VoiceIntent, raw: String = "") {
        switch intent {
        case .dance:
            guard stateMachine.state == .idle else {
                voiceStatus = "现在不在待机（\(stateMachine.state)），先跳不了"
                return
            }
            toggleDance()
            voiceStatus = "听懂了：跳舞"
        case .stopDance:
            stopDance()
            voiceStatus = "听懂了：收舞"
        case .entrance:
            guard canStartEntrance else {
                voiceStatus = "马车现在进不来（\(stateMachine.state)）"
                return
            }
            startEntrance()
            voiceStatus = "听懂了：马车入场"
        case .reset:
            resetScene()
            voiceStatus = "听懂了：重置"
        case .photo:
            capturePhoto()
            voiceStatus = "听懂了：合影"
        case .toggleMusic:
            toggleMusic()
            voiceStatus = "听懂了：音乐\(isMusicEnabled ? "开" : "关")"
        case .stepBack:
            nudgePrincess(by: -0.25)
            voiceStatus = "听懂了：后退"
        case .stepForward:
            nudgePrincess(by: 0.25)
            voiceStatus = "听懂了：向前"
        case let .chat(text):
            voiceStatus = "听懂了：聊天"
            Task { await sendChat(text) }
        case .changeCostume:
            cycleCostume()
            voiceStatus = "听懂了：换装 \(costumeTheme.displayName)"
        case .unrecognised:
            voiceStatus = raw.isEmpty ? "没听到声音" : "听见了「\(raw)」，但不像指令"
        }
        acknowledge(intent)
    }

    /// 语音下完指令后她说一句短话。只用嘴确认，不改变动作本身；
    /// 真实动作已经在上面那套方法里执行过了，这里纯粹是"她听见你了"的反馈。
    /// 聊天和没听懂不在这里啰嗦：聊天由 `sendChat` 自己出声，没听懂由状态条解释。
    private func acknowledge(_ intent: VoiceIntent) {
        let line: String?
        switch intent {
        case .dance: line = "好，我转一圈。"
        case .stopDance: line = "好，我停下。"
        case .entrance: line = "马车这就来。"
        case .reset: line = "重新开始吧。"
        case .photo: line = "笑一个，拍好了。"
        case .toggleMusic: line = isMusicEnabled ? "音乐起。" : "音乐先关掉。"
        case .stepBack: line = "我退后一点。"
        case .stepForward: line = "我再靠近些。"
        case .changeCostume: line = "换上「\(costumeTheme.displayName)」这套。"
        case .chat, .unrecognised: line = nil
        }
        guard let line else { return }
        // 动作本身可能因为状态不对没执行（上面已写原因），只在真的执行了才出声。
        guard voiceStatus.hasPrefix("听懂了") else { return }
        speak(line)
    }

    /// 让公主在朝向方向前后挪一点。语音"退后/往前"用，不破坏缩放与旋转。
    public func nudgePrincess(by meters: Float) {
        guard let entity = princess.entity else { return }
        var position = entity.position
        position.z += meters
        entity.position = position
    }

    public func pause() {
        sessionController.pauseSession()
        audioManager.pauseMusic()
        stopSpeaking()
        stopVoiceControl()
    }

    public func resume() {
        if stateMachine.state == .error { stateMachine.recover() }
        try? sessionController.resumeSession()
    }

    // MARK: - 交互

    /// 点击 → 先看有没有点到她/马车/马，再走"放置"。
    /// 之前点模型任何部位都没反应（用户真机反馈第 5 条），因为这里只处理"往地面上放"。
    public func handleTap(at point: CGPoint) {
        if reactToHitEntity(at: point) { return }
        let decision = arbiter.decide(.placement, in: stateMachine.state)
        guard decision.accepted, let arView else { return }
        guard let result = placementManager.raycast(from: point, in: arView) else {
            statusMessage = "没能识别到地面，请对着平面再点一次"
            return
        }
        do {
            try placePrincessEntity(at: result, in: arView)
        } catch {
            stateMachine.fail("放置失败：\(error)")
        }
    }

    /// 命中她 / 马车 / 马就做一次反应，返回 true 表示这一下点击已被消费。
    func reactToHitEntity(at point: CGPoint) -> Bool {
        guard let arView, let hit = arView.entity(at: point) else { return false }
        if let carriageRoot = carriage.root, Self.isDescendant(hit, of: carriageRoot) {
            // 点在马身上 = 摸马（低头 + 抖耳）；点在车厢上 = 摸车（灯笼亮）。
            // 分开反应，才不至于"点什么都是同一句话"。
            if let horseBody = carriageRoot.findEntity(named: CarriageNode.horseBody.rawValue),
               Self.isDescendant(hit, of: horseBody) {
                horseNuzzle()
            } else {
                showToast("马车：马打了个响鼻，灯笼亮了一瞬")
                statusMessage = "你摸了摸马车"
            }
            return true
        }
        if let princessEntity = princess.entity, Self.isDescendant(hit, of: princessEntity) {
            princessReaction()
            return true
        }
        return false
    }

    /// 摸马：只在她和马都停稳时做，免得跟入场/驱车的补间抢同一根 Transform。
    func horseNuzzle() {
        guard entrancePhase == .princessArrived, !isCarriageDriving else { return }
        let parked = CarriageMotion.pose(phase: .princessArrived, progress: 1,
                                         geometry: carriage.geometry)
        carriage.pokeHorse(basePose: parked)
        statusMessage = "马儿低头蹭了蹭，耳朵抖了一下"
        showToast("马：咴——")
    }

    private func princessReaction() {
        guard let entity = princess.entity else { return }
        let base = entity.position
        var lifted = entity.transform
        lifted.translation = base + SIMD3<Float>(0, 0.05, 0)
        entity.transform = lifted
        statusMessage = "她对视了一眼，轻轻点头"
        showToast("公主：你叫我了？")
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, let entity = self.princess.entity else { return }
            var back = entity.transform
            back.translation = base
            entity.transform = back
        }
    }

    static func isDescendant(_ entity: Entity, of ancestor: Entity) -> Bool {
        var cursor: Entity? = entity
        while let current = cursor {
            if current === ancestor { return true }
            cursor = current.parent
        }
        return false
    }

    func placePrincessEntity(at result: ARRaycastResult, in arView: ARView) throws {
        guard let entity = princess.entity else { throw ARPlacementManager.PlacementError.entityMissing }
        autoPlaceTask?.cancel() // 用户自己点了就不需要自动落位了
        entity.isEnabled = true
        try placementManager.placePrincess(entity, at: result, in: arView)
        // 已经落地了，就不必再持续找平面：平面检测是 ARKit 里一直在烧 CPU 的一项，
        // 落地之后再开着它，纯粹是给机身加温。
        sessionController.stopPlaneDetection()
        stateMachine.transition(to: .placed, reason: "placed by tap")
        _ = try? princess.playIdle()
        stateMachine.transition(to: .idle, reason: "idle started")
    }

    public func handleRotation(deltaRadians: CGFloat) {
        guard arbiter.decide(.rotation, in: stateMachine.state,
                             isAnotherGestureActive: activeGesture == .scale).accepted else { return }
        princess.rotate(by: arbiter.clampedRotationDelta(deltaRadians).floatValue)
    }

    public func handleScale(multiplier: CGFloat) {
        guard arbiter.decide(.scale, in: stateMachine.state,
                             isAnotherGestureActive: activeGesture == .rotation).accepted else { return }
        let factor = arbiter.clampedScale(CGFloat(princess.currentScaleFactor) * multiplier)
        princess.scale(to: factor.floatValue)
    }

    public func beginGesture(_ intent: GestureIntent) {
        activeGesture = intent
    }

    public func endGesture() {
        activeGesture = nil
    }

    // MARK: - 舞蹈

    public func toggleDance() {
        switch stateMachine.state {
        case .idle:
            guard let dance = dances.first(where: { $0.id == selectedDanceID }) else { return }
            // 镜头：环绕看裙摆 → 升到中景换视角 → 推成近景收在表情上。
            playChoreography(.dance)
            // 先试选中的那支舞，再试 catalogue 里其它舞，全都不行就走"即兴摆动"。
            // **绝不能 fail**：真机上模型包里没有舞蹈 clip，fail 会立刻弹出"AR 暂时不可用"，
            // 看起来就是"一点跳舞就崩"。这是用户真机反馈的第一条。
            if let clip = playAnyDance(preferring: dance.id) {
                stateMachine.transition(to: .dancing, reason: "dance \(clip)")
                if let music = dance.musicName, isMusicEnabled {
                    try? audioManager.playMusic(named: music, volume: musicVolume)
                }
                return
            }
            startImprovDance()
        case .dancing:
            stopDance()
        default:
            break
        }
    }

    /// 依次尝试：选中的舞 → 其它舞。返回实际播上的 clip 名。
    private func playAnyDance(preferring id: String) -> String? {
        let ordered = [id] + dances.map(\.id).filter { $0 != id }
        for candidate in ordered {
            if (try? princess.playDance(candidate)) != nil { return candidate }
        }
        return nil
    }

    // MARK: - 即兴摆动（没有舞蹈 clip 时的兜底）

    private var improvTimer: Timer?
    private var improvOrigin = SIMD3<Float>.zero
    private var improvStart = Date()

    /// 真机上模型包里没有舞蹈动画，也不能让人点"跳舞"什么反应都没有。
    /// 用实体变换做一段可见的律动：绕身体轴左右摆 ±12°、上下起伏 6 cm、6 秒收。
    func startImprovDance() {
        guard let entity = princess.entity else { return }
        stopImprovDance(restore: false)
        improvOrigin = entity.position
        improvStart = Date()
        stateMachine.transition(to: .dancing, reason: "improv dance")
        statusMessage = "舞蹈动画未打进包 · 即兴律动中"
        showToast("舞蹈动画还没随包，先来一段即兴的")
        if isMusicEnabled {
            try? audioManager.playMusic(named: PrincessAssets.danceMusic, volume: musicVolume)
        }
        // 帧率跟着档位走：机器一热就从 30 fps 掉到 24 / 15 / 12，
        // 这段律动本来就慢，降帧肉眼看不出，但少了一大半逐帧写入。
        let step = performance.tickStep ?? (1.0 / 30)
        improvTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tickImprovDance() }
        }
    }

    private func tickImprovDance() {
        guard let entity = princess.entity else { stopImprovDance(); return }
        let t = Float(Date().timeIntervalSince(improvStart))
        if t > 6 { stopImprovDance(); return }
        let sway = sin(t * 2.2) * 0.21          // ±12°
        let bob = abs(sin(t * 3.1)) * 0.06      // 0…6 cm
        var transform = entity.transform
        transform.rotation = simd_quatf(angle: sway, axis: [0, 1, 0])
        transform.translation = improvOrigin + SIMD3<Float>(0, bob, 0)
        entity.transform = transform
    }

    /// 收舞：位置、朝向都回到律动前的状态（不 restore 时留给 stopDance 自己复位）。
    func stopImprovDance(restore: Bool = true) {
        improvTimer?.invalidate()
        improvTimer = nil
        guard restore, let entity = princess.entity else { return }
        var transform = entity.transform
        transform.translation = improvOrigin
        transform.rotation = simd_quatf(angle: 0, axis: [0, 1, 0])
        entity.transform = transform
    }

    public func stopDance() {
        stopImprovDance()
        princess.stopDance()
        // 收舞用淡出：舞蹈结束本来就该"渐弱"，直接 stop 会啪一声断。
        audioManager.fadeOutAndStop()
        stateMachine.transition(to: .idle, reason: "dance stopped")
        _ = try? princess.playIdle()
    }

    public func toggleMusic() {
        isMusicEnabled.toggle()
        if !isMusicEnabled {
            audioManager.fadeOutAndStop()
            return
        }
        // 重新开启时，如果正在跳舞就把伴奏接回来，否则只是个不响的开关。
        if stateMachine.state == .dancing,
           let dance = dances.first(where: { $0.id == selectedDanceID }),
           let music = dance.musicName {
            try? audioManager.playMusic(named: music, volume: musicVolume)
        }
    }

    // MARK: - 马车入场（§4.5）

    /// 只有公主已经放置好、并且入场没在跑的时候才能触发。
    public var canStartEntrance: Bool {
        stateMachine.state == .idle && !entranceMachine.isRunning
    }

    /// 启动入场：装载马车 → 状态机进入 .entering → 起 30 Hz 驱动。
    /// 资源缺失时明确报错并回落到 .idle，而不是"点了没反应"。
    public func startEntrance() {
        guard canStartEntrance, let princessEntity = princess.entity else { return }
        // 镜头：远景起幅 → 摇向来路 → 推成中景。先交代空间，观众才知道车从哪来。
        playChoreography(.entrance)

        if !isCarriageLoaded {
            do {
                let carriageRoot = try carriage.load()
                carriageRoot.isEnabled = false
                sceneManager.attach(carriageRoot)
                isCarriageLoaded = true
            } catch {
                statusMessage = "马车资源不可用：\(error)"
                stateMachine.fail("马车装载失败：\(error)")
                return
            }
        }
        // 入场可重来：上一次演完/被打断后先回 waiting。
        _ = entranceMachine.reset()
        guard entranceMachine.start() else { return }

        princessHomePosition = princessEntity.position
        lastEntranceDistance = 0
        // 新一轮入场从静止开始：别把上一轮收尾的残速带进来，否则马一出现就在跑。
        horseSmoother.reset()
        carriage.setHidden(false)
        stageMark("entrance:begin")
        if !stateMachine.transition(to: .entering, reason: "carriage entrance start") {
            entranceMachine.abort(reason: "scene state refused")
            carriage.setHidden(true)
            return
        }
        startEntranceTimer()
    }

    /// 中途打断（重置、报错、切后台）。
    public func abortEntrance(reason: String = "user abort") {
        guard entranceMachine.isRunning || entrancePhase == .princessArrived else { return }
        stopEntranceTimer()
        stopDriveTimer()
        isCarriageDriving = false
        _ = entranceMachine.abort(reason: reason)
        carriage.setHidden(true)
        updateCarriageScreenProbe(force: true)
        stopWalkTimer()
        isPrincessWalking = false
        isPrincessBoarded = false
        boardOffset = .zero
        if let entity = princess.entity { entity.position = princessHomePosition }
        _ = try? princess.playIdle()
        horseSmoother.reset()
        if stateMachine.state == .entering {
            stateMachine.transition(to: .idle, reason: "entrance aborted")
        }
    }

    // MARK: - 上车：走到车门、踏上踏板（§37）

    /// 用户在最新一轮的诉求是"人可以正常走动到马车上，步子要匀称正常"。
    /// 旧版只有下车：车一停就"人从门里滑出来"。这一版把方向反过来：
    /// 车停稳 → 公主朝车门走过去（播 walk 动作、朝向随行进方向）→ 踏上踏板。
    @Published public private(set) var isPrincessWalking = false
    @Published public private(set) var isPrincessBoarded = false

    private var walkTimer: Timer?
    private var walkElapsed: Float = 0
    private var walkStart: SIMD3<Float> = .zero
    private var walkEnd: SIMD3<Float> = .zero
    private var walkLift: Float = 0
    private var walkInside: SIMD3<Float> = .zero
    private var walkDuration: Float = 1.30
    /// 上车后她相对"车厢锚点"的固定偏移，驱车时整段跟着车走。
    private var boardOffset: SIMD3<Float> = .zero

    /// 停稳之后先上车，上去了才允许驱车；否则会出现"车开走了人还杵在原地"。
    public var canBoardCarriage: Bool {
        isCarriageLoaded && entrancePhase == .princessArrived
            && !isPrincessWalking && !isPrincessBoarded
            && !isCarriageDriving && driveTimer == nil
    }

    /// 走到车门外侧站定，再踏一步上车。动画与位移同一段计时驱动，避免"腿在原地划、人平移"。
    public func boardCarriage() {
        guard canBoardCarriage,
              let princessEntity = princess.entity,
              let root = carriage.root,
              let door = root.findEntity(named: CarriageNode.door.rawValue)
        else { return }

        let carWorld = root.position(relativeTo: nil)
        walkStart = princessEntity.position
        walkEnd = PrincessBoarding.standPoint(door: door.position(relativeTo: nil),
                                              carCenter: carWorld,
                                              home: princessHomePosition)
        // 落点放在门外踏板上：车厢是实心的，塞进去就会被箱壁切掉半身。
        walkInside = PrincessBoarding.boardedPoint(door: door.position(relativeTo: nil),
                                                  carCenter: carWorld,
                                                  home: princessHomePosition)
        walkLift = PrincessBoarding.floorHeight(carriage.geometry)
        walkDuration = PrincessBoarding.walkDuration(
            forDistance: PrincessBoarding.flatDistance(walkStart, walkEnd))
        boardOffset = walkEnd - carWorld
        walkElapsed = 0
        isPrincessWalking = true
        // 镜头：先环绕给"她与车门"的关系，再中景跟她的步子，最后退成全景看整车。
        playChoreography(.board, focus: walkInside)
        stageMark("board:begin")
        // 立刻切成 walk：idle 是叉腰站姿，拿它平移就是"滑步"。
        _ = try? princess.playWalk()
        startWalkTimer()
    }

    private func startWalkTimer() {
        stopWalkTimer()
        let fps = performance.frameRate > 0 ? performance.frameRate : 30
        let step = 1.0 / fps
        walkTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickWalk(delta: step)
            }
        }
    }

    private func stopWalkTimer() {
        walkTimer?.invalidate()
        walkTimer = nil
    }

    /// 一帧：0…walkDuration 走完平面移动，最后 liftDuration 抬脚上车。
    func tickWalk(delta: TimeInterval) {
        guard isPrincessWalking, let entity = princess.entity else {
            stopWalkTimer()
            return
        }
        walkElapsed += Float(delta)
        let walkT = min(1, walkElapsed / max(walkDuration, 0.1))
        let liftT = walkElapsed <= walkDuration
            ? 0
            : min(1, (walkElapsed - walkDuration) / PrincessBoarding.liftDuration)
        let lift = PrincessBoarding.progress(liftT)
        let up = walkLift * lift
        // 平面走到门口后，抬脚这一段继续往里挪进车厢：只停在门口会"贴在外面"。
        let end = SIMD3<Float>(walkEnd.x + (walkInside.x - walkEnd.x) * lift,
                               walkEnd.y + (walkInside.y - walkEnd.y) * lift,
                               walkEnd.z + (walkInside.z - walkEnd.z) * lift)
        entity.position = PrincessBoarding.position(start: walkStart, end: end,
                                                   up: up, progress: walkT)
        let yaw = PrincessBoarding.facingYaw(lookingAt: walkEnd, from: walkStart)
        entity.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))

        if liftT >= 1 {
            finishBoarding()
        }
    }

    private func finishBoarding() {
        stopWalkTimer()
        isPrincessWalking = false
        isPrincessBoarded = true
        if let entity = princess.entity {
            entity.position = walkInside + SIMD3<Float>(0, walkLift, 0)
        }
        _ = try? princess.playIdle()
        stageMark("board:done")
        updatePrincessScreenProbe(force: true)
    }
    // MARK: - 马车驾驶（到站后还能操作）

    /// 入场演完之后，马车不是"死"在停车点：点一次"驱车"，车马就沿车头方向
    /// 再走一段，轮子按纯滚动转角、四条腿按实际速度踏。用户反馈第 4 条
    /// "马车不能操作"指的就是这里——旧版入场一结束按钮就灰了。
    @Published public private(set) var isCarriageDriving = false

    private var driveTimer: Timer?
    private var driveElapsed: Float = 0
    private var driveStartOffset: SIMD3<Float> = .zero
    private var driveMetres: Float = 0
    private var driveStartSpin: Float = 0
    private var driveDuration: Float = 1.4

    /// 只有"车已经停稳、下车完毕"才允许驱车，免得和入场动画抢同一根 Transform。
    public var canDriveCarriage: Bool {
        isCarriageLoaded && entrancePhase == .princessArrived
            && isPrincessBoarded && !isPrincessWalking && driveTimer == nil
    }

    public func driveCarriageForward(metres: Float = 0.24) {
        guard canDriveCarriage else { return }
        // 镜头：拉远交代"车马要走" → 摇向车头 → 升起看整条车道 → 切回她收尾。
        let parked = CarriageMotion.pose(phase: .princessArrived, progress: 1,
                                         geometry: carriage.geometry)
        driveStartOffset = parked.offset
        driveStartSpin = parked.wheelSpin
        // 主体点跟着车往前挪半程，车走远了也不会掉出画面。
        let driveFocus = princessHomePosition + parked.offset
            + carriage.geometry.forwardVector * (metres * 0.5)
        playChoreography(.drive, focus: driveFocus)
        driveMetres = metres
        driveElapsed = 0
        isCarriageDriving = true
        horseSmoother.reset()
        statusMessage = "马儿起步，车子往前挪了一段"
        showToast("马车：得儿——驾")
        startDriveTimer()
    }

    public func stopCarriageDrive() {
        guard isCarriageDriving else { return }
        stopDriveTimer()
        isCarriageDriving = false
        statusMessage = "马车停住了"
    }

    private func startDriveTimer() {
        stopDriveTimer()
        // 驱车是缓入缓出，15 fps 也够平滑；按当前档位取步长。
        let fps = performance.frameRate > 0 ? performance.frameRate : 30
        let step = 1.0 / fps
        let timer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickCarriageDrive(delta: step)
            }
        }
        driveTimer = timer
    }

    private func stopDriveTimer() {
        driveTimer?.invalidate()
        driveTimer = nil
    }

    /// 一帧：缓入缓出走完 `driveMetres`，轮子转角与位移严格对应（不打滑），
    /// 马的步态由"这一帧走了多远"推出来，停车时自然收步。
    func tickCarriageDrive(delta: TimeInterval) {
        guard isCarriageDriving else { stopDriveTimer(); return }
        driveElapsed += Float(delta)
        let t = min(1, driveElapsed / max(driveDuration, 0.01))
        // ease-in-out：起步不"弹"，收尾不"撞"。
        let eased = t * t * (3 - 2 * t)
        let metres = driveMetres * eased
        let previousT = max(0, t - Float(delta) / max(driveDuration, 0.01))
        let previousMetres = driveMetres * previousT * previousT * (3 - 2 * previousT)
        let speed = delta > 0 ? max(0, (metres - previousMetres) / Float(delta)) : 0
        let smoothed = horseSmoother.step(targetSpeed: speed, dt: Float(delta))

        var pose = CarriagePose(offset: carriage.geometry.driveOffset(from: driveStartOffset, metres: metres),
                                wheelSpin: driveStartSpin + carriage.geometry.wheelSpin(forDistance: metres),
                                doorAngle: 0,
                                distance: metres,
                                isParked: false)
        let suspension = CarriageMotion.suspension(speed: smoothed, wheelSpin: pose.wheelSpin,
                                                   geometry: carriage.geometry)
        pose.bodyLift = suspension.lift
        pose.bodyRoll = suspension.roll
        // 灯笼呼吸是纯装饰：降档时先牺牲它，直接给 0（灯常亮，但不再逐帧改自发光）。
        let glow = performance.allowsEmissiveAnimation
            ? CarriageMotion.lanternGlow(time: driveElapsed, geometry: carriage.geometry)
            : (left: Float(0.5), right: Float(0.5))
        pose.lanternLeft = glow.left
        pose.lanternRight = glow.right
        let horse = HorseGait.pose(distance: metres, speed: smoothed,
                                   geometry: horseGeometry, time: driveElapsed)
        carriage.apply(pose, horse: horse, origin: princessHomePosition)
        // 人已经在车上就整段跟着走：否则会出现"车启动了、公主留在原地"，
        // 也就是用户说的"交互逻辑不顺畅"。
        if isPrincessBoarded, let entity = princess.entity {
            entity.position = princessHomePosition + pose.offset
                + boardOffset + SIMD3<Float>(0, walkLift, 0)
        }
        updateCarriageScreenProbe()
        updatePrincessScreenProbe()

        if t >= 1 {
            stopDriveTimer()
            isCarriageDriving = false
            statusMessage = "马车停稳了"
        }
    }

    private func startEntranceTimer() {
        stopEntranceTimer()
        let fps = performance.frameRate > 0 ? performance.frameRate : 30
        let step = 1.0 / fps
        let timer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickEntrance(delta: step)
            }
        }
        entranceTimer = timer
    }

    private func stopEntranceTimer() {
        entranceTimer?.invalidate()
        entranceTimer = nil
    }

    /// 一帧：推进状态机 → 写马车姿态 → 写公主位置。
    func tickEntrance(delta: TimeInterval) {
        guard entranceMachine.isRunning else {
            stopEntranceTimer()
            return
        }
        entranceMachine.advance(by: delta)
        let phase = entranceMachine.phase
        let duration = entranceMachine.timeline.duration(of: phase)
        let progress: Float = duration > 0
            ? Float(min(max(entranceMachine.elapsedInPhase / duration, 0), 1))
            : 1
        var pose = CarriageMotion.pose(phase: phase, progress: progress,
                                       geometry: carriage.geometry)
        // 马腿摆幅跟着"实际速度"走：这一帧走了多少米 ÷ 帧间隔。
        // 缓出到站时速度趋零，腿自然停下，不需要另写一段"停车动画"。
        let rawSpeed: Float = delta > 0
            ? max(0, (pose.distance - lastEntranceDistance) / Float(delta))
            : 0
        lastEntranceDistance = pose.distance
        // 到站那一帧瞬时速度会从约 0.9 m/s 直接掉到 0；先过一阶平滑，腿才是
        // "减速—收步—站住"三步收干净，而不是四条腿同时被按暂停。
        let speed = horseSmoother.step(targetSpeed: rawSpeed, dt: Float(delta))
        // 车厢悬挂也跟着平滑后的速度走：车轮相位已经由 pose.wheelSpin 给出，
        // 这里只补"压多少、晃多少"，所以停车时车厢一定是稳稳落回原位。
        let suspension = CarriageMotion.suspension(speed: speed, wheelSpin: pose.wheelSpin,
                                                   geometry: carriage.geometry)
        pose.bodyLift = suspension.lift
        pose.bodyRoll = suspension.roll
        // 灯笼呼吸跟时间走（不是跟距离）：车停住以后灯还在亮、还在喘。
        // 但降档时它是第一个被砍的——自发光每帧重写材质，最费的是它的 shader 重编译路径。
        let glow = performance.allowsEmissiveAnimation
            ? CarriageMotion.lanternGlow(time: Float(entranceMachine.timeInEntrance),
                                         geometry: carriage.geometry)
            : (left: Float(0.5), right: Float(0.5))
        pose.lanternLeft = glow.left
        pose.lanternRight = glow.right
        let horse = HorseGait.pose(distance: pose.distance, speed: speed,
                                   geometry: horseGeometry,
                                   time: Float(entranceMachine.timeInEntrance))
        carriage.apply(pose, horse: horse, origin: princessHomePosition)
        updateCarriageScreenProbe()

        if let entity = princess.entity {
            // 本节诉求变成"人走向马车"：入场阶段她就在原点等着，不再从车里滑出来，
            // 否则会看到"先下车回原点、再走回车门"的来回折返。
            switch phase {
            case .princessExiting, .princessArrived:
                entity.position = princessHomePosition
            default:
                entity.position = princessHomePosition
            }
        }
        updatePrincessScreenProbe()
        if phase == .princessArrived {
            finishEntrance()
        }
    }

    private func applyEntranceSideEffects(for phase: EntrancePhase) {
        switch phase {
        case .doorOpening, .princessExiting:
            // 她站在原点看车进来：待机就好，这一版不再"从门里走出来"。
            _ = try? princess.playIdle()
        case .princessArrived:
            finishEntrance()
        case .aborted:
            _ = try? princess.playIdle()
        default:
            break
        }
    }

    private func finishEntrance() {
        stopEntranceTimer()
        if let entity = princess.entity {
            entity.position = princessHomePosition
        }
        _ = try? princess.playIdle()
        if stateMachine.state == .entering {
            stateMachine.transition(to: .idle, reason: "princess arrived")
        }
    }

    public func dismissError() {
        errorMessage = nil
    }

    // MARK: - 重置

    public func resetScene() {
        stopEntranceTimer()
        if entranceMachine.isRunning || entrancePhase != .waiting {
            _ = entranceMachine.abort(reason: "scene reset")
        }
        carriage.unload()
        isCarriageLoaded = false
        princess.unloadModel()
        isPrincessLoaded = false
        placementManager.resetPlaneCount()
        detectedPlanes = 0
        sceneManager.resetScene()
        audioManager.stopMusic()
        stateMachine.reset()
        // 重新装载（保持"重置即可再次放置"的体验）
        Task { [weak self] in
            guard let self else { return }
            do {
                let entity = self.isPreviewMode
                    ? try await self.princess.loadModelAsync(named: PrincessAssets.previewModelName)
                    : try await self.princess.loadModelAsync()
                if self.isPreviewMode {
                    // 预览舞台没有"点击放置"，重置就是让公主重新站回台上。
                    self.registerBuiltInClips()
                    self.isPrincessLoaded = true
                    self.stateMachine.transition(to: .ready, reason: "preview reload")
                    try self.placePrincessOnStage(entity)
                } else {
                    entity.isEnabled = false
                    self.registerBuiltInClips()
                    self.isPrincessLoaded = true
                    self.stateMachine.transition(to: .ready, reason: "reload after reset")
                    self.scheduleAutoPlacement()
                }
            } catch {
                self.stateMachine.fail("重置后装载失败：\(error)")
            }
        }
    }
}

private extension CGFloat {
    var floatValue: Float { Float(self) }
}

/// 后台解码任务的回传箱：主线程每秒读一次 `finished`，不用无保护的共享状态。
final class StageLoadBox: @unchecked Sendable {
    var entity: Entity?
    var failure: Error?
    var finished = false
}
