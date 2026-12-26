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

    func testCabinPointIsInsideTheCarriage() {
        let door = SIMD3<Float>(0.26, 0.30, -1.05)
        let point = PrincessBoarding.cabinPoint(door: door, carCenter: carCenter, home: home)
        let flat = SIMD2<Float>(point.x - door.x, point.z - door.z)
        XCTAssertEqual(simd_length(flat), PrincessBoarding.cabinInset, accuracy: 1e-4,
                       "上车落点要在车厢里，只站在门口等于挂在车外")
        // 内缩方向必须和"站到门外"正好相反
        let outside = PrincessBoarding.standPoint(door: door, carCenter: carCenter, home: home)
        let outDir = SIMD2<Float>(outside.x - door.x, outside.z - door.z)
        let inDir = SIMD2<Float>(point.x - door.x, point.z - door.z)
        XCTAssertLessThan(simd_dot(simd_normalize(outDir), simd_normalize(inDir)), -0.9,
                          "内缩方向反了：人会穿到车头外侧")
    }

    func testWalkDurationKeepsASteadyPace() {
        // 固定步速：走 0.7 m 与走 1.2 m，每米耗时必须一致（不夹上下限时）
        // 0.6 m 与 1.2 m 都在夹限区间内：时长必须严格等比，步速才是恒定的。
        let near = PrincessBoarding.walkDuration(forDistance: 0.6)
        let far = PrincessBoarding.walkDuration(forDistance: 1.2)
        XCTAssertEqual(near, 1.2, accuracy: 1e-4)
        XCTAssertEqual(far, near * 2, accuracy: 1e-4, "走路忽快忽慢就是这里算错了")
        XCTAssertEqual(PrincessBoarding.walkDuration(forDistance: 0.1), 1.0, accuracy: 1e-5,
                       "再近也不能一帧瞬移")
        XCTAssertEqual(PrincessBoarding.walkDuration(forDistance: 9), 2.6, accuracy: 1e-5,
                       "再远也不能走出镜头")
    }

    func testFlatDistanceIgnoresHeight() {
        let a = SIMD3<Float>(0, 0, 0)
        let b = SIMD3<Float>(3, 5, 4)
        XCTAssertEqual(PrincessBoarding.flatDistance(a, b), 5, accuracy: 1e-5)
        XCTAssertEqual(PrincessBoarding.flatDistance(a, SIMD3<Float>(0, 9, 0)), 0, accuracy: 1e-5)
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
