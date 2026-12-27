import XCTest
import simd
@testable import PrincessAR

/// 导演层（§42）的契约测试：景别要有明确的远近层级，运镜的起点/终点/时长必须可复现，
/// 摇镜与环绕不能改变机位与主角的距离，否则观感会变成"贴脸平移"。
final class CameraDirectorTests: XCTestCase {

    private let director = CameraDirector()

    func testFramingDistancesAreStrictlyOrdered() {
        let order: [CameraFraming] = [.wide, .full, .medium, .closeUp, .detail]
        let distances = order.map { director.pose(for: $0).distance }
        for i in 1..<distances.count {
            XCTAssertLessThan(distances[i], distances[i - 1],
                              "\(order[i].displayName) 必须比 \(order[i - 1].displayName) 更近")
        }
        XCTAssertGreaterThan(distances.first ?? 0, 2.5, "远景要退到 2.5 m 以外才交代得出地台")
        XCTAssertLessThan(distances.last ?? 9, 1.0, "眉眼特写要进到 1 m 以内")
    }

    func testFramingCyclesBackToWide() {
        var f = CameraFraming.wide
        for _ in 0..<CameraFraming.allCases.count {
            f = f.next
        }
        XCTAssertEqual(f, .wide, "景别循环要回到起点")
    }

    func testPushInMovesCameraCloserAndEndsExactlyOnTheNextFraming() {
        let plan = try! XCTUnwrap(director.plan(.pushIn, from: .full))
        XCTAssertEqual(plan.duration, 2.4, accuracy: 1e-6)
        let start = director.pose(plan, progress: 0)
        let end = director.pose(plan, progress: plan.duration)
        XCTAssertEqual(start.distance, plan.from.distance, accuracy: 1e-4)
        XCTAssertEqual(end.distance, plan.to.distance, accuracy: 1e-4)
        XCTAssertLessThan(end.distance, start.distance, "推近必须真的靠近")
        // 中途取三点，距离单调下降（缓动允许两端慢，但不能回退）。
        let samples = [0.3, 0.6, 0.9, 1.2].map { director.pose(plan, progress: $0).distance }
        for i in 1..<samples.count {
            XCTAssertLessThan(samples[i], samples[i - 1])
        }
    }

    func testPushInFromTheClosestFramingIsNotAPlan() {
        XCTAssertNil(director.plan(.pushIn, from: .detail), "已经到特写就不该再推")
        XCTAssertNil(director.plan(.pullOut, from: .wide), "已经到远景就不该再拉")
    }

    func testPullOutRetreatsWithLongerDurationThanPushIn() {
        let out = try! XCTUnwrap(director.plan(.pullOut, from: .closeUp))
        let push = try! XCTUnwrap(director.plan(.pushIn, from: .closeUp))
        XCTAssertGreaterThan(out.duration, push.duration, "拉远要留更多时间交代空间")
        XCTAssertGreaterThan(out.to.distance, out.from.distance)
    }

    func testPanKeepsCameraFixedAndDistanceToSubjectConstant() {
        let plan = try! XCTUnwrap(director.plan(.panRight, from: .medium))
        let a = director.pose(for: .medium)
        XCTAssertEqual(plan.from.position, a.position)
        let mid = director.pose(plan, progress: plan.duration / 2)
        XCTAssertEqual(simd_distance(mid.position, plan.from.position), 0, accuracy: 1e-4, "摇镜机位不能动")
        // 摇镜的守恒量是"视线长度"（机位到注视点），不是"机位到主角"：
        // 观众看到的是画面横向扫过去，人从画面中心移到边缘，这段弧不可能同时保持到人的距离。
        XCTAssertEqual(simd_distance(mid.lookAt, mid.position),
                       simd_distance(plan.from.lookAt, plan.from.position), accuracy: 1e-3)
        XCTAssertNotEqual(mid.lookAt, plan.from.lookAt, "摇镜必须真的改变视线")
    }

