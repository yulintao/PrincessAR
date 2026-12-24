import XCTest
@testable import PrincessAR

/// 马车节点契约：结构件缺失必须报错，装饰件缺失只能降级。
/// 上一版马车资产重建时 `Roof`、`Lantern_L/R` 被 USD 优化掉，装载直接抛
/// "马车资源缺少节点"，入场和跳舞一起弹"AR 暂时不可用"——这条就是那个坑。
final class CarriageNodeContractTests: XCTestCase {

    func testDecorativeNodesAreNotRequired() {
        XCTAssertFalse(CarriageNode.roof.isRequired, "Roof 缺失不该让整台车报废")
        XCTAssertFalse(CarriageNode.lanternLeft.isRequired)
        XCTAssertFalse(CarriageNode.lanternRight.isRequired)
    }

    func testStructuralNodesAreRequired() {
        let structural: [CarriageNode] = [
            .body, .door,
            .wheelFrontLeft, .wheelFrontRight, .wheelRearLeft, .wheelRearRight,
            .horseBody, .horseNeck, .horseHead,
            .horseLegFrontLeft, .horseLegFrontRight, .horseLegRearLeft, .horseLegRearRight,
            .horseKneeFrontLeft, .horseKneeFrontRight, .horseKneeRearLeft, .horseKneeRearRight
        ]
        for node in structural {
            XCTAssertTrue(node.isRequired, "\(node.rawValue) 是结构件，缺了车走不动")
        }
    }

    func testOnlyThreeNodesAreOptional() {
        let optional = CarriageNode.allCases.filter { !$0.isRequired }
        XCTAssertEqual(optional.count, 3, "可选节点只有 Roof 和两盏灯笼：\(optional.map(\.rawValue))")
    }

    func testWheelsSpinAndHorseJointsAreMapped() {
        XCTAssertTrue(CarriageNode.wheelFrontLeft.spins)
        XCTAssertFalse(CarriageNode.body.spins)
        XCTAssertEqual(CarriageNode.horseLegRearRight.leg, .rearRight)
        XCTAssertEqual(CarriageNode.horseKneeFrontLeft.knee, .frontLeft)
    }
}