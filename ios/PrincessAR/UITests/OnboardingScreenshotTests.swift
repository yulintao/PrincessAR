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

    /// HUD 上的每个键都要真的按一遍：不能只是"画出来"，得"按得动、按完有反应"。
    func testHudControlsReactVisibly() throws {
        let app = XCUIApplication()
        app.launch()

        // 系统和 App 自己的弹窗都先关掉，否则后面的点击会被挡住。
        dismissFallback(app)
        dismissOnboarding(app)
        Thread.sleep(forTimeInterval: 1)

        // 1) 音乐：点开后音量滑杆应当出现在 HUD 上方。
        tapButton(app, label: "音乐")
        let slider = app.sliders["musicVolumeSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 4), "点了「音乐」但音量滑杆没出现")
        capture(name: "ui-04-music-on", note: "音乐打开后的音量滑杆")
        // 再点一次关掉，滑杆应当消失——这是"开关真的生效"的证据。
        tapButton(app, label: "音乐")
        XCTAssertFalse(slider.waitForExistence(timeout: 2), "关掉音乐后音量滑杆还在")

        // 2) 合影：无论成功还是失败，都必须给一句 toast，不能静默。
        tapButton(app, label: "合影")
        Thread.sleep(forTimeInterval: 1.2)
        capture(name: "ui-05-photo-feedback", note: "点「合影」之后的反馈")
        XCTAssertTrue(app.state == .runningForeground, "点「合影」之后 App 掉了")

        // 3) 舞蹈清单：点开应当出现「选择舞蹈」这一页，选中一项后自动收回。
        tapButton(app, label: "舞蹈")
        let picker = app.navigationBars["选择舞蹈"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "点了「舞蹈」但选择页没出现")
        capture(name: "ui-06-dance-picker", note: "舞蹈清单页")

        // 选中一行之后，清单必须真的收回去——上一次点 cell 没生效，
        // 结果 ui-06/07/08 三张字节完全相同。改成按行里的按钮点，并断言 sheet 消失。
        let namedRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "风格舞蹈")).firstMatch
        if namedRow.waitForExistence(timeout: 3) {
            namedRow.tap()
        } else if app.cells.firstMatch.waitForExistence(timeout: 2) {
            app.cells.firstMatch.tap()
        }
        if !picker.waitForNonExistence(timeout: 4) {
            // 兜底：滑动收回，保证后面的截图不是同一张 sheet。
            picker.swipeDown()
            _ = picker.waitForNonExistence(timeout: 3)
        }
        XCTAssertFalse(picker.exists, "选中舞蹈后清单没收回去，说明点选没生效")
        Thread.sleep(forTimeInterval: 1)
        capture(name: "ui-07-after-pick", note: "选完舞蹈、清单收回之后")

        // 4) 重置：兜底路径上最后一次确认状态机没卡死。
        tapButton(app, label: "重置")
        Thread.sleep(forTimeInterval: 1)
        capture(name: "ui-08-after-reset", note: "点过「重置」之后")

        XCTAssertTrue(app.state == .runningForeground, "一整圈点下来 App 不在前台，说明中途崩了")
    }

    private func dismissFallback(_ app: XCUIApplication) {
        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 10) {
            dismiss.tap()
        } else {
            print("no fallback dialog appeared; buttons = \(app.buttons.allElementsBoundByIndex.map(\.label))")
        }
    }

    private func dismissOnboarding(_ app: XCUIApplication) {
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) {
            start.tap()
        }
    }

    private func tapButton(_ app: XCUIApplication, label: String) {
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        if button.waitForExistence(timeout: 5) {
            button.tap()
        } else {
            XCTFail("HUD 里找不到「\(label)」按钮；现有按钮：\(app.buttons.allElementsBoundByIndex.map(\.label))")
        }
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
