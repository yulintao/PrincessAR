//
//  ARSessionController.swift
//  PrincessAR
//
//  只负责 AR 会话的生命周期：启动 / 暂停 / 恢复 / 重置 / 错误处理。
//  不碰模型、不碰 UI。ARSession 通过协议注入，便于测试。
//

import ARKit
import Foundation

/// ARSession 抽象（生产实现由 ARSession 提供）。
public protocol ARSessionBacking: AnyObject {
    func run(_ configuration: ARConfiguration, options: ARSession.RunOptions)
    func pause()
    var delegate: ARSessionDelegate? { get set }
    var currentFrame: ARFrame? { get }
}

extension ARSession: ARSessionBacking {}

public final class ARSessionController: NSObject {

    public enum SessionError: Error, Equatable, CustomStringConvertible {
        case notAvailable(ARAvailability)
        case alreadyRunning
        case notRunning

        public var description: String {
            switch self {
            case let .notAvailable(state): return "AR unavailable: \(state)"
            case .alreadyRunning: return "session already running"
            case .notRunning: return "session is not running"
            }
        }
    }

    public private(set) var isRunning = false
    public private(set) var lastError: SessionError?

    private let session: ARSessionBacking
    private let permission: CameraPermissionRequesting
    /// 可用性判定也是可注入的：CI 的模拟器恒为 unsupportedDevice，
    /// 不注入就永远测不到"没授权 → 去申请 → 申请成功"这条真机主路径。
    private let availabilityProvider: () -> ARAvailability
    /// 世界跟踪能力也要可注入：模拟器恒为 false，不注入就测不到"授权成功后真的启动"。
    private let worldTrackingSupported: () -> Bool
    private var observers: [(ARSessionController.Event) -> Void] = []

    public enum Event: Equatable {
        case started
        case paused
        case reset
        case interrupted(String)
        case recovered
        case failed(String)
    }

    public init(session: ARSessionBacking = ARSession(),
                permission: CameraPermissionRequesting = SystemCameraPermission(),
                availability: @escaping () -> ARAvailability = { ARAvailabilityEvaluator.current },
                worldTrackingSupported: @escaping () -> Bool = { ARWorldTrackingConfiguration.isSupported }) {
        self.session = session
        self.permission = permission
        self.availabilityProvider = availability
        self.worldTrackingSupported = worldTrackingSupported
        super.init()
        session.delegate = self
    }

    public func addObserver(_ observer: @escaping (Event) -> Void) {
        observers.append(observer)
    }

    private func emit(_ event: Event) {
        for observer in observers { observer(event) }
    }

