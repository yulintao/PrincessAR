//
//  CarriageController.swift
//  PrincessAR
//
//  把 CarriageMotion 算出来的数字写到 RealityKit 实体上。
//  资源是 `tools/usd_export/make_carriage.py` 生成的积木版马车（blockout），
//  节点名固定：Body / Roof / Wheel_FL / Wheel_FR / Wheel_RL / Wheel_RR /
//  Door / Shaft_L / Shaft_R / Lantern_L / Lantern_R。
//  车轮与车门都是**独立节点**，所以动画不需要烘焙——直接改变换即可。
//

import Foundation
import RealityKit
import simd

public enum CarriageNode: String, CaseIterable {
    case body = "Body"
    case roof = "Roof"
    case wheelFrontLeft = "Wheel_FL"
    case wheelFrontRight = "Wheel_FR"
    case wheelRearLeft = "Wheel_RL"
    case wheelRearRight = "Wheel_RR"
    case door = "Door"
    // 马匹：四条腿 + 脖子 + 尾巴。腿也是 pivot，绕本地 X 轴摆动。
    case horseNeck = "Horse_Neck"
    case horseHead = "Horse_Head"
    case horseLegFrontLeft = "Horse_Leg_FL"
    case horseLegFrontRight = "Horse_Leg_FR"
    case horseLegRearLeft = "Horse_Leg_RL"
    case horseLegRearRight = "Horse_Leg_RR"
    // 膝：挂在对应腿下，负角度对应小腿向后折（抬蹄）。
    case horseKneeFrontLeft = "Horse_Knee_FL"
    case horseKneeFrontRight = "Horse_Knee_FR"
    case horseKneeRearLeft = "Horse_Knee_RL"
    case horseKneeRearRight = "Horse_Knee_RR"
    case horseTail = "Horse_Tail"
    // 鬃毛 pivot：挂在脖子上，比脖子慢半拍地前后甩。
    case horseMane = "Horse_Mane"
    // 尾梢 pivot：挂在上半段尾巴末端，比根段甩得更大更晚，并随俯仰抬起。
    case horseTailTip = "Horse_Tail_2"
    // 两只耳朵各一根 pivot（挂在头上）：抽动是绕耳根转，不会把耳根拔离头顶。
    case horseEarLeft = "Horse_Ear_L"
    case horseEarRight = "Horse_Ear_R"
    // 车尾两盏灯笼：亮度会呼吸（自发光强度 + 一点点缩放），让车"活着"。
    case lanternLeft = "Lantern_L"
    case lanternRight = "Lantern_R"
    // 马身：整匹马的躯干 pivot（make_carriage.py 里是 EMPTY，躯干/脖子/头/尾/鞍毯
    // 都挂在它下面）。写它的 Y 位移就是"马身上下起伏"，四条腿留在原地踩地。
    case horseBody = "Horse_Body"

    /// 会滚动的节点：绕本地 X 轴旋转。
    public var spins: Bool {
        switch self {
        case .wheelFrontLeft, .wheelFrontRight, .wheelRearLeft, .wheelRearRight:
            return true
        default:
            return false
        }
    }

    /// 需要马匹步态驱动的肩/髋 pivot。
    public var leg: HorseLeg? {
        switch self {
        case .horseLegFrontLeft: return .frontLeft
        case .horseLegFrontRight: return .frontRight
        case .horseLegRearLeft: return .rearLeft
        case .horseLegRearRight: return .rearRight
        default: return nil
        }
    }

    /// 需要马匹步态驱动的膝 pivot（同一条腿的下半段）。
    public var knee: HorseLeg? {
        switch self {
        case .horseKneeFrontLeft: return .frontLeft
        case .horseKneeFrontRight: return .frontRight
        case .horseKneeRearLeft: return .rearLeft
        case .horseKneeRearRight: return .rearRight
        default: return nil
        }
    }

    public var isHorseJoint: Bool { leg != nil || knee != nil }

    /// 结构性节点：缺一个车就走不动、马也站不起来，装载必须报错。
    /// `Roof` 与两盏灯笼是装饰件——缺失只降级（灯不呼吸），不能让整台车报废：
    /// 资产重建时这几个 EMPTY 被 USD 优化掉过一次，直接把入场打成"AR 暂时不可用"。
    public var isRequired: Bool {
        switch self {
        case .roof, .lanternLeft, .lanternRight:
            return false
        default:
            return true
        }
    }
}

