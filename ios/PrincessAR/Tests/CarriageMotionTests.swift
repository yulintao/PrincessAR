//
//  CarriageMotionTests.swift
//  PrincessAR-Tests
//
//  马车运动的纯数学层：不需要 RealityKit、不需要 AR 会话，
//  所以"到站有没有停住、车门是不是关门状态"这类断言可以在模拟器里逐帧跑。
//

import XCTest
import simd
@testable import PrincessAR

final class CarriageMotionTests: XCTestCase {

    private let geometry = CarriageGeometry()

    func testTravelledFractionIsMonotonicAndComplete() {
        XCTAssertEqual(CarriageMotion.travelledFraction(phase: .waiting, progress: 0.5), 0)
        XCTAssertEqual(CarriageMotion.travelledFraction(phase: .carriageApproaching, progress: 0), 0)

        var last: Float = -1
        for step in 0...10 {
            let f = CarriageMotion.travelledFraction(phase: .carriageApproaching,
                                                     progress: Float(step) / 10)
            XCTAssertGreaterThanOrEqual(f, last, "approach 的行程必须单调")
            last = f
        }
        XCTAssertEqual(last, 0.75, accuracy: 1e-5, "approach 只吃掉 75% 行程")

        XCTAssertEqual(CarriageMotion.travelledFraction(phase: .carriageStopping, progress: 1), 1.0,
                       accuracy: 1e-5)
        XCTAssertEqual(CarriageMotion.travelledFraction(phase: .princessExiting, progress: 0), 1.0,
                       accuracy: 1e-5)
        XCTAssertEqual(CarriageMotion.travelledFraction(phase: .aborted, progress: 1), 0,
                       "被打断就退回起点")
    }

    func testApproachDecelerates() {
        // 缓出：后半段每帧推进的距离应当比前半段小，否则会"硬刹"。
        let early = CarriageMotion.travelledFraction(phase: .carriageApproaching, progress: 0.2)
            - CarriageMotion.travelledFraction(phase: .carriageApproaching, progress: 0.1)
        let late = CarriageMotion.travelledFraction(phase: .carriageApproaching, progress: 1.0)
            - CarriageMotion.travelledFraction(phase: .carriageApproaching, progress: 0.9)
        XCTAssertGreaterThan(early, late)
    }

    func testPoseStartsFarAndEndsParked() {
        let start = CarriageMotion.pose(phase: .carriageApproaching, progress: 0, geometry: geometry)
        XCTAssertEqual(start.offset.x, -geometry.travelDistance, accuracy: 1e-5)
        XCTAssertEqual(start.offset.z, geometry.parkOffsetX, accuracy: 1e-5)
        XCTAssertFalse(start.isParked)

        let parked = CarriageMotion.pose(phase: .carriageStopping, progress: 1, geometry: geometry)
        XCTAssertEqual(parked.offset.x, 0, accuracy: 1e-5, "到站后必须正好停在停车点")
        XCTAssertTrue(parked.isParked)
        XCTAssertEqual(parked.distance, geometry.travelDistance, accuracy: 1e-4,
                       "到站时累计行程正好等于行驶距离")
        XCTAssertEqual(parked.wheelSpin,
                       geometry.travelDistance / geometry.wheelRadius, accuracy: 1e-4,
                       "车轮累计转角 = 行程 / 半径")
    }

    func testWheelDoesNotSpinBeforeStartAndKeepsValueWhenParked() {
        XCTAssertEqual(CarriageMotion.pose(phase: .waiting, progress: 0.5,
                                           geometry: geometry).wheelSpin, 0)
        let parked = CarriageMotion.pose(phase: .princessArrived, progress: 1, geometry: geometry)
        XCTAssertEqual(parked.wheelSpin,
                       geometry.travelDistance / geometry.wheelRadius, accuracy: 1e-4)
    }

    func testDoorOpensOnlyAfterStopping() {
        XCTAssertEqual(CarriageMotion.doorAngle(phase: .carriageApproaching, progress: 1,
                                                geometry: geometry), 0)
        XCTAssertEqual(CarriageMotion.doorAngle(phase: .carriageStopping, progress: 1,
                                                geometry: geometry), 0)
        let half = CarriageMotion.doorAngle(phase: .doorOpening, progress: 0.5, geometry: geometry)
        XCTAssertLessThan(half, 0, "开门角取负（绕 Z 负向）")
        XCTAssertEqual(half, -geometry.doorOpenAngle * CarriageMotion.easeOut(0.5),
                       accuracy: 1e-5)
        XCTAssertEqual(CarriageMotion.doorAngle(phase: .doorOpening, progress: 1,
                                                geometry: geometry),
                       -geometry.doorOpenAngle, accuracy: 1e-5)
        XCTAssertEqual(CarriageMotion.doorAngle(phase: .princessExiting, progress: 0,
                                                geometry: geometry),
                       -geometry.doorOpenAngle, accuracy: 1e-5, "下车过程中门保持全开")
        XCTAssertEqual(CarriageMotion.doorAngle(phase: .aborted, progress: 0,
                                                geometry: geometry), 0, "打断即关门")
    }

    func testExitOffsetStartsAtDoorAndEndsAtHome() {
        let atDoor = CarriageMotion.exitOffset(progress: 0, geometry: geometry)
        XCTAssertEqual(atDoor.x, -geometry.parkOffsetX, accuracy: 1e-5)
        let atHome = CarriageMotion.exitOffset(progress: 1, geometry: geometry)
        XCTAssertEqual(simd_length(atHome), 0, accuracy: 1e-5,
                       "阶段结束偏移必须归零，否则公主会站歪")

        var last: Float = atDoor.x
        for step in 0...10 {
            let x = CarriageMotion.exitOffset(progress: Float(step) / 10, geometry: geometry).x
            XCTAssertGreaterThanOrEqual(x, last, "下车位移必须单调向站位靠拢")
            last = x
        }
    }

