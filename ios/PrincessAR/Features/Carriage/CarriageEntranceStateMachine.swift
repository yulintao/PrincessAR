//
//  CarriageEntranceStateMachine.swift
//  PrincessAR
//
//  P3 马车入场的纯逻辑状态机（docs/PROJECT_SPEC.md §4.5）。
//
//  这里刻意只做"时间轴 + 阶段迁移"，不碰 RealityKit：马车模型、马匹奔跑、
//  车轮旋转、车门动画都还没有资源，但入场节奏、阶段边界、中途打断这些
//  **逻辑** 现在就能写、现在就能测。等 P3 拿到马车 USDZ 时，只需要把
//  `onPhase` 回调接到具体的动画播放上，不需要重写流程。
//
//  设计约束（沿用 SceneStateMachine 的教训）：所有迁移必须经过
//  transition(to:)，非法迁移被拒绝而不是抛异常；每次迁移都要写进 history，
//  便于真机上复盘"为什么马车没停住"。
//

import Foundation

/// 入场阶段。顺序即真实演出顺序，`waiting` 与 `aborted` 是边界态。
public enum EntrancePhase: String, Equatable, Sendable, CaseIterable {
    /// 还没开始（公主已在场，或场景刚重置）。
    case waiting
    /// 马车由远及近沿路径驶来，马匹奔跑、车轮旋转。
    case carriageApproaching
    /// 平滑减速至停止。
    case carriageStopping
    /// 车门打开。
    case doorOpening
    /// 公主走下马车。
    case princessExiting
    /// 公主到位，面向用户，马车马匹进入待机。
    case princessArrived
    /// 被中途打断（重置、报错、用户切走）。
    case aborted

    /// 演出阶段（非边界态）。
    public var isRunning: Bool {
        switch self {
        case .carriageApproaching, .carriageStopping, .doorOpening, .princessExiting:
            return true
        case .waiting, .princessArrived, .aborted:
            return false
        }
    }
}

/// 各阶段时长（秒）。默认值只是让流程可跑，真机调参只改这里。
public struct EntranceTimeline: Equatable, Sendable {
    public var approach: TimeInterval
    public var braking: TimeInterval
    public var door: TimeInterval
    public var walkingOut: TimeInterval

    public init(approach: TimeInterval = 6.0,
                braking: TimeInterval = 2.0,
                door: TimeInterval = 1.2,
                walkingOut: TimeInterval = 2.5) {
        self.approach = approach
        self.braking = braking
        self.door = door
        self.walkingOut = walkingOut
    }

    /// 阶段 → 该阶段应持续多久；边界态返回 0。
    public func duration(of phase: EntrancePhase) -> TimeInterval {
        switch phase {
        case .carriageApproaching: return approach
        case .carriageStopping: return braking
        case .doorOpening: return door
        case .princessExiting: return walkingOut
        case .waiting, .princessArrived, .aborted: return 0
        }
    }

    public var total: TimeInterval {
        approach + braking + door + walkingOut
    }

    /// 阶段顺序表（不含边界态），用来算"下一个该演什么"。
    public static let runningOrder: [EntrancePhase] = [
        .carriageApproaching, .carriageStopping, .doorOpening, .princessExiting,
    ]
}

public struct EntranceTransition: Equatable, Sendable {
    public let from: EntrancePhase
    public let to: EntrancePhase
    public let sequence: Int
    /// 该步在整条时间轴上的开始时刻（秒）。
    public let atTime: TimeInterval
}

public final class CarriageEntranceStateMachine {

    /// 允许的迁移。修改这里必须同时更新 Tests/CarriageEntranceTests。
    private static let allowed: [EntrancePhase: Set<EntrancePhase>] = [
        .waiting: [.carriageApproaching, .aborted],
        .carriageApproaching: [.carriageStopping, .aborted],
        .carriageStopping: [.doorOpening, .aborted],
        .doorOpening: [.princessExiting, .aborted],
        .princessExiting: [.princessArrived, .aborted],
        // 演完 / 被打断后只能"回到起点"（waiting）再重新入场，
        // 避免"到站了又自己开走"。
        .princessArrived: [.aborted, .waiting],
        .aborted: [.waiting],
    ]

