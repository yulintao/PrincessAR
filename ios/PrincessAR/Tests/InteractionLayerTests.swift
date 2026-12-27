import XCTest
import simd
@testable import PrincessAR

/// 手势识别（§41）的几何契约：同一只手的不同姿态必须稳定落到对应手势。
final class HandGestureTests: XCTestCase {

    /// 造一只"标准手"：手腕 (0.5, 0.90)，中指根 (0.5, 0.80)，手掌尺寸 0.10。
    private func makeHand(index: (Float, Float),
                          middle: (Float, Float),
                          ring: (Float, Float),
                          pinky: (Float, Float),
                          thumb: (Float, Float)) -> HandObservation {
        var points = [HandPoint](repeating: HandPoint(x: 0.5, y: 0.80, z: 0), count: 21)
        points[HandLandmarkIndex.wrist.rawValue] = HandPoint(x: 0.5, y: 0.90, z: 0)
        points[HandLandmarkIndex.middleMCP.rawValue] = HandPoint(x: 0.5, y: 0.80, z: 0)
        points[HandLandmarkIndex.thumbTip.rawValue] = HandPoint(x: thumb.0, y: thumb.1, z: 0)
        points[HandLandmarkIndex.indexTip.rawValue] = HandPoint(x: index.0, y: index.1, z: 0)
        points[HandLandmarkIndex.middleTip.rawValue] = HandPoint(x: middle.0, y: middle.1, z: 0)
        points[HandLandmarkIndex.ringTip.rawValue] = HandPoint(x: ring.0, y: ring.1, z: 0)
        points[HandLandmarkIndex.pinkyTip.rawValue] = HandPoint(x: pinky.0, y: pinky.1, z: 0)
        points[HandLandmarkIndex.indexMCP.rawValue] = HandPoint(x: 0.52, y: 0.78, z: 0)
        points[HandLandmarkIndex.middlePIP.rawValue] = HandPoint(x: 0.5, y: 0.76, z: 0)
        points[HandLandmarkIndex.ringMCP.rawValue] = HandPoint(x: 0.48, y: 0.79, z: 0)
        points[HandLandmarkIndex.pinkyMCP.rawValue] = HandPoint(x: 0.44, y: 0.80, z: 0)
        return HandObservation(landmarks: points, timestamp: 1, isLeftHand: false)
    }

    func testPalmSizeUsesWristToMiddleKnuckle() {
        let hand = makeHand(index: (0.5, 0.70), middle: (0.5, 0.70), ring: (0.5, 0.70), pinky: (0.5, 0.70), thumb: (0.4, 0.82))
        XCTAssertEqual(HandGestureRecognizer().palmSize(hand), 0.10, accuracy: 1e-5)
    }

    func testPinchIsRecognisedWhenThumbMeetsIndex() {
        let hand = makeHand(index: (0.48, 0.72), middle: (0.5, 0.70), ring: (0.45, 0.70), pinky: (0.42, 0.71), thumb: (0.475, 0.722))
        XCTAssertEqual(HandGestureRecognizer().gesture(hand), .pinch)
    }

    func testOpenPalmWhenFingertipsAreFarFromWrist() {
        let hand = makeHand(index: (0.56, 0.66), middle: (0.50, 0.64), ring: (0.44, 0.66), pinky: (0.38, 0.69), thumb: (0.30, 0.75))
        XCTAssertEqual(HandGestureRecognizer().gesture(hand), .openPalm)
    }

    func testGrabWhenFistIsClosed() {
        let hand = makeHand(index: (0.50, 0.82), middle: (0.50, 0.83), ring: (0.50, 0.83), pinky: (0.50, 0.83), thumb: (0.47, 0.80))
        XCTAssertEqual(HandGestureRecognizer().gesture(hand), .grab)
    }

    func testPointWhenOnlyIndexIsExtended() {
        let hand = makeHand(index: (0.54, 0.68), middle: (0.50, 0.82), ring: (0.50, 0.83), pinky: (0.50, 0.83), thumb: (0.40, 0.76))
        XCTAssertEqual(HandGestureRecognizer().gesture(hand), .point)
    }

