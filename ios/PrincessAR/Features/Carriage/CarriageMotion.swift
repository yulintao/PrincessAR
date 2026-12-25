//
//  CarriageMotion.swift
//  PrincessAR
//
//  马车入场的"纯运动学"：把 (阶段, 阶段内进度) 映射成可以直接写进
//  RealityKit Transform 的一组数值。刻意不 import RealityKit 的实体类型，
//  因此这一层可以在模拟器里逐帧断言，不需要真机、也不需要 AR 会话。
//
//  几何约定（与 `tools/usd_export/make_carriage.py` 一致）：
//    * 马车在本地坐标里朝 +Y 方向"车头"，车身长轴沿 Y、左右沿 X；
//    * 车轮是圆柱，盘面法线沿 X，所以"滚动"= 绕本地 X 轴旋转；
//    * 车门铰链在车身左壁（−X），绕本地 Z 轴负向打开。
//

import Foundation
import simd

/// 一帧马车姿态。所有量都是"相对停车点"的本地量。
public struct CarriagePose: Equatable, Sendable {
    /// 相对停车点的位移（米）。X 是驶入方向（负数=还没到），Z 是横向偏移。
    public var offset: SIMD3<Float>
    /// 车轮累计转动（弧度），正负无所谓，只用来保持连续。
    public var wheelSpin: Float
    /// 车门开合角（弧度），0 = 关，负值 = 打开。
    public var doorAngle: Float
    /// 已走过的距离（米）。车轮转角由它推出来，马匹步态也由它推出来，
    /// 所以"轮子转几圈"和"马腿迈几步"永远不会打架。
    public var distance: Float
    /// 是否已经停稳（车轮不再转）。
    public var isParked: Bool
    /// 车厢悬挂的竖直位移（米，负值=压下去）。跟着车轮转过的圈数走，停车时归零。
    public var bodyLift: Float = 0
    /// 车厢侧向摇摆（弧度，绕车身长轴）。四轮不平同高时的"晃一下"。
    public var bodyRoll: Float = 0
    /// 两只灯笼的亮度（0…1）。左灯偏暖、节奏慢，右灯略有偏差，不同步。
    public var lanternLeft: Float = 0
    public var lanternRight: Float = 0

    public static let rest = CarriagePose(offset: .zero, wheelSpin: 0, doorAngle: 0,
                                          distance: 0, isParked: true,
                                          bodyLift: 0, bodyRoll: 0,
                                          lanternLeft: 0, lanternRight: 0)
}

/// 入场参数。默认值与 `EntranceTimeline` 的阶段时长无关——这里只管"走多远、
/// 转多少"，时长由状态机决定，两者改动互不影响。
public struct CarriageGeometry: Equatable, Sendable {
    /// 入场起点相对公主的横向偏移（米，−X 是从左边进场）。
    public var travelStartX: Float
    /// 入场起点相对公主的纵向偏移（米）。**必须是负值**：车从公主身后远处绕过来，
    /// 一旦取正值，停车点会落在相机前方，车会贴着镜头横穿（粉紫糊屏）。
    public var travelStartZ: Float
    /// 停车时相对公主的横向偏移（米，+X 是公主左侧）。
    public var parkOffsetX: Float
    /// 停车点相对公主的纵向偏移（米，负值=比公主更靠里）。
    public var parkOffsetZ: Float
    /// 停车点离地抬升（米）。车轮半径 0.34，车身抬高一点才不被地面切。
    public var parkOffsetY: Float
    public var wheelRadius: Float
    /// 车门全开角度（弧度，取正值，应用时取负）。
    public var doorOpenAngle: Float
    /// 公主下车后向前走的距离（米）。
    public var exitWalkDistance: Float
    /// 车厢悬挂的竖直起伏幅度（米）。
    public var bodyBobAmplitude: Float
    /// 车轮每转一圈，车厢上下颠几下（土路/石板路的颠簸频率）。
    public var bodyBobPerRevolution: Float
    /// 车厢侧倾幅度（弧度）。
    public var bodyRollAmplitude: Float
    /// 悬挂"满幅"对应的速度（米/秒）。低于这个速度按比例减弱，停车归零。
    public var suspensionSpeedReference: Float
    /// 灯笼呼吸的周期（秒）与两灯的相位差（秒）。灯是"活"的，不能一直一个亮度。
    public var lanternPulsePeriod: Float
    public var lanternPhaseOffset: Float
    /// 亮到最满时灯笼放大的比例（1.05 = 大 5%）。灯芯亮起来会显得更"鼓"。
    public var lanternScaleDepth: Float
    /// 车身朝向（绕竖直轴的偏航角）。模型里马在 +Y 侧（车头），Blender→USD 后
    /// 车头指向 **−Z**；而进场是沿 **+X** 走，不转就是"横着挪进来"。
    /// −90° 正好把车头掰到 +X，车轮、缰绳、马头才朝着前进方向。
    public var facingYaw: Float
    /// 整车缩放。资源是按 1 米 = 1 单位导出的，但车厢实测直径 2.6 m、
    /// 车轮 2.4 m——停在公主旁边像一栋房子（截图 `ui-23` 里车轮比她还高）。
    /// 0.30 之后车轮 ≈0.34 m、车厢 ≈0.8 m，跟 1.7 m 的公主才是同一张照片。
    public var carriageScale: Float

