//
//  ARPlacementManager.swift
//  PrincessAR
//
//  平面检测 → 射线检测 → 放置。放置必须来自 ARRaycastResult 的世界坐标，
//  禁止用屏幕坐标伪造定位。
//

import ARKit
import Foundation
import RealityKit
import simd

@MainActor
public final class ARPlacementManager {

    public enum PlacementError: Error, Equatable, CustomStringConvertible {
        case noRaycastHit
        case noPlaneDetected
        case entityMissing

        public var description: String {
            switch self {
            case .noRaycastHit: return "raycast did not hit a detected plane"
            case .noPlaneDetected: return "no horizontal plane detected yet"
            case .entityMissing: return "princess entity is not loaded"
            }
        }
    }

    public private(set) var placedEntity: Entity?
    public private(set) var placedWorldPosition: SIMD3<Float>?
    /// 已检测到的水平平面数量（UI 用来显示"移动手机扫描地面"提示的进度）。
    public private(set) var detectedPlaneCount = 0

    private let sceneManager: ARSceneManager

    public init(sceneManager: ARSceneManager) {
        self.sceneManager = sceneManager
    }

    public func detectPlane() {
        detectedPlaneCount = 0
    }

    public func notePlaneDetected() {
        detectedPlaneCount += 1
    }

    /// 重置平面检测计数（场景重置时调用）。
    public func resetPlaneCount() {
        detectedPlaneCount = 0
    }

    /// 从屏幕点做射线检测，只认水平面。
    ///
    /// 三级回落：已识别平面几何 → 已识别平面（无界）→ ARKit 的估计平面。
    /// 只查 `existingPlaneGeometry` 时，浅色地毯、暗光、刚进门的房间常常一次都打不中，
    /// 用户就会连着点、连着看到"没能识别到地面"，像 App 坏了。
    /// `estimatedPlane` 仍然是 ARKit 基于真实位姿给出的射线结果（精度低），不是伪造坐标。
    public func raycast(from point: CGPoint, in arView: ARView) -> ARRaycastResult? {
        let attempts: [(ARRaycastQuery.Target, ARRaycastQuery.TargetAlignment)] = [
            (.existingPlaneGeometry, .horizontal),
            (.existingPlaneInfinite, .horizontal),
            (.estimatedPlane, .horizontal),
        ]
        for (target, alignment) in attempts {
            if let hit = arView.raycast(from: point, allowing: target, alignment: alignment).first {
                return hit
            }
        }
        return nil
    }

    /// 相机正前方的估算落点，给"一个平面都没识别出来"的情况兜底。
    ///
    /// 取相机朝向在地面上的投影，往前 `distance` 米；地面高度按"手机举在眼前、
    /// 离地 `eyeDrop` 米"估算。这不是射线命中，所以只在自动落位里用，界面要说明是估算。
    public static func estimatedGroundPoint(cameraTransform: simd_float4x4,
                                            distance: Float = 1.2,
                                            eyeDrop: Float = 1.35) -> SIMD3<Float> {
        let position = SIMD3<Float>(cameraTransform.columns.3.x,
                                    cameraTransform.columns.3.y,
                                    cameraTransform.columns.3.z)
        var forward = -SIMD3<Float>(cameraTransform.columns.2.x, 0,
                                    cameraTransform.columns.2.z)
        let length = simd_length(forward)
        forward = length > 1e-5 ? forward / length : SIMD3<Float>(0, 0, -1)
        let ground = SIMD3<Float>(position.x, position.y - eyeDrop, position.z)
        return ground + forward * distance
    }

    /// 把公主放到射线命中点。要求实体已装载。
    @discardableResult
    public func placePrincess(_ entity: Entity,
                              at result: ARRaycastResult,
                              in arView: ARView) throws -> SIMD3<Float> {
        try placePrincess(entity, at: result.worldTransform.translation, in: arView)
    }

    /// 按明确的世界坐标落位。预览舞台（非 AR）没有平面可打射线，用的是这一条。
    @discardableResult
    public func placePrincess(_ entity: Entity,
                              at world: SIMD3<Float>,
                              in arView: ARView) throws -> SIMD3<Float> {
        var transform = entity.transform
        transform.translation = world
        entity.transform = transform
        if entity.parent == nil {
            sceneManager.attach(entity)
        }
        placedEntity = entity
        placedWorldPosition = world
        return world
    }

    public func removePrincess() {
        placedEntity?.removeFromParent()
        placedEntity = nil
        placedWorldPosition = nil
    }

    /// 重新放置：先移除再落位（锚点不搬家，只改 transform）。
    @discardableResult
    public func replacePrincess(_ entity: Entity,
                                at result: ARRaycastResult,
                                in arView: ARView) throws -> SIMD3<Float> {
        removePrincess()
        return try placePrincess(entity, at: result, in: arView)
    }
}

private extension simd_float4x4 {
    var translation: SIMD3<Float> {
        SIMD3<Float>(columns.3.x, columns.3.y, columns.3.z)
    }
}
