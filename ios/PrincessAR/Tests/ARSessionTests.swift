//
//  ARSessionTests.swift
//  PrincessAR-Tests
//
//  设备能力判定 + 会话控制器的错误路径（模拟器上 world tracking 不可用，
//  正好可以验证"不可用时不启动、并如实报错"这条硬要求）。
//

import ARKit
import AVFoundation
import XCTest
@testable import PrincessAR

final class ARAvailabilityTests: XCTestCase {

    func testEvaluatorMatrix() {
        XCTAssertEqual(ARAvailabilityEvaluator.evaluate(worldTrackingSupported: false,
                                                         cameraAuthorization: .authorized),
                       .unsupportedDevice)
        XCTAssertEqual(ARAvailabilityEvaluator.evaluate(worldTrackingSupported: true,
                                                         cameraAuthorization: .authorized),
                       .available)
        XCTAssertEqual(ARAvailabilityEvaluator.evaluate(worldTrackingSupported: true,
                                                         cameraAuthorization: .notDetermined),
                       .cameraNotDetermined)
        XCTAssertEqual(ARAvailabilityEvaluator.evaluate(worldTrackingSupported: true,
                                                         cameraAuthorization: .denied),
                       .cameraDenied)
        XCTAssertEqual(ARAvailabilityEvaluator.evaluate(worldTrackingSupported: true,
                                                         cameraAuthorization: .restricted),
                       .cameraRestricted)
    }

    func testOnlyAvailableCanStart() {
        XCTAssertTrue(ARAvailability.available.canStartSession)
        for state in [ARAvailability.unsupportedDevice, .cameraDenied,
                      .cameraNotDetermined, .cameraRestricted] {
            XCTAssertFalse(state.canStartSession)
        }
    }
}

final class ARSessionControllerTests: XCTestCase {

    final class MockSession: ARSessionBacking {
        weak var delegate: ARSessionDelegate?
        var runCount = 0
        var pauseCount = 0
        var currentFrame: ARFrame?
        var lastConfiguration: ARConfiguration?
        var lastOptions: ARSession.RunOptions = []

        func run(_ configuration: ARConfiguration, options: ARSession.RunOptions) {
            runCount += 1
            lastConfiguration = configuration
            lastOptions = options
        }

        func pause() { pauseCount += 1 }
    }

    func testSessionDelegateIsInstalledOnInit() {
        let mock = MockSession()
        let controller = ARSessionController(session: mock)
        XCTAssertTrue((mock.delegate as AnyObject?) === controller)
    }

    /// 模拟器 / 不支持 world tracking 的设备上必须拒绝启动，而不是假装启动。
    func testStartRefusesWhenUnavailable() {
        let controller = ARSessionController(session: MockSession())
        if ARAvailabilityEvaluator.current.canStartSession {
            // 真机环境：允许启动
            XCTAssertNoThrow(try controller.startSession())
        } else {
            XCTAssertThrowsError(try controller.startSession()) { error in
                guard case .notAvailable? = (error as? ARSessionController.SessionError) else {
                    return XCTFail("unexpected error: \(error)")
                }
            }
            XCTAssertFalse(controller.isRunning)
            XCTAssertNotNil(controller.lastError)
        }
    }

    func testPauseWithoutRunningIsNoop() {
        let mock = MockSession()
        let controller = ARSessionController(session: mock)
        controller.pauseSession()
        XCTAssertEqual(mock.pauseCount, 0)
        XCTAssertFalse(controller.isRunning)
    }

    func testPauseBroadcastsEventWhenRunning() throws {
        let mock = MockSession()
        guard ARAvailabilityEvaluator.current.canStartSession else {
            throw XCTSkip("requires real device with AR capabilities")
        }
        let controller = ARSessionController(session: mock)
        var events: [ARSessionController.Event] = []
        controller.addObserver { events.append($0) }
        try controller.startSession()
        XCTAssertTrue(controller.isRunning)
        controller.pauseSession()
        XCTAssertEqual(events, [.started, .paused])
    }

    func testHandleSessionErrorBroadcastsFailure() {
        let controller = ARSessionController(session: MockSession())
        var events: [ARSessionController.Event] = []
        controller.addObserver { events.append($0) }
        controller.handleSessionError(NSError(domain: "test", code: 42))
        XCTAssertEqual(events.count, 1)
        if case .failed = events[0] {
            // expected
        } else {
            XCTFail("expected .failed, got \(events[0])")
        }
    }

    func testDefaultConfigurationDetectsHorizontalPlanes() {
        let configuration = ARSessionController.makeConfiguration()
        XCTAssertTrue(configuration.planeDetection.contains(.horizontal))
        XCTAssertEqual(configuration.environmentTexturing, .automatic)
    }
}