    // 停车点原来在 +1.15 m，实际投到屏幕上 x≈2.08——整台车停在画面右侧外面，
    // UI 测试量不到它，用户也看不到"车停在公主旁边"。现在收到 +0.55 m、
    // 更靠里一点，让整车落在公主左后方、镜头里完整可见。
    public init(travelStartX: Float = -3.40,
                travelStartZ: Float = -2.20,
                parkOffsetX: Float = 0.55,
                parkOffsetZ: Float = -1.05,
                parkOffsetY: Float = 0.15,
                wheelRadius: Float = 0.34,
                doorOpenAngle: Float = 110 * .pi / 180,
                exitWalkDistance: Float = 1.10,
                bodyBobAmplitude: Float = 0.012,
                bodyBobPerRevolution: Float = 2.0,
                bodyRollAmplitude: Float = 0.010,
                suspensionSpeedReference: Float = 1.4,
                lanternPulsePeriod: Float = 3.2,
                lanternPhaseOffset: Float = 0.9,
                lanternScaleDepth: Float = 0.05,
                facingYaw: Float = -Float.pi / 2,
                carriageScale: Float = 0.30) {
        self.travelStartX = travelStartX
        self.travelStartZ = travelStartZ
        self.parkOffsetX = parkOffsetX
        self.parkOffsetZ = parkOffsetZ
        self.parkOffsetY = parkOffsetY
        self.wheelRadius = wheelRadius
        self.doorOpenAngle = doorOpenAngle
        self.exitWalkDistance = exitWalkDistance
        self.bodyBobAmplitude = bodyBobAmplitude
        self.bodyBobPerRevolution = bodyBobPerRevolution
        self.bodyRollAmplitude = bodyRollAmplitude
        self.suspensionSpeedReference = suspensionSpeedReference
        self.lanternPulsePeriod = lanternPulsePeriod
        self.lanternPhaseOffset = lanternPhaseOffset
        self.lanternScaleDepth = lanternScaleDepth
        self.facingYaw = facingYaw
        self.carriageScale = carriageScale
    }

    /// 弧形车道的实际长度（起终点直线距离，够用于轮转角和步态）。
    public var pathLength: Float {
        simd_distance(SIMD2<Float>(travelStartX, travelStartZ),
                      SIMD2<Float>(parkOffsetX, parkOffsetZ))
    }

    public static let blockout = CarriageGeometry()
}

public enum CarriageMotion {

    /// 缓出：起步快的部分交给 approach，末段几乎停住，避免"到站硬刹"。
    static func easeOut(_ t: Float) -> Float {
        let clamped = min(max(t, 0), 1)
        return 1 - pow(1 - clamped, 3)
    }

    /// 行驶进度 0…1 → 已走过距离占全程的比例。
    /// approach 阶段吃掉 75% 的行程，braking 阶段吃掉剩下 25%：
    /// 这样靠近观众时速度已经很低，观感是"缓缓停下"而不是"急刹"。
    public static func travelledFraction(phase: EntrancePhase, progress: Float) -> Float {
        let p = min(max(progress, 0), 1)
        switch phase {
        case .carriageApproaching:
            return 0.75 * easeOut(p)
        case .carriageStopping:
            return 0.75 + 0.25 * easeOut(p)
        case .doorOpening, .princessExiting, .princessArrived:
            return 1.0
        case .waiting, .aborted:
            return 0.0
        }
    }

    /// 车门开合角（应用时取负）。门开完就保持全开；被打断则立刻回到关闭。
    public static func doorAngle(phase: EntrancePhase, progress: Float,
                                 geometry: CarriageGeometry) -> Float {
        let p = min(max(progress, 0), 1)
        switch phase {
        case .carriageApproaching, .carriageStopping, .waiting:
            return 0
        case .doorOpening:
            return -geometry.doorOpenAngle * easeOut(p)
        case .princessExiting, .princessArrived:
            return -geometry.doorOpenAngle
        case .aborted:
            return 0
        }
    }

    /// 车厢悬挂：把"车轮转了多少"和"现在有多快"变成车身的一点点下沉与侧倾。
    /// 不用另一套时间轴——相位取自车轮转角，所以颠簸永远和轮子同步；速度决定增益，
    /// 停车时增益归零，车厢就稳稳停住，不会停在"半沉"的姿势上。
    public static func suspension(speed: Float, wheelSpin: Float,
                                  geometry: CarriageGeometry) -> (lift: Float, roll: Float) {
        let gain = min(max(speed / max(geometry.suspensionSpeedReference, 0.01), 0), 1)
        guard gain > 0 else { return (0, 0) }
        // 压在下面（负值）比弹起来更符合观感：车轮掉进坑里，车身被自重压下去。
        let lift = -geometry.bodyBobAmplitude * gain
            * abs(sin(wheelSpin * geometry.bodyBobPerRevolution - 0.30))
        // 侧倾频率故意和上下颠簸错开：四个轮子不会同时压到同一块石头。
        let roll = geometry.bodyRollAmplitude * gain
            * sin(wheelSpin * 1.5 - 0.80)
        return (lift, roll)
    }

