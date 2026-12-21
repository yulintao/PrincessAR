//
//  HorseGait.swift
//  PrincessAR
//
//  马匹的步态同样是**纯函数**：给定"已走过多少米"和"当前速度"，算出四条腿
//  的肩/髋角与膝角。和 CarriageMotion 一样不 import RealityKit 实体类型，
//  所以能在模拟器里逐帧断言。
//
//  几何约定（与 `tools/usd_export/make_carriage.py` 的 `_build_horse` 一致）：
//    * 马头朝 +Y，四条腿从髋/肩 pivot 向下延伸（本地 −Z）；
//    * 肩/髋 pivot 绕本地 X 轴旋转，正角度把马蹄甩向 +Y（向前）；
//    * 膝 pivot 挂在肩 pivot 下，负角度让小腿向后折（抬蹄），0 = 伸直；
//    * 小跑（trot）是**对角步**：左前与右后同相，右前与左后同相；
//    * 慢走（walk）是四拍步：左前 → 右后 → 右前 → 左后，相位依次差 90°。
//

import Foundation

public enum HorseGaitKind: String, Equatable, Sendable {
    case standing
    case walk
    case trot
}

/// 步态参数。默认值对应一匹 1.34 m 肩高、小跑节奏的积木马。
public struct HorseGeometry: Equatable, Sendable {
    /// 一个完整步态周期走过的距离（米）。马腿摆一个来回约走 1.15 m。
    public var strideLength: Float
    /// 小跑全速时肩/髋的最大摆角（弧度）。
    public var legAmplitude: Float
    /// 膝部最大折角（弧度，取正值，应用时取负）。
    public var kneeAmplitude: Float
    /// 达到最大摆角所需的速度（米/秒）。低于它按比例减小。
    public var nominalSpeed: Float
    /// 低于这个速度走四拍慢步，高于它切对角小跑。
    public var walkTrotSpeed: Float
    /// 慢步的摆幅系数：慢步本来就比小跑幅度小。
    public var walkAmplitudeFactor: Float
    /// 蹄子的"找平"系数：蹄相对小腿反转多少，才能在世界里保持贴地。
    public var hoofCompensation: Float
    /// 点头幅度系数（相对摆幅）：每迈一步点一次头。
    public var headNodFactor: Float
    /// 马身上下起伏的最大幅度（米）。真实马小跑时躯干上下 2–4 cm，
    /// 这里是"整匹马身前后两拍"的竖向位移，蹄子仍留在地上。
    public var bodyBobAmplitude: Float
    /// 拉车时马身前低后高的最大俯仰（弧度）。满速时整段躯干低头，
    /// 让"它在使劲拉"这件事看得见，而不是只在原地划腿。
    public var bodyPitchAmplitude: Float
    /// 俯仰随步伐摆动的比例（相对上面的最大值）。0.25 表示在低头基础上
    /// 再加 ±25% 的起伏，比点头慢一拍、幅度更小。
    public var bodyPitchBobFactor: Float
    /// 鬃毛摆动幅度（弧度，相对摆幅）。鬃毛比脖子慢半拍，看着才像"跟着甩"。
    public var maneAmplitude: Float
    /// 鬃毛相对脖子的相位滞后（弧度）。
    public var manePhaseLag: Float
    /// 尾梢摆动幅度（弧度）。尾巴分两段，尾梢比根段甩得更大、更晚。
    public var tailTipAmplitude: Float
    /// 尾梢相对根段的相位滞后（弧度）。
    public var tailTipPhaseLag: Float
    /// 俯仰 → 尾梢抬角的耦合系数。马低头拉车时后躯抬高，尾巴会往上甩，
    /// 所以这里是"负俯仰 × 正系数"（符号已在 Blender 里量过顶点高度确认）。
    public var tailDroopCoupling: Float
    /// 耳朵抽动的峰值角（弧度）与周期/脉宽（秒）。真实马匹不会一直抖耳，
    /// 而是隔一两秒突然抽一下，所以用"窄脉冲"而不是正弦。
    public var earFlickAmplitude: Float
    public var earFlickPeriod: Float
    public var earFlickWidth: Float
    /// 右耳相位相对左耳的偏移（秒）：两只耳朵不会同时抽。
    public var earFlickOffsetRight: Float