    func testInvalidAndEmptyHandReturnsNone() {
        XCTAssertEqual(HandGestureRecognizer().gesture(.empty), HandGesture.neutral)
    }

    func testActionMappingCoversEveryGesture() {
        let r = HandGestureRecognizer()
        XCTAssertEqual(r.action(for: .pinch), .confirm)
        XCTAssertEqual(r.action(for: .grab), .move)
        XCTAssertEqual(r.action(for: .openPalm), .scale)
        XCTAssertEqual(r.action(for: .point), .select)
        XCTAssertEqual(r.action(for: .swipeLeft), .previousCostume)
        XCTAssertEqual(r.action(for: .swipeRight), .nextCostume)
        XCTAssertNil(r.action(for: .neutral))
    }

    func testSwipeNeedsMeaningfulHorizontalTravel() {
        let r = HandGestureRecognizer()
        XCTAssertEqual(r.swipe(dx: -0.30), .swipeLeft)
        XCTAssertEqual(r.swipe(dx: 0.30), .swipeRight)
        XCTAssertEqual(r.swipe(dx: 0.05), HandGesture.neutral)
    }

    func testScaleFactorGrowsWithOpennessWithinBounds() {
        let r = HandGestureRecognizer()
        let open = makeHand(index: (0.56, 0.66), middle: (0.50, 0.64), ring: (0.44, 0.66), pinky: (0.38, 0.69), thumb: (0.30, 0.75))
        let fist = makeHand(index: (0.50, 0.82), middle: (0.50, 0.83), ring: (0.50, 0.83), pinky: (0.50, 0.83), thumb: (0.47, 0.80))
        XCTAssertGreaterThan(r.scaleFactor(open), r.scaleFactor(fist))
        XCTAssertLessThanOrEqual(r.scaleFactor(open), 2.0)
        XCTAssertGreaterThanOrEqual(r.scaleFactor(fist), 0.5)
    }

    func testDebouncerRequiresConsecutiveFrames() {
        var d = HandGestureDebouncer(requiredFrames: 3)
        XCTAssertNil(d.feed(.grab))
        XCTAssertNil(d.feed(.grab))
        XCTAssertEqual(d.feed(.grab), HandGesture.grab)
        // 已经是 grab，再喂同样的手势不该重复触发。
        XCTAssertNil(d.feed(.grab))
        d.reset()
        XCTAssertEqual(d.confirmed, HandGesture.neutral)
    }
}

/// 截图聊天（§41）的模型与存储契约。
final class ScreenshotChatTests: XCTestCase {

    func testHistoryCapsAtMaxTurns() {
        var history = ScreenshotChatHistory()
        for i in 0..<40 {
            history.append(ScreenshotChatTurn(role: .user, text: "第 \(i) 句"))
        }
        XCTAssertEqual(history.turns.count, ScreenshotChatHistory.maxTurns)
        XCTAssertEqual(history.turns.last?.text, "第 39 句")
        XCTAssertEqual(history.recent(2).count, 2)
    }

    func testPromptCarriesCostumeAndQuestion() {
        let prompt = ScreenshotChatPrompt.user(question: "  这条裙子好看吗  ", costume: "冰原", stage: "室内舞台")
        XCTAssertTrue(prompt.contains("冰原"))
        XCTAssertTrue(prompt.contains("室内舞台"))
        XCTAssertTrue(prompt.contains("这条裙子好看吗"))
        XCTAssertFalse(prompt.contains("  这条"))
    }

    func testPromptFallsBackWhenQuestionIsBlank() {
        let prompt = ScreenshotChatPrompt.user(question: "   ", costume: nil, stage: nil)
        XCTAssertTrue(prompt.contains("帮我看看现在的样子怎么样"))
        XCTAssertFalse(ScreenshotChatPrompt.system().isEmpty)
    }

    func testScreenshotStoreRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("princessar-shot-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ScreenshotStore(directory: dir)
        let data = Data([0x89, 0x50, 0x4E, 0x47])
        let name = try XCTUnwrap(store.save(data, name: "shot-test.png"))
        XCTAssertEqual(name, "shot-test.png")
        XCTAssertEqual(store.load(name)?.count, 4)
        store.clear()
        XCTAssertNil(store.load(name))
    }
}
