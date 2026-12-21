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

    /// 从屏幕点做射线检测，只允许水平面结果。
    public func raycast(from point: CGPoint, in arView: ARView) -> ARRaycastResult? {
        let results = arView.raycast(from: point,
                                     allowing: .existingPlaneGeometry,
                                     alignment: .horizontal)
        return results.first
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
