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
    private var observers: [(ARSessionController.Event) -> Void] = []

    public enum Event: Equatable {
        case started
        case paused
        case reset
        case interrupted(String)
        case recovered
        case failed(String)
    }

    public init(session: ARSessionBacking = ARSession()) {
        self.session = session
        super.init()
        session.delegate = self
    }

    public func addObserver(_ observer: @escaping (Event) -> Void) {
        observers.append(observer)
    }

    private func emit(_ event: Event) {
        for observer in observers { observer(event) }
    }

    /// 水平平面检测的配置（P2 只需要 horizontal）。
    public static func makeConfiguration(planeDetection: ARWorldTrackingConfiguration.PlaneDetection = .horizontal) -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = planeDetection
        configuration.environmentTexturing = .automatic
        return configuration
    }

    @discardableResult
    public func startSession(configuration: ARWorldTrackingConfiguration = ARSessionController.makeConfiguration()) throws -> ARWorldTrackingConfiguration {
        let availability = ARAvailabilityEvaluator.current
        guard availability.canStartSession else {
            lastError = .notAvailable(availability)
            throw SessionError.notAvailable(availability)
        }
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
