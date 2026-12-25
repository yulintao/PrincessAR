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
                                wheelSpin: 2.0, doorAngle: -1.2,
                                distance: 2.0, isParked: false)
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

    func testApplySwingsHorseLegs() throws {
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let leg = try XCTUnwrap(root.findEntity(named: CarriageNode.horseLegFrontLeft.rawValue),
                                "马匹左前腿必须是独立 pivot")
        let knee = try XCTUnwrap(root.findEntity(named: CarriageNode.horseKneeFrontLeft.rawValue),
                                 "马匹左前膝必须是独立 pivot")
        let tail = try XCTUnwrap(root.findEntity(named: CarriageNode.horseTail.rawValue))
        let pose = CarriagePose(offset: .zero, wheelSpin: 0, doorAngle: 0,
                                distance: 2.0, isParked: false)

        let horse = HorsePose(legFrontLeft: 0.3, legFrontRight: -0.3,
                              legRearLeft: -0.3, legRearRight: 0.3,
                              kneeFrontLeft: -0.5, kneeFrontRight: 0,
                              kneeRearLeft: 0, kneeRearRight: -0.5,
                              neck: 0.05, head: 0.06,
                              hoofFrontLeft: 0.17, hoofFrontRight: -0.17,
                              hoofRearLeft: -0.17, hoofRearRight: 0.17,
                              tail: 0.08)
        controller.apply(pose, horse: horse, origin: .zero)
        XCTAssertEqual(abs(leg.orientation.angle), 0.3, accuracy: 1e-4,
                       "马腿必须按 HorsePose 摆动")
        XCTAssertEqual(abs(knee.orientation.angle), 0.5, accuracy: 1e-4,
                       "马膝必须按 HorsePose 折起来")
        XCTAssertEqual(abs(tail.orientation.angle), 0.08, accuracy: 1e-4)

        // 头 pivot 与蹄网格都要被写进去，否则"点头 / 蹄找平"只是纸面上的数字。
        let head = try XCTUnwrap(root.findEntity(named: CarriageNode.horseHead.rawValue))
        XCTAssertEqual(abs(head.orientation.angle), 0.06, accuracy: 1e-4,
                       "头必须按 HorsePose.head 点头")
        let hoof = try XCTUnwrap(root.findEntity(named: "Horse_Leg_FL_Hoof"),
                                 "蹄网格 Horse_Leg_FL_Hoof 必须存在")
        XCTAssertEqual(abs(hoof.orientation.angle), 0.17, accuracy: 1e-4,
                       "蹄必须按找平角反转")

        // 停稳后必须回到站立姿势，否则马会静止在原地踏步。
        controller.apply(pose, horse: .rest, origin: .zero)
        XCTAssertEqual(abs(leg.orientation.angle), 0, accuracy: 1e-4)
        XCTAssertEqual(abs(knee.orientation.angle), 0, accuracy: 1e-4)
        XCTAssertEqual(abs(tail.orientation.angle), 0, accuracy: 1e-4)
        XCTAssertEqual(abs(head.orientation.angle), 0, accuracy: 1e-4)
        XCTAssertEqual(abs(hoof.orientation.angle), 0, accuracy: 1e-4)
    }

    func testHorseBodyRisesAndFallsWithBodyLift() throws {
        // 马身起伏写在 Horse_Body 的 Y 位移上，且必须"静止位置 + 位移"，
        // 不能逐帧累加（累加会让马一路飞走）。腿不是它的子节点，所以腿不动。
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let body = try XCTUnwrap(root.findEntity(named: CarriageNode.horseBody.rawValue),
                                 "Horse_Body 必须是契约节点")
        let leg = try XCTUnwrap(root.findEntity(named: CarriageNode.horseLegFrontLeft.rawValue))
        // 资源根上带 Blender→RealityKit 的 −90° 旋转，所以一律看**世界坐标**：
        // 起伏必须真的是世界竖直方向，不能顺着本地轴把马"往前推"。
        //
        // 基准必须**在第一次 apply 之后**取：apply 会做两件装载时没做的事——
        // 把 root 摆到 `origin + pose.offset`（装载位置不是原点）、
        // 以及按 `facingYaw` 转 −90° 让车头朝 +X。先取基准再 apply，量到的
        // 就是"整台车被搬走 + 转了个身"，不是马身自己在动（实测跑出 2.54 m 漂移）。
        controller.apply(.rest)
        let baseWorld = body.position(relativeTo: nil)
        let legBaseWorld = leg.position(relativeTo: nil)
        // root 上挂着整车缩放（carriageScale），世界里的位移会被一起缩掉，
        // 所以"下沉 2 cm"在世界上是 0.02 × scale。基准仍取第一次 apply 之后。
        let worldScale = root.scale.x

        controller.apply(.rest, horse: HorsePose(legFrontLeft: 0, legFrontRight: 0,
                                                legRearLeft: 0, legRearRight: 0,
                                                kneeFrontLeft: 0, kneeFrontRight: 0,
                                                kneeRearLeft: 0, kneeRearRight: 0,
                                                neck: 0, head: 0,
                                                hoofFrontLeft: 0, hoofFrontRight: 0,
                                                hoofRearLeft: 0, hoofRearRight: 0,
                                                tail: 0, bodyLift: -0.02))
        XCTAssertEqual(body.position(relativeTo: nil).y, baseWorld.y - 0.02 * worldScale, accuracy: 1e-4,
                       "马身必须在世界里竖直下沉 bodyLift")
        let drift = body.position(relativeTo: nil) - baseWorld
        XCTAssertEqual(hypot(drift.x, drift.z), 0, accuracy: 1e-4,
                       "只能上下动，不能沿水平方向漂")
        XCTAssertEqual(leg.position(relativeTo: nil).y, legBaseWorld.y, accuracy: 1e-4,
                       "四条腿必须仍踩在地上")

        // 连续多帧同一个 float 也不该累加。
        for _ in 0..<5 {
            controller.apply(.rest, horse: HorsePose(legFrontLeft: 0, legFrontRight: 0,
                                                    legRearLeft: 0, legRearRight: 0,
                                                    kneeFrontLeft: 0, kneeFrontRight: 0,
                                                    kneeRearLeft: 0, kneeRearRight: 0,
                                                    neck: 0, head: 0,
                                                    hoofFrontLeft: 0, hoofFrontRight: 0,
                                                    hoofRearLeft: 0, hoofRearRight: 0,
                                                    tail: 0, bodyLift: -0.02))
        }
        XCTAssertEqual(body.position(relativeTo: nil).y, baseWorld.y - 0.02 * worldScale, accuracy: 1e-4,
                       "同一帧重复应用不能累加")

        controller.apply(.rest)
        XCTAssertEqual(body.position(relativeTo: nil).y, baseWorld.y, accuracy: 1e-4,
                       "停稳后要回到静止高度")
    }

    func testHorseBodyPitchesWithoutStackingOrMovingTheLegs() throws {
        // 俯仰写 `Horse_Body` 的朝向：静止朝向 × 绕车身横轴的角。
        // 关键三点：角度不叠加、轴是水平的、腿不跟着转。
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let body = try XCTUnwrap(root.findEntity(named: CarriageNode.horseBody.rawValue))
        let leg = try XCTUnwrap(root.findEntity(named: CarriageNode.horseLegFrontLeft.rawValue))
        // 同样：先 apply 一次把 root 摆到最终位置与朝向后，再取静止朝向基准。
        controller.apply(.rest)
        let base = body.orientation(relativeTo: nil)

        func pose(_ pitch: Float) -> HorsePose {
            HorsePose(legFrontLeft: 0, legFrontRight: 0,
                      legRearLeft: 0, legRearRight: 0,
                      kneeFrontLeft: 0, kneeFrontRight: 0,
                      kneeRearLeft: 0, kneeRearRight: 0,
                      neck: 0, head: 0,
                      hoofFrontLeft: 0, hoofFrontRight: 0,
                      hoofRearLeft: 0, hoofRearRight: 0,
                      tail: 0, bodyLift: 0, bodyPitch: pitch)
        }

        // 腿 pivot 自带角度（静止朝向不是单位四元数），先写一帧俯仰为 0 的姿态，
        // 把腿的基准朝向记下来，再检查俯仰有没有把它带走。
        controller.apply(.rest, horse: pose(0))
        let legBase = leg.orientation(relativeTo: nil)

        for _ in 0..<3 {
            controller.apply(.rest, horse: pose(-0.06))
        }
        // `simd_quatf.angle` 落在 0…2π：负俯仰（前低后高）会读成 2π−0.06。
        // 这里要的是"角度大小"，先把四元数角折到 ±π 再取绝对值。
        let rel = body.orientation(relativeTo: nil) * base.inverse
        let relAngle = rel.angle > .pi ? rel.angle - 2 * .pi : rel.angle
        XCTAssertEqual(abs(relAngle), 0.06, accuracy: 1e-4, "俯仰角不能被反复应用叠成 3 倍")
        XCTAssertEqual(abs(rel.axis.y), 0, accuracy: 1e-3, "俯仰轴必须是水平的（车身横轴）")
        XCTAssertEqual(abs((leg.orientation(relativeTo: nil) * legBase.inverse).angle), 0,
                       accuracy: 1e-4, "腿不能跟着马身转")
        controller.apply(.rest)
        XCTAssertEqual(abs((body.orientation(relativeTo: nil) * base.inverse).angle), 0,
                       accuracy: 1e-4, "停稳后要回到静止朝向")
    }

    func testManePivotSwingsAndResets() throws {
        // 鬃毛必须是独立 pivot（挂在脖子下），否则次级摆动会跟脖子硬焊在一起。
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let mane = try XCTUnwrap(root.findEntity(named: CarriageNode.horseMane.rawValue),
                                 "Horse_Mane 必须是独立 pivot")
        XCTAssertNotNil(mane.parent, "鬃毛应挂在脖子下")
        XCTAssertEqual(mane.parent?.name, CarriageNode.horseNeck.rawValue)

        controller.apply(.rest, horse: HorsePose(legFrontLeft: 0, legFrontRight: 0,
                                                legRearLeft: 0, legRearRight: 0,
                                                kneeFrontLeft: 0, kneeFrontRight: 0,
                                                kneeRearLeft: 0, kneeRearRight: 0,
                                                neck: 0, head: 0,
                                                hoofFrontLeft: 0, hoofFrontRight: 0,
                                                hoofRearLeft: 0, hoofRearRight: 0,
                                                tail: 0, bodyLift: 0, bodyPitch: 0,
                                                mane: 0.1))
        XCTAssertEqual(abs(mane.orientation.angle), 0.1, accuracy: 1e-4,
                       "鬃毛必须按 HorsePose.mane 摆动")

        controller.apply(.rest)
        XCTAssertEqual(abs(mane.orientation.angle), 0, accuracy: 1e-4, "停稳后鬃毛归零")
    }

    func testTailTipPivotSwingsAndLifts() throws {
        // 尾梢是第二根 pivot，挂在 `Horse_Tail` 下；左右甩与抬角要能各自生效，
        // 不能互相覆盖（同一个节点的两个旋转必须合成一个四元数）。
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let tip = try XCTUnwrap(root.findEntity(named: CarriageNode.horseTailTip.rawValue),
                                "Horse_Tail_2 必须是独立 pivot")
        XCTAssertEqual(tip.parent?.name, CarriageNode.horseTail.rawValue, "尾梢应挂在上半段尾巴下")

        func pose(swing: Float, droop: Float) -> HorsePose {
            HorsePose(legFrontLeft: 0, legFrontRight: 0,
                      legRearLeft: 0, legRearRight: 0,
                      kneeFrontLeft: 0, kneeFrontRight: 0,
                      kneeRearLeft: 0, kneeRearRight: 0,
                      neck: 0, head: 0,
                      hoofFrontLeft: 0, hoofFrontRight: 0,
                      hoofRearLeft: 0, hoofRearRight: 0,
                      tail: 0, bodyLift: 0, bodyPitch: 0,
                      mane: 0, tailTip: swing, tailDroop: droop)
        }

        controller.apply(.rest, horse: pose(swing: 0.2, droop: 0))
        XCTAssertEqual(abs(tip.orientation.angle), 0.2, accuracy: 1e-4, "尾梢必须左右甩")

        controller.apply(.rest, horse: pose(swing: 0, droop: 0.1))
        XCTAssertEqual(abs(tip.orientation.angle), 0.1, accuracy: 1e-4, "尾梢必须能抬起")

        controller.apply(.rest)
        XCTAssertEqual(abs(tip.orientation.angle), 0, accuracy: 1e-4, "停稳后尾梢归零")
    }

    func testCabinSuspensionMovesOnlyTheShell() throws {
        // 悬挂写在 `Body` 这一个 pivot 上：整节车厢（墙/座椅/门）跟着下沉与侧倾，
        // 车轮必须还压在地上。也验证"静止位置 + 位移"，重复应用不累加。
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let body = try XCTUnwrap(root.findEntity(named: CarriageNode.body.rawValue))
        let wheel = try XCTUnwrap(root.findEntity(named: CarriageNode.wheelFrontLeft.rawValue))
        // 先跑一次 apply(.rest)：它会写 root.scale 与 root 位置，
        // 基准必须在"车已经摆好"之后取，否则量到的是整车缩放/搬家。
        controller.apply(.rest)
        let worldScale = root.scale.x
        let baseWorld = body.position(relativeTo: nil)
        let wheelBaseWorld = wheel.position(relativeTo: nil)
        let baseOrientation = body.orientation

        func assertOrientationMatchesBase(_ message: String, file: StaticString = #filePath,
                                          line: UInt = #line) {
            XCTAssertEqual(body.orientation.real, baseOrientation.real, accuracy: 1e-5,
                           message, file: file, line: line)
            XCTAssertEqual(simd_length(body.orientation.imag), simd_length(baseOrientation.imag),
                           accuracy: 1e-5, message, file: file, line: line)
        }

        var pose = CarriagePose.rest
        pose.bodyLift = -0.012
        controller.apply(pose)
        XCTAssertEqual(body.position(relativeTo: nil).y, baseWorld.y - 0.012 * worldScale, accuracy: 1e-4,
                       "车厢必须在世界里竖直下沉 bodyLift")
        let drift = body.position(relativeTo: nil) - baseWorld
        XCTAssertEqual(hypot(drift.x, drift.z), 0, accuracy: 1e-4,
                       "悬挂不能把车厢沿水平方向推走")
        XCTAssertEqual(wheel.position(relativeTo: nil).y, wheelBaseWorld.y, accuracy: 1e-4,
                       "车轮必须仍压在地上")
        assertOrientationMatchesBase("只有位移时不该带出侧倾角")

        pose.bodyLift = 0
        pose.bodyRoll = 0.01
        controller.apply(pose)
        XCTAssertEqual(body.position(relativeTo: nil).y, baseWorld.y, accuracy: 1e-4)
        let rolled = body.orientation
        XCTAssertGreaterThan(abs(simd_length(rolled.imag) - simd_length(baseOrientation.imag)),
                             1e-3, "侧倾必须真的写到车厢朝向上")

        for _ in 0..<4 { controller.apply(pose) }
        XCTAssertEqual(body.orientation.real, rolled.real, accuracy: 1e-5,
                       "同一帧重复应用不能累加侧倾")
        XCTAssertEqual(simd_length(body.orientation.imag), simd_length(rolled.imag),
                       accuracy: 1e-5, "同一帧重复应用不能累加侧倾")

        controller.apply(.rest)
        XCTAssertEqual(body.position(relativeTo: nil).y, baseWorld.y, accuracy: 1e-4)
        assertOrientationMatchesBase("停稳后车厢必须回正")
    }

    func testEarsArePivotsUnderTheHeadAndKeepTheirSpread() throws {
        // 耳朵是 pivot，抽动叠在资源自带的"外张角"上——如果直接覆盖朝向，
        // 耳朵会立正成一柱（近景一眼就能看出来）。这里用"相对静止朝向的差角"断言。
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let head = try XCTUnwrap(root.findEntity(named: CarriageNode.horseHead.rawValue))
        let left = try XCTUnwrap(root.findEntity(named: CarriageNode.horseEarLeft.rawValue))
        let right = try XCTUnwrap(root.findEntity(named: CarriageNode.horseEarRight.rawValue))
        XCTAssertEqual(left.parent?.name, head.name, "耳朵必须挂在头上")
        XCTAssertEqual(right.parent?.name, head.name)
        let leftBase = left.orientation
        let rightBase = right.orientation
        XCTAssertGreaterThan(abs(simd_length(leftBase.imag)), 0, "资源里耳朵应自带外张角")
        XCTAssertGreaterThan(abs(simd_length(rightBase.imag)), 0)

        var pose = HorsePose.rest
        pose.earLeft = 0.2
        controller.apply(.rest, horse: pose)
        let leftDelta = leftBase.inverse * left.orientation
        XCTAssertEqual(abs(leftDelta.angle), 0.2, accuracy: 1e-3,
                       "抽动角必须叠加在静止朝向上")
        XCTAssertEqual(abs((rightBase.inverse * right.orientation).angle), 0, accuracy: 1e-3,
                       "右耳不该跟着左耳动")

        controller.apply(.rest)
        let backDelta = leftBase.inverse * left.orientation
        XCTAssertEqual(abs(backDelta.angle), 0, accuracy: 1e-3,
                       "静止姿势要把耳朵放回外张角")
    }

    func testLanternsGlowAndLeanWithoutStacking() throws {
        // 亮度写成"灯笼放大"（1 + 深度 × 亮度）与自发光强度。这里断言缩放这条：
        // 它既不依赖材质可读性，也足以证明"亮的时候灯真的鼓起来"。
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let left = try XCTUnwrap(root.findEntity(named: CarriageNode.lanternLeft.rawValue))
        let right = try XCTUnwrap(root.findEntity(named: CarriageNode.lanternRight.rawValue))
        let leftBase = left.scale
        let rightBase = right.scale

        var pose = CarriagePose.rest
        pose.lanternLeft = 1
        controller.apply(pose)
        XCTAssertEqual(left.scale.x, leftBase.x * (1 + controller.geometry.lanternScaleDepth),
                       accuracy: 1e-4, "最亮时左灯应胀到满幅")
        XCTAssertEqual(right.scale.x, rightBase.x, accuracy: 1e-4, "右灯不该跟着左灯亮")

        pose.lanternRight = 1
        controller.apply(pose)
        XCTAssertEqual(right.scale.x, rightBase.x * (1 + controller.geometry.lanternScaleDepth),
                       accuracy: 1e-4)

        for _ in 0..<4 { controller.apply(pose) }
        XCTAssertEqual(left.scale.x, leftBase.x * (1 + controller.geometry.lanternScaleDepth),
                       accuracy: 1e-4, "同一亮度重复应用不能把灯笼越吹越大")

        controller.apply(.rest)
        XCTAssertEqual(left.scale.x, leftBase.x, accuracy: 1e-4, "亮度归零时灯笼回到原尺寸")
    }

    func testEveryHoofMeshExists() throws {
        // 蹄没有自己的契约节点（它是膝下的网格），所以这里按实体名逐个确认，
        // 免得哪天改了导出脚本、App 的找平动画静默失效。
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        for leg in HorseLeg.allCases {
            XCTAssertNotNil(root.findEntity(named: CarriageController.hoofEntityName(leg)),
                            "缺少蹄网格 \(CarriageController.hoofEntityName(leg))")
        }
    }

    func testEveryHorseJointHasAnEntity() throws {
        let controller = try loadOrSkip()
        let root = try XCTUnwrap(controller.root)
        let joints = CarriageNode.allCases.filter(\.isHorseJoint)
        // 四条肩/髋 + 四条膝 = 8 个关节 pivot，任何一个缺失都会让腿摆不动。
        XCTAssertEqual(joints.count, 8)
        for node in joints {
            XCTAssertNotNil(root.findEntity(named: node.rawValue),
                            "缺少马匹关节节点 \(node.rawValue)")
        }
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
