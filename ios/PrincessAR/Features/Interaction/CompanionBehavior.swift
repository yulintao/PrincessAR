//
//  CompanionBehavior.swift
//  PrincessAR
//
//  角色行为层：动作库 + 关系值 + 自主行为。
//
//  用户反馈"不要简简单单的指令，要有复杂的交互逻辑"，落点就在这里：
//  她不是一个只会播放 dance 的模型，而是一个有状态的角色——
//    · 你摸头，她害羞；你打招呼，她行礼回你；
//    · 长时间不理她，她会张望、招手喊你；
//    · 关系值高了，她会得意地转圈；
//    · 跳舞的时候叫她，她会打断舞步先应你。
//  行为由「关系值 × 精力 × 场景状态」共同加权选出，而不是随机播动画。
//

import Foundation

/// 她的动作库。`clip` 为 nil 表示走程序化动作（转身/位移），
/// 有值则播对应动作资源（`idle` / `walk` / `file:` 前缀的外部 USDZ）。
enum CharacterAct: String, CaseIterable, Equatable {
    case greet      // 问安：轻轻颔首
    case curtsy     // 行礼：提裙微蹲
    case twirl      // 转圈：裙摆打开
    case wave       // 挥手
    case beckon     // 招手喊你过来
    case nod        // 点头应下
    case shy        // 害羞：低头侧身
    case proud      // 得意：抬下巴
    case lookAround // 张望
    case settle     // 静立收势

    var displayName: String {
        switch self {
        case .greet: return "向你问安"
        case .curtsy: return "提裙行礼"
        case .twirl: return "转了个圈"
        case .wave: return "挥手"
        case .beckon: return "招手喊你"
        case .nod: return "点头"
        case .shy: return "害羞地低下头"
        case .proud: return "得意地抬起下巴"
        case .lookAround: return "四下张望"
        case .settle: return "安静站着"
        }
    }

    /// 播放用的动作资源；nil = 只做程序化位移/转身。
    var clip: String? {
        switch self {
        case .twirl: return "idle"
        case .curtsy: return "idle"
        default: return nil
        }
    }

    var duration: TimeInterval {
        switch self {
        case .greet, .nod: return 1.2
        case .curtsy: return 2.4
        case .twirl: return 2.0
        case .wave, .beckon: return 1.8
        case .shy, .proud: return 1.6
        case .lookAround: return 2.2
        case .settle: return 1.0
        }
    }

    /// 优先级高的会打断低的（比如"叫她"能打断张望）。
    var priority: Int {
        switch self {
        case .settle: return 0
        case .lookAround, .proud, .shy: return 1
        case .wave, .beckon, .nod: return 2
        case .greet, .curtsy, .twirl: return 3
        }
    }

    /// 转圈这类动作要真的转起来（弧度）。0 = 不转。
    var spin: Float {
        self == .twirl ? .pi * 2 : 0
    }

    /// 对关系值的影响。
    var affinityDelta: Float {
        switch self {
        case .greet, .curtsy, .twirl: return 0.02
        case .wave, .beckon, .shy: return 0.01
        case .proud: return 0.015
        case .lookAround: return -0.02
        case .nod, .settle: return 0
        }
    }
}

/// 关系/情绪状态。0–1。
struct CompanionMoodState: Equatable {
    /// 亲近值：越高越愿意主动表演、回应越快。
    var affinity: Float = 0.35
    /// 精力：跳舞、长时间互动会掉。
    var energy: Float = 0.82
    /// 耐心：被冷落、被反复折腾会掉；掉了会走开/张望。
    var patience: Float = 1.0
    /// 最后一次被打扰的时间（用于判断"被冷落"）。
    var lastInteraction: TimeInterval = 0

    func clamped() -> CompanionMoodState {
        var copy = self
        copy.affinity = min(max(copy.affinity, 0), 1)
        copy.energy = min(max(copy.energy, 0), 1)
        copy.patience = min(max(copy.patience, 0), 1)
        return copy
    }
}

/// 会影响她情绪的事件。
enum MoodEvent: String, CaseIterable, Equatable {
    case petted
    case greeted
    case dancedWith
    case boardedTogether
    case commanded
    case ignored
    case startled

