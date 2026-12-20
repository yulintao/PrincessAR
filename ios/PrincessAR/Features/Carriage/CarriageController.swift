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

    /// 会滚动的节点：绕本地 X 轴旋转。
    public var spins: Bool {
        switch self {
        case .wheelFrontLeft, .wheelFrontRight, .wheelRearLeft, .wheelRearRight:
            return true
        default:
            return false
        }
    }
}

public final class CarriageController {

    public private(set) var root: Entity?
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
        let missing = CarriageNode.allCases.filter {
            entity.findEntity(named: $0.rawValue) == nil
        }
        if !missing.isEmpty {
            throw CarriageError.nodesMissing(names: missing.map(\.rawValue))
        }
        root = entity
        return entity
    }

    public func unload() {
        root?.removeFromParent()
        root = nil
    }

    /// 应用一帧姿态。`origin` 是停车点在父坐标系里的位置。
    public func apply(_ pose: CarriagePose, origin: SIMD3<Float> = .zero) {
        guard let root else { return }
        root.position = origin + pose.offset

        for node in CarriageNode.allCases where node.spins {
            if let wheel = root.findEntity(named: node.rawValue) {
                wheel.orientation = simd_quatf(angle: pose.wheelSpin, axis: SIMD3<Float>(1, 0, 0))
            }
        }
        if let door = root.findEntity(named: CarriageNode.door.rawValue) {
            door.orientation = simd_quatf(angle: pose.doorAngle, axis: SIMD3<Float>(0, 0, 1))
        }
    }

    /// 隐藏 / 显示整辆马车（重置与打断时用）。
    public func setHidden(_ hidden: Bool) {
        root?.isEnabled = !hidden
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
