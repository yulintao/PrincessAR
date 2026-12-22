import Foundation

/// 一句话 → 一个动作。
///
/// 这层是纯函数，不碰麦克风也不碰 RealityKit：语音识别结果先过这里，才好写单测、
/// 也才能在识别引擎不可用时（模拟器、没授权、老设备）给出确定的行为。
public enum VoiceIntent: Equatable {
    case dance
    case stopDance
    case entrance
    case reset
    case photo
    case toggleMusic
    case stepBack
    case stepForward
    case chat(String)
    /// 说了话，但不像任何指令，也不像提问。
    case unrecognised
    /// 换一套配色。三套循环：冰原 → 月光 → 暖炉。
    case changeCostume
}

public enum VoiceIntentParser {

    /// 关键词表。顺序即优先级：先说"别跳了"再匹配"跳"，否则就反了。
    /// 每条都要求"包含"，因为中文口语里指令很少是整句。
    private static let rules: [(keywords: [String], intent: VoiceIntent)] = [
        (["别跳", "不要跳", "停舞", "停止跳", "不跳了", "收舞"], .stopDance),
        (["换装", "换衣", "换件衣服", "换个造型", "换套", "换身"], .changeCostume),
        (["马车", "入场", "坐车来", "来接我"], .entrance),
        (["重置", "复位", "重来", "回到原位", "恢复初始"], .reset),
        (["合影", "拍照", "照片", "截图"], .photo),
        (["音乐", "伴奏", "背景音乐"], .toggleMusic),
        (["退后", "后退", "往后", "退一步"], .stepBack),
        (["往前", "向前", "走近", "靠近", "前进一步"], .stepForward),
        (["跳舞", "跳支舞", "跳个舞", "来支舞", "转一圈", "转个圈", "舞蹈"], .dance),
    ]

    /// 问句标记：出现这些就当成"跟公主聊天"，交给 persona 去接。
    private static let questionMarkers = ["为什么", "怎么", "什么", "你是谁", "吗", "呢", "？", "?", "讲讲", "说说", "聊天", "讲个", "故事"]

    public static func parse(_ raw: String) -> VoiceIntent {
        let text = normalise(raw)
        guard !text.isEmpty else { return .unrecognised }

        for rule in rules where rule.keywords.contains(where: { text.contains($0) }) {
            return rule.intent
        }
        if questionMarkers.contains(where: { text.contains($0) }) {
            return .chat(text)
        }
        return .unrecognised
    }

    /// 去空白与标点，避免"跳 舞。"这种识别结果匹配不上。
    static func normalise(_ raw: String) -> String {
        let dropped = CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters)
            .union(.symbols)
        return String(raw.unicodeScalars.filter { !dropped.contains($0) })
    }
}