/// 四条腿的枚举顺序，方便测试与驱动代码共用同一份"哪条腿"的映射。
public enum HorseLeg: String, CaseIterable {
    case frontLeft, frontRight, rearLeft, rearRight
}

public final class CarriageController {

    public private(set) var root: Entity?
    /// Horse_Body 的静止本地位置：起伏是"静止位置 + 位移"，不能累加，
    /// 否则每帧都叠一点，马身会飞走。
    private var horseBodyBase: SIMD3<Float>?
    /// 世界向上方向落在 `Horse_Body` 父节点本地空间后的向量（装载时算一次）。
    private var horseBodyUpLocal = SIMD3<Float>(0, 1, 0)
    /// `Horse_Body` 的静止朝向。俯仰是"静止朝向 × 俯仰角"，不能逐帧相乘。
    private var horseBodyBaseOrientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    /// 车身横轴落在 `Horse_Body` 父节点本地空间后的方向：俯仰必须绕它转。
    private var horseBodyPitchLocal = SIMD3<Float>(1, 0, 0)
    /// `Body`（整节车厢）的静止本地位置与朝向：悬挂起伏同样是"静止 + 位移"。
    private var carriageBodyBase: SIMD3<Float>?
    private var carriageBodyUpLocal = SIMD3<Float>(0, 1, 0)
    private var carriageBodyBaseOrientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    /// 两只耳朵的静止朝向：原资源里耳朵本身带外张角，抽动要在这个静帧上叠加，
    /// 直接写角度会把外张角抹掉（耳朵会立正成一柱）。
    private var earBaseOrientations: [String: simd_quatf] = [:]
    /// 两盏灯笼的静止缩放：呼吸是"1 + 深度 × 亮度"，不能逐帧累乘。
    private var lanternBaseScales: [String: SIMD3<Float>] = [:]
    /// 摸马时的"低头 + 抖耳"叠加量。停稳后 VM 的入场计时器已经停了，
    /// 没有循环帮忙推帧，所以这两个量由控制器自己的短补间衰减回 0。
    private var pokeHeadAngle: Float = 0
    private var pokeEarAngle: Float = 0
    private var pokeTask: Task<Void, Never>?
    public let bundle: Bundle
    public let geometry: CarriageGeometry

    public init(bundle: Bundle = .main, geometry: CarriageGeometry = .blockout) {
        self.bundle = bundle
        self.geometry = geometry
    }

    /// 装载马车。失败原因是给 UI 用的字符串，而不是抛一个没人接的 error。
    public func load(named name: String = PrincessAssets.carriageModel) throws -> Entity {
        let entity: Entity
        do {
            entity = try Entity.load(named: name, in: bundle)
        } catch {
            throw CarriageError.modelMissing(name: name, underlying: "\(error)")
        }
        // 只有"没它车就动不了"的节点才算结构性缺失。`Roof`、`Lantern_L/R`
        // 是装饰件：上一版资产重建时它们被 USD 优化掉了，结果整台车判"缺节点"，
        // 入场直接弹"AR 暂时不可用"。装饰件缺失时降级（灯不呼吸），但车照样能走。
        var missing: [String] = []
        for node in CarriageNode.allCases where node.isRequired {
            if entity.findEntity(named: node.rawValue) == nil {
                missing.append(node.rawValue)
            }
        }
        if !missing.isEmpty {
            throw CarriageError.nodesMissing(names: missing)
        }
        root = entity
        // "马匹要拟真"：模型是低模 blockout，这里给马加蹄铁/护腿/鬃毛/尾梢/笼头/鞍垫，
        // 都是挂在原节点下的子实体，不影响节点契约，也跟着步态动画走。
        HorseTrim.decorate(root: entity)
        let body = entity.findEntity(named: CarriageNode.horseBody.rawValue)
        horseBodyBase = body?.position
        // "世界向上"在 `Horse_Body` 父节点本地空间里的方向。资源带着
        // Blender Z-up → RealityKit Y-up 的轴转换（而且这层转换可能落在
        // root 的子层），所以用 **convert(direction:from:)** 让 RealityKit
        // 自己按真实层级换算，别手写四元数去猜哪个轴是上。
        horseBodyUpLocal = body?.parent?.convert(direction: SIMD3<Float>(0, 1, 0), from: nil)
            ?? SIMD3<Float>(0, 1, 0)
        horseBodyBaseOrientation = body?.orientation ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        // 俯仰轴也要换算：资产经过 Blender→RealityKit 轴转换后，`Horse_Body` 的
        // 本地 X 并不是"车身横轴"。直接在本地 X 上转会变成"整匹马侧倒"（单测实测
        // 复合角 4.71 rad、轴落在 Y 上）。世界 X 才是横轴，装一次换算到父系。
        horseBodyPitchLocal = body?.parent?.convert(direction: SIMD3<Float>(1, 0, 0), from: nil)
            ?? SIMD3<Float>(1, 0, 0)
        // 车厢壳体挂在 `Body` 下，悬挂起伏要写同一个 pivot：同样是"世界向上 →
        // 父节点本地"，避免根节点那层轴转换把车厢推动成水平漂移。
        let cabin = entity.findEntity(named: CarriageNode.body.rawValue)
        carriageBodyBase = cabin?.position
        carriageBodyUpLocal = cabin?.parent?.convert(direction: SIMD3<Float>(0, 1, 0), from: nil)
            ?? SIMD3<Float>(0, 1, 0)
        carriageBodyBaseOrientation = cabin?.orientation ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        earBaseOrientations = [:]
        for node in [CarriageNode.horseEarLeft, .horseEarRight] {
            if let ear = entity.findEntity(named: node.rawValue) {
                earBaseOrientations[node.rawValue] = ear.orientation
            }
        }
        lanternBaseScales = [:]
        for node in [CarriageNode.lanternLeft, .lanternRight] {
            if let lantern = entity.findEntity(named: node.rawValue) {
                lanternBaseScales[node.rawValue] = lantern.scale
            }
        }
        return entity
    }