    public private(set) var phase: EntrancePhase = .waiting
    /// 当前阶段已播放的秒数。
    public private(set) var elapsedInPhase: TimeInterval = 0
    public private(set) var history: [EntranceTransition] = []

    public let timeline: EntranceTimeline

    private var sequence = 0
    private var clock: TimeInterval = 0
    private var observers: [(EntranceTransition) -> Void] = []
    private var phaseObservers: [(EntrancePhase, TimeInterval) -> Void] = []

    public init(timeline: EntranceTimeline = EntranceTimeline()) {
        self.timeline = timeline
    }

    public var isRunning: Bool { phase.isRunning }

    /// 整条入场已走过的秒数（含当前阶段已过部分）。
    public var timeInEntrance: TimeInterval {
        guard phase != .waiting else { return 0 }
        return clock
    }

    public static func canTransition(from: EntrancePhase, to: EntrancePhase) -> Bool {
        allowed[from]?.contains(to) ?? false
    }

    public func addObserver(_ observer: @escaping (EntranceTransition) -> Void) {
        observers.append(observer)
    }

    /// 阶段入口回调：告诉你"刚进入哪个阶段、它有多长"，直接接动画播放用。
    public func addPhaseObserver(_ observer: @escaping (EntrancePhase, TimeInterval) -> Void) {
        phaseObservers.append(observer)
    }

    @discardableResult
    public func transition(to newPhase: EntrancePhase, reason: String = "") -> Bool {
        guard Self.canTransition(from: phase, to: newPhase) else { return false }
        let event = EntranceTransition(from: phase, to: newPhase,
                                       sequence: sequence, atTime: clock)
        sequence += 1
        phase = newPhase
        elapsedInPhase = 0
        history.append(event)
        for observer in observers { observer(event) }
        let duration = timeline.duration(of: newPhase)
        for observer in phaseObservers { observer(newPhase, duration) }
        return true
    }

    /// 开始入场。只有在 `waiting` 才有效，重复点击不会重播。
    @discardableResult
    public func start() -> Bool {
        clock = 0
        return transition(to: .carriageApproaching, reason: "entrance start")
    }

    /// 按真实时间的增量推进。返回值是本次推进"跨过"的阶段数，
    /// 便于调用方在掉帧时补齐触发（真机上 60 Hz 偶然缺一帧不该丢阶段）。
    @discardableResult
    public func advance(by delta: TimeInterval) -> Int {
        guard isRunning, delta > 0 else { return 0 }
        var remaining = delta
        var crossed = 0
        while remaining > 0, isRunning {
            let left = timeline.duration(of: phase) - elapsedInPhase
            if remaining < left {
                elapsedInPhase += remaining
                clock += remaining
                remaining = 0
                break
            }
            // 吃掉本阶段剩余时间，然后进入下一个阶段。
            clock += left
            remaining -= left
            elapsedInPhase = left
            guard let next = nextPhase(after: phase) else {
                // princessExiting 走完即到站。
                transition(to: .princessArrived, reason: "timeline complete")
                break
            }
            transition(to: next, reason: "timeline advance")
            crossed += 1
        }
        return crossed
    }

    /// 中途打断：重置按钮、报错、切后台都走这里。
    @discardableResult
    public func abort(reason: String) -> Bool {
        transition(to: .aborted, reason: reason)
    }

    /// 允许重新入场：只有到站或被打断之后才需要，`waiting` 时返回 false。
    @discardableResult
    public func reset() -> Bool {
        guard phase == .aborted || phase == .princessArrived else { return false }
        clock = 0
        elapsedInPhase = 0
        return transition(to: .waiting, reason: "entrance reset")
    }

    private func nextPhase(after phase: EntrancePhase) -> EntrancePhase? {
        guard let index = EntranceTimeline.runningOrder.firstIndex(of: phase) else {
            return nil
        }
        let nextIndex = index + 1
        guard nextIndex < EntranceTimeline.runningOrder.count else { return nil }
        return EntranceTimeline.runningOrder[nextIndex]
    }
}
