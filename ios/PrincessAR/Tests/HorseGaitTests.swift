//
//  HorseGaitTests.swift
//  PrincessAR-Tests
//
//  马匹步态是纯函数层：不碰 RealityKit，所以"停稳后腿有没有停"、
//  "对角步对不对"都能在模拟器里断言。
//

import XCTest
@testable import PrincessAR

final class HorseGaitTests: XCTestCase {

    private let geometry = HorseGeometry()

    func testZeroSpeedKeepsLegsStill() {
        // 停稳（速度为 0）时四条腿必须回零，否则马会在原地踏步。
        let pose = HorseGait.pose(distance: 3.4, speed: 0, geometry: geometry)
        XCTAssertEqual(pose, HorsePose.rest)
    }

    func testAmplitudeTracksSpeed() {
        XCTAssertEqual(HorseGait.amplitude(speed: 0, geometry: geometry), 0)
        // 半速 0.7 m/s 落在慢步区间，所以摆幅 = 幅度 × 0.5 × 慢步系数。
        let half = HorseGait.amplitude(speed: geometry.nominalSpeed / 2, geometry: geometry)
        XCTAssertEqual(HorseGait.gait(speed: geometry.nominalSpeed / 2, geometry: geometry), .walk)
        XCTAssertEqual(half, geometry.legAmplitude / 2 * geometry.walkAmplitudeFactor,
                       accuracy: 1e-5)
        // 小跑区间里半速（0.9 m/s，高于切档阈值）不带慢步系数。
        let trotHalfSpeed = geometry.walkTrotSpeed + (geometry.nominalSpeed - geometry.walkTrotSpeed) / 2
        let trotHalf = HorseGait.amplitude(speed: trotHalfSpeed, geometry: geometry)
        XCTAssertEqual(trotHalf, geometry.legAmplitude * (trotHalfSpeed / geometry.nominalSpeed),
                       accuracy: 1e-5)
        let full = HorseGait.amplitude(speed: geometry.nominalSpeed * 2, geometry: geometry)
        XCTAssertEqual(full, geometry.legAmplitude, accuracy: 1e-5,
                       "超过额定速度也不该放大到夸张")
    }

    func testTrotIsDiagonal() {
        // 小跑是"对角步"：左前与右后同相，右前与左后同相，且前后互为反相。
        for step in 0...10 {
            let distance = geometry.strideLength * Float(step) / 10
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            XCTAssertEqual(pose.legFrontLeft, pose.legRearRight, accuracy: 1e-6,
                           "左前与右后必须同相")
            XCTAssertEqual(pose.legFrontRight, pose.legRearLeft, accuracy: 1e-6,
                           "右前与左后必须同相")
            XCTAssertEqual(pose.legFrontLeft, -pose.legFrontRight, accuracy: 1e-5,
                           "两条前腿必须反相")
        }
    }

    func testStrideLengthClosesTheCycle() {
        // 走一个步幅距离，姿态应当回到起点（sin 的整周期）。
        let start = HorseGait.pose(distance: 0, speed: geometry.nominalSpeed, geometry: geometry)
        let oneStride = HorseGait.pose(distance: geometry.strideLength,
                                       speed: geometry.nominalSpeed, geometry: geometry)
        XCTAssertEqual(start.legFrontLeft, 0, accuracy: 1e-5)
        XCTAssertEqual(oneStride.legFrontLeft, 0, accuracy: 1e-4)
        XCTAssertEqual(oneStride.legFrontLeft, start.legFrontLeft, accuracy: 1e-4)
        // 四分之一个步幅处是 sin 的峰值，应当是摆到最大的时刻。
        let quarter = HorseGait.pose(distance: geometry.strideLength / 4,
                                     speed: geometry.nominalSpeed, geometry: geometry)
        XCTAssertEqual(abs(quarter.legFrontLeft), geometry.legAmplitude, accuracy: 1e-4)
    }

    func testLegsMoveWithDistanceNotWithTime() {
        // 同样的距离、不同的速度，相位必须一致——步态只跟"走了多远"绑。
        let slow = HorseGait.pose(distance: 0.8, speed: 0.4, geometry: geometry)
        let fast = HorseGait.pose(distance: 0.8, speed: geometry.nominalSpeed, geometry: geometry)
        let slowRatio = slow.legFrontLeft / max(slow.legFrontRight, 1e-6)
        let fastRatio = fast.legFrontLeft / max(fast.legFrontRight, 1e-6)
        XCTAssertEqual(slowRatio, fastRatio, accuracy: 1e-3,
                       "相位相同就应该是同一个摆动比例")
        XCTAssertLessThan(abs(slow.legFrontLeft), abs(fast.legFrontLeft),
                          "慢速时摆幅必须更小")
    }

