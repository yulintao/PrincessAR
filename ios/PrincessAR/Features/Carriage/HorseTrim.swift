//
//  HorseTrim.swift
//  PrincessAR
//
//  用户反馈："马匹要拟真，四肢，尾巴，马鬃，头部马蹄等全身部位，需要重点修饰"。
//  资源是低模 blockout：马身是一块方块、四条腿是方块、蹄子是圆柱、鬃毛尾巴是几片薄板，
//  在 AR 里放大后就是"塑料玩具马"。重做网格要回 Blender 重建整套骨架，风险太大；
//  这里走"运行时加装饰件"的路子：
//
//    · 蹄铁/蹄冠：每只蹄子底下一圈深色蹄铁 + 一圈银边
//    · 护腿：四条腿各一圈绑腿（下段深色、上段米白），让腿看起来有肌肉分节
//    · 鬃毛：沿颈脊加 6 撮发绺，深栗色、微倾，盖住原来那几片平板
//    · 尾梢：尾巴末端加 5 缕向下的发绺
//    · 头部：笼头（额带 + 鼻带 + 颊带）+ 额前银饰
//    · 马身：鞍垫 + 金色胸饰
//
//  全部是"挂在对应节点下的子实体"，因此照样跟着马腿/马尾/马头的动画走，
//  也不会破坏 CarriageNode 的节点契约（只增子节点，不改原有节点）。
//

import Foundation
import RealityKit
import UIKit
import simd

public enum HorseTrim {

    /// 所有装饰件统一加这个前缀，方便测试统计、也方便重复加载时先去重。
    public static let nodePrefix = "HorseTrim_"

