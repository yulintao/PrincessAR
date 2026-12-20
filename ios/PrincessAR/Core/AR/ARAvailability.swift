//
//  ARAvailability.swift
//  PrincessAR
//
//  设备能力与相机权限的统一判定。把"能不能跑 AR"集中在一个纯函数里，
//  避免 UI 各处零散判断，也方便单元测试这三条分支。
//

import ARKit
import AVFoundation
import Foundation

public enum ARAvailability: Equatable, Sendable {
    /// 可用
    case available
    /// 设备不支持 world tracking
    case unsupportedDevice
    /// 用户未授权相机（可再次请求）
    case cameraNotDetermined
    /// 用户拒绝相机权限（需引导去设置）
    case cameraDenied
    /// 相机受限（家长控制等）
    case cameraRestricted

    public var canStartSession: Bool { self == .available }
}

public enum ARAvailabilityEvaluator {

    /// 纯函数：给定两个输入得出可运行状态，便于测试。
    public static func evaluate(worldTrackingSupported: Bool,
                                cameraAuthorization: AVAuthorizationStatus) -> ARAvailability {
        guard worldTrackingSupported else { return .unsupportedDevice }
        switch cameraAuthorization {
        case .authorized: return .available
        case .notDetermined: return .cameraNotDetermined
        case .denied: return .cameraDenied
        case .restricted: return .cameraRestricted
        @unknown default: return .cameraDenied
        }
    }

    /// 生产环境的取值。模拟器上 world tracking 为 false → unsupportedDevice。
    public static var current: ARAvailability {
        evaluate(worldTrackingSupported: ARWorldTrackingConfiguration.isSupported,
                 cameraAuthorization: AVCaptureDevice.authorizationStatus(for: .video))
    }
}
