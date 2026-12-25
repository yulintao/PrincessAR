//
//  CarriageTrim.swift
//  PrincessAR
//
//  用户第 4 条：马车"马蹄/马匹/马车都没装饰"。
//  资产里其实已经有 7 种材质（车身/金饰/玻璃/马毛/马蹄/马眼），真正的问题是
//  **轮圈和轮毂跟车身用的是同一个材质**，远看就是一团浅色，轮子没有轮廓。
//  再往资产里加几何装饰风险太大（§31 教训：Blender 往返会改坏节点，把入场打成崩溃），
//  所以改成运行时按"网格名 + 父节点名"给已有网格换材质：
//
//  · 轮圈（`Torus`，父 `Wheel_*`）→ 青铜金；
//  · 轮毂（`Cylinder`，父 `Wheel_*`）→ 冷灰蓝；
//  · 马蹄（`Cylinder`，父 `Horse_Knee_*`）→ 深板岩；
//  · 马鬃/马尾（`Horse_ManeMesh_*` / 父 `Horse_Tail*`）→ 冰蓝；
//  · 马眼（父 `Horse_Head` 的 `Sphere_002…005`）→ 亮黑。
//
//  只换材质、不动层级，装载契约（CarriageNode）与动画代码一行都不用改。
//

import Foundation
import RealityKit
import UIKit
import simd

/// 一辆马车的装饰配色。纯数据，单测可以逐条校验。
public enum CarriageTrimPalette {

    public struct Trim: Equatable {
        public let color: SIMD3<Float>
        public let metallic: Float
        public let roughness: Float
    }

    /// 青铜金：轮圈。
    public static let wheelRim = Trim(color: SIMD3<Float>(0.78, 0.62, 0.28),
                                      metallic: 0.85, roughness: 0.32)
    /// 冷灰蓝：轮毂与车辐。
    public static let wheelHub = Trim(color: SIMD3<Float>(0.30, 0.38, 0.55),
                                      metallic: 0.45, roughness: 0.45)
    /// 深板岩：马蹄。
    public static let hoof = Trim(color: SIMD3<Float>(0.16, 0.17, 0.20),
                                  metallic: 0.10, roughness: 0.70)
    /// 冰蓝：鬃毛与尾梢。
    public static let hair = Trim(color: SIMD3<Float>(0.62, 0.78, 0.95),
                                  metallic: 0.15, roughness: 0.55)
    /// 亮黑：马眼。
    public static let eye = Trim(color: SIMD3<Float>(0.05, 0.06, 0.08),
                                 metallic: 0.30, roughness: 0.18)

    /// 一个网格该不该换色、换成什么。
    /// - Parameters:
    ///   - name: 网格实体名（USD 回读后是 `Torus` / `Cylinder_004` / `Sphere_003` 这种）
    ///   - parent: 父 pivot 名（`Wheel_FL` / `Horse_Knee_FR` / `Horse_Head`…）
    public static func trim(forMeshNamed name: String, parent: String?) -> Trim? {
        let parent = parent ?? ""
        if parent.hasPrefix("Wheel_") {
            if name.hasPrefix("Torus") { return wheelRim }
            if name.hasPrefix("Cylinder") { return wheelHub }
        }
        if parent.hasPrefix("Horse_Knee_"), name.hasPrefix("Cylinder") { return hoof }
        if parent.hasPrefix("Horse_Head"), name.hasPrefix("Sphere_") { return eye }
        if name.hasPrefix("Horse_ManeMesh") { return hair }
        if parent.hasPrefix("Horse_Tail") { return hair }
        return nil
    }

    /// 装饰一共覆盖几类部件（测试用它钉住"别悄悄退化成什么都没做"）。
    public static let kindCount = 5
}

public enum CarriageTrim {

    /// 把配色刷到一个已装载的马车根节点上。返回换过材质的网格数。
    @discardableResult
    public static func apply(to root: Entity) -> Int {
        var painted = 0
        var walker: (Entity) -> Void = { _ in }
        walker = { node in
            if let model = node.components[ModelComponent.self], !model.materials.isEmpty,
               let trim = CarriageTrimPalette.trim(forMeshNamed: node.name,
                                                   parent: node.parent?.name) {
                var pbr = PhysicallyBasedMaterial()
                pbr.baseColor = .init(tint: UIColor(red: CGFloat(trim.color.x),
                                                    green: CGFloat(trim.color.y),
                                                    blue: CGFloat(trim.color.z),
                                                    alpha: 1))
                pbr.metallic = .float(trim.metallic)
                pbr.roughness = .float(trim.roughness)
                node.components.set(ModelComponent(mesh: model.mesh, materials: [pbr]))
                painted += 1
            }
            node.children.forEach(walker)
        }
        walker(root)
        return painted
    }
}
