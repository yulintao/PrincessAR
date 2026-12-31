//
//  CameraDirector.swift
//  PrincessAR
//
//  导演层：把「景别」和「运镜」变成可计算的机位曲线。
//
//  为什么要单独一层：以前只有全身 / 特写两档硬跳，点一下镜头就"瞬移"，观感是截图而不是电影。
//  舞台上是 1.6 m 的人、0.85 m 的近景，唯一能让画面有叙事感的变量就是机位怎么动。
//  所以这里定义五档景别（远景/全景/中景/近景/特写）和七种运镜（推、拉、左右摇、环绕、升降、甩），
//  全部输出 `CameraPose`（位置 + 注视点），并用缓动曲线插值——步进、时长、方向都可测。
//

import Foundation
import simd

/// 一次机位采样：相机在哪、看向哪。
struct CameraPose: Equatable {
    var position: SIMD3<Float>
    var lookAt: SIMD3<Float>

    /// 到注视点的距离，用来判断"推近了多少"。
    var distance: Float { simd_distance(position, lookAt) }
}

/// 景别。数值越大越近。
enum CameraFraming: Int, CaseIterable {
    case wide = 0      // 远景：连带地台与背幕
    case full = 1      // 全景：完整人物
    case medium = 2    // 中景：腰以上
    case closeUp = 3   // 近景：胸以上
    case detail = 4    // 特写：眉眼

    var displayName: String {
        switch self {
        case .wide: return "远景"
        case .full: return "全景"
        case .medium: return "中景"
        case .closeUp: return "近景"
        case .detail: return "特写"
        }
    }

    var next: CameraFraming {
        CameraFraming(rawValue: (rawValue + 1) % CameraFraming.allCases.count) ?? .full
    }
}

/// 运镜种类。
enum CameraMoveKind: String, CaseIterable {
    case pushIn      // 推：机位沿视线靠近，压迫感递增
    case pullOut     // 拉：退开，交代空间与代价
    case panLeft     // 摇：机位不动，视线左转
    case panRight    // 摇：机位不动，视线右转
    case orbit       // 移：绕主角环绕，露出侧脸与披帛
    case craneUp     // 升降：抬升，从人到场景
    case craneDown   // 升降：下压，从场景回到人
    case whipPan     // 甩：快速横摇后急停，用于切换段落
    case follow      // 跟：整台机位平移到新的主体点，人走机位也走

    /// 手动轮换里不出现「跟」：它需要目标点，由镜头谱按主体位置生成。
    static var allCases: [CameraMoveKind] {
        [.pushIn, .pullOut, .panLeft, .panRight, .orbit, .craneUp, .craneDown, .whipPan]
    }

    var displayName: String {
        switch self {
        case .pushIn: return "推近"
        case .pullOut: return "拉远"
        case .panLeft: return "左摇"
        case .panRight: return "右摇"
        case .orbit: return "环绕"
        case .craneUp: return "升起"
        case .craneDown: return "下压"
        case .whipPan: return "甩镜"
        case .follow: return "跟移"
        }
    }
}

/// 一段运镜：起点、终点、时长、缓动。
struct CameraMovePlan: Equatable {
    var kind: CameraMoveKind
    var from: CameraPose
    var to: CameraPose
    /// 秒。低于 0.2 s 在 60 fps 下只剩十几帧，不做。
    var duration: TimeInterval
    /// 环绕/摇镜的中途点，用来让轨迹是弧而不是直线。
    var arcCenter: SIMD3<Float>?

    var isValid: Bool { duration >= 0.2 }
}

/// 缓动函数：镜头不能匀速，匀速看着像机器在平移。
enum CameraEasing {
    /// 两端慢中间快：推拉的标准曲线。
    case easeInOutCubic
    /// 起步快后段收：甩镜、急停。
    case easeOutQuint
    case linear

    func apply(_ t: Float) -> Float {
        let x = min(max(t, 0), 1)
        switch self {
        case .linear:
            return x
        case .easeInOutCubic:
            return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
        case .easeOutQuint:
            return 1 - pow(1 - x, 5)
        }
    }
}

