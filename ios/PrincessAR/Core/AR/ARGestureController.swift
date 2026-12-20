//
//  ARGestureController.swift
//  PrincessAR
//
//  手势仲裁：决定"当前状态下哪个手势生效"，并保证旋转/缩放/放置互不冲突。
//  纯逻辑部分（GestureArbiter）不依赖 ARKit，可在模拟器里单元测试。
//

import CoreGraphics
import Foundation

public enum GestureIntent: String, CaseIterable, Sendable {
    /// 单指水平拖动 → 绕自身 Y 轴旋转
    case rotation
    /// 双指捏合 → 等比缩放
    case scale
    /// 单指点击 → 在平面上放置
    case placement
}

public struct GestureDecision: Equatable, Sendable {
    public let intent: GestureIntent
    public let accepted: Bool
    public let reason: String
}

/// 规则中心：状态 → 允许的手势集合；再加"同一时刻只允许一个"的互斥约束。
public struct GestureArbiter: Sendable {

    public init() {}

    public func allowedIntents(in state: SceneState) -> Set<GestureIntent> {
        switch state {
        case .loading, .error:
            return []
        case .detecting:
            return [.placement]
        case .ready:
            return [.placement]
        case .placed, .idle:
            return [.rotation, .scale, .placement]
        case .dancing:
            // 跳舞时不允许重新放置，避免锚点搬家打断舞蹈
            return [.rotation, .scale]
        case .entering:
            return []
        }
    }

    /// 判定一次手势能否开始。
    /// - Parameters:
    ///   - isAnotherGestureActive: 已有手势进行中（例如正在捏合）
    public func decide(_ intent: GestureIntent,
                       in state: SceneState,
                       isAnotherGestureActive: Bool = false) -> GestureDecision {
        let allowed = allowedIntents(in: state)
        guard allowed.contains(intent) else {
            return GestureDecision(intent: intent, accepted: false,
                                   reason: "\(intent.rawValue) not allowed in \(state.rawValue)")
        }
        if isAnotherGestureActive {
            return GestureDecision(intent: intent, accepted: false,
                                   reason: "another gesture is already active")
        }
        return GestureDecision(intent: intent, accepted: true, reason: "ok")
    }

    /// 旋转角度夹紧到合法范围，并保证结果是"绕自身 Y 轴"的增量。
    public func clampedRotationDelta(_ delta: CGFloat, limit: CGFloat = .pi * 2) -> CGFloat {
        min(max(delta, -limit), limit)
    }

    /// 缩放夹紧：公主高度维持在 0.6 m – 3.0 m 之间（相对初始高度的倍率）。
    public func clampedScale(_ proposed: CGFloat,
                             min minimum: CGFloat = 0.5,
                             max maximum: CGFloat = 2.0) -> CGFloat {
        guard proposed.isFinite, proposed > 0 else { return minimum }
        return min(max(proposed, minimum), maximum)
    }
}
