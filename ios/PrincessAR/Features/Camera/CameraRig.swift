//
//  CameraRig.swift
//  PrincessAR
//
//  机位执行器：拿 CADisplayLink 每帧采样清洗好的机位曲线，写进舞台相机。
//
//  为什么不用 RealityKit 的 move(to:)：
//  它只会直线插值位置与朝向，做不出"绕人走弧""先抬眼再抬机位"这类镜头语法，
//  而且 setFraming 与运镜会互相打断。这里自己跑一条曲线，暂停/被打断都好控。
//
//  两条入口：
//    * `play(_:)`        —— 用户手动点一个运镜；
//    * `playSequence(_:)` —— 按场次镜头谱自动走完一串（入场/上车/驱车/跳舞）。
//  后者才是"镜头语言"：单镜再准，串不起来还是散的。
//

import Foundation
import QuartzCore
import RealityKit
import simd

@MainActor
final class CameraRig {

    private weak var arView: ARView?
    private var director: CameraDirector
    /// 正在播的运镜；为空表示静止在某个景别上。
    private var playback: CameraPlayback?
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    /// 最近一次写进舞台的机位。跟移要从"现在在哪"起算。
    private var lastPose: CameraPose?
    /// 出场时的主体点，场次播完要还原，否则下一次手动运镜会对着马车拍。
    private let homeSubject: SIMD3<Float>

    /// 正在走的镜头谱；为空表示没有场次在拍。
    private var sequence: CameraSequence?
    private var holdTimer: Timer?
    /// 场次播完的回调（HUD 收尾、状态回写用）。
    private var completion: (() -> Void)?

    /// 当前景别。运镜结束后会自动落到最接近的那一档，于是连点"推近"能一档档推进。
    private(set) var framing: CameraFraming = .full
    var isPlaying: Bool { playback != nil }
    var isRunningSequence: Bool { sequence != nil }
    /// 正在播的运镜名，给 HUD 用。
    var currentMoveName: String? { playback.map { $0.plan.kind.displayName } }

    init(arView: ARView, director: CameraDirector = CameraDirector(subject: PreviewStageLayout.princessPosition)) {
        self.arView = arView
        self.director = director
        self.homeSubject = director.subject
    }

    // MARK: - 景别

    /// 瞬时落到某一档景别（切换景别是剪辑点，不需要运动过程）。
    func setFraming(_ framing: CameraFraming) {
        stop()
        applyFraming(framing)
    }

    private func applyFraming(_ framing: CameraFraming) {
        self.framing = framing
        apply(director.pose(for: framing))
    }

    // MARK: - 单镜运镜

    /// 播一段运镜。返回 false 表示这一档已经到头（比如特写上再推）。
    @discardableResult
    func play(_ kind: CameraMoveKind) -> Bool {
        guard let plan = director.plan(kind, from: framing) else { return false }
        stop()
        startPlayback(plan)
        return true
    }

    // MARK: - 场次镜头谱

    /// 按镜头谱自动走完一整段戏。会打断上一段（用户点了新按钮就该立刻转场）。
    func playSequence(_ shots: [ShotSetup], onFinish: (() -> Void)? = nil) {
        stop()
        guard !shots.isEmpty else { onFinish?(); return }
        sequence = CameraSequence(shots)
        completion = onFinish
        startCurrentShot()
    }

    private func startCurrentShot() {
        guard let shot = sequence?.current else {
            finishSequence()
            return
        }
        // 这一镜要求重锚主体点：先跟着人走（跟），再按新景别重新构图。
        // 不这么做，公主走到车边就会飘到画面右缘、马车被裁掉——ui-26 那一帧就是这样。
        if let focus = shot.focus, simd_distance(focus, director.subject) > 0.02 {
            let from = lastPose ?? director.pose(for: framing)
            let plan = director.followPlan(to: focus, from: from)
            director.subject = focus
            pendingHold = shot.hold
            startPlayback(plan)
            return
        }
        applyFraming(shot.framing)
        if let move = shot.move, let plan = director.plan(move, from: shot.framing) {
            pendingHold = shot.hold
            startPlayback(plan)
        } else {
            // 定场镜，或这一档已经到头：直接按停留时间停住再看下一镜。
            scheduleHold(shot.hold)
        }
    }

    /// 当前这一镜播完后要停多久。
    private var pendingHold: TimeInterval = 0

    private func startPlayback(_ plan: CameraMovePlan) {
        playback = CameraPlayback(plan: plan, director: director)
        lastTimestamp = 0
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(step(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func scheduleHold(_ seconds: TimeInterval) {
        holdTimer?.invalidate()
        guard seconds > 0 else {
            advanceShot()
            return
        }
        holdTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.advanceShot()
            }
        }
    }

    private func advanceShot() {
        guard sequence != nil else { return }
        sequence?.advance()
        if sequence?.isFinished == true {
            finishSequence()
        } else {
            startCurrentShot()
        }
    }

    private func finishSequence() {
        let done = completion
        // 主体点还原：场次结束后机位停在原地没问题，但下一次运镜要重新对着人。
        director.subject = homeSubject
        sequence = nil
        completion = nil
        pendingHold = 0
        stopLinkOnly()
        done?()
    }

    /// 主动打断（换装、上车、用户再点别的）。
    func stop() {
        stopLinkOnly()
        holdTimer?.invalidate()
        holdTimer = nil
        sequence = nil
        completion = nil
        pendingHold = 0
    }

    private func stopLinkOnly() {
        link?.invalidate()
        link = nil
        playback = nil
        lastTimestamp = 0
    }

    @objc private func step(_ link: CADisplayLink) {
        guard var pb = playback else { stopLinkOnly(); return }
        let dt = lastTimestamp == 0 ? 1.0 / 60.0 : link.timestamp - lastTimestamp
        lastTimestamp = link.timestamp
        let pose = pb.tick(dt)
        let finished = pb.isFinished
        let finalPose = finished ? pb.finish() : pose
        playback = pb
        apply(finalPose)

        if finished {
            framing = nearestFraming(to: finalPose)
            stopLinkOnly()
            // 在镜头谱里：一镜播完进入停留；手动单镜：到这里就结束。
            if sequence != nil {
                scheduleHold(pendingHold)
            }
        }
    }

    // MARK: - 写入舞台

    private func apply(_ pose: CameraPose) {
        lastPose = pose
        guard let arView else { return }
        PreviewStageBuilder.apply(pose, to: arView)
    }

    /// 运镜结束后，按"到主角的距离"重新认一档景别，这样下一次运镜是从新位置起算的。
    private func nearestFraming(to pose: CameraPose) -> CameraFraming {
        var best: (CameraFraming, Float) = (.full, .greatestFiniteMagnitude)
        for framing in CameraFraming.allCases {
            let anchor = director.pose(for: framing)
            let d = abs(anchor.position.z - pose.position.z)
            if d < best.1 { best = (framing, d) }
        }
        return best.0
    }
}