/// 机位导演：景别锚点 + 运镜插值。
struct CameraDirector {

    // MARK: - 景别锚点

    /// 舞台布局里的主角位置（与 `PreviewStageLayout.princessPosition` 一致）。
    var subject: SIMD3<Float>

    init(subject: SIMD3<Float> = SIMD3<Float>(0, 0, -2.0)) {
        self.subject = subject
    }

    /// 五档景别的机位（相机位置 + 注视点），全部以"人站原点、面朝 +Z"为基准。
    func pose(for framing: CameraFraming) -> CameraPose {
        let s = subject
        switch framing {
        case .wide:
            return CameraPose(position: SIMD3<Float>(s.x, 1.62, s.z + 3.30),
                              lookAt: SIMD3<Float>(s.x, 0.95, s.z))
        case .full:
            return CameraPose(position: SIMD3<Float>(s.x, 1.02, s.z + 2.15),
                              lookAt: SIMD3<Float>(s.x, 0.86, s.z))
        case .medium:
            return CameraPose(position: SIMD3<Float>(s.x, 1.15, s.z + 1.45),
                              lookAt: SIMD3<Float>(s.x, 1.15, s.z))
        case .closeUp:
            return CameraPose(position: SIMD3<Float>(s.x, 1.18, s.z + 0.85),
                              lookAt: SIMD3<Float>(s.x, 1.15, s.z))
        case .detail:
            return CameraPose(position: SIMD3<Float>(s.x, 1.24, s.z + 0.55),
                              lookAt: SIMD3<Float>(s.x, 1.22, s.z))
        }
    }

    // MARK: - 运镜计划

    /// 生成一段运镜。推/拉在景别锚点之间走；摇/甩/环绕/升降在同一景别上变形。
    func plan(_ kind: CameraMoveKind, from framing: CameraFraming) -> CameraMovePlan? {
        let start = pose(for: framing)
        switch kind {
        case .pushIn:
            let end = pose(for: CameraFraming(rawValue: min(framing.rawValue + 1, CameraFraming.detail.rawValue)) ?? framing)
            guard end != start else { return nil }
            return CameraMovePlan(kind: kind, from: start, to: end, duration: 2.4, arcCenter: nil)
        case .pullOut:
            let end = pose(for: CameraFraming(rawValue: max(framing.rawValue - 1, CameraFraming.wide.rawValue)) ?? framing)
            guard end != start else { return nil }
            return CameraMovePlan(kind: kind, from: start, to: end, duration: 2.8, arcCenter: nil)
        case .panLeft:
            return CameraMovePlan(kind: kind, from: start, to: pan(start, radians: 0.30), duration: 2.0, arcCenter: start.position)
        case .panRight:
            return CameraMovePlan(kind: kind, from: start, to: pan(start, radians: -0.30), duration: 2.0, arcCenter: start.position)
        case .whipPan:
            return CameraMovePlan(kind: kind, from: start, to: pan(start, radians: -0.55), duration: 0.55, arcCenter: start.position)
        case .orbit:
            return CameraMovePlan(kind: kind, from: start, to: orbit(start, radians: -0.90), duration: 4.0, arcCenter: subject)
        case .craneUp:
            var end = start
            end.position.y = start.position.y + 0.55
            end.lookAt.y = start.lookAt.y + 0.20
            return CameraMovePlan(kind: kind, from: start, to: end, duration: 3.0, arcCenter: nil)
        case .craneDown:
            var end = start
            end.position.y = max(start.position.y - 0.55, 0.35)
            end.lookAt.y = max(start.lookAt.y - 0.20, 0.30)
            return CameraMovePlan(kind: kind, from: start, to: end, duration: 3.0, arcCenter: nil)
        case .follow:
            // 跟没有"从某个景别推出去"的含义：它需要目标点，见 `followPlan(to:from:)`。
            return nil
        }
    }

