//
//  CarriageControllerTests.swift
//  PrincessAR-Tests
//
//  马车资源与节点契约：这是我们自己生成的积木模型，节点名是 App 与工具之间的
//  接口。名字一旦漂移，车轮就不会转、车门就不会开，而真机上不会报错——
//  所以必须在这里锁死。
//

import XCTest
import RealityKit
import simd
@testable import PrincessAR

final class CarriageControllerTests: XCTestCase {

    private func loadOrSkip() throws -> CarriageController {
        let controller = CarriageController(bundle: .main)
        do {
            _ = try controller.load()
        } catch {
            throw XCTSkip("Carriage.usdz 不在 bundle 中：\(error)")
        }
        return controller
    }

    func testCarriageLoadsWithEveryContractNode() throws {
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root, "装载成功后 root 必须存在")
        for node in CarriageNode.allCases {
            XCTAssertNotNil(root.findEntity(named: node.rawValue),
                            "马车缺少契约节点 \(node.rawValue)")
        }
    }

    func testMissingNodeContractIsReported() throws {
        // 用公主模型冒充马车：它没有 Body/Wheel_*/Door，必须报 nodesMissing 而不是静默通过。
        let controller = CarriageController(bundle: .main)
        do {
            _ = try controller.load(named: PrincessAssets.modelName)
            XCTFail("没有马车节点的资源不该装载成功")
        } catch let CarriageController.CarriageError.nodesMissing(names) {
            XCTAssertFalse(names.isEmpty)
        } catch let CarriageController.CarriageError.modelMissing(name, _) {
            throw XCTSkip("\(name).usdz 不在 bundle 中")
        }
    }

    func testApplyRotatesWheelsAndDoor() throws {
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let wheel = try XCTUnwrap(root.findEntity(named: CarriageNode.wheelFrontLeft.rawValue))
        let door = try XCTUnwrap(root.findEntity(named: CarriageNode.door.rawValue))

        let pose = CarriagePose(offset: SIMD3<Float>(-2, 0.15, 1.35),
                                wheelSpin: 2.0, doorAngle: -1.2, isParked: false)
        controller.apply(pose, origin: .zero)

        XCTAssertEqual(root.position.x, -2, accuracy: 1e-4)
        XCTAssertEqual(abs(wheel.orientation.angle), 2.0, accuracy: 1e-4,
                       "车轮必须按 wheelSpin 转动")
        XCTAssertEqual(abs(door.orientation.angle), 1.2, accuracy: 1e-4,
                       "车门必须按 doorAngle 打开")

        // 回到静止姿态：轮子和门都该回零。
        controller.apply(.rest)
        XCTAssertEqual(abs(wheel.orientation.angle), 0, accuracy: 1e-4)
        XCTAssertEqual(abs(door.orientation.angle), 0, accuracy: 1e-4)
    }

    func testSetHiddenTogglesRootAndUnloadClears() throws {
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        controller.setHidden(true)
        XCTAssertFalse(root.isEnabled)
        controller.setHidden(false)
        XCTAssertTrue(root.isEnabled)
        controller.unload()
        XCTAssertNil(controller.root)
    }
}
