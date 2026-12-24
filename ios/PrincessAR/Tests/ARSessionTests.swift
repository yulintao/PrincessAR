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
        // 现在故意关掉实时环境贴图：它是 AR 里最费电的一项，
        // 而我们的角色材质是烘焙好的，固定环境光就够（见 §32 省电）。
        XCTAssertEqual(configuration.environmentTexturing, .none)
        XCTAssertTrue(configuration.frameSemantics.isEmpty, "只要位姿，不要语义帧")
    }
}

//
//  真机黑屏的根因测试（第 23 节）
//
//  用户装到 iPhone 上看到的是"黑屏 + AR 不可用"。根因是：
//  `startSession()` 在 `.cameraNotDetermined` 时直接拒绝启动，而相机授权弹窗
//  恰恰是 `session.run` 才触发的——于是弹窗永不出现，ARView 停在纯黑。
//  下面几条把"先申请、再启动；拒了就兜底"这条路径钉住。
//
final class ARCameraPermissionTests: XCTestCase {

    final class FakePermission: CameraPermissionRequesting {
        private(set) var asked = 0
        let granted: Bool

        init(granted: Bool) { self.granted = granted }

        func requestCameraAccess() async -> Bool {
            asked += 1
            return granted
        }
    }

    private func makeController(availability: ARAvailability,
                                granted: Bool = true) -> (ARSessionController,
                                                          ARSessionControllerTests.MockSession,
                                                          FakePermission) {
        let mock = ARSessionControllerTests.MockSession()
        let permission = FakePermission(granted: granted)
        let controller = ARSessionController(session: mock,
                                             permission: permission,
                                             availability: { availability },
                                             worldTrackingSupported: { true })
        return (controller, mock, permission)
    }

    /// 首次启动的主路径：未授权 → 弹授权 → 授权成功 → 会话真的跑起来。
    func testNotDeterminedAsksForCameraThenStarts() async throws {
        let (controller, mock, permission) = makeController(availability: .cameraNotDetermined,
                                                            granted: true)
        _ = try await controller.startSessionRequestingCamera()
        XCTAssertEqual(permission.asked, 1, "未授权时必须先申请，否则永远等不到系统弹窗")
        XCTAssertEqual(mock.runCount, 1, "授权成功后必须真的启动会话")
        XCTAssertTrue(controller.isRunning)
    }

    /// 用户点了"不允许"：不许假装启动，必须如实带着 .cameraDenied 抛出去。
    func testDeniedCameraThrowsAndDoesNotRun() async {
        let (controller, mock, permission) = makeController(availability: .cameraNotDetermined,
                                                            granted: false)
        do {
            _ = try await controller.startSessionRequestingCamera()
            XCTFail("拒授权还能启动，等于又要用户看一块黑屏")
        } catch {
            guard case let .notAvailable(state)? = (error as? ARSessionController.SessionError) else {
                return XCTFail("unexpected error: \(error)")
            }
            XCTAssertEqual(state, .cameraDenied)
        }
        XCTAssertEqual(permission.asked, 1)
        XCTAssertEqual(mock.runCount, 0)
        XCTAssertFalse(controller.isRunning)
    }

    /// 已经授权过的第二次启动：不要再打扰用户。
    func testAuthorizedSkipsThePermissionPrompt() async throws {
        let (controller, mock, permission) = makeController(availability: .available)
        _ = try await controller.startSessionRequestingCamera()
        XCTAssertEqual(permission.asked, 0, "已授权不该再弹窗")
        XCTAssertEqual(mock.runCount, 1)
    }

    /// 设备本身不支持：连授权都不该问。
    func testUnsupportedDeviceDoesNotAskForCamera() async {
        let (controller, _, permission) = makeController(availability: .unsupportedDevice)
        do {
            _ = try await controller.startSessionRequestingCamera()
            XCTFail("不支持的设备不该启动会话")
        } catch {
            // expected
        }
        XCTAssertEqual(permission.asked, 0)
    }
}

@MainActor
final class ARFallbackToPreviewTests: XCTestCase {

    /// AR 起不来时，画布必须切走，而且原因要能读出来（界面据此给"去设置"）。
    func testCameraDeniedFallsBackToPreviewWithAReason() async {
        let viewModel = PrincessARViewModel()
        await viewModel.fallBackToPreview(
            after: ARSessionController.SessionError.notAvailable(.cameraDenied))
        XCTAssertTrue(viewModel.usesPreviewStage, "相机拒了还留在黑 ARView 上就是用户看到的黑屏")
        XCTAssertEqual(viewModel.previewReason, "相机权限未开启")
        XCTAssertNil(viewModel.errorMessage, "不许再弹「AR 暂时不可用」这种死胡同弹窗")
        XCTAssertTrue(viewModel.statusMessage.contains("预览"), "状态条要说清已经切到预览")
    }

    func testUnsupportedDeviceSaysSoInsteadOfBlamingTheCamera() async {
        let viewModel = PrincessARViewModel()
        await viewModel.fallBackToPreview(
            after: ARSessionController.SessionError.notAvailable(.unsupportedDevice))
        XCTAssertEqual(viewModel.previewReason, "此设备不支持 AR")
        XCTAssertTrue(viewModel.usesPreviewStage)
    }
}

extension ARCameraPermissionTests {

    /// 控制器必须把底层会话暴露出来，`ARView` 才有得可挂。
    func testDefaultControllerExposesTheUnderlyingARSession() {
        XCTAssertNotNil(ARSessionController().arSession, "ARView 只能画这条会话的相机流")
    }

    /// 测试注入的是假壳子，不该假装自己是真 `ARSession`。
    func testInjectedFakeSessionHasNoUnderlyingARSession() {
        let controller = ARSessionController(session: ARSessionControllerTests.MockSession())
        XCTAssertNil(controller.arSession)
    }
}