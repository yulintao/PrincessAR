//
//  InteractionRouter.swift
//  PrincessAR
//
//  语境路由：同一手势在不同情境下做不同的事。
//
//  这一层解决的是"指令太简单"的问题。真正的交互逻辑不是 `pinch -> 选中`，
//  而是：
//    · 先伸手**指**着她，再**捏**一下 → 她收到"过来/去那边"的指令；
//    · 直接捏一下 → 只是摸头（亲近值上升），不是命令；
//    · 捏住不放 → 她凑近、蹭你的手；
//    · 指着马车捏一下 → 她自己去上车；
//    · 握拳抓住马车拖 → 马车跟着手走；五指张开 → 场景缩放。
//  也就是说：**手势 × 目标 × 场景状态** 三者一起决定意图。
//

import Foundation

/// 场景里能被选中的东西。
enum StageTarget: String, CaseIterable, Equatable {
    case princess
    case horse
    case carriage
    case ground

    var displayName: String {
        switch self {
        case .princess: return "公主"
        case .horse: return "白马"
        case .carriage: return "马车"
        case .ground: return "地面"
        }
    }
}

/// 一次交互意图（交给 ViewModel 执行的高层动作）。
enum StageIntent: Equatable {
    /// 选中目标（高亮 + 后续手势作用在它身上）
    case select(StageTarget)
    /// 下令：让她走向目标 / 上马车
    case command(StageTarget)
    /// 摸头等亲昵动作（只影响关系，不改变位置）
    case pet(StageTarget)
    /// 打招呼（她回礼）
    case greet
    /// 唤起马车（把马车叫到面前）
    case summonCarriage
    /// 拖动马车（dx 为归一化位移）
    case moveCarriage(dx: Float)
    /// 缩放场景（factor 为倍率）
    case resize(factor: Float)
    case nextCostume
    case previousCostume

    /// 冷却表用的键：同一种意图在短时间内不重复触发。
    var key: String {
        switch self {
        case .select: return "select"
        case .command: return "command"
        case .pet: return "pet"
        case .greet: return "greet"
        case .summonCarriage: return "summon"
        case .moveCarriage: return "move"
        case .resize: return "resize"
        case .nextCostume: return "nextCostume"
        case .previousCostume: return "prevCostume"
        }
    }

    /// 只有"离散"意图需要冷却；连续型（拖动/缩放）不冷却，否则手感发涩。
    var isContinuous: Bool {
        switch self {
        case .moveCarriage, .resize, .select: return true
        default: return false
        }
    }
}

/// 路由需要的语境快照。
struct StageContext: Equatable {
    var state: SceneState
    /// 手指当前指着谁（射线选取结果）。
    var aiming: StageTarget?
    /// 已经选中的物体。
    var selected: StageTarget?
    /// 她是不是已经在车上。
    var isBoarding: Bool

    init(state: SceneState = .idle,
         aiming: StageTarget? = nil,
         selected: StageTarget? = nil,
         isBoarding: Bool = false) {
        self.state = state
        self.aiming = aiming
        self.selected = selected
        self.isBoarding = isBoarding
    }

    /// 手势作用的"有效目标"：指着谁就是谁，否则用已选中的。
    var effectiveTarget: StageTarget? { aiming ?? selected }
}

/// 手势 → 意图的路由器。带一点记忆：判断"刚才是不是在指"。
struct InteractionRouter {

    /// 指向结束后多久之内捏一下，仍算"指 + 捏"这个组合指令。
    var aimMemory: TimeInterval = 0.55

    private var lastAimTarget: StageTarget?
    private var lastAimAt: TimeInterval = -.greatestFiniteMagnitude

    /// 显式初始化：私有存储属性会把合成的成员初始化器降成 private。
    init() {}

    mutating func reset() {
        lastAimTarget = nil
        lastAimAt = -.greatestFiniteMagnitude
    }

    mutating func route(_ event: PhraseEvent, at time: TimeInterval, context: StageContext) -> StageIntent? {
        switch event.phrase {
        case .aim:
            // 指着谁就选中谁；松手后记住 0.55 s，等待可能的"捏合下令"。
            guard let target = context.effectiveTarget else { return nil }
            if event.phase == .ended {
                lastAimTarget = target
                lastAimAt = time
                return nil
            }
            return .select(target)

        case .tap:
            guard event.phase == .ended else { return nil }
            guard let target = context.effectiveTarget else { return nil }
            // 指 + 捏 = 下令；纯捏 = 摸头。
            if let aimed = lastAimTarget, time - lastAimAt <= aimMemory, aimed == target {
                lastAimTarget = nil
                return .command(target)
            }
            switch target {
            case .princess:
                return .pet(.princess)
            case .carriage:
                return .summonCarriage
            case .horse, .ground:
                return .select(target)
            }

        case .doubleTap:
            guard event.phase == .ended, let target = context.effectiveTarget else { return nil }
            switch target {
            case .princess: return .greet
            case .carriage: return .summonCarriage
            case .horse, .ground: return nil
            }

        case .hold:
            guard event.phase == .began, let target = context.effectiveTarget else { return nil }
            switch target {
            case .princess: return .pet(.princess)
            case .carriage: return .summonCarriage
            case .horse, .ground: return nil
            }

        case .drag:
            // 只有抓着马车才平移；抓别的先只做选中，避免误拖主角。
            guard context.effectiveTarget == StageTarget.carriage else {
                return event.phase == .began ? .select(.carriage) : nil
            }
            guard event.phase != .ended else { return nil }
            return .moveCarriage(dx: event.value)

        case .spread:
            guard event.phase != .ended else { return nil }
            return .resize(factor: event.value)
        }
    }
}

/// 意图闸门：状态合法性 + 冷却。防止"手一抖连开三个面板"。
struct IntentGate {

    /// 离散意图的最短重复间隔。
    var repeatInterval: TimeInterval = 0.35
    private var lastFired: [String: TimeInterval] = [:]

    /// 显式初始化：私有存储属性会把合成的成员初始化器降成 private。
    init() {}

    mutating func reset() {
        lastFired.removeAll()
    }

    /// 这个状态下允许哪些意图。跳舞时只允许亲昵/打招呼，不允许搬动场景。
    func isAllowed(_ intent: StageIntent, in state: SceneState) -> Bool {
        switch state {
        case .loading, .error, .detecting, .ready:
            return false
        case .entering:
            // 入场动画期间只允许打招呼，避免打断走位
            if case .greet = intent { return true }
            return false
        case .dancing:
            switch intent {
            case .pet, .greet: return true
            default: return false
            }
        case .placed, .idle:
            return true
        }
    }

    mutating func accept(_ intent: StageIntent, in state: SceneState, at time: TimeInterval) -> Bool {
        guard isAllowed(intent, in: state) else { return false }
        if intent.isContinuous { return true }
        if let last = lastFired[intent.key], time - last < repeatInterval { return false }
        lastFired[intent.key] = time
        return true
    }
}