    /// 「跟」：整台机位平移到新的主体点，机位与视线的相对关系保持不变。
    /// 人走到马车边、马车再往前跑，都是这个动作——不跟，人就会飘到画面边缘。
    func followPlan(to target: SIMD3<Float>, from current: CameraPose,
                    duration: TimeInterval = 1.4) -> CameraMovePlan {
        let delta = target - subject
        let end = CameraPose(position: current.position + delta, lookAt: current.lookAt + delta)
        return CameraMovePlan(kind: .follow, from: current, to: end, duration: duration, arcCenter: nil)
    }

    /// 采样：progress 0…1，超出范围夹住。
    func pose(_ plan: CameraMovePlan, progress: TimeInterval) -> CameraPose {
        guard plan.isValid else { return plan.from }
        let raw = Float(progress / plan.duration)
        let t = CameraEasing.easeInOutCubic.apply(raw)
        guard let center = plan.arcCenter else {
            return CameraPose(position: mix(plan.from.position, plan.to.position, t),
                              lookAt: mix(plan.from.lookAt, plan.to.lookAt, t))
        }

        // 摇与移必须分开算：转的是机位（环绕）还是视线（摇）。
        if horizontalDistance(plan.from.position, plan.to.position) > 1e-4 {
            let fromAngle = azimuth(around: center, of: plan.from.position)
            let delta = shortestAngle(from: fromAngle, to: azimuth(around: center, of: plan.to.position))
            let radius = horizontalDistance(plan.from.position, center)
            let angle = fromAngle + delta * t
            let position = SIMD3<Float>(center.x + radius * sin(angle),
                                        mixFloat(plan.from.position.y, plan.to.position.y, t),
                                        center.z + radius * cos(angle))
            return CameraPose(position: position, lookAt: mix(plan.from.lookAt, plan.to.lookAt, t))
        }

        // 摇：机位钉死，视线按角度绕主角转，到主角的距离因此守恒。
        let fromAngle = azimuth(around: center, of: plan.from.lookAt)
        let delta = shortestAngle(from: fromAngle, to: azimuth(around: center, of: plan.to.lookAt))
        let radius = horizontalDistance(plan.from.lookAt, center)
        let angle = fromAngle + delta * t
        let lookAt = SIMD3<Float>(center.x + radius * sin(angle),
                                  mixFloat(plan.from.lookAt.y, plan.to.lookAt.y, t),
                                  center.z + radius * cos(angle))
        return CameraPose(position: SIMD3<Float>(plan.from.position.x,
                                                 mixFloat(plan.from.position.y, plan.to.position.y, t),
                                                 plan.from.position.z),
                          lookAt: lookAt)
    }

    // MARK: - 工具

    /// 摇：机位不动，视线绕机位转（绕主角转会退化成原地不动的退化情形——中景里
     /// 注视点正好在主角正上方，横轴偏移为零，怎么转都看不出变化）。
    private func pan(_ pose: CameraPose, radians: Float) -> CameraPose {
        let offset = pose.lookAt - pose.position
        let c = cos(radians)
        let s = sin(radians)
        let rotated = SIMD3<Float>(offset.x * c + offset.z * s, offset.y, -offset.x * s + offset.z * c)
        return CameraPose(position: pose.position, lookAt: pose.position + rotated)
    }

    /// 移：机位绕主角转，注视点钉在主角上。
    private func orbit(_ pose: CameraPose, radians: Float) -> CameraPose {
        let offset = pose.position - subject
        let c = cos(radians)
        let s = sin(radians)
        let rotated = SIMD3<Float>(offset.x * c + offset.z * s, offset.y, -offset.x * s + offset.z * c)
        return CameraPose(position: subject + rotated, lookAt: pose.lookAt)
    }

    private func horizontalDistance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        simd_length(SIMD2<Float>(a.x - b.x, a.z - b.z))
    }

    private func azimuth(around center: SIMD3<Float>, of point: SIMD3<Float>) -> Float {
        atan2(point.x - center.x, point.z - center.z)
    }

    private func shortestAngle(from: Float, to: Float) -> Float {
        var d = to - from
        while d > Float.pi { d -= Float.pi * 2 }
        while d < -Float.pi { d += Float.pi * 2 }
        return d
    }

    private func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        a + (b - a) * min(max(t, 0), 1)
    }

    private func mixFloat(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * min(max(t, 0), 1)
    }
}
