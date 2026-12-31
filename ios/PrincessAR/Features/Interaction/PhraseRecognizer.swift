//
//  PhraseRecognizer.swift
//  PrincessAR
//
//  手势「短语」识别：把逐帧手势升级成带时序的事件。
//
//  为什么需要这一层：一帧一个手势只能表达"点一下"，做不出真实交互。
//  真人用手势说话是靠**时序**的——快速一捏是点击，捏住不放是长按（亲昵），
//  连着捏两下是双击（打招呼），握拳并移动才是拖拽，张开手掌才是缩放。
//  同一帧的 `pinch` 在这四种语义里长得一模一样，只有时间能区分它们。
//

import Foundation

/// 一次手势短语（带时序语义）。
enum HandPhrase: String, Equatable {
    case tap          // 快速一捏：点选 / 摸头
    case doubleTap    // 连捏两下：打招呼
    case hold         // 捏住不放：亲昵、长按唤起菜单
    case drag         // 握拳并移动：拖动
    case spread       // 五指张开：缩放
    case aim          // 只伸食指：指向（射线选取）
}

/// 短语的阶段。AR 操作要区分"开始/持续/结束"，否则拖拽没法连续。
enum PhrasePhase: String, Equatable {
    case began
    case changed
    case ended
}

/// 一条短语事件。`value` 携带数值：拖拽是横向位移，缩放是张合倍率。
struct PhraseEvent: Equatable {
    var phrase: HandPhrase
    var phase: PhrasePhase
    /// 从开始到现在的秒数（ended 时是全长）。
    var duration: TimeInterval
    var value: Float

    init(_ phrase: HandPhrase, _ phase: PhrasePhase,
         duration: TimeInterval = 0, value: Float = 0) {
        self.phrase = phrase
        self.phase = phase
        self.duration = duration
        self.value = value
    }
}

/// 短语识别器：纯值、吃"第几秒 + 当前手势"，吐事件。
struct PhraseRecognizer {

    /// 捏合后这么快松开 = 单击。
    var tapMax: TimeInterval = 0.30
    /// 捏住超过这么久 = 长按（并在按住期间只发一次 began）。
    var holdMin: TimeInterval = 0.45
    /// 两次单击的最大间隔 = 双击。
    var doubleTapGap: TimeInterval = 0.30
    /// 握拳后要先"稳住"这么久才算进入拖拽，避免挠手抖一下就拖走东西。
    var dragArmDelay: TimeInterval = 0.12

    private var active: HandGesture = .neutral
    private var startedAt: TimeInterval = 0
    private var lastTapAt: TimeInterval = -.greatestFiniteMagnitude
    private var holdFired = false
    private var dragFired = false

    /// 当前是否处在某个短语里（UI 用，比如显示"捏住中…"）。
    var isEngaged: Bool { active != .neutral }

    /// 显式初始化：私有存储属性会把合成的成员初始化器降成 private。
    init() {}

    mutating func reset() {
        active = .neutral
        startedAt = 0
        lastTapAt = -.greatestFiniteMagnitude
        holdFired = false
        dragFired = false
    }

    /// 喂一帧。`value` 在拖拽/缩放时是位移或倍率，其余时候忽略。
    mutating func feed(_ gesture: HandGesture, at time: TimeInterval, value: Float = 0) -> [PhraseEvent] {
        var events: [PhraseEvent] = []

        if gesture == active {
            // 手势没变：只有"持续型"短语会继续发事件。
            let elapsed = time - startedAt
            switch active {
            case .pinch:
                if !holdFired, elapsed >= holdMin {
                    holdFired = true
                    events.append(PhraseEvent(.hold, .began, duration: elapsed))
                }
            case .grab:
                if !dragFired, elapsed >= dragArmDelay {
                    dragFired = true
                    events.append(PhraseEvent(.drag, .began, duration: elapsed, value: value))
                } else if dragFired, value != 0 {
                    events.append(PhraseEvent(.drag, .changed, duration: elapsed, value: value))
                }
            case .openPalm:
                events.append(PhraseEvent(.spread, .changed, duration: elapsed, value: value))
            case .point:
                events.append(PhraseEvent(.aim, .changed, duration: elapsed, value: value))
            default:
                break
            }
            return events
        }

        // 手势变了：先把旧的收尾，再开新的。
        events.append(contentsOf: closeActive(at: time, value: value))
        active = gesture
        startedAt = time
        holdFired = false
        dragFired = false

        switch gesture {
        case .grab:
            // 起手先不发，等稳住 dragArmDelay 再进入拖拽（见上面 same-gesture 分支）。
            break
        case .openPalm:
            events.append(PhraseEvent(.spread, .began, duration: 0, value: value))
        case .point:
            events.append(PhraseEvent(.aim, .began, duration: 0, value: value))
        case .pinch:
            // 双击的判定放在"松开"时做：那时才知道这一下是单击还是双击。
            break
        case .neutral, .swipeLeft, .swipeRight:
            break
        }
        return events
    }

    /// 结束当前短语。返回的事件里包含 tap / doubleTap / hold 的收尾。
    private mutating func closeActive(at time: TimeInterval, value: Float) -> [PhraseEvent] {
        let elapsed = time - startedAt
        var events: [PhraseEvent] = []
        switch active {
        case .pinch:
            if holdFired {
                events.append(PhraseEvent(.hold, .ended, duration: elapsed))
            } else if elapsed <= tapMax {
                // 落在双击窗口里就是双击，否则算单击。
                if time - lastTapAt <= doubleTapGap {
                    events.append(PhraseEvent(.doubleTap, .began, duration: elapsed))
                    events.append(PhraseEvent(.doubleTap, .ended, duration: elapsed))
                    lastTapAt = -.greatestFiniteMagnitude
                } else {
                    events.append(PhraseEvent(.tap, .began, duration: elapsed))
                    events.append(PhraseEvent(.tap, .ended, duration: elapsed))
                    lastTapAt = time
                }
            } else {
                // 捏了 0.30…0.45 s：不算点也不算长按，按单击收，避免"点了没反应"。
                events.append(PhraseEvent(.tap, .ended, duration: elapsed))
                lastTapAt = time
            }
        case .grab:
            if dragFired {
                events.append(PhraseEvent(.drag, .ended, duration: elapsed, value: value))
            }
        case .openPalm:
            events.append(PhraseEvent(.spread, .ended, duration: elapsed, value: value))
        case .point:
            events.append(PhraseEvent(.aim, .ended, duration: elapsed, value: value))
        default:
            break
        }
        return events
    }
}
