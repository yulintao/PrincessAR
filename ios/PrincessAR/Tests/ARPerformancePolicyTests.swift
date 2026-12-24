//
//  ARPerformancePolicyTests.swift
//  PrincessAR-Tests
//
//  省电档位是纯逻辑：热状态 → 帧率 / 自发光 / 平面检测 / 是否暂停会话。
//  这几条一旦翻车，体感就是"手机烫、掉电快、点一下半天没反应"，
//  所以把映射关系和行为都锁在这里。
//

import ARKit
import XCTest
@testable import PrincessAR

final class ARPerformancePolicyTests: XCTestCase {

    func testThermalStatesMapToDecreasingFrameRates() {
        let nominal = ARPerformancePolicy.forThermalState(.nominal)
        let fair = ARPerformancePolicy.forThermalState(.fair)
        let serious = ARPerformancePolicy.forThermalState(.serious)
        let critical = ARPerformancePolicy.forThermalState(.critical)

        XCTAssertEqual(nominal.frameRate, 30)
        XCTAssertEqual(fair.frameRate, 24)
        XCTAssertEqual(serious.frameRate, 15)
        XCTAssertEqual(critical.frameRate, 12)
        XCTAssertGreaterThan(nominal.frameRate, fair.frameRate)
        XCTAssertGreaterThan(fair.frameRate, serious.frameRate)
        XCTAssertGreaterThan(serious.frameRate, critical.frameRate)
    }

    func testTickStepMatchesFrameRate() {
        for policy in [ARPerformancePolicy.nominal, .fair, .serious, .critical] {
            let step = try? XCTUnwrap(policy.tickStep)
            XCTAssertEqual(step ?? 0, 1.0 / policy.frameRate, accuracy: 1e-9,
                           "帧率 \(policy.frameRate) 的步长必须是 1/fps")
        }
        XCTAssertNil(ARPerformancePolicy.paused.tickStep, "停机档不该再起定时器")
    }

    func testEmissiveAnimationIsSacrificedFirst() {
        XCTAssertTrue(ARPerformancePolicy.nominal.allowsEmissiveAnimation)
        XCTAssertTrue(ARPerformancePolicy.fair.allowsEmissiveAnimation)
        XCTAssertFalse(ARPerformancePolicy.serious.allowsEmissiveAnimation,
                       "开始发热就要先关掉灯笼呼吸这类纯装饰动效")
        XCTAssertFalse(ARPerformancePolicy.critical.allowsEmissiveAnimation)
    }

    func testPlaneDetectionStopsWhenHot() {
        XCTAssertTrue(ARPerformancePolicy.nominal.allowsPlaneDetection)
        XCTAssertTrue(ARPerformancePolicy.fair.allowsPlaneDetection)
        XCTAssertFalse(ARPerformancePolicy.serious.allowsPlaneDetection,
                       "发热时不再持续找平面——那是 ARKit 里一直在烧 CPU 的一项")
        XCTAssertFalse(ARPerformancePolicy.critical.allowsPlaneDetection)
    }

    func testOnlyCriticalPrefersPausingTheSession() {
        XCTAssertFalse(ARPerformancePolicy.nominal.prefersPausedSession)
        XCTAssertFalse(ARPerformancePolicy.fair.prefersPausedSession)
        XCTAssertFalse(ARPerformancePolicy.serious.prefersPausedSession,
                       "serious 还能用，只是降帧；别把用户的画面直接停掉")
        XCTAssertTrue(ARPerformancePolicy.critical.prefersPausedSession,
                      "critical 就该停相机流，否则只会更烫")
    }

    func testBackgroundPausesEverything() {
        let background = ARPerformancePolicy.forScenePhase(isActive: false, thermalState: .nominal)
        XCTAssertEqual(background, ARPerformancePolicy.paused)
        XCTAssertTrue(background.prefersPausedSession)
        XCTAssertNil(background.tickStep)

        let foreground = ARPerformancePolicy.forScenePhase(isActive: true, thermalState: .serious)
        XCTAssertEqual(foreground, ARPerformancePolicy.serious,
                       "回前台该按当时的热状态恢复，而不是一律回满帧")
    }

    func testSessionConfigurationIsLowPower() {
        let configuration = ARSessionController.makeConfiguration()
        XCTAssertEqual(configuration.environmentTexturing, ARWorldTrackingConfiguration.EnvironmentTexturing.none,
                       "实时环境贴图要持续采样现实光照，是最费电的一项，必须关掉")
        XCTAssertTrue(configuration.frameSemantics.isEmpty,
                      "只要 6DoF 位姿，不要每帧都算的语义帧")
    }

    func testPreferredVideoFormatCapsAtThirtyFPS() {
        // 模拟器上 supportedVideoFormats 可能为空，那就没什么可挑的。
        let formats = ARWorldTrackingConfiguration.supportedVideoFormats
        guard !formats.isEmpty else { return }
        let chosen = ARSessionController.preferredVideoFormat(in: formats)
        let format = try? XCTUnwrap(chosen)
        XCTAssertNotNil(format)
        XCTAssertLessThanOrEqual(format?.framesPerSecond ?? 61, 30,
                                 "60 fps 的流只会让 ISP 和 VIO 烧双倍电")
    }
}