    public init(strideLength: Float = 1.15,
                legAmplitude: Float = 0.34,
                kneeAmplitude: Float = 0.55,
                nominalSpeed: Float = 1.4,
                walkTrotSpeed: Float = 0.85,
                walkAmplitudeFactor: Float = 0.62,
                hoofCompensation: Float = 0.85,
                headNodFactor: Float = 0.12,
                bodyBobAmplitude: Float = 0.02,
                bodyPitchAmplitude: Float = 0.06,
                bodyPitchBobFactor: Float = 0.25,
                maneAmplitude: Float = 0.10,
                manePhaseLag: Float = 0.6,
                tailTipAmplitude: Float = 0.35,
                tailTipPhaseLag: Float = 0.45,
                tailDroopCoupling: Float = 1.5,
                earFlickAmplitude: Float = 0.22,
                earFlickPeriod: Float = 1.9,
                earFlickWidth: Float = 0.16,
                earFlickOffsetRight: Float = 0.75) {
        self.strideLength = strideLength
        self.legAmplitude = legAmplitude
        self.kneeAmplitude = kneeAmplitude
        self.nominalSpeed = nominalSpeed
        self.walkTrotSpeed = walkTrotSpeed
        self.walkAmplitudeFactor = walkAmplitudeFactor
        self.hoofCompensation = hoofCompensation
        self.headNodFactor = headNodFactor
        self.bodyBobAmplitude = bodyBobAmplitude
        self.bodyPitchAmplitude = bodyPitchAmplitude
        self.bodyPitchBobFactor = bodyPitchBobFactor
        self.maneAmplitude = maneAmplitude
        self.manePhaseLag = manePhaseLag
        self.tailTipAmplitude = tailTipAmplitude
        self.tailTipPhaseLag = tailTipPhaseLag
        self.tailDroopCoupling = tailDroopCoupling
        self.earFlickAmplitude = earFlickAmplitude
        self.earFlickPeriod = earFlickPeriod
        self.earFlickWidth = earFlickWidth
        self.earFlickOffsetRight = earFlickOffsetRight
    }

    public static let blockout = HorseGeometry()
}

/// 一帧马匹姿态（弧度）。
public struct HorsePose: Equatable, Sendable {
    public var legFrontLeft: Float
    public var legFrontRight: Float
    public var legRearLeft: Float
    public var legRearRight: Float
    public var kneeFrontLeft: Float
    public var kneeFrontRight: Float
    public var kneeRearLeft: Float
    public var kneeRearRight: Float
    /// 颈部俯仰（跟随速度，读出"用力拉车"的感觉）。
    public var neck: Float
    /// 头部点头：每落一次蹄点一次头（2 拍/周期），比脖子快一倍。
    public var head: Float = 0
    /// 蹄子的"找平"角：蹄相对小腿反转，抵消腿+膝的旋转，落地那半圈才不像
    /// "帽檐插在木棍上"。正值 = 蹄尖向下压。
    public var hoofFrontLeft: Float = 0
    public var hoofFrontRight: Float = 0
    public var hoofRearLeft: Float = 0
    public var hoofRearRight: Float = 0
    /// 尾巴左右摆。
    public var tail: Float
    /// 马身整体上下起伏（米，正值向上）。挂在 Horse_Body 节点的位移上，
    /// 脖子/头/尾/鞍毯都是它的子节点，所以会一起起伏；四条腿留在原地踩地。
    public var bodyLift: Float = 0
    /// 马身俯仰（弧度，负值 = 前低后高 / 低头）。绕车身横轴（本地 X）旋转，
    /// 只动 Horse_Body，所以脖子/头/尾跟着低下去，四条腿仍踩地。
    public var bodyPitch: Float = 0
    /// 鬃毛摆动（弧度）：比脖子慢半拍，幅度也小，看起来像被风吹着拖。
    public var mane: Float = 0
    /// 尾梢左右甩（弧度，绕 Z）：比根段大、比根段晚。
    public var tailTip: Float = 0
    /// 尾梢抬角（弧度，绕 X）：由马身俯仰耦合，低头拉车时尾巴往上送。
    public var tailDroop: Float = 0
    /// 左耳抖一下的角（弧度，绕本地 Z）。多数时间是 0，偶尔快速抽一下。
    public var earLeft: Float = 0
    /// 右耳抖一下的角（弧度）。相位与左耳错开，不会两只一起抽。
    public var earRight: Float = 0

    public static let rest = HorsePose(legFrontLeft: 0, legFrontRight: 0,
                                       legRearLeft: 0, legRearRight: 0,
                                       kneeFrontLeft: 0, kneeFrontRight: 0,
                                       kneeRearLeft: 0, kneeRearRight: 0,
                                       neck: 0, head: 0,
                                       hoofFrontLeft: 0, hoofFrontRight: 0,
                                       hoofRearLeft: 0, hoofRearRight: 0,
                                       tail: 0, bodyLift: 0, bodyPitch: 0, mane: 0,
                                       tailTip: 0, tailDroop: 0, earLeft: 0, earRight: 0)
}