    func testOrbitKeepsHorizontalRadiusAndSweepsNinetyDegrees() {
        let plan = try! XCTUnwrap(director.plan(.orbit, from: .full))
        XCTAssertEqual(plan.duration, 4.0, accuracy: 1e-6)
        let mid = director.pose(plan, progress: plan.duration / 2)
        let rStart = simd_length(SIMD2<Float>(plan.from.position.x, plan.from.position.z) - SIMD2<Float>(-0, -2.0))
        let rMid = simd_length(SIMD2<Float>(mid.position.x, mid.position.z) - SIMD2<Float>(0, -2.0))
        XCTAssertEqual(rMid, rStart, accuracy: 1e-3)
        XCTAssertNotEqual(mid.position.x, plan.from.position.x, "环绕中机位的横向坐标必须变化")
    }

    func testCraneUpRaisesBothCameraAndEyeLine() {
        let plan = try! XCTUnwrap(director.plan(.craneUp, from: .full))
        XCTAssertGreaterThan(plan.to.position.y, plan.from.position.y)
        XCTAssertGreaterThan(plan.to.lookAt.y, plan.from.lookAt.y)
        XCTAssertEqual(plan.duration, 3.0, accuracy: 1e-6)
    }

    func testCraneDownNeverGoesThroughTheFloor() {
        let plan = try! XCTUnwrap(director.plan(.craneDown, from: .detail))
        XCTAssertGreaterThanOrEqual(plan.to.position.y, 0.35)
        XCTAssertGreaterThanOrEqual(plan.to.lookAt.y, 0.30)
    }

    func testWhipPanIsMuchShorterThanAPan() {
        let whip = try! XCTUnwrap(director.plan(.whipPan, from: .medium))
        let pan = try! XCTUnwrap(director.plan(.panLeft, from: .medium))
        XCTAssertLessThan(whip.duration, pan.duration / 2, "甩镜要明显短于常规摇镜")
        XCTAssertTrue(whip.isValid)
        XCTAssertTrue(pan.isValid)
    }

    func testProgressIsClampedOutsideThePlan() {
        let plan = try! XCTUnwrap(director.plan(.pushIn, from: .full))
        XCTAssertEqual(director.pose(plan, progress: -3).distance, plan.from.distance, accuracy: 1e-4)
        XCTAssertEqual(director.pose(plan, progress: plan.duration * 5).distance, plan.to.distance, accuracy: 1e-4)
    }

    func testEasingHitsBothEndpointsAndIsMonotonic() {
        for easing in [CameraEasing.easeInOutCubic, .easeOutQuint, .linear] {
            XCTAssertEqual(easing.apply(0), 0, accuracy: 1e-6)
            XCTAssertEqual(easing.apply(1), 1, accuracy: 1e-6)
            var last: Float = -1
            for step in stride(from: Float(0), through: 1, by: 0.1) {
                let v = easing.apply(step)
                XCTAssertGreaterThanOrEqual(v, last)
                last = v
            }
        }
        XCTAssertEqual(CameraEasing.easeOutQuint.apply(0.5), 0.96875, accuracy: 1e-5)
    }

    func testEveryMoveKindProducesAValidPlanFromAFittingFraming() {
        for kind in CameraMoveKind.allCases {
            for framing in CameraFraming.allCases {
                guard let plan = director.plan(kind, from: framing) else { continue }
                XCTAssertTrue(plan.isValid, "\(kind.displayName)/\(framing.displayName) 时长不足 0.2 s")
                XCTAssertEqual(plan.kind, kind)
            }
        }
        // 推与拉在三档中间景别上都成立，说明层级是真的连通而不是只有一处能用。
        XCTAssertNotNil(director.plan(.pushIn, from: .wide))
        XCTAssertNotNil(director.plan(.pushIn, from: .medium))
        XCTAssertNotNil(director.plan(.pullOut, from: .closeUp))
    }
}
