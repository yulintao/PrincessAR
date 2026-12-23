//
//  CameraPermission.swift
//  PrincessAR
//
//  相机权限申请。抽成协议只有一个原因：真机上这条路径必须有测试，
//  而 CI 的模拟器既没有摄像头、也没人能点系统弹窗。
//

import AVFoundation
import Foundation

public protocol CameraPermissionRequesting: Sendable {
    /// 触发系统授权弹窗（或直接返回已有结果），true = 已授权。
    func requestCameraAccess() async -> Bool
}

public struct SystemCameraPermission: CameraPermissionRequesting {

    public init() {}

    public func requestCameraAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }
}