public enum HorseGait {

    /// 已走距离 → 步态相位（弧度）。距离除以步幅再乘 2π，所以"走了多远"
    /// 直接决定"腿摆到哪"，不存在动画时长对不上位移的问题。
    public static func phase(distance: Float, geometry: HorseGeometry = .blockout) -> Float {
        let stride = max(geometry.strideLength, 0.01)
        return distance / stride * 2 * .pi
    }

    /// 速度决定步态：站着不动 → standing，慢走 → walk，跑起来 → trot。
    public static func gait(speed: Float, geometry: HorseGeometry = .blockout) -> HorseGaitKind {
        guard speed > 0 else { return .standing }
        return speed >= geometry.walkTrotSpeed ? .trot : .walk
    }

    /// 速度 → 摆幅。速度为 0 时腿完全不动（停稳后就是"站着"），
    /// 达到 nominalSpeed 时是满幅，中间线性过渡；慢步另乘一个较小的系数。
    public static func amplitude(speed: Float, geometry: HorseGeometry = .blockout) -> Float {
        guard speed > 0 else { return 0 }
        let factor = min(speed / max(geometry.nominalSpeed, 0.01), 1)
        let gaitFactor = gait(speed: speed, geometry: geometry) == .walk
            ? geometry.walkAmplitudeFactor
            : 1
        return geometry.legAmplitude * factor * gaitFactor
    }

    /// 每条腿在一个步态周期里的相位偏移。trot 只有两个相位（对角成对），
    /// walk 有四个相位（四拍）。
    static func phaseOffsets(gait: HorseGaitKind) -> (frontLeft: Float, frontRight: Float,
                                                       rearLeft: Float, rearRight: Float) {
        switch gait {
        case .trot:
            // 对角步：左前 + 右后 同相，右前 + 左后 同相。
            return (0, .pi, .pi, 0)
        case .walk:
            // 四拍：左前 → 右后 → 右前 → 左后。
            return (0, .pi, 1.5 * .pi, 0.5 * .pi)
        case .standing:
            return (0, 0, 0, 0)
        }
    }

    /// 耳朵抽动：`time` 是入场开始后的秒数（不是距离——站着不动也会抖耳）。
    /// 一个周期里只有 `earFlickWidth` 这么一小段有值，形状是半个正弦，
    /// 所以观感是"抽一下"而不是"来回摆"。
    public static func earFlick(time: Float, offset: Float,
                                geometry: HorseGeometry = .blockout) -> Float {
        let period = max(geometry.earFlickPeriod, 0.01)
        let width = min(max(geometry.earFlickWidth, 0.001), period)
        var cycle = (time + offset).truncatingRemainder(dividingBy: period)
        if cycle < 0 { cycle += period }
        guard cycle <= width else { return 0 }
        return geometry.earFlickAmplitude * sin(.pi * cycle / width)
    }

