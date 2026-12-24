//
//  ARPerformancePolicy.swift
//  PrincessAR
//
//  AR 是这台手机上最贵的功能：相机流（60 fps）+ 世界跟踪（VIO）+ 实时渲染同时在跑，
//  再叠上环境贴图采样和每帧 30 次的骨骼/节点写入，机身必然发烫、掉电、触控发飘。
//
//  这个文件只做"降档决策"，不碰 ARKit / RealityKit 对象，所以逻辑可在测试里跑：
//  给定机器热状态，应该跑多少帧、要不要继续跑自发光呼吸、要不要继续找平面。
//  真机上把 `ProcessInfo.processInfo.thermalState` 喂进来即可。
//

import Foundation

public struct ARPerformancePolicy: Equatable {

    /// 每档允许的动画帧率。0 表示"不要再跑连续逐帧动画"。
    public let frameRate: Double
    /// 灯笼自发光呼吸这类"纯装饰"的逐帧动效，降档后先牺牲它。
    public let allowsEmissiveAnimation: Bool
    /// 已经放好之后还要不要继续平面检测（检测是 ARKit 里持续烧 CPU 的一项）。
    public let allowsPlaneDetection: Bool
    /// 最烫的时候建议直接暂停会话，让相机流停下来，等机器凉了再恢复。
    public let prefersPausedSession: Bool

    public static let nominal = ARPerformancePolicy(frameRate: 30,
                                                    allowsEmissiveAnimation: true,
                                                    allowsPlaneDetection: true,
                                                    prefersPausedSession: false)
    public static let fair = ARPerformancePolicy(frameRate: 24,
                                                 allowsEmissiveAnimation: true,
                                                 allowsPlaneDetection: true,
                                                 prefersPausedSession: false)
    public static let serious = ARPerformancePolicy(frameRate: 15,
                                                    allowsEmissiveAnimation: false,
                                                    allowsPlaneDetection: false,
                                                    prefersPausedSession: false)
    public static let critical = ARPerformancePolicy(frameRate: 12,
                                                     allowsEmissiveAnimation: false,
                                                     allowsPlaneDetection: false,
                                                     prefersPausedSession: true)

    public init(frameRate: Double,
                allowsEmissiveAnimation: Bool,
                allowsPlaneDetection: Bool,
                prefersPausedSession: Bool) {
        self.frameRate = frameRate
        self.allowsEmissiveAnimation = allowsEmissiveAnimation
        self.allowsPlaneDetection = allowsPlaneDetection
        self.prefersPausedSession = prefersPausedSession
    }

    /// 把系统热状态翻成档位。`nominal` 是正常，`fair` 已经有点热，`serious`/`critical`
    /// 是系统在警告"你再这样我要降频了"——这时主动降档，比被系统降频体感更好。
    public static func forThermalState(_ state: ProcessInfo.ThermalState) -> ARPerformancePolicy {
        switch state {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .fair
        }
    }

    /// 逐帧定时器的步长（秒）。0 帧率时给 nil，调用方就不该起定时器。
    public var tickStep: TimeInterval? {
        guard frameRate > 0 else { return nil }
        return 1.0 / frameRate
    }

    /// 后台/前台切换：进后台必须停（相机流继续跑就是纯烧电），回前台再按热状态恢复。
    public static func forScenePhase(isActive: Bool,
                                     thermalState: ProcessInfo.ThermalState) -> ARPerformancePolicy {
        isActive ? forThermalState(thermalState) : .paused
    }

    /// 完全停机档：不跑动画、不自发光、不检测平面、会话暂停。
    public static let paused = ARPerformancePolicy(frameRate: 0,
                                                   allowsEmissiveAnimation: false,
                                                   allowsPlaneDetection: false,
                                                   prefersPausedSession: true)
}