    /// 会话配置：**省电档**。
    ///
    /// 之前这里是 `environmentTexturing = .automatic` + 默认 60 fps 相机格式，
    /// 这两项是 AR 里最贵的：环境贴图要持续拍全景并重建探针，60 fps 的流让 ISP、
    /// VIO 和渲染都翻倍。我们的角色是烘焙好的材质，靠固定环境光就够，30 fps 也
    /// 完全看不出差别——但机身温度和电量差得很明显。
    public static func makeConfiguration(planeDetection: ARWorldTrackingConfiguration.PlaneDetection = .horizontal) -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = planeDetection
        // 关掉实时环境贴图：不再持续采样现实光照。
        configuration.environmentTexturing = .none
        // 只要 6DoF 位姿，不要深度图 / 人像分割 / 场景几何这些每帧都在算的语义帧。
        configuration.frameSemantics = []
        // 相机流挑"30 fps 且分辨率最低"的那一档。
        if let format = preferredVideoFormat(in: ARWorldTrackingConfiguration.supportedVideoFormats) {
            configuration.videoFormat = format
        }
        return configuration
    }

    /// 在支持的相机格式里挑最省的一档：先卡 30 fps，再挑分辨率最低的。
    /// 60 fps 对"把模型贴在地上"这件事没有任何收益，只是让 ISP 和 VIO 烧双倍电。
    public static func preferredVideoFormat(
        in formats: [ARConfiguration.VideoFormat]
    ) -> ARConfiguration.VideoFormat? {
        guard !formats.isEmpty else { return nil }
        let capped = formats.filter { $0.framesPerSecond <= 30 }
        let pool = capped.isEmpty ? formats : capped
        return pool.min { lhs, rhs in
            let l = lhs.imageResolution.width * lhs.imageResolution.height
            let r = rhs.imageResolution.width * rhs.imageResolution.height
            return l < r
        }
    }

    @discardableResult
    public func startSession(configuration: ARWorldTrackingConfiguration = ARSessionController.makeConfiguration()) throws -> ARWorldTrackingConfiguration {
        let availability = availabilityProvider()
        guard availability.canStartSession else {
            lastError = .notAvailable(availability)
            throw SessionError.notAvailable(availability)
        }
        return try run(configuration)
    }

    /// **真机首次启动的唯一正确入口**：先申请相机权限，拿到授权再启动会话。
    ///
    /// 之前这里只有上面那个同步版本，它用 `.cameraNotDetermined` 直接拒绝启动——
    /// 而 ARKit 的相机授权弹窗恰恰是 `session.run` 才触发的，于是弹窗永远不会出现，
    /// `ARView` 停在纯黑背景上，界面只剩一句"AR 暂不可用"。
    /// 用户装到 iPhone 上看到的"黑屏 + AR 不可用"就是这个死循环。
    @discardableResult
    public func startSessionRequestingCamera(
        configuration: ARWorldTrackingConfiguration = ARSessionController.makeConfiguration()
    ) async throws -> ARWorldTrackingConfiguration {
        var availability = availabilityProvider()
        if availability == .cameraNotDetermined {
            let granted = await permission.requestCameraAccess()
            availability = granted
                ? ARAvailabilityEvaluator.evaluate(worldTrackingSupported: worldTrackingSupported(),
                                                   cameraAuthorization: .authorized)
                : .cameraDenied
        }
        guard availability.canStartSession else {
            lastError = .notAvailable(availability)
            throw SessionError.notAvailable(availability)
        }
        return try run(configuration)
    }

    /// 底层那条 `ARSession`（测试里注入的是假壳子，这里就是 nil）。
    ///
    /// **必须挂到 `ARView.session` 上**：控制器自己 new 一条会话、再让 `ARView` 用另一条，
    /// 相机流永远不会进到 RealityKit 的渲染管线里——授权、平面检测全正常，屏幕仍是纯黑。
    public var arSession: ARSession? { session as? ARSession }

    /// 真正把会话跑起来。授权与否的判定留给上面两个入口，这里只做"能不能重复启动"的守门。
    private func run(_ configuration: ARWorldTrackingConfiguration) throws -> ARWorldTrackingConfiguration {
        guard !isRunning else {
            lastError = .alreadyRunning
            throw SessionError.alreadyRunning
        }
        session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        isRunning = true
        lastError = nil
        emit(.started)
        return configuration
    }

    /// 放好之后就别再找平面了：平面检测是 ARKit 里持续吃 CPU 的一项，
    /// 而我们只有在"还没落地"的时候才需要它。用 options: [] 更新配置，
    /// 已建好的锚点与位姿都不会丢。
    public func stopPlaneDetection() {
        guard isRunning else { return }
        session.run(Self.makeConfiguration(planeDetection: []), options: [])
    }

    /// 热到系统开始警告时，把平面检测也关掉（策略层调用）。
    public func setPlaneDetection(enabled: Bool) {
        guard isRunning else { return }
        session.run(Self.makeConfiguration(planeDetection: enabled ? .horizontal : []), options: [])
    }

    public func pauseSession() {
        guard isRunning else { return }
        session.pause()
        isRunning = false
        emit(.paused)
    }

    public func resumeSession() throws {
        guard !isRunning else { return }
        try startSession()
        emit(.recovered)
    }

    public func resetSession() throws {
        isRunning = false
        try startSession()
        emit(.reset)
    }

    /// 会话异常统一入口：记录原因并向外广播，由状态机决定去 error 还是重试。
    public func handleSessionError(_ error: Error) {
        let reason = (error as NSError).localizedDescription
        lastError = .notRunning
        emit(.failed(reason))
    }

    public var currentFrame: ARFrame? { session.currentFrame }
}

extension ARSessionController: ARSessionDelegate {
    public func session(_ session: ARSession, didFailWithError error: Error) {
        handleSessionError(error)
    }

    public func sessionWasInterrupted(_ session: ARSession) {
        emit(.interrupted("session interrupted"))
    }

    public func sessionInterruptionEnded(_ session: ARSession) {
        emit(.recovered)
    }
}