    func testGaitSwitchesBetweenWalkAndTrot() {
        XCTAssertEqual(HorseGait.gait(speed: 0, geometry: geometry), .standing)
        XCTAssertEqual(HorseGait.gait(speed: geometry.walkTrotSpeed * 0.5,
                                      geometry: geometry), .walk)
        XCTAssertEqual(HorseGait.gait(speed: geometry.walkTrotSpeed,
                                      geometry: geometry), .trot)
        XCTAssertEqual(HorseGait.gait(speed: geometry.nominalSpeed,
                                      geometry: geometry), .trot)
    }

    func testWalkIsFourBeat() {
        // 慢步是四拍：四条腿在同一时刻不应当只有两种取值（那是对角步）。
        let speed = geometry.walkTrotSpeed * 0.5
        let pose = HorseGait.pose(distance: geometry.strideLength * 0.13,
                                  speed: speed, geometry: geometry)
        let angles = [pose.legFrontLeft, pose.legFrontRight,
                      pose.legRearLeft, pose.legRearRight].map { ($0 * 1000).rounded() / 1000 }
        XCTAssertEqual(Set(angles).count, 4, "四拍步四条腿相位必须两两不同：\(angles)")
        XCTAssertLessThan(abs(pose.legFrontLeft), geometry.legAmplitude,
                          "慢步摆幅要小于小跑")
    }

    func testKneeOnlyFoldsWhenLegSwingsForward() {
        // 抬蹄：腿向前摆的那半圈折膝，向后蹬地的半圈必须伸直，
        // 否则马蹄会一直悬空、像在滑行。
        for step in 0...11 {
            let distance = geometry.strideLength * Float(step) / 12
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            if pose.legFrontLeft > 1e-4 {
                XCTAssertLessThan(pose.kneeFrontLeft, -1e-4,
                                  "前摆时必须折膝（负角度）")
            } else if pose.legFrontLeft < -1e-4 {
                XCTAssertEqual(pose.kneeFrontLeft, 0, accuracy: 1e-6,
                               "后蹬时必须伸直")
            }
            XCTAssertLessThanOrEqual(pose.kneeFrontLeft, 1e-6)
            XCTAssertGreaterThanOrEqual(pose.kneeFrontLeft, -geometry.kneeAmplitude - 1e-5)
        }
    }

    func testHoofCancelsLegAndKneeRotation() {
        // 蹄子找平：蹄角 ≈ -(腿角 + 膝角) × 系数。所以"腿抬起来 + 膝折下去"
        // 两笔互相抵消，落地那一刻蹄面才接近水平，不会像斜插的帽子。
        for step in 0...11 {
            let distance = geometry.strideLength * Float(step) / 12
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            let expected = -(pose.legFrontLeft + pose.kneeFrontLeft) * geometry.hoofCompensation
            XCTAssertEqual(pose.hoofFrontLeft, expected, accuracy: 1e-5)
            let expectedRear = -(pose.legRearRight + pose.kneeRearRight) * geometry.hoofCompensation
            XCTAssertEqual(pose.hoofRearRight, expectedRear, accuracy: 1e-5)
        }
        // 站着不动时蹄角必须是 0（否则马站在地上蹄子还是歪的）。
        XCTAssertEqual(HorseGait.pose(distance: 1.2, speed: 0, geometry: geometry), HorsePose.rest)
    }

    func testHoofStaysFlatWhileStandingHalfOfTheStride() {
        // 后蹬半圈膝是伸直的，腿角最大 → 蹄角应当是正的（蹄尖压向地面），
        // 这样蹄面才不会跟着腿往前翘。
        let pose = HorseGait.pose(distance: geometry.strideLength * 0.75,
                                  speed: geometry.nominalSpeed, geometry: geometry)
        XCTAssertLessThan(pose.legFrontLeft, 0, "四分之三周期处前左腿应当在后蹬位置")
        XCTAssertEqual(pose.kneeFrontLeft, 0, accuracy: 1e-6)
        XCTAssertGreaterThan(pose.hoofFrontLeft, 0, "后蹬时蹄要找平，蹄尖向下")
    }

    func testHeadNodsTwicePerStride() {
        // 点头频率是腿的一倍（每落一次蹄点一次），且幅度按 headNodFactor 缩放。
        for step in 0...11 {
            let distance = geometry.strideLength * Float(step) / 12
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            let expected = HorseGait.amplitude(speed: geometry.nominalSpeed, geometry: geometry)
                * geometry.headNodFactor * sin(2 * HorseGait.phase(distance: distance, geometry: geometry))
            XCTAssertEqual(pose.head, expected, accuracy: 1e-5)
            XCTAssertLessThanOrEqual(abs(pose.head),
                                     geometry.legAmplitude * geometry.headNodFactor + 1e-5)
        }
    }
}
