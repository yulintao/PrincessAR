import XCTest
import simd
@testable import PrincessAR

/// "人可以正常走动到马车上"这条诉求的纯逻辑测试：
/// 站立点必须落在车门外侧、朝向必须朝着行进方向、缓动必须单调且端点精确。
final class PrincessBoardingTests: XCTestCase {

    private let home = SIMD3<Float>(0, 0, 0)
    private let carCenter = SIMD3<Float>(0.45, 0, -1.05)

    func testStandPointSitsOutsideTheDoorAtAGap() {
        let door = SIMD3<Float>(0.45, 0.30, -1.05)
        let point = PrincessBoarding.standPoint(door: door, carCenter: carCenter, home: home)
        let flat = SIMD2<Float>(point.x - door.x, point.z - door.z)
        XCTAssertEqual(simd_length(flat), PrincessBoarding.standGap, accuracy: 1e-4,
                       "站位必须离门 standGap，太近穿门框、太远够不到踏板")
        XCTAssertEqual(point.y, home.y, accuracy: 1e-5, "上台阶之前脚要在地上")
    }

    func testStandPointFallsBackTowardHomeWhenDoorIsAtCenter() {
        // 门正好在车身中心（资源里门是贴在侧面的，退化情况也要有解）
        let point = PrincessBoarding.standPoint(door: carCenter, carCenter: carCenter, home: home)
        let flat = SIMD2<Float>(point.x - carCenter.x, point.z - carCenter.z)
        XCTAssertEqual(simd_length(flat), PrincessBoarding.standGap, accuracy: 1e-4)
    }

    func testFacingYawPointsAtTarget() {
        // 模型正面朝 −Z：看向正前方偏航应为 0，看向 +X 应是 +π/2。
        XCTAssertEqual(PrincessBoarding.facingYaw(lookingAt: home + SIMD3<Float>(0, 0, -1),
                                                  from: home), 0, accuracy: 1e-5)
        XCTAssertEqual(PrincessBoarding.facingYaw(lookingAt: home + SIMD3<Float>(1, 0, 0),
                                                  from: home), .pi / 2, accuracy: 1e-5)
    }

    func testProgressIsMonotonicAndClamped() {
        XCTAssertEqual(PrincessBoarding.progress(-3), 0)
        XCTAssertEqual(PrincessBoarding.progress(0), 0, accuracy: 1e-6)
        XCTAssertEqual(PrincessBoarding.progress(1), 1, accuracy: 1e-6)
        XCTAssertEqual(PrincessBoarding.progress(9), 1)
        var last: Float = -1
        for i in 0...20 {
            let p = PrincessBoarding.progress(Float(i) / 20)
            XCTAssertGreaterThanOrEqual(p, last)
            last = p
        }
    }

    func testPositionWalksFlatThenLifts() {
        let start = SIMD3<Float>(0, 0, 0)
        let end = SIMD3<Float>(0.6, 0, -0.4)
        let flat = PrincessBoarding.position(start: start, end: end, up: 0, progress: 0.5)
        XCTAssertEqual(flat.y, 0, accuracy: 1e-5, "走路时脚不离地")
        let lifted = PrincessBoarding.position(start: start, end: end, up: 0.2, progress: 1)
        XCTAssertEqual(lifted.y, 0.2, accuracy: 1e-5, "走完才抬起上车")
        XCTAssertEqual(lifted.x, end.x, accuracy: 1e-5)
        XCTAssertEqual(lifted.z, end.z, accuracy: 1e-5)
    }

    func testFloorHeightScalesWithTheCarriage() {
        let geometry = CarriageGeometry.blockout
        let expected = max(0.12, geometry.wheelRadius * 2 * geometry.carriageScale * 0.72)
        XCTAssertEqual(PrincessBoarding.floorHeight(geometry), expected, accuracy: 1e-5)
        // 踏板必须在膝盖附近：太矮不像台阶，太高人得跳上去
        XCTAssertGreaterThan(PrincessBoarding.floorHeight(geometry), 0.12)
        XCTAssertLessThan(PrincessBoarding.floorHeight(geometry), 0.40)
    }
}