    /// 深栗毛色（鬃毛/尾梢）
    static let coatColor = UIColor(red: 0.42, green: 0.24, blue: 0.14, alpha: 1)`n    static let maneColor = UIColor(red: 0.16, green: 0.10, blue: 0.07, alpha: 1)
    /// 蹄铁黑
    static let hoofColor = UIColor(red: 0.11, green: 0.10, blue: 0.10, alpha: 1)
    /// 银饰
    static let steelColor = UIColor(red: 0.78, green: 0.80, blue: 0.84, alpha: 1)
    /// 鞍垫深红
    static let saddleColor = UIColor(red: 0.45, green: 0.12, blue: 0.16, alpha: 1)
    /// 金色饰件
    static let goldColor = UIColor(red: 0.85, green: 0.68, blue: 0.32, alpha: 1)
    /// 绑腿米白
    static let wrapColor = UIColor(red: 0.30, green: 0.19, blue: 0.13, alpha: 1)

    /// 给整棵马车根节点加装饰。重复调用安全（已存在就直接返回）。
    public static func decorate(root: Entity) {
        guard root.findEntity(named: "HorseTrimHost") == nil else { return }
        let host = root.findEntity(named: "HorseTrimHost") ?? makeHost(in: root)

        recolorHorse(root: root)`n        decorateHooves(root: root)
        decorateLegWraps(root: root)
        decorateMane(root: root)
        decorateTail(root: root)
        decorateBridle(root: root)
        decorateSaddle(root: root)
    }

    /// 装饰总数（测试与诊断用）。
    public static func decorationCount(in root: Entity) -> Int {
        var total = 0
        func walk(_ e: Entity) {
            if e.name.hasPrefix(nodePrefix) { total += 1 }
            for child in e.children { walk(child) }
        }
        walk(root)
        return total
    }

    // MARK: - 具体部件

    /// 把低模马原本的白模刷成栗色：只动 `Horse_*` 节点下的网格，
    /// 马车车厢、车轮、灯笼一概不碰。
    private static func recolorHorse(root: Entity) {
        let coatNodes: [String] = [
            CarriageNode.horseBody.rawValue, CarriageNode.horseNeck.rawValue,
            CarriageNode.horseHead.rawValue,
            CarriageNode.horseLegFrontLeft.rawValue, CarriageNode.horseLegFrontRight.rawValue,
            CarriageNode.horseLegRearLeft.rawValue, CarriageNode.horseLegRearRight.rawValue,
            CarriageNode.horseKneeFrontLeft.rawValue, CarriageNode.horseKneeFrontRight.rawValue,
            CarriageNode.horseKneeRearLeft.rawValue, CarriageNode.horseKneeRearRight.rawValue,
            CarriageNode.horseEarLeft.rawValue, CarriageNode.horseEarRight.rawValue
        ]
        let hairNodes: [String] = [
            CarriageNode.horseMane.rawValue, CarriageNode.horseTail.rawValue,
            CarriageNode.horseTailTip.rawValue
        ]
        for name in coatNodes {
            guard let node = root.findEntity(named: name) else { continue }
            paint(node, color: coatColor)
        }
        for name in hairNodes {
            guard let node = root.findEntity(named: name) else { continue }
            paint(node, color: maneColor)
        }
        // 蹄子本身（膝节点下的圆柱）压黑，跟蹄铁连成一体
        for name in [CarriageNode.horseKneeFrontLeft.rawValue, CarriageNode.horseKneeFrontRight.rawValue,
                     CarriageNode.horseKneeRearLeft.rawValue, CarriageNode.horseKneeRearRight.rawValue] {
            guard let knee = root.findEntity(named: name) else { continue }
            for child in knee.children where child.name.hasPrefix(nodePrefix) == false {
                paint(child, color: hoofColor)
            }
        }
    }

    /// 递归把网格换成纯色材质（低模资产是纯色 blockout，没有贴图可丢）。
    private static func paint(_ entity: Entity, color: UIColor) {
        if var model = entity.components[ModelComponent.self] {
            model.materials = [SimpleMaterial(color: color, isMetallic: false)]
            entity.components[ModelComponent.self] = model
        }
        for child in entity.children {
            paint(child, color: color)
        }
    }
    private static func decorateHooves(root: Entity) {
        let knees: [(String, String)] = [
            (CarriageNode.horseKneeFrontLeft.rawValue, "FL"),
            (CarriageNode.horseKneeFrontRight.rawValue, "FR"),
            (CarriageNode.horseKneeRearLeft.rawValue, "RL"),
            (CarriageNode.horseKneeRearRight.rawValue, "RR")
        ]
        for (nodeName, tag) in knees {
            guard let knee = root.findEntity(named: nodeName) else { continue }
            let b = knee.visualBounds(relativeTo: knee)
            let size = SIMD3<Float>(b.extents.x * 1.16, max(0.012, b.extents.y * 0.30), b.extents.z * 1.16)
            let shoe = box(name: "\(nodePrefix)Hoof_\(tag)", size: size,
                           color: hoofColor, metallic: false)
            // 蹄铁压在最下缘，稍微往外露一点边
            shoe.position = SIMD3<Float>(b.center.x, b.min.y + size.y * 0.42, b.center.z)
            knee.addChild(shoe)

            let rimSize = SIMD3<Float>(size.x * 1.06, size.y * 0.28, size.z * 1.06)
            let rim = box(name: "\(nodePrefix)HoofRim_\(tag)", size: rimSize,
                          color: steelColor, metallic: true)
            rim.position = SIMD3<Float>(b.center.x, b.min.y + size.y * 0.86, b.center.z)
            knee.addChild(rim)
        }
    }

    private static func decorateLegWraps(root: Entity) {
        let legs: [(String, String)] = [
            (CarriageNode.horseLegFrontLeft.rawValue, "FL"),
            (CarriageNode.horseLegFrontRight.rawValue, "FR"),
            (CarriageNode.horseLegRearLeft.rawValue, "RL"),
            (CarriageNode.horseLegRearRight.rawValue, "RR")
        ]
        for (nodeName, tag) in legs {
            guard let leg = root.findEntity(named: nodeName) else { continue }
            let b = leg.visualBounds(relativeTo: leg)
            // 只包下三分之一：上半段留出"肩/肘"的轮廓，看起来才有分节而不是一根柱子
            let size = SIMD3<Float>(b.extents.x * 1.10, max(0.015, b.extents.y * 0.32), b.extents.z * 1.10)
            let wrap = box(name: "\(nodePrefix)Wrap_\(tag)", size: size,
                           color: wrapColor, metallic: false)
            wrap.position = SIMD3<Float>(b.center.x, b.min.y + size.y * 0.5 + b.extents.y * 0.10, b.center.z)
            leg.addChild(wrap)

            let cuff = box(name: "\(nodePrefix)Cuff_\(tag)",
                           size: SIMD3<Float>(size.x * 1.08, size.y * 0.18, size.z * 1.08),
                           color: saddleColor, metallic: false)
            cuff.position = SIMD3<Float>(b.center.x, b.min.y + size.y * 1.05, b.center.z)
            leg.addChild(cuff)
        }
    }

    private static func decorateMane(root: Entity) {
        guard let mane = root.findEntity(named: CarriageNode.horseMane.rawValue) else { return }
        let b = mane.visualBounds(relativeTo: mane)
        // 沿颈脊（局部 X 轴）排 6 撮，越靠后越长，形成自然的鬃毛坡度
        let count = 6
        for i in 0..<count {
            let t = Float(i) / Float(max(count - 1, 1))
            let length = b.extents.x * (0.16 + 0.12 * t)
            let strand = box(name: "\(nodePrefix)Mane_\(i)",
                             size: SIMD3<Float>(length, b.extents.y * (0.36 + 0.18 * t), b.extents.z * 0.22),
                             color: maneColor, metallic: false)
            strand.position = SIMD3<Float>(
                b.min.x + b.extents.x * (0.06 + 0.16 * Float(i)),
                b.max.y - b.extents.y * (0.10 + 0.06 * Float(i)),
                b.center.z
            )
            // 往后倒一点，看起来是"垂"下来的，不是插上去的
            strand.orientation = simd_quatf(angle: 0.16 + 0.05 * Float(i), axis: SIMD3<Float>(0, 0, 1))
            mane.addChild(strand)
        }
    }

    private static func decorateTail(root: Entity) {
        for (nodeName, dx) in [("Horse_Tail_2", Float(0)), ("Horse_Tail", Float(-0.02))] {
            guard let node = root.findEntity(named: nodeName) else { continue }
            let b = node.visualBounds(relativeTo: node)
            let count = nodeName == "Horse_Tail_2" ? 5 : 3
            for i in 0..<count {
                let t = Float(i) / Float(max(count - 1, 1))
                let strand = box(name: "\(nodePrefix)Tail_\(nodeName)_\(i)",
                                 size: SIMD3<Float>(b.extents.x * 0.22, b.extents.y * 0.42,
                                                    b.extents.z * 0.22),
                                 color: maneColor, metallic: false)
                strand.position = SIMD3<Float>(b.center.x + (t - 0.5) * b.extents.x * 0.55,
                                               b.min.y + b.extents.y * 0.20,
                                               b.center.z + dx)
                node.addChild(strand)
            }
        }
    }

    private static func decorateBridle(root: Entity) {
        guard let head = root.findEntity(named: CarriageNode.horseHead.rawValue) else { return }
        let b = head.visualBounds(relativeTo: head)
        // 鼻带：横过口鼻的一条皮具
        let noseband = box(name: "\(nodePrefix)Noseband",
                           size: SIMD3<Float>(b.extents.x * 0.92, b.extents.y * 0.13, b.extents.z * 1.14),
                           color: saddleColor, metallic: false)
        noseband.position = SIMD3<Float>(b.center.x, b.min.y + b.extents.y * 0.26, b.center.z)
        head.addChild(noseband)

        // 颊带：两耳后方竖着一条
        let cheek = box(name: "\(nodePrefix)Cheekband",
                        size: SIMD3<Float>(b.extents.x * 0.24, b.extents.y * 0.55, b.extents.z * 1.14),
                        color: saddleColor, metallic: false)
        cheek.position = SIMD3<Float>(b.max.x - b.extents.x * 0.14,
                                      b.min.y + b.extents.y * 0.62, b.center.z)
        head.addChild(cheek)

        // 额饰：两眼之间一枚银片，替代原来空洞的方块脸
        let browband = box(name: "\(nodePrefix)Browband",
                           size: SIMD3<Float>(b.extents.x * 0.34, b.extents.y * 0.07, b.extents.z * 0.86),
                           color: steelColor, metallic: true)
        browband.position = SIMD3<Float>(b.center.x, b.max.y - b.extents.y * 0.16, b.center.z)
        head.addChild(browband)

        // 额前宝石
        let gem = sphere(name: "\(nodePrefix)BrowGem",
                         radius: max(0.008, b.extents.z * 0.10), color: goldColor, metallic: true)
        gem.position = SIMD3<Float>(b.center.x, b.max.y - b.extents.y * 0.06, b.center.z)
        head.addChild(gem)
    }

    private static func decorateSaddle(root: Entity) {
        guard let body = root.findEntity(named: CarriageNode.horseBody.rawValue) else { return }
        let b = body.visualBounds(relativeTo: body)
        let saddle = box(name: "\(nodePrefix)Saddle",
                         size: SIMD3<Float>(b.extents.x * 0.46, b.extents.y * 0.10, b.extents.z * 0.86),
                         color: saddleColor, metallic: false)
        saddle.position = SIMD3<Float>(b.center.x, b.max.y + b.extents.y * 0.06, b.center.z)
        body.addChild(saddle)

        let trim = box(name: "\(nodePrefix)SaddleTrim",
                       size: SIMD3<Float>(b.extents.x * 0.48, b.extents.y * 0.035, b.extents.z * 0.88),
                       color: goldColor, metallic: true)
        trim.position = SIMD3<Float>(b.center.x, b.max.y + b.extents.y * 0.12, b.center.z)
        body.addChild(trim)

        // 胸饰：扁平的一块金色胸牌（球体在低模马上会变成"贴了个球"，改成薄片）
        let chest = box(name: "\(nodePrefix)ChestPlate",
                        size: SIMD3<Float>(b.extents.x * 0.10, b.extents.y * 0.30, b.extents.z * 0.28),
                        color: goldColor, metallic: true)
        chest.position = SIMD3<Float>(b.max.x + b.extents.x * 0.02, b.center.y, b.center.z)
        body.addChild(chest)
    }

    // MARK: - 工具

    private static func makeHost(in root: Entity) -> Entity {
        let host = Entity()
        host.name = "HorseTrimHost"
        root.addChild(host)
        return host
    }

    private static func box(name: String, size: SIMD3<Float>,
                            color: UIColor, metallic: Bool) -> ModelEntity {
        let mesh = MeshResource.generateBox(size: size, cornerRadius: min(size.x, min(size.y, size.z)) * 0.18)
        let entity = ModelEntity(mesh: mesh,
                                 materials: [SimpleMaterial(color: color, isMetallic: metallic)])
        entity.name = name
        return entity
    }

    private static func sphere(name: String, radius: Float,
                               color: UIColor, metallic: Bool) -> ModelEntity {
        let mesh = MeshResource.generateSphere(radius: radius)
        let entity = ModelEntity(mesh: mesh,
                                 materials: [SimpleMaterial(color: color, isMetallic: metallic)])
        entity.name = name
        return entity
    }
}
