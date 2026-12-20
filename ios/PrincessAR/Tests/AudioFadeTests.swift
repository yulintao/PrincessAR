//
//  AudioFadeTests.swift
//  PrincessAR-Tests
//
//  淡入淡出的曲线与 AudioManager 的兑现逻辑。曲线本身是纯函数，
//  兑现部分用 AudioPlaying 替身 + 手推虚拟时间，不依赖 RunLoop。
//

import XCTest
@testable import PrincessAR

final class AudioFadeTests: XCTestCase {

    func testCurveHitsBothEndsAndIsMonotonic() {
        XCTAssertEqual(AudioFade.curve(0), 0, accuracy: 1e-6)
        XCTAssertEqual(AudioFade.curve(1), 1, accuracy: 1e-6)
        XCTAssertEqual(AudioFade.curve(0.5), 0.5, accuracy: 1e-6, "中点应落在 0.5")
        var last: Float = -1
        for step in 0...10 {
            let value = AudioFade.curve(Float(step) / 10)
            XCTAssertGreaterThanOrEqual(value, last, "曲线必须单调")
            last = value
        }
        // smoothstep 在两端更慢：四分之一处应当低于线性插值的 0.25。
        XCTAssertLessThan(AudioFade.curve(0.25), 0.25)
    }

    func testCurveWorksWhenFadingDown() {
        // 淡出用的是同一条曲线：0.5 处正好是 1 与 0 的中点。
        XCTAssertEqual(AudioFade.volume(from: 1, to: 0, progress: 0.5), 0.5, accuracy: 1e-6)
        XCTAssertEqual(AudioFade.volume(from: 0.8, to: 0.2, progress: 1), 0.2, accuracy: 1e-6)
        // 越界进度被夹紧，不会出现负音量。
        XCTAssertEqual(AudioFade.volume(from: 0.4, to: 0.9, progress: -1), 0.4, accuracy: 1e-6)
        XCTAssertEqual(AudioFade.volume(from: 0.4, to: 0.9, progress: 2), 0.9, accuracy: 1e-6)
    }
}
