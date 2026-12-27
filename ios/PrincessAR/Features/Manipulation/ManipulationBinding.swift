//
//  ManipulationBinding.swift
//  PrincessAR
//
//  把 SceneManipulator 的纯值结果应用到 RealityKit 实体，并提供一个
//  从实体反读状态的入口（保存空间地图时要用）。
//

import Foundation
import RealityKit
import simd

extension Entity {

    /// 把操作状态写进实体（位置 / 偏航 / 等比缩放）。
    func applyManipulation(_ state: ManipulationState) {
        let current = transform
        let scaled = current.scale * state.scaleVector
        transform = Transform(
            scale: SIMD3<Float>(scaled.x, scaled.y, scaled.z),
            rotation: simd_quatf(angle: state.yaw, axis: SIMD3<Float>(0, 1, 0)),
            translation: state.position
        )
    }

    /// 直接从实体的世界变换读出状态（偏航取 Y 轴分量）。
    func readManipulation() -> ManipulationState {
        let t = transform
        var state = ManipulationState()
        state.position = t.translation
        state.scale = max(t.scale.x, 0.0001)
        // 模型中立方向是 -Z，取前向量在水平面上的角度作为偏航。
        let forward = t.matrix.columns.2
        state.yaw = atan2(-forward.x, -forward.z)
        return state
    }

    /// 只改位置，保留当前旋转与缩放（拖动时用，避免整数化抖动）。
    func moveManipulation(to position: SIMD3<Float>) {
        var t = transform
        t.translation = position
        transform = t
    }
}

/// 供 UI 层直接拿到的可操作对象清单。
enum ManipulationTarget: String, CaseIterable {
    case princess
    case horse
    case carriage

    var label: String {
        switch self {
        case .princess: return "公主"
        case .horse: return "马匹"
        case .carriage: return "马车"
        }
    }
}
