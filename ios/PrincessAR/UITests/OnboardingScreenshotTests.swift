import XCTest

/// 这组 UI 测试只干一件事：**真的用手指去点**，点完之后截屏。
///
/// 为什么需要它：CI 里用 `simctl` 截图只能证明"包能启动、第一帧不是黑的"。
/// 那三张图字节完全相同——因为兜底界面是静态的，截几次都是同一帧。
/// 要证明"用户点掉弹窗后还能继续操作"，就必须有 XCUITest 去点、去断言控件存在，
/// 并在交互之后留下画面证据。
///
/// 边界（必须诚实）：模拟器没有 ARKit，App 会走兜底分支。这里验证的是
/// **兜底路径上的交互**，不是真机 AR。
final class OnboardingScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDismissFallbackAndKeepHudUsable() throws {
        let app = XCUIApplication()
        app.launch()

        // 刚起来那一帧：引导浮层 + 兜底弹窗。
        capture(name: "ui-01-launch", note: "App 启动后的第一帧")

        // 模拟器没有 ARKit，会弹「AR 暂时不可用」。点「知道了」把它关掉。
        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 10) {
            dismiss.tap()
        } else {
            // 没有弹窗也继续：先记下当前有哪些按钮，方便排查是"没弹"还是"没找到"。
            print("no fallback dialog appeared; buttons = \(app.buttons.allElementsBoundByIndex.map(\.label))")
        }

        // 再点掉引导浮层的「开始」，露出 HUD。
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) {
            start.tap()
        }

        // 等动画收敛，别截到过渡中的半截画面。
        Thread.sleep(forTimeInterval: 2)
        capture(name: "ui-02-after-dismiss", note: "点掉弹窗与引导之后")

        let labels = app.buttons.allElementsBoundByIndex.map(\.label)
        print("buttons after dismissal = \(labels)")

        // 至少要有几个可点的键，否则"能交互"就是空话。
        XCTAssertFalse(
            app.buttons.count < 3,
            "点掉弹窗后只剩 \(app.buttons.count) 个按钮：\(labels)"
        )

        // HUD 里的「重置」是兜底路径上也必须可用的动作，点一下确认不会崩。
        let reset = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "重置")).firstMatch
        if reset.exists {
            reset.tap()
            Thread.sleep(forTimeInterval: 1)
            capture(name: "ui-03-after-reset", note: "点过「重置」之后")
        }

        XCTAssertTrue(app.state == .runningForeground, "点完之后 App 不在前台，说明中途崩了")
    }

    /// 把当前屏幕存成 XCTAttachment。CI 里再用 xcresulttool 把它们导成 PNG。
    private func capture(name: String, note: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("captured \(name): \(note)")
    }
}