    /// 一帧马匹姿态。`speed` 由调用方按"这一帧走了多少米 ÷ 帧间隔"算出。
    /// `time` 只驱动耳朵这类"与步态无关"的小动作。
    public static func pose(distance: Float, speed: Float,
                            geometry: HorseGeometry = .blockout,
                            time: Float = 0) -> HorsePose {
        let earLeft = earFlick(time: time, offset: 0, geometry: geometry)
        let earRight = earFlick(time: time, offset: geometry.earFlickOffsetRight,
                                geometry: geometry)
        let a = amplitude(speed: speed, geometry: geometry)
        guard a > 0 else {
            // 站住时腿全归零，但耳朵照样会抽——马不是雕塑。
            var rest = HorsePose.rest
            rest.earLeft = earLeft
            rest.earRight = earRight
            return rest
        }
        let p = phase(distance: distance, geometry: geometry)
        let kind = gait(speed: speed, geometry: geometry)
        let offsets = phaseOffsets(gait: kind)
        let kneeAmp = geometry.kneeAmplitude * (a / max(geometry.legAmplitude, 0.001))

        func legAngle(_ offset: Float) -> Float { a * sin(p + offset) }
        // 抬蹄：只有腿在"向前摆"的那半圈才折膝，向后蹬地的半圈必须伸直，
        // 否则马蹄会一直悬空、看起来像在滑行。
        func kneeAngle(_ offset: Float) -> Float {
            let swing = max(0, sin(p + offset))
            return -kneeAmp * swing
        }
        // 找平：蹄在世界里的姿态 = 腿角 + 膝角 + 蹄自身角，所以给它一个反向量，
        // 只抵消 85%（留一点"蹄跟着腿翻"的自然感，全抵消会显得像钉死的）。
        func hoofAngle(_ offset: Float) -> Float {
            return -(legAngle(offset) + kneeAngle(offset)) * geometry.hoofCompensation
        }
        // 俯仰先算成局部量：身子要用它，尾梢的抬角也是它的耦合结果。
        let ratio = a / max(geometry.legAmplitude, 0.001)
        let pitch = -geometry.bodyPitchAmplitude * ratio
            * (1 + geometry.bodyPitchBobFactor * sin(p))

        return HorsePose(
            legFrontLeft: legAngle(offsets.frontLeft),
            legFrontRight: legAngle(offsets.frontRight),
            legRearLeft: legAngle(offsets.rearLeft),
            legRearRight: legAngle(offsets.rearRight),
            kneeFrontLeft: kneeAngle(offsets.frontLeft),
            kneeFrontRight: kneeAngle(offsets.frontRight),
            kneeRearLeft: kneeAngle(offsets.rearLeft),
            kneeRearRight: kneeAngle(offsets.rearRight),
            neck: a * 0.18 * sin(2 * p),
            head: a * geometry.headNodFactor * sin(2 * p),
            hoofFrontLeft: hoofAngle(offsets.frontLeft),
            hoofFrontRight: hoofAngle(offsets.frontRight),
            hoofRearLeft: hoofAngle(offsets.rearLeft),
            hoofRearRight: hoofAngle(offsets.rearRight),
            tail: a * 0.25 * sin(p),
            // 马身起伏：一个步幅两拍（abs(sin)），正好和点头同频——头点下去时
            // 身体也落到最低点，看着才"一步一沉"。蹄着地那半圈身体最低。
            bodyLift: -geometry.bodyBobAmplitude
                * ratio
                * abs(sin(p)),
            // 俯仰：先按速度"低头"（负角），再叠一个两步幅一拍的轻微摆动。
            bodyPitch: pitch,
            // 鬃毛滞后：比脖子晚一个相位角，幅度更小，看起来才像"被带着甩"。
            mane: geometry.maneAmplitude
                * ratio
                * sin(p - geometry.manePhaseLag),
            // 尾梢：左右甩得比根段更大、更晚；再叠一个由俯仰带来的抬角
            // （低头时躯干后段上抬，尾巴往上送，符号已在 Blender 量过顶点高度）。
            tailTip: geometry.tailTipAmplitude
                * ratio
                * sin(p - geometry.tailTipPhaseLag),
            tailDroop: -pitch * geometry.tailDroopCoupling,
            earLeft: earLeft,
            earRight: earRight
        )
    }
}

/// 步态速度的一阶平滑器：把"这一帧算出来的瞬时速度"抹平，避免到站那一帧
/// 速度从 0.9 m/s 直接掉到 0、四条腿同时硬停（观感上像被按了暂停键）。
///
/// 用指数平滑（时间常数 `tau` 秒）：`v += (target - v) * (1 - e^{-dt/tau})`。
/// 纯值类型、无副作用，所以"减速多久收住腿"可以在模拟器里逐帧断言。
public struct HorseSpeedSmoother: Equatable, Sendable {
    /// 当前平滑后的速度（米/秒）。
    public private(set) var speed: Float
    /// 时间常数：越大越"黏"，0.35 s 大约 1 秒内基本收干净。
    public var tau: Float
    /// 速度上限，防止某一帧 dt 异常小导致爆冲。
    public var maxSpeed: Float

    public init(speed: Float = 0, tau: Float = 0.35, maxSpeed: Float = 2.8) {
        self.speed = speed
        self.tau = tau
        self.maxSpeed = maxSpeed
    }

    /// 推进一帧，返回平滑后的速度。
    @discardableResult
    public mutating func step(targetSpeed: Float, dt: Float) -> Float {
        guard dt > 0, tau > 0 else { return speed }
        let alpha = 1 - exp(-dt / tau)
        let target = min(max(targetSpeed, 0), maxSpeed)
        speed += (target - speed) * alpha
        if abs(speed) < 1e-4 { speed = 0 }
        return speed
    }

    /// 入场重来 / 打断时清空，别把上一次的速度带进新一轮。
    public mutating func reset() {
        speed = 0
    }
}