    /// 该事件立刻触发的回应动作。
    var reaction: CharacterAct? {
        switch self {
        case .petted: return .shy
        case .greeted: return .curtsy
        case .dancedWith: return .twirl
        case .boardedTogether: return .nod
        case .commanded: return .nod
        case .ignored: return .lookAround
        case .startled: return .greet
        }
    }
}

/// 情绪规则（纯函数，好测）。
struct CompanionMood {

    static func apply(_ event: MoodEvent, to state: inout CompanionMoodState, at time: TimeInterval) {
        switch event {
        case .petted:
            state.affinity += 0.04
            state.patience = min(state.patience + 0.05, 1)
        case .greeted:
            state.affinity += 0.03
            state.energy = max(state.energy - 0.01, 0)
        case .dancedWith:
            state.affinity += 0.06
            state.energy = max(state.energy - 0.08, 0)
        case .boardedTogether:
            state.affinity += 0.08
        case .commanded:
            state.affinity += 0.01
            state.patience = max(state.patience - 0.03, 0)
        case .ignored:
            state.patience = max(state.patience - 0.08, 0)
            state.affinity -= 0.02
        case .startled:
            state.patience = max(state.patience - 0.05, 0)
        }
        if event != .ignored {
            state.lastInteraction = time
        }
        state = state.clamped()
    }

    /// 随时间自然回落：精力慢慢回，亲近值超过 0.5 会缓慢掉落，冷落会掉耐心。
    static func decay(_ state: inout CompanionMoodState, dt: TimeInterval, at time: TimeInterval) {
        guard dt > 0 else { return }
        let seconds = Float(min(dt, 30))
        state.energy = min(state.energy + 0.004 * seconds, 1)
        if state.affinity > 0.5 {
            state.affinity = max(state.affinity - 0.0015 * seconds, 0)
        }
        let idleFor = time - state.lastInteraction
        if idleFor > 45 {
            state.patience = max(state.patience - 0.002 * seconds, 0)
        }
        state = state.clamped()
    }

    /// 是否被冷落了（自主行为会据此挑"招手/张望"）。
    static func isNeglected(_ state: CompanionMoodState, at time: TimeInterval) -> Bool {
        time - state.lastInteraction > 40
    }

    /// 给她的台词/语气用的一句话。
    static func line(for state: CompanionMoodState) -> String {
        if state.patience < 0.25 { return "她别过脸，好像有点不乐意了。" }
        if state.energy < 0.25 { return "她有点累了，靠在你身边喘气。" }
        if state.affinity > 0.75 { return "她眼里有光，正等着你夸她。" }
        if state.affinity < 0.25 { return "她还不太熟，安静地看着你。" }
        return "她看着你，等你开口。"
    }

    /// 喂给 AI 人设的语气标签。
    static func toneTag(_ state: CompanionMoodState) -> String {
        if state.affinity > 0.75 { return "亲密" }
        if state.affinity < 0.25 { return "生疏" }
        if state.patience < 0.3 { return "闹脾气" }
        if state.energy < 0.3 { return "疲倦" }
        return "温和"
    }
}

/// 一次自主行为的决策结果（带原因，方便调试和展示）。
struct BehaviorDecision: Equatable {
    var act: CharacterAct
    var reason: String
    /// 是她自己想做的（true），还是回应你的动作（false）。
    /// 自主行为不能打字幕、不能打断走位，否则 UI 测试和真机手感都会被搅乱。
    var spontaneous: Bool = true
}

/// 行为导演：决定"她现在该做什么"。纯值 + 固定种子，测试可复现。
struct BehaviorDirector {

    /// 两次自主表演之间的基准间隔。
    var idleInterval: TimeInterval = 12
    /// 同一个动作的最短冷却。
    var actCooldown: TimeInterval = 5

    private var lastActAt: [CharacterAct: TimeInterval] = [:]
    private var nextIdleAt: TimeInterval = -1
    /// 待播的回应动作（被摸头→害羞）：下一次 tick 立刻执行。
    private var pendingReaction: CharacterAct?
    private var seed: UInt64 = 0x9E37_79B9_7F4A_7C15

    /// 显式初始化：私有存储属性会把合成的成员初始化器降成 private。
    init() {}

    mutating func reset(at time: TimeInterval) {
        lastActAt.removeAll()
        pendingReaction = nil
        nextIdleAt = time + idleInterval
    }

