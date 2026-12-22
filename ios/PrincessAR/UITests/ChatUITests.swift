import XCTest

/// “能通过 AI 和人物交互”这件事的端到端证据：
/// 打开对话面板 → 说一句话 → 公主动嘴回话 → 截图。
///
/// 不去等 Apple 设备端模型（模拟器上通常不可用），但一定要走真实的
/// ViewModel → PersonaResponding 链路，这样“回复”不是写死在 UI 里的假字。
final class ChatUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testChatWithPrincessProducesReply() throws {
        let app = XCUIApplication()
        app.launch()

        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始")).firstMatch
        if start.waitForExistence(timeout: 8) { start.tap() }
        let dismiss = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "知道了")).firstMatch
        if dismiss.waitForExistence(timeout: 4) { dismiss.tap() }

        let chatButton = app.descendants(matching: .any)
            .matching(identifier: "chatButton")
            .firstMatch
        XCTAssertTrue(chatButton.waitForExistence(timeout: 10), "HUD 上应该有「对话」入口")
        chatButton.tap()

        let log = app.descendants(matching: .any).matching(identifier: "chatLog").firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 8), "对话面板没有打开")

        // 快捷话术比 typeText 稳（中文输入在 XCUITest 里不可靠）。
        let quick = app.buttons.matching(identifier: "chatQuick0").firstMatch
        XCTAssertTrue(quick.waitForExistence(timeout: 8), "缺少快捷话术按钮")
        quick.tap()

        // 先把"我说了、她还在想"这一帧留下来：对话链路真断的时候，这张图就是证据。
        Thread.sleep(forTimeInterval: 2)
        capture(name: "ui-12-ai-chat-asking", note: "发出问题后")

        // 用户气泡先出现，然后公主必须回话。
        // 注意：气泡是 HStack 上挂了 identifier，XCUI 会把它当容器元素，
        // 按 staticTexts 查会查不到；这里用 any + label 包含来判断。
        let princessBubble = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "安娜丝塔夏")
        ).firstMatch
        if !princessBubble.waitForExistence(timeout: 30) {
            print("chat labels = \(app.descendants(matching: .any).allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty })")
        }
        XCTAssertTrue(princessBubble.exists, "公主没有回复（对话链路断了）")

        capture(name: "ui-12-ai-chat", note: "AI 对话：用户提问 + 公主回复")

        // 再发一条，证明是多轮而不是一次性回放。
        let quick2 = app.buttons.matching(identifier: "chatQuick1").firstMatch
        if quick2.exists { quick2.tap() }
        let danceReply = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "跳舞")
        ).firstMatch
        XCTAssertTrue(danceReply.waitForExistence(timeout: 30), "第二轮没有回复")
        capture(name: "ui-13-ai-chat-second-turn", note: "AI 对话：第二轮（跳舞）")
    }

    private func capture(name: String, note: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        print("captured \(name): \(note)")
    }
}
