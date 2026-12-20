//
//  HorseGait.swift
//  PrincessAR
//
//  马匹的步态同样是**纯函数**：给定"已走过多少米"和"当前速度"，算出四条腿
//  该摆多少度。和 CarriageMotion 一样不 import RealityKit 实体类型，所以能
//  在模拟器里逐帧断言。
//
//  几何约定（与 `tools/usd_export/make_carriage.py` 的 `_build_horse` 一致）：
//    * 马头朝 +Y，四条腿从髋/肩 pivot 向下延伸（本地 −Z）；
//    * 腿 pivot 绕本地 X 轴旋转，正角度把马蹄甩向 +Y（向前）；
//    * 小跑（trot）是**对角步**：左前与右后同相，右前与左后同相。
//

import Foundation

/// 步态参数。默认值对应一匹 1.34 m 肩高、小跑节奏的积木马。
public struct HorseGeometry: Equatable, Sendable {
    /// 一个完整步态周期走过的距离（米）。马腿摆一个来回约走 1.15 m。
    public var strideLength: Float
    /// 全速时腿的最大摆角（弧度）。
    public var legAmplitude: Float
    /// 达到最大摆角所需的速度（米/秒）。低于它按比例减小。
    public var nominalSpeed: Float

    public init(strideLength: Float = 1.15,
                legAmplitude: Float = 0.34,
                nominalSpeed: Float = 1.4) {
        self.strideLength = strideLength
        self.legAmplitude = legAmplitude
        self.nominalSpeed = nominalSpeed
    }

    public static let blockout = HorseGeometry()
}

/// 一帧马匹姿态（弧度）。
public struct HorsePose: Equatable, Sendable {
    public var legFrontLeft: Float
    public var legFrontRight: Float
    public var legRearLeft: Float
    public var legRearRight: Float
    /// 颈部俯仰（跟随速度，读出"用力拉车"的感觉）。
    public var neck: Float
    /// 尾巴左右摆。
    public var tail: Float

    public static let rest = HorsePose(legFrontLeft: 0, legFrontRight: 0,
                                       legRearLeft: 0, legRearRight: 0,
                                       neck: 0, tail: 0)
}

public enum HorseGait {

    /// 已走距离 → 步态相位（弧度）。距离除以步幅再乘 2π，所以"走了多远"
    /// 直接决定"腿摆到哪"，不存在动画时长对不上位移的问题。
    public static func phase(distance: Float, geometry: HorseGeometry = .blockout) -> Float {
        let stride = max(geometry.strideLength, 0.01)
        return distance / stride * 2 * .pi
    }

    /// 速度 → 摆幅。速度为 0 时腿完全不动（停稳后就是"站着"），
    /// 达到 nominalSpeed 时是满幅，中间线性过渡。
    public static func amplitude(speed: Float, geometry: HorseGeometry = .blockout) -> Float {
        guard speed > 0 else { return 0 }
        let factor = min(speed / max(geometry.nominalSpeed, 0.01), 1)
        return geometry.legAmplitude * factor
    }

    /// 一帧马匹姿态。`speed` 由调用方按"这一帧走了多少米 ÷ 帧间隔"算出。
    public static func pose(distance: Float, speed: Float,
                            geometry: HorseGeometry = .blockout) -> HorsePose {
        let p = phase(distance: distance, geometry: geometry)
        let a = amplitude(speed: speed, geometry: geometry)
        guard a > 0 else { return .rest }
        let front = a * sin(p)
        let rear = a * sin(p)
        return HorsePose(
            legFrontLeft: front,
            legFrontRight: -front,
            legRearLeft: -rear,
            legRearRight: rear,
            neck: a * 0.18 * sin(2 * p),
            tail: a * 0.25 * sin(p)
        )
    }
}
