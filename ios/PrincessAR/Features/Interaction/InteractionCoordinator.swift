//
//  InteractionCoordinator.swift
//  PrincessAR
//
//  交互总调度：手势短语 → 语境意图 → 关系/情绪 → 行为。
//
//  这一层是"复杂交互逻辑"的落点。它把三件原本分散的事拧在一起：
//    1. PhraseRecognizer 负责"手势在时间上是什么意思"；
//    2. InteractionRouter 负责"这个意思在当前语境里该做什么"；
//    3. BehaviorDirector + CompanionMood 负责"她怎么回应、心情怎么变"。
//  对外只暴露 hand / tap / tick 三个入口，ViewModel 不需要知道内部细节。
//

import Foundation

@MainActor
final class InteractionCoordinator {

    private(set) var mood = CompanionMoodState()
    private(set) var selected: StageTarget?
    /// 最近一次识别出的手势短语（HUD 可以显示"捏住中…"）。
    private(set) var lastPhrase: HandPhrase?

    private var recognizer = PhraseRecognizer()
    private var router = InteractionRouter()
    private var gate = IntentGate()
    private var director = BehaviorDirector()
    private var lastTickAt: TimeInterval = -1

    /// 意图出口：ViewModel 在这里执行真正的场景动作。
    var onIntent: ((StageIntent) -> Void)?
    /// 自主行为的出口：ViewModel 在这里播动作 / 更新提示。
    var onAct: ((CharacterAct, String, Bool) -> Void)?

    init() {
        director.reset(at: 0)
    }

    // MARK: - 入口

    /// 喂一帧手势（来自 MediaPipe 或任何 21 点后端）。
    func hand(_ gesture: HandGesture, at time: TimeInterval, value: Float = 0, context: StageContext) {
        let events = recognizer.feed(gesture, at: time, value: value)
        for event in events {
            lastPhrase = event.phrase
            dispatch(event, at: time, context: context)
        }
    }

    /// 直接点选（触屏路径，没有手部关键点时用）。
    func tap(on target: StageTarget, at time: TimeInterval, context: StageContext) {
        var ctx = context
        ctx.aiming = target
        dispatch(PhraseEvent(.tap, .ended), at: time, context: ctx)
    }

    /// 外部事件（开始跳舞、一起上车等）也能改关系值。
    func note(_ event: MoodEvent, at time: TimeInterval) {
        CompanionMood.apply(event, to: &mood, at: time)
        director.react(to: event)
    }

    /// 每秒一拍：自然衰减 + 自主行为。
    @discardableResult
    func tick(at time: TimeInterval, context: StageContext) -> CharacterAct? {
        let dt = lastTickAt < 0 ? 0 : time - lastTickAt
        lastTickAt = time
        CompanionMood.decay(&mood, dt: dt, at: time)

        guard let decision = director.tick(mood: mood, context: context, at: time) else { return nil }
        mood.affinity += decision.act.affinityDelta
        mood = mood.clamped()
        onAct?(decision.act, decision.reason, decision.spontaneous)
        return decision.act
    }

    func reset(at time: TimeInterval) {
        recognizer.reset()
        router.reset()
        gate.reset()
        director.reset(at: time)
        lastTickAt = time
        selected = nil
        lastPhrase = nil
    }

    // MARK: - 内部

    private func dispatch(_ event: PhraseEvent, at time: TimeInterval, context: StageContext) {
        guard let intent = router.route(event, at: time, context: context) else { return }
        guard gate.accept(intent, in: context.state, at: time) else { return }

        switch intent {
        case let .select(target):
            selected = target
        default:
            break
        }

        // 手势本身也在改变她的心情：摸头是亲近，被指挥是被指挥。
        switch intent {
        case .pet:
            CompanionMood.apply(.petted, to: &mood, at: time)
            director.react(to: .petted)
        case .greet:
            CompanionMood.apply(.greeted, to: &mood, at: time)
            director.react(to: .greeted)
        case .command, .summonCarriage:
            CompanionMood.apply(.commanded, to: &mood, at: time)
            director.react(to: .commanded)
        case .moveCarriage, .resize, .select:
            mood.lastInteraction = time
        case .nextCostume, .previousCostume:
            mood.lastInteraction = time
        }

        onIntent?(intent)
    }
}
