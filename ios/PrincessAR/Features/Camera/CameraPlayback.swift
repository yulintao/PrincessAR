//
//  CameraPlayback.swift
//  PrincessAR
//
//  运镜回放：把一段 `CameraMovePlan` 变成"按时间推进就能取到当前机位"的纯值对象。
//
//  为什么要跟 CameraRig 分开：驱动逐帧的是 CADisplayLink，那个东西在单测里没法点，
//  于是把它挪到外面，回放本身只吃"过了多少秒"，测试就能一条一条核对
//  "第 0 秒在原位、第 2.4 秒到位、到位之后不再抖"。
//

import Foundation
import simd

/// 一段运镜的回放状态。纯值类型，无定时器、无渲染依赖。
struct CameraPlayback {

    var plan: CameraMovePlan
    var director: CameraDirector
    /// 已经播了多少秒。
    private(set) var elapsed: TimeInterval = 0

    init(plan: CameraMovePlan, director: CameraDirector) {
        self.plan = plan
        self.director = director
    }

    /// 播到尽头了吗。判断放在这里，驱动层只负责"停了就把 link 拆掉"。
    var isFinished: Bool { elapsed >= plan.duration }

    /// 0…1 的进度，给 HUD 显示"推到一半"用。
    var progress: Double { plan.duration <= 0 ? 1 : min(max(elapsed / plan.duration, 0), 1) }

    /// 当前机位。
    var pose: CameraPose { director.pose(plan, progress: elapsed) }

    /// 推进时间并返回当前机位。追帧时 dt 可能很大（掉帧、切后台），夹在 0.1 s 内，
    /// 否则一刀跳过整段运镜就是"瞬移"，又退回硬切的观感。
    @discardableResult
    mutating func tick(_ deltaTime: TimeInterval) -> CameraPose {
        elapsed = min(elapsed + min(max(deltaTime, 0), 0.1), plan.duration)
        return pose
    }

    /// 落到收尾帧。驱动层在 isFinished 之后调一次，确保终点精确到位。
    mutating func finish() -> CameraPose {
        elapsed = plan.duration
        return pose
    }
}
