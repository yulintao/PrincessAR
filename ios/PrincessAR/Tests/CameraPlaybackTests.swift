//
//  CameraPlaybackTests.swift
//  PrincessAR
//
//  回放层只吃"过了多少秒"，所以这里能把一段运镜拆到帧级核对：
//  起点不跳、终点必到、掉帧不瞬移、播完就停。
//

import XCTest
import simd
@testable import PrincessAR

final class CameraPlaybackTests: XCTestCase {

    private let director = CameraDirector()

    private func plan(_ kind: CameraMoveKind, _ framing: CameraFraming = .full) -> CameraMovePlan {
        try! XCTUnwrap(director.plan(kind, from: framing))
    }

    func testPlaybackStartsExactlyAtTheFromPose() {
        let p = plan(.pushIn)
        var playback = CameraPlayback(plan: p, director: director)
        XCTAssertEqual(playback.pose.position, p.from.position)
        XCTAssertEqual(playback.pose.lookAt, p.from.lookAt)
        XCTAssertEqual(playback.progress, 0, accuracy: 1e-6)
        XCTAssertFalse(playback.isFinished)
    }

    func testTickAdvancesAndStopsAtTheDestination() {
        let p = plan(.orbit)
        var playback = CameraPlayback(plan: p, director: director)
        // 每帧 1/60 s 推满整段：终点必须落在 to 上，不能欠一点。
        var guardCount = 0
        while !playback.isFinished && guardCount < 10_000 {
            playback.tick(1.0 / 60.0)
            guardCount += 1
        }
        XCTAssertTrue(playback.isFinished, "4 s 的环绕应该能被 240 帧推完")
        playback.finish()
        XCTAssertEqual(playback.pose.position.x, p.to.position.x, accuracy: 1e-3)
        XCTAssertEqual(playback.pose.position.z, p.to.position.z, accuracy: 1e-3)
    }

    func testHugeFrameDeltaCannotTeleportPastTheMove() {
        let p = plan(.whipPan)
        var playback = CameraPlayback(plan: p, director: director)
        // 切后台回来可能一次给 3 s，若原样累加就等于整段瞬移；
        // 夹到 0.1 s 之后，一帧最多推进 1/6 段，运动仍然看得见。
        playback.tick(3.0)
        XCTAssertLessThan(playback.elapsed, p.duration / 3, "一帧不能吃掉三分之一以上的运镜")
        XCTAssertGreaterThan(playback.elapsed, 0)
    }

    func testNegativeDeltaIsIgnored() {
        let p = plan(.craneUp)
        var playback = CameraPlayback(plan: p, director: director)
        playback.tick(-5)
        XCTAssertEqual(playback.elapsed, 0)
    }

    func testProgressIsClampedToOne() {
        let p = plan(.pullOut)
        var playback = CameraPlayback(plan: p, director: director)
        playback.finish()
        XCTAssertEqual(playback.progress, 1, accuracy: 1e-6)
        XCTAssertTrue(playback.isFinished)
    }
}
