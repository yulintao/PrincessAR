//
//  CompanionInteractionTests.swift
//  PrincessARTests
//
//  §45 复杂交互层：手势短语 / 语境路由 / 意图闸门 / 关系情绪 / 行为导演。
//  全部是纯值类型的测试，不碰 ARKit，模拟器上能跑。
//

import XCTest
@testable import PrincessAR

final class CompanionInteractionTests: XCTestCase {

    private func hasTap(_ events: [PhraseEvent]) -> Bool {
        events.contains { $0.phrase == HandPhrase.tap && $0.phase == PhrasePhase.ended }
    }

    private func hasDoubleTap(_ events: [PhraseEvent]) -> Bool {
        events.contains { $0.phrase == HandPhrase.doubleTap && $0.phase == PhrasePhase.ended }
    }

    // MARK: - 手势短语（时间才是语义）

    func testQuickPinchBecomesTap() {
        var recognizer = PhraseRecognizer()
        XCTAssertTrue(recognizer.feed(.pinch, at: 0).isEmpty, "按下瞬间不该立即出事件")
        XCTAssertTrue(hasTap(recognizer.feed(.neutral, at: 0.12)), "0.12 s 松开应该是一次点击")
    }

    func testTwoQuickPinchesBecomeDoubleTap() {
        var recognizer = PhraseRecognizer()
        _ = recognizer.feed(.pinch, at: 0)
        _ = recognizer.feed(.neutral, at: 0.10)
        _ = recognizer.feed(.pinch, at: 0.16)
        XCTAssertTrue(hasDoubleTap(recognizer.feed(.neutral, at: 0.26)),
                      "两次快速捏合应该合成双击，而不是两次点击")
    }

    func testHoldingPinchBecomesHoldOnce() {
        var recognizer = PhraseRecognizer()
        _ = recognizer.feed(.pinch, at: 0)
        let began = recognizer.feed(.pinch, at: 0.5)
        XCTAssertEqual(began.filter { $0.phrase == HandPhrase.hold && $0.phase == PhrasePhase.began }.count, 1)
        let stillHolding = recognizer.feed(.pinch, at: 0.9)
        XCTAssertFalse(stillHolding.contains { $0.phrase == HandPhrase.hold && $0.phase == PhrasePhase.began },
                       "长按只应该发一次 began")
        let released = recognizer.feed(.neutral, at: 1.2)
        XCTAssertTrue(released.contains { $0.phrase == HandPhrase.hold && $0.phase == PhrasePhase.ended })
    }

    func testGrabNeedsArmDelayBeforeDrag() {
        var recognizer = PhraseRecognizer()
        let immediate = recognizer.feed(.grab, at: 0)
        XCTAssertFalse(immediate.contains { $0.phrase == HandPhrase.drag }, "刚握拳不算拖拽，要防抖")
        let armed = recognizer.feed(.grab, at: 0.20, value: 0.05)
        XCTAssertTrue(armed.contains { $0.phrase == HandPhrase.drag && $0.phase == PhrasePhase.began })
    }

    func testPointEmitsAimImmediately() {
        var recognizer = PhraseRecognizer()
        let events = recognizer.feed(.point, at: 0, value: 0)
        XCTAssertTrue(events.contains { $0.phrase == HandPhrase.aim && $0.phase == PhrasePhase.began })
    }

    // MARK: - 语境路由（手势 × 目标 × 状态）

    func testDirectTapOnPrincessIsPetting() {
        var router = InteractionRouter()
        let context = StageContext(state: .idle, aiming: .princess, selected: nil, isBoarding: false)
        let intent = router.route(PhraseEvent(.tap, .ended), at: 2, context: context)
        XCTAssertEqual(intent, StageIntent.pet(.princess))
    }

    func testTapOnCarriageSummonsIt() {
        var router = InteractionRouter()
        let context = StageContext(state: .idle, aiming: .carriage)
        XCTAssertEqual(router.route(PhraseEvent(.tap, .ended), at: 2, context: context),
                       StageIntent.summonCarriage)
    }

