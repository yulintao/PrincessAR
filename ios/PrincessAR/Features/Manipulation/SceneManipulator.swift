//
//  SceneManipulator.swift
//  PrincessAR
//
//  参照 PICO 空间交互（空间地图 + 实体全 3D 操作）的纯逻辑层。
//  把「单指拖动 / 双指扭转 / 双指捏合」三种手势折算成实体的世界位姿增量和等比缩放，
//  并把结果夹在舞台可容纳的范围内，保证任何手势都不会把公主、马匹或马车甩出画幅。
//

import Foundation
import simd

/// 全 3D 操作的边界约束（单位：米 / 倍）。
struct ManipulationLimits: Equatable {
    var minScale: Float
    var maxScale: Float
    /// 底面允许的最低高度，负数表示容许轻微入地（贴地时留一点余量）。
    var minY: Float
    var maxY: Float
    /// 以舞台原点为中心的水平半径上限。
    var maxRadius: Float

    static let `default` = ManipulationLimits(
        minScale: 0.35,
        maxScale: 2.5,
        minY: -0.15,
        maxY: 2.40,
        maxRadius: 5.0
    )
}

/// 一次操作的累计状态：位置、偏航、等比缩放。
///
/// 纯值类型，不依赖 RealityKit，单测可以直接比对矩阵与标量。
struct ManipulationState: Equatable {
    var position: SIMD3<Float> = .zero
    var yaw: Float = 0
    var scale: Float = 1

    /// 用于 `Entity.transform` 的缩放向量。
    var scaleVector: SIMD3<Float> { SIMD3<Float>(repeating: scale) }

    /// 绕 Y 轴的旋转四元数。
    var orientation: simd_quatf { simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0)) }

    /// 4×4 变换矩阵（RealityKit 与单测共用同一条算式）。
    var transform: float4x4 {
        var m = float4x4(diagonal: SIMD4<Float>(scale, scale, scale, 1))
        let c = cos(yaw)
        let s = sin(yaw)
        m.columns.0 = SIMD4<Float>(c * scale, 0, -s * scale, 0)
        m.columns.1 = SIMD4<Float>(0, scale, 0, 0)
        m.columns.2 = SIMD4<Float>(s * scale, 0, c * scale, 0)
        m.columns.3 = SIMD4<Float>(position.x, position.y, position.z, 1)
        return m
    }

    /// 水平半径。
    var radius: Float { sqrt(position.x * position.x + position.z * position.z) }
}

/// 手势 → 位姿的换算器。
struct SceneManipulator {
    var limits: ManipulationLimits
    private(set) var state: ManipulationState
    private var dragAnchor: SIMD3<Float>?

    init(state: ManipulationState = ManipulationState(), limits: ManipulationLimits = .default) {
        self.state = state
        self.limits = limits
    }

    // MARK: - 拖动

    /// 开始拖动，记录锚点，避免多指抬起时位置跳变。
    mutating func beginDrag() {
        dragAnchor = state.position
    }

    /// 单指在水平面上的位移（相机空间已投影到地面，单位米）。
    mutating func drag(by delta: SIMD3<Float>) {
        guard let anchor = dragAnchor else {
            dragAnchor = state.position
            drag(by: delta)
            return
        }
        var next = SIMD3<Float>(anchor.x + delta.x, anchor.y + delta.y, anchor.z + delta.z)
        next.y = min(max(next.y, limits.minY), limits.maxY)

        let flat = SIMD3<Float>(next.x, 0, next.z)
        let length = simd_length(flat)
        if limits.maxRadius > 0, length > limits.maxRadius {
            let k = limits.maxRadius / length
            next.x = flat.x * k
            next.z = flat.z * k
        }
        state.position = next
    }

    /// 结束拖动，松开锚点。
    mutating func endDrag() {
        dragAnchor = nil
    }

    var isDragging: Bool { dragAnchor != nil }

    // MARK: - 扭转 / 缩放

    /// 双指绕屏幕中心的旋转，单位弧度。
    mutating func twist(by radians: Float) {
        state.yaw = normalizeAngle(state.yaw + radians)
    }

    /// 双指捏合倍率（相对手势开始时的 1.0）。
    mutating func pinch(to factor: Float) {
        guard factor.isFinite, factor > 0 else { return }
        let scaled = state.scale * factor
        state.scale = min(max(scaled, limits.minScale), limits.maxScale)
    }

    /// 直接把缩放设成绝对值（滑块或按钮用）。
    mutating func setScale(_ value: Float) {
        guard value.isFinite else { return }
        state.scale = min(max(value, limits.minScale), limits.maxScale)
    }

    /// 把实体吸到脚下地面（y = height）。
    mutating func snapToFloor(height: Float) {
        state.position.y = min(max(height, limits.minY), limits.maxY)
    }

    /// 回到初始位姿。
    mutating func reset(to origin: ManipulationState = ManipulationState()) {
        state = origin
        state.position.y = min(max(state.position.y, limits.minY), limits.maxY)
        state.scale = min(max(state.scale, limits.minScale), limits.maxScale)
        dragAnchor = nil
    }

    /// 把角度归一到 (-π, π]，避免多圈旋转后数值漂移。
    private func normalizeAngle(_ value: Float) -> Float {
        guard value.isFinite else { return state.yaw }
        let twoPi = Float.pi * 2
        var v = value.truncatingRemainder(dividingBy: twoPi)
        if v > Float.pi { v -= twoPi }
        if v <= -Float.pi { v += twoPi }
        return v
    }
}
