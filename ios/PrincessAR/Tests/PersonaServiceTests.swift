import XCTest

@testable import PrincessAR

/// 对话层的契约：固定文案钉死、多轮不重复、后端选择如实。
///
/// 这些断言故意写死具体中文，是为了让“回复被悄悄改掉”在 CI 上直接红，
/// 而不是靠人去看截图。
@MainActor
final class PersonaServiceTests: XCTestCase {

    func testGreetingIsStable() async throws {
        let service = ScriptedPersonaService()
        let reply = try await service.reply(to: "你好", history: [])
        XCTAssertEqual(reply, "你好呀。我在这儿，一直都在。")
    }

    func testIdentityMentionsPersonaName() async throws {
        let service = ScriptedPersonaService(name: "安娜丝塔夏")
        let reply = try await service.reply(to: "你是谁", history: [])
        XCTAssertTrue(reply.contains("安娜丝塔夏"), "自我介绍里必须有名字：\(reply)")
    }

    func testWhitespaceOnlyPromptIsRejected() async {
        let service = ScriptedPersonaService()
        do {
            _ = try await service.reply(to: "   \n ", history: [])
            XCTFail("空白输入不该被当成一句话")
        } catch {
            XCTAssertEqual(error as? PersonaError, .emptyOutput)
        }
    }

    func testDanceAndCarriagePointAtRealButtons() async throws {
        let service = ScriptedPersonaService()
        let dance = try await service.reply(to: "跳支舞", history: [])
        XCTAssertTrue(dance.contains("跳舞"), "跳舞的回复要指向界面按钮：\(dance)")
        let carriage = try await service.reply(to: "马车呢", history: [])
        XCTAssertTrue(carriage.contains("马车"), "马车的回复要指向界面按钮：\(carriage)")
    }

    func testGenericRepliesRotateAcrossTurns() async throws {
        let service = ScriptedPersonaService()
        let historyWithOnePrincessTurn = [
            ChatMessage(speaker: .user, text: "随便说说"),
            ChatMessage(speaker: .princess, text: "嗯，我在听。")
        ]
        let first = try await service.reply(to: "天气真好", history: [])
        let second = try await service.reply(to: "天气真好", history: historyWithOnePrincessTurn)
        XCTAssertNotEqual(first, second, "多轮兜底不该一直是同一句")
    }

    func testRouterAlwaysReturnsUsableBackendWithHonestLabel() {
        let backend = PersonaRouter.makeDefault()
        XCTAssertFalse(backend.backendLabel.isEmpty)
        XCTAssertFalse(PersonaRouter.lastResolutionNote.isEmpty)
        // 模拟器没有 Apple Intelligence：这里必须是脚本，不能假装跑的是设备端模型。
        if PersonaRouter.lastResolutionNote.contains("不可用") || PersonaRouter.lastResolutionNote.contains("低于") {
            XCTAssertFalse(backend.usesOnDeviceModel, "设备端模型不可用时不该声称在用模型")
        }
    }

    func testScriptedBackendIsOfflineAndDeterministic() async throws {
        let a = try await ScriptedPersonaService().reply(to: "讲个故事", history: [])
        let b = try await ScriptedPersonaService().reply(to: "讲个故事", history: [])
        XCTAssertEqual(a, b, "脚本后端必须确定性，否则 UI 测试等不到稳定文案")
    }
}