    /// 情绪事件 → 安排一个即时回应。
    mutating func react(to event: MoodEvent) {
        guard let act = event.reaction else { return }
        // 高优先级的回应才抢得掉当前动作。
        if let pending = pendingReaction, pending.priority > act.priority { return }
        pendingReaction = act
    }

    /// 各动作的权重。权重为 0 表示当前不该出现。
    func weights(for mood: CompanionMoodState, context: StageContext) -> [CharacterAct: Float] {
        var w: [CharacterAct: Float] = [:]
        // 基础：关系越好越爱表现；精力低就只想歇着。
        w[.wave] = 0.6 + mood.affinity
        w[.twirl] = mood.affinity * (mood.energy > 0.4 ? 1.4 : 0.1)
        w[.proud] = mood.affinity * 1.1
        w[.settle] = (1 - mood.energy) * 2.0 + 0.3
        w[.lookAround] = (1 - mood.patience) * 2.2
        w[.beckon] = 0
        w[.greet] = 0.2
        w[.curtsy] = 0.1
        w[.nod] = 0
        w[.shy] = 0

        // 耐心掉到一半以下 → 主动招手喊人。
        if mood.patience < 0.5 {
            w[.beckon] = 2.4
        }
        // 已经在车上 / 入场中：不做大动作，免得穿模。
        if context.isBoarding || context.state == .entering {
            w[.twirl] = 0
            w[.wave] = 0.2
            w[.lookAround] = 0.3
        }
        return w
    }

    /// 每一拍调用一次（1 Hz 足够）。
    mutating func tick(mood: CompanionMoodState, context: StageContext, at time: TimeInterval) -> BehaviorDecision? {
        if nextIdleAt < 0 { nextIdleAt = time + idleInterval }

        // 1) 待播的回应动作优先，立刻给。
        if let act = pendingReaction, isOffCooldown(act, at: time) {
            pendingReaction = nil
            mark(act, at: time)
            return BehaviorDecision(act: act, reason: "回应你刚才的动作", spontaneous: false)
        }

        // 2) 还没到自主表演的时间点。
        guard time >= nextIdleAt else { return nil }
        // 入场/上手过程不插戏。
        guard context.state == .idle || context.state == .placed || context.state == .dancing else {
            nextIdleAt = time + idleInterval
            return nil
        }

        // 3) 按权重挑一个（过滤冷却）。被冷落超过 40 s 时额外抬一手"招手"。
        var table = weights(for: mood, context: context)
        if CompanionMood.isNeglected(mood, at: time) {
            table[.beckon] = (table[.beckon] ?? 0) + 2.6
        }
        table = table.filter { $0.value > 0 && isOffCooldown($0.key, at: time) }
        guard let picked = pick(from: table) else {
            nextIdleAt = time + idleInterval
            return nil
        }
        mark(picked, at: time)
        // 下次的间隔带 ±30% 抖动，别像节拍器。
        let jitter = 0.7 + TimeInterval(nextRandomUnit()) * 0.6
        nextIdleAt = time + idleInterval * jitter
        return BehaviorDecision(act: picked, reason: mood.affinity > 0.6 ? "关系已经很熟了" : "自己找点事做", spontaneous: true)
    }

    // MARK: - 内部

    private func isOffCooldown(_ act: CharacterAct, at time: TimeInterval) -> Bool {
        guard let last = lastActAt[act] else { return true }
        return time - last >= actCooldown
    }

    private mutating func mark(_ act: CharacterAct, at time: TimeInterval) {
        lastActAt[act] = time
    }

    private mutating func pick(from table: [CharacterAct: Float]) -> CharacterAct? {
        guard !table.isEmpty else { return nil }
        let total = table.values.reduce(0, +)
        guard total > 0 else { return nil }
        var roll = Float(nextRandomUnit()) * total
        for act in CharacterAct.allCases {
            guard let weight = table[act] else { continue }
            roll -= weight
            if roll <= 0 { return act }
        }
        return table.keys.first
    }

    /// 固定种子的 LCG：测试里结果可复现。
    private mutating func nextRandomUnit() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double((seed >> 33) & 0xFFFF_FFFF) / Double(UInt32.max)
    }
}
