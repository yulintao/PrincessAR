//
//  SceneStateMachine.swift
//  PrincessAR
//
//  场景状态机的唯一入口。所有迁移都要经过 transition(to:reason:)，
//  非法迁移被拒绝并记录，避免"两个动画同时操作同一套骨骼"。
//

import Foundation

public final class SceneStateMachine {

    /// 允许的迁移表。修改这里必须同时更新 Tests/SceneStateMachineTests。
    private static let allowed: [SceneState: Set<SceneState>] = [
        .loading: [.detecting, .error],
        // 预览舞台没有"等平面识别"这一步：模型装好就直接落位。
        // 之前漏了这一条，`detecting → placed` 被拒，状态永远停在 detecting——
        // 于是"跳舞""马车"两个按钮一直是灰的，而截图里的探针照样写着 idle（假绿灯）。
        .detecting: [.ready, .placed, .loading, .error],
        .ready: [.placed, .detecting, .error],
        .placed: [.idle, .ready, .detecting, .error],
        .idle: [.dancing, .entering, .placed, .detecting, .error],
        // dancing / entering 允许直接回 detecting：重置按钮在舞蹈中途也必须生效，
        // 否则 state 卡在 dancing，后续放置手势永远被仲裁拒绝。
        .dancing: [.idle, .detecting, .error],
        .entering: [.idle, .detecting, .error],
        .error: [.detecting, .loading],
    ]

    public private(set) var state: SceneState = .loading
    public private(set) var history: [SceneTransition] = []

    private var observers: [(SceneTransition) -> Void] = []
    private var sequence = 0

    public init(initialState: SceneState = .loading) {
        self.state = initialState
    }

    /// 查询某次迁移是否合法，不产生副作用。
    public static func canTransition(from: SceneState, to: SceneState) -> Bool {
        guard from != to else { return false }
        return allowed[from]?.contains(to) ?? false
    }

    /// 观测状态变化（UI、动画、音频都通过它拿到事件，而不是互相轮询）。
    public func addObserver(_ observer: @escaping (SceneTransition) -> Void) {
        observers.append(observer)
    }

    /// 执行迁移。返回 true 表示已生效。
    @discardableResult
    public func transition(to newState: SceneState,
                          reason: String = "",
                          timestamp: Date = Date()) -> Bool {
        guard Self.canTransition(from: state, to: newState) else {
            return false
        }
        let event = SceneTransition(from: state, to: newState,
                                    reason: reason, sequence: sequence)
        sequence += 1
        state = newState
        history.append(event)
        for observer in observers {
            observer(event)
        }
        return true
    }

    /// 出错时的统一入口：带上错误原因进入 .error，便于 UI 展示。
    @discardableResult
    public func fail(_ reason: String) -> Bool {
        transition(to: .error, reason: reason)
    }

    /// 从错误中恢复：重新扫描平面。
    @discardableResult
    public func recover() -> Bool {
        transition(to: .detecting, reason: "recover from error")
    }

    /// 场景重置：清空到 detecting，并保留历史（历史不清零，便于复盘）。
    @discardableResult
    public func reset() -> Bool {
        if state == .detecting { return false }
        return transition(to: .detecting, reason: "scene reset")
    }
}
