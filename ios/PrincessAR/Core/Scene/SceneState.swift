//
//  SceneState.swift
//  PrincessAR
//
//  场景状态定义。状态机的唯一"词汇表"，其它模块只上报事件，不直接改状态。
//

import Foundation

/// 应用场景的生命周期状态。
public enum SceneState: String, CaseIterable, Sendable {
    /// 资源装载中（模型 / 动画 / 音频）。
    case loading
    /// 正在扫描水平平面。
    case detecting
    /// 已检测到平面，等待用户点击放置。
    case ready
    /// 公主已放置到锚点。
    case placed
    /// 待机（Idle 动画循环）。
    case idle
    /// 正在跳舞。
    case dancing
    /// 马车入场流程（P3）。
    case entering
    /// 出错，需要用户处理或自动恢复。
    case error

    /// UI 是否需要展示"点击地面放置"提示。
    public var wantsPlacementHint: Bool {
        self == .ready || self == .detecting
    }

    /// 该状态下公主是否已经存在于场景中。
    public var hasPlacedPrincess: Bool {
        switch self {
        case .placed, .idle, .dancing, .entering:
            return true
        case .loading, .detecting, .ready, .error:
            return false
        }
    }
}

/// 一次状态迁移记录，用于复盘"动画打架"这类问题。
public struct SceneTransition: Equatable, Sendable {
    public let from: SceneState
    public let to: SceneState
    public let reason: String
    public let sequence: Int

    public init(from: SceneState, to: SceneState, reason: String, sequence: Int) {
        self.from = from
        self.to = to
        self.reason = reason
        self.sequence = sequence
    }
}

/// 状态机拒绝迁移的原因。
public enum SceneTransitionError: Error, Equatable, CustomStringConvertible {
    case illegal(from: SceneState, to: SceneState)

    public var description: String {
        switch self {
        case let .illegal(from, to):
            return "illegal transition \(from.rawValue) -> \(to.rawValue)"
        }
    }
}
