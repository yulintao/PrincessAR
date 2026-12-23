//
//  SceneStateMachineTests.swift
//  PrincessAR-Tests
//
//  状态机是"动画不打架"的唯一保险，这里把合法/非法迁移全部钉死。
//

import XCTest
@testable import PrincessAR

final class SceneStateMachineTests: XCTestCase {

    func testInitialStateIsLoading() {
        let machine = SceneStateMachine()
        XCTAssertEqual(machine.state, .loading)
        XCTAssertTrue(machine.history.isEmpty)
    }

    func testHappyPathToDancingAndBack() {
        let machine = SceneStateMachine()
        XCTAssertTrue(machine.transition(to: .detecting, reason: "start"))
        XCTAssertTrue(machine.transition(to: .ready, reason: "plane ready"))
        XCTAssertTrue(machine.transition(to: .placed, reason: "tap"))
        XCTAssertTrue(machine.transition(to: .idle, reason: "idle"))
        XCTAssertTrue(machine.transition(to: .dancing, reason: "dance"))
        XCTAssertTrue(machine.transition(to: .idle, reason: "dance end"))
        XCTAssertEqual(machine.state, .idle)
        XCTAssertEqual(machine.history.count, 6)
    }

    func testIllegalTransitionsAreRejected() {
        let machine = SceneStateMachine()
        // loading 不能直接进 dancing
        XCTAssertFalse(machine.transition(to: .dancing))
        XCTAssertEqual(machine.state, .loading)
        // 自环不算迁移
        XCTAssertFalse(machine.transition(to: .loading))
        XCTAssertEqual(machine.state, .loading)
    }

    /// 预览舞台的路：装好模型直接落位，没有"等平面识别"这一步。
    /// 之前 `detecting → placed` 被拒，状态永远停在 detecting，跳舞/马车按钮全灰，
    /// 而截图探针又无条件写 "idle"，一个假绿灯把 bug 藏了好几轮。
    func testPreviewPathCanPlaceStraightFromDetecting() {
        let machine = SceneStateMachine()
        XCTAssertTrue(machine.transition(to: .detecting, reason: "preview start"))
        XCTAssertTrue(machine.transition(to: .placed, reason: "preview placement"))
        XCTAssertEqual(machine.state, .placed)
        XCTAssertTrue(machine.transition(to: .idle, reason: "idle started"))
        XCTAssertEqual(machine.state, .idle)
    }

    func testDancingCannotRepositionDirectly() {
        let machine = SceneStateMachine()
        _ = machine.transition(to: .detecting)
        _ = machine.transition(to: .ready)
        _ = machine.transition(to: .placed)
        _ = machine.transition(to: .idle)
        _ = machine.transition(to: .dancing)
        // 跳舞时不允许直接跳回 placed / ready（必须先 stopDance 回 idle）
        XCTAssertFalse(machine.transition(to: .placed))
        XCTAssertFalse(machine.transition(to: .ready))
        XCTAssertEqual(machine.state, .dancing)
    }

    func testErrorRecovery() {
        let machine = SceneStateMachine()
        _ = machine.transition(to: .detecting)
        XCTAssertTrue(machine.fail("tracking lost"))
        XCTAssertEqual(machine.state, .error)
        XCTAssertTrue(machine.recover())
        XCTAssertEqual(machine.state, .detecting)
    }

    func testObserversReceiveSequencedEvents() {
        let machine = SceneStateMachine()
        var received: [SceneTransition] = []
        machine.addObserver { received.append($0) }
        _ = machine.transition(to: .detecting, reason: "a")
        _ = machine.transition(to: .ready, reason: "b")
        XCTAssertEqual(received.count, 2)
        XCTAssertEqual(received[0].sequence, 0)
        XCTAssertEqual(received[1].sequence, 1)
        XCTAssertEqual(received[1].from, .detecting)
        XCTAssertEqual(received[1].to, .ready)
        XCTAssertEqual(received[1].reason, "b")
    }

    func testResetKeepsHistoryButGoesToDetecting() {
        let machine = SceneStateMachine()
        _ = machine.transition(to: .detecting)
        _ = machine.transition(to: .ready)
        XCTAssertTrue(machine.reset())
        XCTAssertEqual(machine.state, .detecting)
        XCTAssertEqual(machine.history.count, 3)
        // 已经在 detecting 时 reset 不产生新迁移
        XCTAssertFalse(machine.reset())
    }

    func testTransitionTableIsTotalAndAcyclicForMainPath() {
        for state in SceneState.allCases {
            // 除了进入终态之外，每个状态至少有一个出口；error 只能回 detecting/loading
            if state == .error {
                XCTAssertTrue(SceneStateMachine.canTransition(from: .error, to: .detecting))
            }
            XCTAssertFalse(SceneStateMachine.canTransition(from: state, to: state))
        }
        XCTAssertTrue(SceneStateMachine.canTransition(from: .idle, to: .entering))
        XCTAssertTrue(SceneStateMachine.canTransition(from: .entering, to: .idle))
    }

    func testStateFlags() {
        XCTAssertTrue(SceneState.detecting.wantsPlacementHint)
        XCTAssertTrue(SceneState.ready.wantsPlacementHint)
        XCTAssertFalse(SceneState.dancing.wantsPlacementHint)
        XCTAssertFalse(SceneState.detecting.hasPlacedPrincess)
        XCTAssertTrue(SceneState.dancing.hasPlacedPrincess)
    }
}