    public func unload() {
        pokeTask?.cancel()
        pokeTask = nil
        pokeHeadAngle = 0
        pokeEarAngle = 0
        root?.removeFromParent()
        root = nil
        horseBodyBase = nil
        horseBodyBaseOrientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        carriageBodyBase = nil
        carriageBodyBaseOrientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        earBaseOrientations = [:]
        lanternBaseScales = [:]
    }

    /// 应用一帧姿态。`origin` 是停车点在父坐标系里的位置。
    /// `horse` 默认是静止姿态，所以只想摆马车时不必传。
    /// 车身朝向只需设一次，但放在 apply 里更稳：每次入场都会重新摆正，
    /// 不依赖 load 的顺序，也不会被手势改掉。
    private func applyFacing() {
        guard let root, geometry.facingYaw != 0 else { return }
        root.orientation = simd_quatf(angle: geometry.facingYaw, axis: [0, 1, 0])
    }

    public func apply(_ pose: CarriagePose, horse: HorsePose = .rest,
                      origin: SIMD3<Float> = .zero) {
        guard let root else { return }
        applyFacing()
        root.position = origin + pose.offset
        // 资源是 1 米 = 1 单位导出的，但车厢/车轮实测比公主大一倍多。
        // 每帧都写同一个缩放值（不是连乘），所以不会被累加成"越走越小"。
        root.scale = SIMD3<Float>(repeating: geometry.carriageScale)

        for node in CarriageNode.allCases where node.spins {
            if let wheel = root.findEntity(named: node.rawValue) {
                wheel.orientation = simd_quatf(angle: pose.wheelSpin, axis: SIMD3<Float>(1, 0, 0))
            }
        }
        if let door = root.findEntity(named: CarriageNode.door.rawValue) {
            door.orientation = simd_quatf(angle: pose.doorAngle, axis: SIMD3<Float>(0, 0, 1))
        }
        // 车厢悬挂：整节车厢（墙、顶、座椅、垂帘、门）挂在 `Body` 下，所以一根 pivot
        // 就能让它上下颠一下、侧倾一点；车轮、车轴、辕杆留在 root，仍压在地上。
        if let cabin = root.findEntity(named: CarriageNode.body.rawValue),
           let base = carriageBodyBase {
            cabin.position = base + carriageBodyUpLocal * pose.bodyLift
            // 绕车身长轴（本地 Y）侧倾：先乘静止朝向，反复应用也不会累加。
            cabin.orientation = carriageBodyBaseOrientation
                * simd_quatf(angle: pose.bodyRoll, axis: SIMD3<Float>(0, 1, 0))
        }
        for (node, glow) in [(CarriageNode.lanternLeft, pose.lanternLeft),
                             (.lanternRight, pose.lanternRight)] {
            guard let lantern = root.findEntity(named: node.rawValue) else { continue }
            let scale = 1 + geometry.lanternScaleDepth * glow
            lantern.scale = (lanternBaseScales[node.rawValue] ?? SIMD3<Float>(1, 1, 1))
                * scale
            applyLanternGlow(lantern, glow: glow)
        }
        applyHorse(horse)
    }

