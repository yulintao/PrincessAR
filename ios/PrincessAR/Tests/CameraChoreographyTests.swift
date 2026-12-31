//
//  CameraChoreographyTests.swift
//  PrincessAR
//
//  镜头谱的验收点不是"有没有内容"，而是编排原则有没有被守住：
//  每段先交代后靠近、动要有目的、收尾落在人身上、每一镜都真的播得出来。
//

import XCTest
import simd
@testable import PrincessAR

final class CameraChoreographyTests: XCTestCase {

    private let director = CameraDirector()

    func testEveryBeatHasAMultiShotSequence() {
        for beat in CameraBeat.allCases {
            let shots = CameraChoreography.shots(for: beat)
            XCTAssertGreaterThanOrEqual(shots.count, 3, "\(beat.displayName) 至少要有三镜，单个镜头不构成镜头语言")
            XCTAssertFalse(CameraChoreography.duration(of: beat).isZero, "\(beat.displayName) 的总时长不能为零")
        }
    }

    func testEachSequenceStartsWideAndEndsOnThePerson() {
        for beat in CameraBeat.allCases {
            let shots = CameraChoreography.shots(for: beat)
            guard let first = shots.first, let last = shots.last else {
                return XCTFail("\(beat.displayName) 序列为空")
            }
            XCTAssertLessThanOrEqual(first.framing.rawValue, CameraFraming.full.rawValue,
                                     "\(beat.displayName) 必须先交代空间（远景或全景起幅）")
            XCTAssertGreaterThanOrEqual(last.framing.rawValue, CameraFraming.medium.rawValue,
                                        "\(beat.displayName) 要收在中景/近景，情绪才有落点")
        }
    }

    func testEveryMoveInEverySequenceIsPlayable() {
        for beat in CameraBeat.allCases {
            for (i, shot) in CameraChoreography.shots(for: beat).enumerated() {
                guard let move = shot.move else { continue }
                XCTAssertNotNil(director.plan(move, from: shot.framing),
                                "\(beat.displayName) 第 \(i + 1) 镜：\(shot.framing) 上做 \(move.displayName) 播不出来")
            }
        }
    }

    func testSequencesMixAtLeastTwoKindsOfCameraMovement() {
        for beat in CameraBeat.allCases {
            let kinds = Set(CameraChoreography.shots(for: beat).compactMap { $0.move })
            XCTAssertGreaterThanOrEqual(kinds.count, 2,
                                        "\(beat.displayName) 只用了 \(kinds.count) 种运动，节奏会腻")
        }
    }

    func testHoldsAreNeverNegative() {
        for beat in CameraBeat.allCases {
            for shot in CameraChoreography.shots(for: beat) {
                XCTAssertGreaterThanOrEqual(shot.hold, 0)
            }
        }
        XCTAssertEqual(ShotSetup(.full, hold: -3).hold, 0, "负停留要夹到 0")
    }

    func testTotalDurationAddsMovesAndHolds() {
        let beat = CameraBeat.dance
        let shots = CameraChoreography.shots(for: beat)
        let expected = shots.reduce(0.0) { total, shot in
            total + (CameraChoreography.planDuration(shot, director: director) ?? 0) + shot.hold
        }
        XCTAssertEqual(CameraChoreography.duration(of: beat, director: director), expected, accuracy: 1e-6)
    }

    func testSequenceAdvancesAndFinishesInOrder() {
        var seq = CameraSequence(CameraChoreography.shots(for: .board))
        XCTAssertEqual(seq.index, 0)
        XCTAssertFalse(seq.isFinished)
        let count = seq.shots.count
        for expected in 1...count {
            seq.advance()
            XCTAssertEqual(seq.index, expected)
            XCTAssertEqual(seq.remaining, count - expected)
        }
        XCTAssertTrue(seq.isFinished)
        XCTAssertNil(seq.current)
    }

    /// 「跟」= 整台机位平移，机位与视线的相对关系守恒。
    /// 人走到车边、马车往前跑都靠它；不跟就会飘出画面（ui-26 实测）。
    func testFollowTranslatesTheWholeCameraUnit() {
        let director = CameraDirector(subject: SIMD3<Float>(0, 0, -2.0))
        let start = director.pose(for: .full)
        let target = SIMD3<Float>(0.92, 0, -2.10)
        let plan = director.followPlan(to: target, from: start)
        XCTAssertEqual(plan.kind, .follow)
        XCTAssertGreaterThan(plan.duration, 0.2)

        let mid = director.pose(plan, progress: plan.duration)
        let delta = target - director.subject
        XCTAssertEqual(mid.position.x - start.position.x, delta.x, accuracy: 1e-4)
        XCTAssertEqual(mid.position.z - start.position.z, delta.z, accuracy: 1e-4)
        XCTAssertEqual(mid.lookAt.x - start.lookAt.x, delta.x, accuracy: 1e-4,
                       "视线要跟着机位一起平移，构图关系才不变")
    }

    func testFollowIsNotOfferedInTheManualCycle() {
        XCTAssertFalse(CameraMoveKind.allCases.contains(.follow), "跟需要目标点，只能由镜头谱生成")
        XCTAssertEqual(CameraMoveKind.follow.displayName, "跟移")
    }

    /// 上车/驱车两段必须带重锚点，否则机位还钉在原点、人被挤到画面边缘。
    func testBoardAndDriveSequencesReanchorToTheSubject() {
        let focus = SIMD3<Float>(0.9, 0, -2.1)
        XCTAssertTrue(CameraChoreography.shots(for: .board, focus: focus).contains { $0.focus == focus })
        XCTAssertTrue(CameraChoreography.shots(for: .drive, focus: focus).contains { $0.focus == focus })
        XCTAssertFalse(CameraChoreography.shots(for: .entrance).contains { $0.focus != nil },
                       "入场时人还在原点，不需要重锚")
    }
    /// 上车落点必须在车门外侧：车厢是实心几何体，往里塞就会被箱壁切掉半身。
    func testBoardedPointStaysOutsideTheDoor() {
        let door = SIMD3<Float>(0.26, 0.30, -1.05)
        let carCenter = SIMD3<Float>(0.16, 0.15, -1.05)
        let home = SIMD3<Float>(0, 0, -2.0)
        let point = PrincessBoarding.boardedPoint(door: door, carCenter: carCenter, home: home)
        let flat = SIMD2<Float>(point.x - door.x, point.z - door.z)
        XCTAssertGreaterThanOrEqual(simd_length(flat), PrincessBoarding.standGap,
                                    "落点不能往车壁里钻")
        XCTAssertGreaterThan(simd_length(flat), PrincessBoarding.cabinInset,
                             "必须比旧的『内缩进车厢』更靠外")
        XCTAssertEqual(point.y, home.y, accuracy: 1e-5, "高度由抬脚那一段补，落点本身贴地")
    }
}
