import XCTest
@testable import PrincessAR

/// 语音控制的第一层：一句话到底被解析成什么。
/// 这层不碰麦克风，所以能在 CI 的模拟器上稳定跑——麦克风那层只有真机能验。
@MainActor
final class VoiceIntentParserTests: XCTestCase {

    func testDancePhrases() {
        XCTAssertEqual(VoiceIntentParser.parse("跳支舞吧"), .dance)
        XCTAssertEqual(VoiceIntentParser.parse("给我 跳 舞。"), .dance, "识别结果常带空格和句号")
        XCTAssertEqual(VoiceIntentParser.parse("转一圈"), .dance)
    }

    func testStopDanceBeatsDance() {
        XCTAssertEqual(VoiceIntentParser.parse("别跳了"), .stopDance,
                       "「别跳」必须优先于「跳」，否则用户越喊停她越跳")
        XCTAssertEqual(VoiceIntentParser.parse("不要跳舞了"), .stopDance)
    }

    func testCarriageAndResetAndPhotoAndMusic() {
        XCTAssertEqual(VoiceIntentParser.parse("让马车过来"), .entrance)
        XCTAssertEqual(VoiceIntentParser.parse("重来一次"), .reset)
        XCTAssertEqual(VoiceIntentParser.parse("帮我拍张照片"), .photo)
        XCTAssertEqual(VoiceIntentParser.parse("把音乐关掉"), .toggleMusic)
    }

    func testStepBackAndForward() {
        XCTAssertEqual(VoiceIntentParser.parse("往后退一点"), .stepBack)
        XCTAssertEqual(VoiceIntentParser.parse("往前走一步"), .stepForward)
    }

    func testCostumePhrases() {
        XCTAssertEqual(VoiceIntentParser.parse("换件衣服"), .changeCostume)
        XCTAssertEqual(VoiceIntentParser.parse("换个造型吧"), .changeCostume)
        XCTAssertEqual(VoiceIntentParser.parse("换装"), .changeCostume)
    }

    @MainActor
    func testVoiceCostumeCommandCyclesThePalette() {
        let viewModel = PrincessARViewModel()
        XCTAssertEqual(viewModel.costumeTheme, .iceRealm)
        viewModel.handleVoiceTranscript("换件衣服")
        XCTAssertEqual(viewModel.costumeTheme, .moonlight, "说完「换件衣服」配色必须真的切过去")
        XCTAssertTrue(viewModel.voiceStatus.contains("换装"), viewModel.voiceStatus)
        viewModel.handleVoiceTranscript("换套衣服")
        XCTAssertEqual(viewModel.costumeTheme, .ember, "连续说到第三套要能继续往下走")
    }

    func testQuestionBecomesChat() {
        XCTAssertEqual(VoiceIntentParser.parse("你是谁？"), .chat("你是谁"))
        XCTAssertEqual(VoiceIntentParser.parse("给我讲个故事"), .chat("给我讲个故事"))
    }

    func testNoiseIsNotAnAction() {
        XCTAssertEqual(VoiceIntentParser.parse("今天天气不错"), .unrecognised)
        XCTAssertEqual(VoiceIntentParser.parse("   "), .unrecognised)
    }

    // MARK: - ViewModel 侧：解析出来的动作用同一套方法执行

    func testVoiceTranscriptDrivesTheSameActionAsTheButton() {
        let viewModel = PrincessARViewModel()
        _ = viewModel.stateMachine.transition(to: .detecting, reason: "test")
        _ = viewModel.stateMachine.transition(to: .ready, reason: "test")
        _ = viewModel.stateMachine.transition(to: .placed, reason: "test")
        _ = viewModel.stateMachine.transition(to: .idle, reason: "test")

        viewModel.handleVoiceTranscript("别跳了")
        XCTAssertEqual(viewModel.voiceTranscript, "别跳了", "听到的话要如实显示出来")
        XCTAssertTrue(viewModel.voiceStatus.contains("收舞"), "状态里要写清听懂了什么：\(viewModel.voiceStatus)")
    }

    func testUnknownPhraseSaysSoInsteadOfDoingSomething() {
        let viewModel = PrincessARViewModel()
        viewModel.handleVoiceTranscript("今天天气不错")
        XCTAssertTrue(viewModel.voiceStatus.contains("不像指令"), viewModel.voiceStatus)
    }

    func testNoMicMeansAnHonestMessage() {
        // 模拟器没有麦克风：这里用一个必然抛错的假 listener，
        // 验证"开不起来"会变成一句用户能看懂的话，而不是按钮点下去没反应。
        let viewModel = PrincessARViewModel()
        viewModel.voiceListener = FailingListener()
        viewModel.beginListening()
        XCTAssertFalse(viewModel.isListening)
        XCTAssertFalse(viewModel.voiceStatus.isEmpty)
    }
}

@MainActor
private final class FailingListener: VoiceCommandListening {
    var isListening = false
    func start(onTranscript: @escaping (String) -> Void,
               onFailure: @escaping (String) -> Void) throws {
        throw VoiceControlError.noAudioInput
    }
    func stop() {}
}