    /// 灯笼的自发光：iOS 17 SDK 的 `PhysicallyBasedMaterial` 没有可写的 `emissive.intensity`
    /// （编译期直接报 no member），所以这条先只做"亮的时候灯鼓起来"（scale），
    /// 自发光强度留给后续按实际 SDK API 再补。不要写"已验证发光变化"。
    private func applyLanternGlow(_ lantern: Entity, glow: Float) {
        _ = glow
        _ = lantern
    }

    /// 马匹：肩/髋 pivot 摆动整条腿，膝 pivot 折小腿抬蹄，脖子与尾巴做次级运动。
    /// 每帧都整份写上去（包括 0），所以停稳后腿会自然回到站立姿势。
    private func applyHorse(_ horse: HorsePose) {
        guard let root else { return }
        let xAxis = SIMD3<Float>(1, 0, 0)

        func shoulderAngle(_ leg: HorseLeg) -> Float {
            switch leg {
            case .frontLeft: return horse.legFrontLeft
            case .frontRight: return horse.legFrontRight
            case .rearLeft: return horse.legRearLeft
            case .rearRight: return horse.legRearRight
            }
        }
        func kneeAngle(_ leg: HorseLeg) -> Float {
            switch leg {
            case .frontLeft: return horse.kneeFrontLeft
            case .frontRight: return horse.kneeFrontRight
            case .rearLeft: return horse.kneeRearLeft
            case .rearRight: return horse.kneeRearRight
            }
        }
        func hoofAngle(_ leg: HorseLeg) -> Float {
            switch leg {
            case .frontLeft: return horse.hoofFrontLeft
            case .frontRight: return horse.hoofFrontRight
            case .rearLeft: return horse.hoofRearLeft
            case .rearRight: return horse.hoofRearRight
            }
        }

        for node in CarriageNode.allCases where node.isHorseJoint {
            guard let entity = root.findEntity(named: node.rawValue) else { continue }
            if let leg = node.leg {
                entity.orientation = simd_quatf(angle: shoulderAngle(leg), axis: xAxis)
            } else if let leg = node.knee {
                entity.orientation = simd_quatf(angle: kneeAngle(leg), axis: xAxis)
            }
        }
        if let neck = root.findEntity(named: CarriageNode.horseNeck.rawValue) {
            neck.orientation = simd_quatf(angle: horse.neck, axis: xAxis)
        }
        // 点头：头 pivot 挂在脖子下，绕同一条本地 X 轴转，所以"脖子抬 + 头点"
        // 会叠加成一个自然的点头，而不是互相对抗。
        if let head = root.findEntity(named: CarriageNode.horseHead.rawValue) {
            head.orientation = simd_quatf(angle: horse.head + pokeHeadAngle, axis: xAxis)
        }
        // 鬃毛：挂在脖子下，绕同一条横轴摆动，但相位比脖子晚（数值在 HorseGait 里算好）。
        if let mane = root.findEntity(named: CarriageNode.horseMane.rawValue) {
            mane.orientation = simd_quatf(angle: horse.mane, axis: xAxis)
        }
        // 蹄子没有独立 pivot（它是膝下的网格），所以直接按实体名抓这四块蹄，
        // 让它们绕自己的中心反转——落地时保持平贴，而不是永远跟着小腿斜着。
        for leg in HorseLeg.allCases {
            guard let hoof = root.findEntity(named: Self.hoofEntityName(leg)) else { continue }
            hoof.orientation = simd_quatf(angle: hoofAngle(leg), axis: xAxis)
        }
        // 马身上下起伏：只动 Horse_Body 这一个 pivot，它下面的躯干、脖子、头、
        // 尾巴、鞍毯全部跟着走；四条腿是 root 的孩子，仍踩在地上。
        if let body = root.findEntity(named: CarriageNode.horseBody.rawValue),
           let base = horseBodyBase {
            // 位移方向用装载时算好的"世界向上 → 父节点本地"向量：
            // 资源里 Blender Z-up → RealityKit Y-up 的轴转换可能落在 root 的子层，
            // 手写"本地 +Y 就是向上"会让马沿水平方向漂（实测跑偏过）。
            body.position = base + horseBodyUpLocal * horse.bodyLift
            // 俯仰：绕**车身横轴**（世界 X 换算到父系）转，再乘静止朝向。
            // 顺序是 `pitch × base` 而不是 `base × pitch`：我们要的是"在世界横轴上
            // 转这个角"，写成 base × pitch 会变成绕 base 自己转过的轴，马会侧翻。
            // 负角 = 前低后高。
            body.orientation = simd_quatf(angle: horse.bodyPitch, axis: horseBodyPitchLocal)
                * horseBodyBaseOrientation
        }
        // 尾巴住在 Z 轴上：绕 Z 摆才能左右甩，而不是前后抬。
        if let tail = root.findEntity(named: CarriageNode.horseTail.rawValue) {
            tail.orientation = simd_quatf(angle: horse.tail, axis: SIMD3<Float>(0, 0, 1))
        }
        // 尾梢：左右甩（Z）叠上俯仰带来的抬角（X），两个旋转必须合成一个四元数，
        // 分开写会互相覆盖。
        if let tip = root.findEntity(named: CarriageNode.horseTailTip.rawValue) {
            let swing = simd_quatf(angle: horse.tailTip, axis: SIMD3<Float>(0, 0, 1))
            let droop = simd_quatf(angle: horse.tailDroop, axis: xAxis)
            tip.orientation = swing * droop
        }
        // 耳朵：静止朝向 × 绕本地 Z 的抽动角。叠加而不是覆盖，否则资源里那点
        // 外张角会被抹掉，两只耳朵会立成一根柱子。
        for (node, flick) in [(CarriageNode.horseEarLeft, horse.earLeft),
                              (.horseEarRight, horse.earRight)] {
            guard let ear = root.findEntity(named: node.rawValue),
                  let base = earBaseOrientations[node.rawValue] else { continue }
            ear.orientation = base
                * simd_quatf(angle: flick + pokeEarAngle, axis: SIMD3<Float>(0, 0, 1))
        }
    }

