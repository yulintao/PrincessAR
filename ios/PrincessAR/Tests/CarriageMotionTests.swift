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
}