    /// 灯笼亮度：慢呼吸（周期 3.2 s）+ 一点高频抖动（火苗的"跳"）。
    /// 两灯相位差 0.9 s，所以不会一起亮一起暗——那是"电路同步"，不是烛火。
    public static func lanternGlow(time: Float, offsetSeconds: Float = 0,
                                   geometry: CarriageGeometry = .blockout) -> Float {
        let period = max(geometry.lanternPulsePeriod, 0.01)
        let t = time + offsetSeconds
        let breath = 0.5 + 0.5 * sin(2 * .pi * t / period)
        // 高频抖动幅度很小，但足以让亮度不是纯正弦（纯正弦看着像呼吸灯）。
        let flicker = 0.06 * sin(t * 11.3 + offsetSeconds * 3.1)
        return min(max(0.25 + 0.75 * breath + flicker, 0), 1)
    }

    /// 两灯一起算，省得调用方记相位。
    public static func lanternGlow(time: Float,
                                   geometry: CarriageGeometry = .blockout) -> (left: Float,
                                                                              right: Float) {
        (lanternGlow(time: time, offsetSeconds: 0, geometry: geometry),
         lanternGlow(time: time, offsetSeconds: geometry.lanternPhaseOffset, geometry: geometry))
    }

    /// 给定阶段与阶段内进度，算出马车该处于什么姿态。
    public static func pose(phase: EntrancePhase, progress: Float,
                            geometry: CarriageGeometry = .blockout,
                            speed: Float = 0) -> CarriagePose {
        let travelled = travelledFraction(phase: phase, progress: progress)
        // 弧形进场：横向按缓动直插；纵向用正弦曲线，前段贴着远处走、末段才并到停车位。
        // 两条曲线节奏不同，路径就是弯的——而且全程 z 都留在公主身后，绝不经过相机平面。
        let lateral = geometry.travelStartX
            + (geometry.parkOffsetX - geometry.travelStartX) * travelled
        let depthFactor = sin(travelled * .pi / 2)
        let depth = geometry.travelStartZ
            + (geometry.parkOffsetZ - geometry.travelStartZ) * depthFactor
        let offset = SIMD3<Float>(lateral, geometry.parkOffsetY, depth)
        // 车轮转角 = 行程 / 半径。倒车（被打断回起点）时同样按时长连续变化。
        let distance = travelled * geometry.pathLength
        let spin = distance / max(geometry.wheelRadius, 0.01)
        let angle = doorAngle(phase: phase, progress: progress, geometry: geometry)
        let parked = travelled >= 1.0 && phase != .aborted
        let suspension = suspension(speed: speed, wheelSpin: spin, geometry: geometry)
        return CarriagePose(offset: offset, wheelSpin: spin, doorAngle: angle,
                            distance: distance, isParked: parked,
                            bodyLift: suspension.lift, bodyRoll: suspension.roll)
    }

    /// 公主下车时的位移：从车门位置走回她自己的站位。
    /// `progress` 是 princessExiting 阶段内的进度；起止都相对她的放置点，
    /// 所以阶段结束时偏移正好归零，不会留下"公主站歪了"的残差。
    public static func exitOffset(progress: Float,
                                  geometry: CarriageGeometry = .blockout) -> SIMD3<Float> {
        let p = min(max(progress, 0), 1)
        // 先慢后快再收住，接近人走路起步/收步的节奏。
        let eased = p * p * (3 - 2 * p)
        // 从车门（车的停车点，在她左侧偏后）斜走到她自己的站位：横向和纵深同时归零。
        return SIMD3<Float>(geometry.parkOffsetX * (1 - eased), 0,
                            geometry.parkOffsetZ * (1 - eased))
    }
}

extension CarriageGeometry {
    /// 车头在世界里指向哪。车身本地朝向是 −Z（Blender 里车头在 +Y），
    /// `facingYaw` 把它掰到行进方向；这个式子给出的就是"车头真的朝哪"。
    public var forwardVector: SIMD3<Float> {
        SIMD3<Float>(-sin(facingYaw), 0, -cos(facingYaw))
    }

    /// 从停车点往车头方向再走 `metres` 米之后的偏移。
    /// 用到站后的"再走一段"：用户点一次"驱车"，车马就往车头方向前进一段。
    public func driveOffset(from parkOffset: SIMD3<Float>, metres: Float) -> SIMD3<Float> {
        parkOffset + forwardVector * metres
    }

    /// 走了 `metres` 米之后车轮该转多少弧度（纯滚动，不打滑）。
    public func wheelSpin(forDistance metres: Float) -> Float {
        wheelRadius > 0 ? metres / wheelRadius : 0
    }
}
