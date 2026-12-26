import XCTest
import RealityKit
import simd
@testable import PrincessAR

/// 马匹装饰（§38）的契约测试：装饰件必须挂在正确的节点下（这样才跟着步态动画走），
/// 而且重复调用不能翻倍堆叠。
@MainActor
final class HorseTrimTests: XCTestCase {

    private func makeHorseTree() -> Entity {
        let root = Entity()
        let joints: [CarriageNode] = [
            .horseBody, .horseNeck, .horseHead, .horseMane,
            .horseLegFrontLeft, .horseLegFrontRight, .horseLegRearLeft, .horseLegRearRight,
            .horseKneeFrontLeft, .horseKneeFrontRight, .horseKneeRearLeft, .horseKneeRearRight,
            .horseTail, .horseTailTip
        ]
        for joint in joints {
            let node = Entity()
            node.name = joint.rawValue
            // 给个 5 cm 的占位网格，装饰要按 bounds 定位
            let mesh = MeshResource.generateBox(size: SIMD3<Float>(repeating: 0.05))
            let box = ModelEntity(mesh: mesh, materials: [SimpleMaterial(color: .gray, isMetallic: false)])
            node.addChild(box)
            root.addChild(node)
        }
        return root
    }

    func testDecorationCountIsSubstantial() {
        let root = makeHorseTree()
        HorseTrim.decorate(root: root)
        // 4 蹄铁 + 4 蹄铁银边 + 4 护腿 + 4 绑腿上沿 + 6 鬃毛 + 5 尾梢 + 3 尾根
        // + 鼻带 + 颊带 + 额带 + 额饰 + 鞍垫 + 鞍垫金边 + 胸饰 = 32
        let count = HorseTrim.decorationCount(in: root)
        XCTAssertGreaterThanOrEqual(count, 24, "马匹装饰太少，等于没修")
        XCTAssertLessThanOrEqual(count, 48, "装饰堆太多了：\(count)")
    }

    func testHoovesAreChildrenOfTheKneePivots() {
        let root = makeHorseTree()
        HorseTrim.decorate(root: root)
        let knee = root.findEntity(named: CarriageNode.horseKneeFrontLeft.rawValue)
        let hoof = knee?.findEntity(named: "\(HorseTrim.nodePrefix)Hoof_FL")
        XCTAssertNotNil(hoof, "蹄铁必须挂在 Horse_Knee_FL 下，否则抬蹄时会留在原地")
    }

    func testManeAndTailAttachToTheirPivots() {
        let root = makeHorseTree()
        HorseTrim.decorate(root: root)
        let mane = root.findEntity(named: CarriageNode.horseMane.rawValue)
        let maneChildren = mane?.children.filter { $0.name.hasPrefix("\(HorseTrim.nodePrefix)Mane_") } ?? []
        XCTAssertEqual(maneChildren.count, 6, "鬃毛要成绺，不是一整块")

        let tailTip = root.findEntity(named: CarriageNode.horseTailTip.rawValue)
        let tailChildren = tailTip?.children.filter { $0.name.contains("Tail_Horse_Tail_2") } ?? []
        XCTAssertEqual(tailChildren.count, 5, "尾梢要分缕，甩尾时才像毛")
    }

    func testDecorateIsIdempotent() {
        let root = makeHorseTree()
        HorseTrim.decorate(root: root)
        let first = HorseTrim.decorationCount(in: root)
        HorseTrim.decorate(root: root)
        XCTAssertEqual(HorseTrim.decorationCount(in: root), first, "重复加载不能把装饰叠成两层")
    }
}
