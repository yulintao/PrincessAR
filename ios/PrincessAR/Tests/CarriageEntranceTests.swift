//
//  CarriageEntranceTests.swift
//  PrincessAR-Tests
//
//  P3 入场状态机的逻辑测试。这里测的是"流程对不对"，不是"马车好不好看"——
//  真机验收仍然只能在 iPhone 上做（docs/testing.md 第 5 节）。
//

import XCTest
@testable import PrincessAR

final class CarriageEntranceTests: XCTestCase {

    private func makeMachine(_ timeline: EntranceTimeline = EntranceTimeline()) -> CarriageEntranceStateMachine {
        CarriageEntranceStateMachine(timeline: timeline)
    }

    // MARK: - 基本迁移

    func testStartsInWaitingAndOnlyStartBeginsTheShow() {
        let machine = makeMachine()
        XCTAssertEqual(machine.phase, .waiting)
        XCTAssertFalse(machine.isRunning)

        XCTAssertTrue(machine.start())
        XCTAssertEqual(machine.phase, .carriageApproaching)
        XCTAssertTrue(machine.isRunning)

        // 重复点击"入场"不能重播，否则马车会往回跳。
        XCTAssertFalse(machine.start())
        XCTAssertEqual(machine.history.count, 1)
    }

    func testAdvanceWalksThroughEveryPhaseInOrder() {
        let machine = makeMachine(EntranceTimeline(approach: 3, braking: 1, door: 0.5, walkingOut: 1.5))
        XCTAssertTrue(machine.start())

        var seen: [EntrancePhase] = [machine.phase]
        var guard_ = 0
        while machine.isRunning && guard_ < 100 {
            machine.advance(by: 0.25)
            if let last = seen.last, last != machine.phase, machine.phase.isRunning {
                seen.append(machine.phase)
            }
            guard_ += 1
        }

        XCTAssertEqual(seen, EntranceTimeline.runningOrder)
        XCTAssertEqual(machine.phase, .princessArrived)
        XCTAssertFalse(machine.isRunning)
    }

    func testSingleLargeDeltaCrossesMultiplePhases() {
        // 掉帧/后台回来时一次推进很大，不能把中间阶段吞掉。
        let machine = makeMachine(EntranceTimeline(approach: 1, braking: 1, door: 1, walkingOut: 1))
        XCTAssertTrue(machine.start())

        let crossed = machine.advance(by: 100)
        XCTAssertEqual(crossed, 3, "应跨过 stopping / door / exiting 三个阶段")
        XCTAssertEqual(machine.phase, .princessArrived)
        XCTAssertEqual(machine.history.map(\.to),
                       [.carriageApproaching, .carriageStopping, .doorOpening, .princessExiting, .princessArrived])
    }

    func testPhaseDurationMatchesTimeline() {
        let timeline = EntranceTimeline(approach: 6, braking: 2, door: 1.2, walkingOut: 2.5)
        let machine = makeMachine(timeline)
        var durs: [EntrancePhase: TimeInterval] = [:]
        machine.addPhaseObserver { phase, duration in durs[phase] = duration }
        machine.start()

        XCTAssertEqual(durs[.carriageApproaching], 6)
        XCTAssertEqual(timeline.duration(of: .princessArrived), 0)
        XCTAssertEqual(timeline.total, 11.7, accuracy: 0.0001)
    }

    // MARK: - 打断与重播

    func testAbortMidwayStopsTheShow() {
        let machine = makeMachine(EntranceTimeline(approach: 5, braking: 1, door: 1, walkingOut: 1))
        machine.start()
        machine.advance(by: 2)
        XCTAssertEqual(machine.phase, .carriageApproaching)

        XCTAssertTrue(machine.abort(reason: "user reset"))
        XCTAssertEqual(machine.phase, .aborted)
        XCTAssertFalse(machine.isRunning)

        // 已中止后继续推进不应再动。
        XCTAssertEqual(machine.advance(by: 10), 0)
        XCTAssertEqual(machine.phase, .aborted)
    }

    func testAbortTwiceIsRejectedNotCrashing() {
        let machine = makeMachine()
        machine.start()
        XCTAssertTrue(machine.abort(reason: "first"))
        XCTAssertFalse(machine.abort(reason: "second"))
    }

    func testResetOnlyFromTerminalStatesAndAllowsReplay() {
        let machine = makeMachine(EntranceTimeline(approach: 1, braking: 1, door: 1, walkingOut: 1))
        XCTAssertFalse(machine.reset(), "waiting 状态下 reset 无意义")

        machine.start()
        XCTAssertFalse(machine.reset(), "演出中不允许 reset，必须先 abort")
        machine.abort(reason: "scene reset")
        XCTAssertTrue(machine.reset())
        XCTAssertEqual(machine.phase, .waiting)
        XCTAssertEqual(machine.timeInEntrance, 0)

        XCTAssertTrue(machine.start(), "回到起点后应能重新入场")
    }

    func testCannotJumpStraightToArrived() {
        let machine = makeMachine()
        XCTAssertFalse(CarriageEntranceStateMachine.canTransition(from: .waiting, to: .princessArrived))
        XCTAssertFalse(machine.transition(to: .princessArrived))
        XCTAssertEqual(machine.phase, .waiting)
    }

    func testHistoryRecordsSequenceAndTimestamps() {
        let machine = makeMachine(EntranceTimeline(approach: 2, braking: 1, door: 1, walkingOut: 1))
        machine.start()
        machine.advance(by: 2.5)
        XCTAssertEqual(machine.phase, .carriageStopping)

        XCTAssertEqual(machine.history.count, 2)
        XCTAssertEqual(machine.history[1].sequence, 1)
        XCTAssertEqual(machine.history[1].atTime, 2.0, accuracy: 0.0001)
        XCTAssertEqual(machine.timeInEntrance, 2.5, accuracy: 0.0001)
    }

    // MARK: - 与 SceneStateMachine 的联动契约

    func testRunningPhasesReportThemselvesAsRunning() {
        for phase in EntrancePhase.allCases {
            let running = phase.isRunning
            XCTAssertEqual(running, [.carriageApproaching, .carriageStopping,
                                     .doorOpening, .princessExiting].contains(phase), "\(phase)")
        }
    }

    func testEntranceMapsOntoSceneStateEntering() {
        // 入场期间场景状态必须是 .entering；演完回到 .idle。这条防的是
        // "马车在放、UI 却在 prompt 放置"这类状态错位。
        let scene = SceneStateMachine(initialState: .idle)
        let entrance = makeMachine(EntranceTimeline(approach: 1, braking: 1, door: 1, walkingOut: 1))
        entrance.addPhaseObserver { phase, _ in
            switch phase {
            case .carriageApproaching, .carriageStopping, .doorOpening, .princessExiting:
                // 入场期间进 .entering；已经在 .entering 时再进一次是幂等的，
                // 这里只要求"绝不落到别的状态"。
                if scene.state != .entering {
                    XCTAssertTrue(scene.transition(to: .entering, reason: "entrance \(phase)"))
                }
            case .princessArrived:
                XCTAssertTrue(scene.transition(to: .idle, reason: "entrance arrived"))
            case .waiting, .aborted:
                break
            }
        }

        entrance.start()
        entrance.advance(by: 10)
        XCTAssertEqual(entrance.phase, .princessArrived)
        XCTAssertEqual(scene.state, .idle)
    }
}