    func testPointThenPinchIssuesACommand() {
        var router = InteractionRouter()
        let pointing = StageContext(state: .idle, aiming: .carriage)
        XCTAssertEqual(router.route(PhraseEvent(.aim, .began), at: 1.0, context: pointing),
                       StageIntent.select(.carriage))
        _ = router.route(PhraseEvent(.aim, .ended), at: 1.3, context: pointing)
        // 手指放下后 0.3 s 内捏一下：仍然是"指着马车下令"，而不是"唤马车"。
        XCTAssertEqual(router.route(PhraseEvent(.tap, .ended), at: 1.55, context: pointing),
                       StageIntent.command(.carriage))
    }

    func testAimMemoryExpires() {
        var router = InteractionRouter()
        let pointing = StageContext(state: .idle, aiming: .carriage)
        _ = router.route(PhraseEvent(.aim, .ended), at: 1.0, context: pointing)
        // 隔了 2 s 才捏：记忆过期，退回普通点击语义。
        XCTAssertEqual(router.route(PhraseEvent(.tap, .ended), at: 3.0, context: pointing),
                       StageIntent.summonCarriage)
    }

    func testDragMovesOnlyTheCarriage() {
        var router = InteractionRouter()
        let carriage = StageContext(state: .idle, aiming: .carriage)
        let dragged = router.route(PhraseEvent(.drag, .changed, value: 0.18), at: 1, context: carriage)
        guard case let .moveCarriage(dx)? = dragged else {
            return XCTFail("抓着马车拖应该产生 moveCarriage")
        }
        XCTAssertEqual(dx, 0.18, accuracy: 0.0001)

        let princess = StageContext(state: .idle, aiming: .princess)
        let grabbed = router.route(PhraseEvent(.drag, .began, value: 0.2), at: 1, context: princess)
        guard case .select? = grabbed else {
            return XCTFail("抓公主不该把她拖走，只应该选中")
        }
    }

    func testDoubleTapGreets() {
        var router = InteractionRouter()
        let context = StageContext(state: .idle, aiming: .princess)
        XCTAssertEqual(router.route(PhraseEvent(.doubleTap, .ended), at: 2, context: context),
                       StageIntent.greet)
    }

    // MARK: - 意图闸门（状态 + 冷却）

    func testDancingOnlyAllowsAffection() {
        let gate = IntentGate()
        XCTAssertTrue(gate.isAllowed(.pet(.princess), in: .dancing))
        XCTAssertTrue(gate.isAllowed(.greet, in: .dancing))
        XCTAssertFalse(gate.isAllowed(.moveCarriage(dx: 0.1), in: .dancing))
        XCTAssertFalse(gate.isAllowed(.nextCostume, in: .dancing), "跳舞时滑一下不该换衣服")
    }

    func testEnteringOnlyAllowsGreeting() {
        let gate = IntentGate()
        XCTAssertTrue(gate.isAllowed(.greet, in: .entering))
        XCTAssertFalse(gate.isAllowed(.pet(.princess), in: .entering))
    }

    func testDiscreteIntentHasCooldownButDragDoesNot() {
        var gate = IntentGate()
        XCTAssertTrue(gate.accept(.greet, in: .idle, at: 0))
        XCTAssertFalse(gate.accept(.greet, in: .idle, at: 0.1), "0.35 s 内不重复打招呼")
        XCTAssertTrue(gate.accept(.greet, in: .idle, at: 0.4))
        XCTAssertTrue(gate.accept(.moveCarriage(dx: 0.1), in: .idle, at: 0.45))
        XCTAssertTrue(gate.accept(.moveCarriage(dx: 0.2), in: .idle, at: 0.46), "拖动是连续动作，不能冷却")
    }

    // MARK: - 关系与情绪

