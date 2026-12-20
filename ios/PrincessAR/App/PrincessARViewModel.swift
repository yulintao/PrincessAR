//
//  PrincessARViewModel.swift
//  PrincessAR
//
//  MVVM 的应用层：把 UI 意图翻译成对 Manager 的调用，并把状态同步给视图。
//  所有状态迁移都走 SceneStateMachine，视图只读 @Published 结果。
//

import ARKit
import Combine
import Foundation
import RealityKit
import SwiftUI

@MainActor
public final class PrincessARViewModel: ObservableObject {

    @Published public private(set) var state: SceneState = .loading
    @Published public private(set) var statusMessage: String = "正在加载资源…"
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var isPrincessLoaded = false
    @Published public private(set) var detectedPlanes = 0
    @Published public var selectedDanceID: String?
    @Published public private(set) var isMusicEnabled = false

    public let dances: [Dance]
    public let stateMachine: SceneStateMachine

    let sessionController: ARSessionController
    let sceneManager: ARSceneManager
    let placementManager: ARPlacementManager
    let animationManager: AnimationManager
    let audioManager: AudioManager
    let princess: PrincessController
    let arbiter = GestureArbiter()

    private weak var arView: ARView?
    private var activeGesture: GestureIntent?

    public init(stateMachine: SceneStateMachine = SceneStateMachine(),
                sessionController: ARSessionController = ARSessionController(),
                sceneManager: ARSceneManager = ARSceneManager(),
                dances: [Dance]? = nil) {
        self.stateMachine = stateMachine
        self.sessionController = sessionController
        self.sceneManager = sceneManager
        self.placementManager = ARPlacementManager(sceneManager: sceneManager)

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
                self.statusMessage = Self.message(for: transition.to)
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
    }

    static func message(for state: SceneState) -> String {
        switch state {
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

    // MARK: - 生命周期

    public func attachScene(_ arView: ARView) {
        self.arView = arView
        sceneManager.createScene(in: arView)
    }

    /// 启动：检查可用性 → 装载模型 → 启动 AR 会话。
    public func start() async {
        guard stateMachine.state == .loading else { return }
        stateMachine.transition(to: .detecting, reason: "app start")

        do {
            let configuration = try sessionController.startSession()
            _ = configuration
        } catch {
            stateMachine.fail("AR 不可用：\(error)")
            return
        }

        do {
            let entity = try await princess.loadModel()
            entity.isEnabled = false // 放置前不可见，避免"贴在相机上"的伪 AR 观感
            registerBuiltInClips()
            isPrincessLoaded = true
            stateMachine.transition(to: .ready, reason: "model loaded")
        } catch {
            stateMachine.fail("模型装载失败：\(error)")
        }
    }

    private func registerBuiltInClips() {
        // 内建动作走独立的动作 USDZ（模型与动画分离，PROJECT_SPEC §4.2）：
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

    public func pause() {
        sessionController.pauseSession()
        audioManager.pauseMusic()
    }

    public func resume() {
        if stateMachine.state == .error { stateMachine.recover() }
        try? sessionController.resumeSession()
    }

    // MARK: - 交互

    /// 点击 → 放置（必须来自射线命中水平面）。
    public func handleTap(at point: CGPoint) {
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

    func placePrincessEntity(at result: ARRaycastResult, in arView: ARView) throws {
        guard let entity = princess.entity else { throw ARPlacementManager.PlacementError.entityMissing }
        entity.isEnabled = true
        try placementManager.placePrincess(entity, at: result, in: arView)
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
            do {
                _ = try princess.playDance(dance.id)
                stateMachine.transition(to: .dancing, reason: "dance \(dance.id)")
                if let music = dance.musicName, isMusicEnabled {
                    try? audioManager.playMusic(named: music)
                }
            } catch {
                stateMachine.fail("舞蹈播放失败：\(error)")
            }
        case .dancing:
            stopDance()
        default:
            break
        }
    }

    public func stopDance() {
        princess.stopDance()
        audioManager.stopMusic()
        stateMachine.transition(to: .idle, reason: "dance stopped")
        _ = try? princess.playIdle()
    }

    public func toggleMusic() {
        isMusicEnabled.toggle()
        if !isMusicEnabled { audioManager.stopMusic() }
    }

    public func dismissError() {
        errorMessage = nil
    }

    // MARK: - 重置

    public func resetScene() {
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
                let entity = try await self.princess.loadModel()
                entity.isEnabled = false
                self.registerBuiltInClips()
                self.isPrincessLoaded = true
                self.stateMachine.transition(to: .ready, reason: "reload after reset")
            } catch {
                self.stateMachine.fail("重置后装载失败：\(error)")
            }
        }
    }
}

private extension CGFloat {
    var floatValue: Float { Float(self) }
}
