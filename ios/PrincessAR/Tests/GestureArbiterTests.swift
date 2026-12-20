//
//  GestureArbiterTests.swift
//  PrincessAR-Tests
//
//  手势冲突是 AR 应用最常见的"手感 bug"，这里用纯逻辑把规则钉死。
//

import XCTest
@testable import PrincessAR

final class GestureArbiterTests: XCTestCase {

    private let arbiter = GestureArbiter()

    func testAllowedIntentsPerState() {
        XCTAssertEqual(arbiter.allowedIntents(in: .loading), [])
        XCTAssertEqual(arbiter.allowedIntents(in: .detecting), [.placement])
        XCTAssertEqual(arbiter.allowedIntents(in: .ready), [.placement])
        XCTAssertEqual(arbiter.allowedIntents(in: .placed), [.rotation, .scale, .placement])
        XCTAssertEqual(arbiter.allowedIntents(in: .idle), [.rotation, .scale, .placement])
        XCTAssertEqual(arbiter.allowedIntents(in: .dancing), [.rotation, .scale])
        XCTAssertEqual(arbiter.allowedIntents(in: .entering), [])
        XCTAssertEqual(arbiter.allowedIntents(in: .error), [])
    }

    func testPlacementRejectedWhileDancing() {
        let decision = arbiter.decide(.placement, in: .dancing)
        XCTAssertFalse(decision.accepted)
        XCTAssertFalse(decision.reason.isEmpty)
    }

    func testRotationAllowedInEveryPlacedState() {
        for state in [SceneState.placed, .idle, .dancing] {
            XCTAssertTrue(arbiter.decide(.rotation, in: state).accepted)
            XCTAssertTrue(arbiter.decide(.scale, in: state).accepted)
        }
    }

    func testSecondGestureIsBlockedWhileOneIsActive() {
        let decision = arbiter.decide(.rotation, in: .idle, isAnotherGestureActive: true)
        XCTAssertFalse(decision.accepted)
    }

    func testRotationDeltaClamp() {
        XCTAssertEqual(arbiter.clampedRotationDelta(0.4), 0.4, accuracy: 0.0001)
        XCTAssertEqual(arbiter.clampedRotationDelta(99), .pi * 2, accuracy: 0.0001)
        XCTAssertEqual(arbiter.clampedRotationDelta(-99), -.pi * 2, accuracy: 0.0001)
    }

    func testScaleClamp() {
        XCTAssertEqual(arbiter.clampedScale(1.0), 1.0)
        XCTAssertEqual(arbiter.clampedScale(0.01), 0.5)
        XCTAssertEqual(arbiter.clampedScale(9.0), 2.0)
        XCTAssertEqual(arbiter.clampedScale(-3.0), 0.5)
        XCTAssertEqual(arbiter.clampedScale(.nan), 0.5)
    }
}