    func testPettingRaisesAffinityAndIgnoringCutsPatience() {
        var mood = CompanionMoodState()
        let before = mood.affinity
        CompanionMood.apply(.petted, to: &mood, at: 10)
        XCTAssertGreaterThan(mood.affinity, before)

        let patience = mood.patience
        CompanionMood.apply(.ignored, to: &mood, at: 60)
        XCTAssertLessThan(mood.patience, patience)
        XCTAssertEqual(mood.lastInteraction, 10, "被冷落不算一次互动")
    }

    func testMoodStaysInsideUnitRange() {
        var mood = CompanionMoodState()
        for _ in 0..<80 { CompanionMood.apply(.boardedTogether, to: &mood, at: 1) }
        XCTAssertLessThanOrEqual(mood.affinity, 1)
        for _ in 0..<80 { CompanionMood.apply(.ignored, to: &mood, at: 2) }
        XCTAssertGreaterThanOrEqual(mood.patience, 0)
    }

    func testNeglectIsMeasuredFromLastInteraction() {
        var mood = CompanionMoodState()
        mood.lastInteraction = 100
        XCTAssertFalse(CompanionMood.isNeglected(mood, at: 120))
        XCTAssertTrue(CompanionMood.isNeglected(mood, at: 200))
    }

    func testToneTagReflectsMood() {
        var warm = CompanionMoodState()
        warm.affinity = 0.9
        XCTAssertEqual(CompanionMood.toneTag(warm), "亲密")
        var cold = CompanionMoodState()
        cold.affinity = 0.1
        XCTAssertEqual(CompanionMood.toneTag(cold), "生疏")
    }

    // MARK: - 行为导演

    func testEveryActHasADurationAndPriority() {
        for act in CharacterAct.allCases {
            XCTAssertGreaterThan(act.duration, 0, "\(act.rawValue) 必须有时长")
            XCTAssertGreaterThanOrEqual(act.priority, 0)
        }
        XCTAssertGreaterThan(CharacterAct.twirl.spin, 0, "转圈要真的转起来")
    }

    func testReactionToPettingFiresOnNextTick() {
        var director = BehaviorDirector()
        director.reset(at: 0)
        director.react(to: .petted)
        let decision = director.tick(mood: CompanionMoodState(),
                                     context: StageContext(state: .idle), at: 1)
        XCTAssertEqual(decision?.act, CharacterAct.shy)
    }

    func testAutonomousActWaitsForInterval() {
        var director = BehaviorDirector()
        director.reset(at: 0)
        XCTAssertNil(director.tick(mood: CompanionMoodState(),
                                   context: StageContext(state: .idle), at: 1),
                     "刚上场不该马上自己演戏")
        XCTAssertNotNil(director.tick(mood: CompanionMoodState(),
                                      context: StageContext(state: .idle), at: 20),
                        "过了间隔就该自己找事做")
    }

    func testLowPatienceRaisesBeckonWeight() {
        let director = BehaviorDirector()
        var unhappy = CompanionMoodState()
        unhappy.patience = 0.2
        let unhappyWeights = director.weights(for: unhappy, context: StageContext())
        XCTAssertGreaterThan(unhappyWeights[CharacterAct.beckon] ?? 0, 0, "耐心低时会主动招手喊你")

        let calmWeights = director.weights(for: CompanionMoodState(), context: StageContext())
        XCTAssertEqual(calmWeights[CharacterAct.beckon] ?? 0, 0, "关系正常时不该一直招手")
    }

    func testBoardingSuppressesBigMoves() {
        var mood = CompanionMoodState()
        mood.affinity = 0.9
        let director = BehaviorDirector()
        let context = StageContext(state: .idle, selected: .carriage, isBoarding: true)
        XCTAssertEqual(director.weights(for: mood, context: context)[CharacterAct.twirl] ?? 0, 0,
                       "站在马车上不能转圈，会穿模")
    }
}
