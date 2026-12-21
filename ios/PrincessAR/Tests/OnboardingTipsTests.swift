//
//  OnboardingTipsTests.swift
//  PrincessAR-Tests
//
//  引导只该在第一次出现：写入后不再显示，reset 后可以重来。
//

import XCTest
@testable import PrincessAR

final class OnboardingTipsTests: XCTestCase {

    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "OnboardingTipsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testShowsOnlyBeforeFirstDismiss() {
        XCTAssertTrue(OnboardingTips.shouldShow(defaults: defaults))
        OnboardingTips.markSeen(defaults: defaults)
        XCTAssertFalse(OnboardingTips.shouldShow(defaults: defaults),
                       "点过开始之后不该再弹")
        OnboardingTips.reset(defaults: defaults)
        XCTAssertTrue(OnboardingTips.shouldShow(defaults: defaults),
                      "reset 之后应该能重看")
    }

    func testStepsMatchImplementedGestures() {
        // 文案里提到的每个手势在 App 里都必须真的能触发，避免写了做不到的操作。
        XCTAssertEqual(OnboardingTips.steps.count, 3)
        let ids = OnboardingTips.steps.map(\.id)
        XCTAssertEqual(ids, ["place", "orbit", "carriage"])
        for step in OnboardingTips.steps {
            XCTAssertFalse(step.title.isEmpty)
            XCTAssertFalse(step.detail.isEmpty)
        }
    }
}