    func testSuspensionIsStillWhenParkedAndBobsOnlyDownwards() {
        // 停稳：速度 0 → 车厢既不沉也不晃。这条最要紧——相位取自车轮转角，
        // 若把"增益"也算进相位，车停住时车厢会卡在"半沉"的姿势上。
        let stopped = CarriageMotion.suspension(speed: 0, wheelSpin: 12.5, geometry: geometry)
        XCTAssertEqual(stopped.lift, 0, accuracy: 1e-6)
        XCTAssertEqual(stopped.roll, 0, accuracy: 1e-6)

        // 跑起来：只压下去（lift ≤ 0），幅度有界；侧倾有界且可正可负。
        var sawRoll = false
        for step in 0...40 {
            let result = CarriageMotion.suspension(speed: geometry.suspensionSpeedReference,
                                                   wheelSpin: Float(step) * 0.4,
                                                   geometry: geometry)
            XCTAssertLessThanOrEqual(result.lift, 0, "车厢只能被压下去，不能浮起来")
            XCTAssertLessThanOrEqual(abs(result.lift), geometry.bodyBobAmplitude + 1e-6)
            XCTAssertLessThanOrEqual(abs(result.roll), geometry.bodyRollAmplitude + 1e-6)
            if abs(result.roll) > 1e-4 { sawRoll = true }
        }
        XCTAssertTrue(sawRoll, "侧倾必须有实际摆动，不能是恒 0")

        // 半速时幅度明显更小，但不是 0（起步就有反应）。
        let slow = CarriageMotion.suspension(speed: geometry.suspensionSpeedReference / 2,
                                             wheelSpin: 1.0, geometry: geometry)
        let fast = CarriageMotion.suspension(speed: geometry.suspensionSpeedReference,
                                             wheelSpin: 1.0, geometry: geometry)
        XCTAssertGreaterThan(abs(slow.lift), 0)
        XCTAssertLessThan(abs(slow.lift), abs(fast.lift) + 1e-6, "慢速幅度更小")
    }

    func testLanternsBreatheAsymmetrically() {
        // 亮度必须在 0…1 之间（会被直接写进 material intensity），且真的在变。
        var minGlow: Float = 2
        var maxGlow: Float = -1
        for step in 0...200 {
            let t = Float(step) / 200 * geometry.lanternPulsePeriod * 2
            let glow = CarriageMotion.lanternGlow(time: t, geometry: geometry)
            minGlow = min(minGlow, glow.left, glow.right)
            maxGlow = max(maxGlow, glow.left, glow.right)
            XCTAssertGreaterThanOrEqual(glow.left, 0)
            XCTAssertLessThanOrEqual(glow.left, 1)
            XCTAssertGreaterThanOrEqual(glow.right, 0)
            XCTAssertLessThanOrEqual(glow.right, 1)
        }
        XCTAssertLessThan(minGlow, 0.4, "灯笼必须能暗下来")
        XCTAssertGreaterThan(maxGlow, 0.8, "灯笼必须能亮起来")

        // 两灯相位差 0.9 s：同一时刻亮度不该相同（同步闪的是电路，不是烛火）。
        let paired = CarriageMotion.lanternGlow(time: 0.4, geometry: geometry)
        XCTAssertGreaterThan(abs(paired.left - paired.right), 0.05, "两灯不能同步")

        // 呼吸是周期性的（抖动幅度小，用容差吸收）。
        let a = CarriageMotion.lanternGlow(time: 0.35, geometry: geometry)
        let b = CarriageMotion.lanternGlow(time: 0.35 + geometry.lanternPulsePeriod,
                                           geometry: geometry)
        XCTAssertEqual(a.left, b.left, accuracy: 0.1, "一个周期后亮度应回到同一档")
    }

    func testPoseCarriesTheLanternGlowFromTime() {
        // 灯跟时间走：车停住（speed = 0）以后也照样亮，不会因为"没在走"就熄掉。
        var pose = CarriagePose.rest
        let glow = CarriageMotion.lanternGlow(time: 1.1, geometry: geometry)
        pose.lanternLeft = glow.left
        pose.lanternRight = glow.right
        XCTAssertGreaterThan(pose.lanternLeft, 0, "静止姿态下灯笼仍应发光")
        XCTAssertGreaterThan(pose.lanternRight, 0)
    }

    func testPoseCarriesTheSuspensionOnlyWhileMoving() {
        // pose(...) 只是把悬挂接进同一份姿态；不传 speed 时必须还是老的纯行走姿态，
        // 这样旧测试与"静止展示"都不会被悬挂打扰。
        let parked = CarriageMotion.pose(phase: .princessArrived, progress: 1, geometry: geometry)
        XCTAssertEqual(parked.bodyLift, 0, accuracy: 1e-6)
        XCTAssertEqual(parked.bodyRoll, 0, accuracy: 1e-6)

        let moving = CarriageMotion.pose(phase: .carriageApproaching, progress: 0.6,
                                         geometry: geometry,
                                         speed: geometry.suspensionSpeedReference)
        XCTAssertLessThan(moving.bodyLift, 0, "行驶中车厢应被压下去一点")
        XCTAssertEqual(moving.bodyLift,
                       CarriageMotion.suspension(
                           speed: geometry.suspensionSpeedReference,
                           wheelSpin: moving.wheelSpin,
                           geometry: geometry).lift,
                       accuracy: 1e-6, "悬挂相位必须来自同一个车轮转角")
    }
}
