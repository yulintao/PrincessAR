import XCTest

/// 预览舞台（非 AR）的验收：证明"就算没有 ARKit，屏幕上也有公主"。
///
/// 之前所有截图都是一块黑板：模拟器没有相机流，App 又只给一句"AR 不可用"。
/// 这块舞台就是针对这个缺口做的，所以必须有一条测试专门证明它真的走到了待机态
/// （= USDZ 装载成功、落位成功），而不是"界面画出来了、模型没出来"。
final class PreviewStageUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testPreviewStageReachesIdleWithPrincess() throws {
        let app = XCUIApplication()
        app.launch()

        // 把可能挡路的弹窗/引导都收掉（没有就跳过）。
        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 8) { dismiss.tap() }
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 6) { start.tap() }

        // 1) 必须明确告诉用户"这是预览，不是 AR"。
        let badge = app.descendants(matching: .any)
            .matching(identifier: "previewBadge")
            .firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 8), "没有出现「预览模式」标识")

        // 先留一张"舞台刚立起来"的证据：就算后面待机断言失败，也有图可看。
        Thread.sleep(forTimeInterval: 15)
        capture(name: "ui-09-preview-stage", note: "预览舞台（等了 15 s）")

        // 2) 状态机必须走到待机态。这一步等于断言：USDZ 装载 + 舞台落位都成功。
        //    10.76 MB / 772 关节的模型在模拟器上解码很慢，给到 150 s；
        //    每 15 s 记一条（含 stageDiag 探针），红了能直接看出卡在哪一步、等了多久。
        let started = Date()
        var reached = false
        while Date().timeIntervalSince(started) < 150 {
            // 判据用探针，不用横幅文案：探针里的 `idle@Nms` 是状态机真的走完，
            // `scene:in` 是公主真的挂在场景里（`scene:orphan` 说明被挂到已移除的锚点上，
            // 那种情况下横幅照样写"待机"，但画面里永远没有人）。
            let diag = stageDiag(app)
            if diag.contains("idle@") && diag.contains("scene:in") {
                reached = true
                break
            }
            print("still loading after \(Int(Date().timeIntervalSince(started))) s: \(statusLabel(app)) diag=\(stageDiag(app))")
            Thread.sleep(forTimeInterval: 15)
        }
        if !reached {
            print("static texts = \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
            capture(name: "ui-10-preview-stuck", note: "等了 150 s 还没到待机态")
        }
        XCTAssertTrue(reached, "预览舞台没进入待机态，状态栏停在：\(statusLabel(app)) 探针：\(stageDiag(app))")

        // 3) 不该再弹「AR 暂时不可用」——预览路径不是错误路径。
        XCTAssertFalse(app.alerts.count > 0, "预览模式下不该弹 AR 错误框")

        Thread.sleep(forTimeInterval: 1.5)
        capture(name: "ui-11-preview-princess", note: "预览舞台上的公主（非 AR）")
    }

    private func statusLabel(_ app: XCUIApplication) -> String {
        let banner = app.descendants(matching: .any)
            .matching(identifier: "statusBanner")
            .firstMatch
        return banner.exists ? banner.label : "(找不到状态栏)"
    }

    private func stageDiag(_ app: XCUIApplication) -> String {
        let probe = app.descendants(matching: .any)
            .matching(identifier: "stageDiag")
            .firstMatch
        return probe.exists ? probe.label : "(没有探针)"
    }

    private func capture(name: String, note: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("captured \(name): \(note)")
    }
}
