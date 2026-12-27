//
//  CameraRig.swift
//  PrincessAR
//
//  机位执行器：拿 CADisplayLink 每帧采样清洗好的机位曲线，写进舞台相机。
//
//  为什么不用 RealityKit 的 move(to:)：
//  它只会直线插值位置与朝向，做不出"绕人走弧""先抬眼再抬机位"这类镜头语法，
//  而且 setFraming 与运镜会互相打断。这里自己跑一条曲线，暂停/被打断都好控，
//  也为后面"跟着马车走"留了接口（外部只要每帧问 playback.pose 就行）。
//

import Foundation
import QuartzCore
import RealityKit

@MainActor
final class CameraRig {

    private weak var arView: ARView?
    private var director: CameraDirector
    /// 正在播的运镜；为空表示静止在某个景别上。
    private var playback: CameraPlayback?
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0

    /// 当前景别。运镜结束后会自动落到最接近的那一档，于是连点"推近"能一档档推进。
    private(set) var framing: CameraFraming = .full
    var isPlaying: Bool { playback != nil }
    /// 正在播的运镜名，给 HUD 用。
    var currentMoveName: String? { playback.map { $0.plan.kind.displayName } }

    init(arView: ARView, director: CameraDirector = CameraDirector(subject: PreviewStageLayout.princessPosition)) {
        self.arView = arView
        self.director = director
    }

    // MARK: - 景别

    /// 瞬时落到某一档景别（切换景别是剪辑点，不需要运动过程）。
    func setFraming(_ framing: CameraFraming) {
        stop()
        self.framing = framing
        apply(director.pose(for: framing))
    }

    // MARK: - 运镜

    /// 播一段运镜。返回 false 表示这一档已经到头（比如特写上再推）。
    @discardableResult
    func play(_ kind: CameraMoveKind) -> Bool {
        guard let plan = director.plan(kind, from: framing) else { return false }
        stop()
        playback = CameraPlayback(plan: plan, director: director)
        lastTimestamp = 0
        let l = CADisplayLink(target: self, selector: #selector(step(_:)))
        l.add(to: .main, forMode: .common)
        link = l
        return true
    }

    /// 主动打断（换装、上车、用户再点别的）。
    func stop() {
        link?.invalidate()
        link = nil
        playback = nil
        lastTimestamp = 0
    }

    @objc private func step(_ link: CADisplayLink) {
        guard var pb = playback else { stop(); return }
        let dt = lastTimestamp == 0 ? 1.0 / 60.0 : link.timestamp - lastTimestamp
        lastTimestamp = link.timestamp
        let pose = pb.tick(dt)
        let finished = pb.isFinished
        let finalPose = finished ? pb.finish() : pose
        playback = pb
        apply(finalPose)

        if finished {
            framing = nearestFraming(to: finalPose)
            stop()
        }
    }

    // MARK: - 写入舞台

    private func apply(_ pose: CameraPose) {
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
