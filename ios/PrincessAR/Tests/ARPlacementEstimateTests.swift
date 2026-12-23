//
//  ARPlacementEstimateTests.swift
//  PrincessAR
//
//  真机上"一个平面都没识别出来"时的自动落位，靠的是这一小段纯几何。
//  ARSession 在模拟器里给不出真实帧，所以这里只锁算法本身。
//

import ARKit
import simd
import XCTest

@testable import PrincessAR

@MainActor
final class ARPlacementEstimateTests: XCTestCase {

    /// 相机举在 1.5 m 高、正朝 -Z：落点应当落在正前方 1.2 m，地面按"离地 1.35 m"估算。
    func testEstimateProjectsCameraForwardOntoTheFloor() {
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4<Float>(0, 1.5, 0, 1)

        let point = ARPlacementManager.estimatedGroundPoint(cameraTransform: transform)

        XCTAssertEqual(point.x, 0, accuracy: 0.001)
        XCTAssertEqual(point.y, 0.15, accuracy: 0.001, "1.5 m 的手机高度减去 1.35 m，地面约 0.15 m")
        XCTAssertEqual(point.z, -1.2, accuracy: 0.001, "相机朝 -Z，落点必须在正前方")
    }

    /// 手机几乎垂直对着地面时，前向向量在地面上的投影趋近于零，
    /// 这时必须退回到"正 -Z"而不是除以零、算出 NaN 把模型甩到无穷远。
    func testPhonePointedStraightDownStillGivesAFiniteForwardPoint() {
        var transform = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0)))
        transform.columns.3 = SIMD4<Float>(0, 1.5, 0, 1)

        let point = ARPlacementManager.estimatedGroundPoint(cameraTransform: transform)

        XCTAssertTrue(point.x.isFinite && point.y.isFinite && point.z.isFinite)
        XCTAssertEqual(point.y, 0.15, accuracy: 0.001)
        XCTAssertEqual(point.z, -1.2, accuracy: 0.001, "退化时必须给出稳定的正前方落点")
    }

    /// 落点不能贴脸：默认距离必须够远，否则公主会糊在镜头上。
    func testDefaultDistanceKeepsThePrincessOutOfTheCameraLens() {
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4<Float>(0, 1.5, 0, 1)
        let point = ARPlacementManager.estimatedGroundPoint(cameraTransform: transform)
        let distance = simd_length(SIMD3<Float>(point.x, 0, point.z))
        XCTAssertGreaterThan(distance, 0.8, "落点太近，人会顶在镜头上")
        XCTAssertLessThan(distance, 2.0, "落点太远，1.6 m 高的人会小成一个点")
    }
}