//
//  CarriageScaleTests.swift
//  PrincessAR-Tests
//
//  马车资源是 1 米 = 1 单位导出的，但实测车厢直径 2.6 m、车轮 2.4 m，
//  停在 1.7 m 的公主旁边像一栋房子（截图 ui-23 里车轮比她还高）。
//  这里锁住"整车缩放"这条：车轮直径必须落在人能推的尺寸里。
//

import XCTest
@testable import PrincessAR

final class CarriageScaleTests: XCTestCase {

    func testDefaultScaleShrinksWheelsToHumanSize() {
        let geometry = CarriageGeometry.blockout
        XCTAssertEqual(geometry.carriageScale, 0.30, accuracy: 1e-5,
                       "缩放到 0.30 之后车轮才跟公主同一个量级")
        let wheelDiameter = geometry.wheelRadius * 2 * geometry.carriageScale
        XCTAssertLessThan(wheelDiameter, 0.75,
                          "车轮直径 \(wheelDiameter) m 还是太大：马车会盖住公主")
        XCTAssertGreaterThan(wheelDiameter, 0.16,
                             "车轮直径 \(wheelDiameter) m 太小：车会像玩具")
    }

    func testScaleDoesNotChangePathLengthOrSpin() {
        // 缩放只影响渲染，不该偷偷改米制行程：轮转角仍按真实距离/半径算。
        let geometry = CarriageGeometry.blockout
        let pose = CarriageMotion.pose(phase: .princessArrived, progress: 1,
                                       geometry: geometry)
        XCTAssertEqual(pose.distance, geometry.pathLength, accuracy: 1e-4)
        XCTAssertEqual(pose.wheelSpin, geometry.pathLength / geometry.wheelRadius,
                       accuracy: 1e-4)
    }
}
