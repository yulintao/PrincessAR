import XCTest
import simd
@testable import PrincessAR

/// 到站后"再走一段"的纯运动学：方向、位移、轮子转角。
/// 这一段不需要 RealityKit，可以在模拟器里逐项断言。
final class CarriageDriveTests: XCTestCase {
    private let geometry = CarriageGeometry.blockout

    /// 自己算模长，不赌 simd 的 `length` 在不同 SDK 上的导入名。
    private func norm(_ v: SIMD3<Float>) -> Float {
        (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot()
    }

    func testForwardVectorPointsWhereTheNoseFaces() {
        // 车头在 Blender 里朝 +Y，转成 USD 后指 −Z；facingYaw = −π/2 把它掰到 +X，
        // 也就是"进场的方向"。驱车必须沿这个方向走，而不是侧着平移。
        let forward = geometry.forwardVector
        XCTAssertEqual(forward.x, 1.0, accuracy: 1e-4, "默认朝向的车头应该指向 +X")
        XCTAssertEqual(forward.y, 0.0, accuracy: 1e-4)
        XCTAssertEqual(forward.z, 0.0, accuracy: 1e-4)
        XCTAssertEqual(norm(forward), 1.0, accuracy: 1e-4, "方向向量必须归一")
    }

    func testEveryYawGivesAUnitForwardVector() {
        for degrees in stride(from: -180.0, through: 180.0, by: 30.0) {
            var g = CarriageGeometry.blockout
            g.facingYaw = Float(degrees) * .pi / 180
            XCTAssertEqual(norm(g.forwardVector), 1.0, accuracy: 1e-4,
                           "yaw=\(degrees) 时方向不归一，车会越走越偏")
        }
    }

    func testDriveOffsetMovesExactlyAlongTheNose() {
        let parked = SIMD3<Float>(1.15, 0.15, -0.55)
        let moved = geometry.driveOffset(from: parked, metres: 1.2)
        XCTAssertEqual(moved.x, parked.x + 1.2, accuracy: 1e-4)
        XCTAssertEqual(moved.y, parked.y, accuracy: 1e-4)
        XCTAssertEqual(moved.z, parked.z, accuracy: 1e-4)
    }

    func testWheelSpinMatchesRollingWithoutSlip() {
        // 纯滚动：走过 s 米，轮子转 s / r 弧度。不这么算，轮子会在手机上"打滑"。
        let spin = geometry.wheelSpin(forDistance: 1.2)
        XCTAssertEqual(spin, 1.2 / geometry.wheelRadius, accuracy: 1e-4)
        XCTAssertEqual(geometry.wheelSpin(forDistance: 0), 0, accuracy: 1e-6)
    }

    func testDriveIsMonotonicAndFinite() {
        // 缓入缓出下每一帧的位移必须单调不减，且不出现 NaN。
        let metres: Float = 1.2
        var previous: Float = 0
        for step in 0...40 {
            let t = Float(step) / 40
            let eased = t * t * (3 - 2 * t)
            let moved = metres * eased
            XCTAssertFalse(moved.isNaN)
            XCTAssertGreaterThanOrEqual(moved, previous)
            previous = moved
        }
        XCTAssertEqual(previous, metres, accuracy: 1e-4, "最后一帧必须正好走完")
    }
}