    /// 摸马：低头 0.6 秒再抬起来，耳朵同相位抖一下。
    /// `basePose` 是当前停车姿态——补间只改头部叠加角，不动车轮与位移，
    /// 所以摸马不会把车挪走。
    public func pokeHorse(basePose: CarriagePose) {
        pokeTask?.cancel()
        let peakHead: Float = -0.28
        let peakEar: Float = 0.55
        let total: Float = 0.6
        pokeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let step: Float = 1.0 / 30.0
            var elapsed: Float = 0
            while elapsed < total {
                try? await Task.sleep(nanoseconds: 33_000_000)
                guard !Task.isCancelled else { return }
                elapsed += step
                let k = Float(max(0, 1 - Double(elapsed / total)))
                let decay = k * k
                self.pokeHeadAngle = peakHead * decay
                self.pokeEarAngle = peakEar * decay
                self.apply(basePose)
            }
            self.pokeHeadAngle = 0
            self.pokeEarAngle = 0
            self.apply(basePose)
        }
    }

    /// 隐藏 / 显示整辆马车（重置与打断时用）。
    public func setHidden(_ hidden: Bool) {
        root?.isEnabled = !hidden
    }

    /// 蹄子网格在 USDZ 里的实体名：`make_carriage.py` 里蹄叫 `{腿名}_Hoof`，
    /// 腿名是 `Horse_Leg_FL` 这类，所以拼出来就是 `Horse_Leg_FL_Hoof`。
    static func hoofEntityName(_ leg: HorseLeg) -> String {
        switch leg {
        case .frontLeft: return "Horse_Leg_FL_Hoof"
        case .frontRight: return "Horse_Leg_FR_Hoof"
        case .rearLeft: return "Horse_Leg_RL_Hoof"
        case .rearRight: return "Horse_Leg_RR_Hoof"
        }
    }

    public enum CarriageError: Error, CustomStringConvertible {
        case modelMissing(name: String, underlying: String)
        case nodesMissing(names: [String])

        public var description: String {
            switch self {
            case let .modelMissing(name, underlying):
                return "马车资源 \(name).usdz 装载失败：\(underlying)"
            case let .nodesMissing(names):
                return "马车资源缺少节点：\(names.joined(separator: ", "))"
            }
        }
    }
}
