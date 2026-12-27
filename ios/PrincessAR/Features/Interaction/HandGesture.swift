//
//  HandGesture.swift
//  PrincessAR
//
//  MediaPipe Hand Landmarker 输出的 21 个手部关键点 → 可执行的 AR 操作。
//  这一层刻意不引入 MediaPipe 依赖：只吃 21 个归一化坐标，
//  这样单测能直接跑，换推理后端（MediaPipe / Vision）也不用改逻辑。
//

import Foundation
import simd

/// 21 个关键点里我们用到的那些（索引与 MediaPipe Hand Landmarker 一致）。
enum HandLandmarkIndex: Int, CaseIterable {
    case wrist = 0
    case thumbCMC = 1
    case thumbMCP = 2
    case thumbIP = 3
    case thumbTip = 4
    case indexMCP = 5
    case indexPIP = 6
    case indexDIP = 7
    case indexTip = 8
    case middleMCP = 9
    case middlePIP = 10
    case middleDIP = 11
    case middleTip = 12
    case ringMCP = 13
    case ringPIP = 14
    case ringDIP = 15
    case ringTip = 16
    case pinkyMCP = 17
    case pinkyPIP = 18
    case pinkyDIP = 19
    case pinkyTip = 20
}

/// 关键点归一化坐标（x/y 为 0–1 的图像比例，z 为相对手腕的深度）。
struct HandPoint: Equatable {
    var x: Float
    var y: Float
    var z: Float

    var simd: SIMD3<Float> { SIMD3<Float>(x, y, z) }
}

/// 一帧手部观测。
struct HandObservation: Equatable {
    var landmarks: [HandPoint]
    var timestamp: TimeInterval
    /// 左右手，MediaPipe 会给，用来区分"两只手缩放"和"单手拖动"。
    var isLeftHand: Bool

    static let empty = HandObservation(landmarks: [], timestamp: 0, isLeftHand: false)
    var isValid: Bool { landmarks.count == 21 }
}

/// 识别出来的手势。
enum HandGesture: String, Equatable {
    case neutral
    /// 拇指 + 食指捏合：抓取 / 放下当前目标。
    case pinch
    /// 五指收拢成拳：拖拽移动。
    case grab
    /// 五指张开：缩放（张合幅度决定倍率）。
    case openPalm
    /// 只伸食指：点选目标（射线选取公主/马/车）。
    case point
    /// 快速横向位移：切换下一套服饰或下一个舞蹈。
    case swipeLeft
    case swipeRight
}

/// 手势对应的 AR 操作。
enum HandAction: String, Equatable {
    case select
    case move
    case rotate
    case scale
    case confirm
    case nextCostume
    case previousCostume
}

/// 纯几何手势识别器。
struct HandGestureRecognizer {
    /// 捏合判定：指尖间距 / 手掌尺寸 小于该比例算捏住。
    var pinchRatio: Float = 0.28
    /// 握拳判定：四个指尖到手腕的平均距离 / 手掌尺寸 小于该比例算收拢。
    var grabRatio: Float = 1.15
    /// 张开手掌判定：指尖平均距离大于该比例。
    var openRatio: Float = 1.70
    /// 食指伸出、其余收拢时的"点选"判定阈值。
    var pointRatio: Float = 1.25

    /// 手掌尺度：手腕到中指根的距离，作为所有阈值的归一化基准（远近自适应）。
    func palmSize(_ hand: HandObservation) -> Float {
        guard hand.isValid else { return 0 }
        let wrist = hand.landmarks[HandLandmarkIndex.wrist.rawValue]
        let middle = hand.landmarks[HandLandmarkIndex.middleMCP.rawValue]
        let d = simd_distance(wrist.simd, middle.simd)
        return max(d, 0.001)
    }

    private func distance(_ hand: HandObservation, _ a: HandLandmarkIndex, _ b: HandLandmarkIndex) -> Float {
        simd_distance(hand.landmarks[a.rawValue].simd, hand.landmarks[b.rawValue].simd)
    }

    private func tipToWristRatio(_ hand: HandObservation, tip: HandLandmarkIndex) -> Float {
        distance(hand, .wrist, tip) / palmSize(hand)
    }

    func gesture(_ hand: HandObservation) -> HandGesture {
        guard hand.isValid else { return .neutral }
        let pinch = distance(hand, .thumbTip, .indexTip) / palmSize(hand)
        if pinch < pinchRatio { return .pinch }

        let indexTip = tipToWristRatio(hand, tip: .indexTip)
        let middleTip = tipToWristRatio(hand, tip: .middleTip)
        let ringTip = tipToWristRatio(hand, tip: .ringTip)
        let pinkyTip = tipToWristRatio(hand, tip: .pinkyTip)
        let average = (indexTip + middleTip + ringTip + pinkyTip) / 4

        // 只伸食指：其余三指都贴近掌心。
        if indexTip > pointRatio, middleTip < pointRatio, ringTip < pointRatio, pinkyTip < pointRatio {
            return .point
        }
        if average > openRatio { return .openPalm }
        if average < grabRatio { return .grab }
        return .neutral
    }

    /// 张开幅度 → 缩放倍率（1.0 为中立，张开越大越大）。
    func scaleFactor(_ hand: HandObservation) -> Float {
        guard hand.isValid else { return 1 }
        let average = (tipToWristRatio(hand, tip: .indexTip)
            + tipToWristRatio(hand, tip: .middleTip)
            + tipToWristRatio(hand, tip: .ringTip)
            + tipToWristRatio(hand, tip: .pinkyTip)) / 4
        let base: Float = (openRatio + grabRatio) / 2
        let raw = average / base
        return min(max(raw, 0.5), 2.0)
    }

    /// 手腕在画面里的横向位移 → 左/右滑（单位：手势开始时的位移，归一化）。
    func swipe(dx: Float) -> HandGesture {
        if dx <= -0.22 { return .swipeLeft }
        if dx >= 0.22 { return .swipeRight }
        return .neutral
    }

    /// 手势 → 操作映射（UI 层只认这张表）。
    func action(for gesture: HandGesture) -> HandAction? {
        switch gesture {
        case .neutral: return nil
        case .pinch: return .confirm
        case .grab: return .move
        case .openPalm: return .scale
        case .point: return .select
        case .swipeLeft: return .previousCostume
        case .swipeRight: return .nextCostume
        }
    }
}

/// 时间序列上的手势平滑：连续 N 帧一致才确认，避免抖动误触。
struct HandGestureDebouncer {
    var requiredFrames: Int
    private(set) var confirmed: HandGesture = .neutral
    private var candidate: HandGesture = .neutral
    private var streak: Int = 0

    /// 显式初始化：`private(set)` 会把合成的成员初始化器降成 private，测试里就构造不出来。
    init(requiredFrames: Int = 3) {
        self.requiredFrames = max(requiredFrames, 1)
    }

    mutating func feed(_ gesture: HandGesture) -> HandGesture? {
        if gesture == candidate {
            streak += 1
        } else {
            candidate = gesture
            streak = 1
        }
        guard streak >= requiredFrames, candidate != confirmed else { return nil }
        confirmed = candidate
        return candidate
    }

    mutating func reset() {
        candidate = .neutral
        streak = 0
        confirmed = .neutral
    }
}
