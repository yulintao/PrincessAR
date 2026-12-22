//
//  PersonaService.swift
//  PrincessAR
//
//  “和公主对话”的模型层：把“谁在回答”这件事收敛成一个协议。
//  真正调用 iOS 端 AI 能力的是 FoundationModelsPersona（iOS 26 的设备端模型），
//  这里同时提供一个确定性的脚本实现——它负责两件事：
//    1. 模拟器/老机型（没有 Apple Intelligence）上仍然能完成一次真实的多轮交互；
//    2. 让 CI 能断言“用户说了话、公主回了话”，而不用等设备端模型可用。
//

import Foundation

/// 一条对话。`backend` 只在公主的回复上出现，用来在界面上如实标注“这句是谁生成的”。
public struct ChatMessage: Identifiable, Equatable, Sendable {

    public enum Speaker: String, Sendable {
        case user
        case princess
    }

    public let id: UUID
    public let speaker: Speaker
    public let text: String
    public let backend: String?

    public init(speaker: Speaker, text: String, backend: String? = nil) {
        self.id = UUID()
        self.speaker = speaker
        self.text = text
        self.backend = backend
    }
}

/// 人物对话后端。实现必须自己处理“能不能用”，不要把这个判断甩给 UI。
public protocol PersonaResponding: AnyObject {

    /// 界面上显示的来源（如「设备端模型」「脚本」），不许含糊成一句“AI”。
    var backendLabel: String { get }

    /// 是否真的调用了 Apple 的设备端模型。CI 与文档都靠这一位区分“真 AI”与“兜底”。
    var usesOnDeviceModel: Bool { get }

    func reply(to prompt: String, history: [ChatMessage]) async throws -> String
}

public enum PersonaError: Error, Equatable {
    case modelUnavailable(String)
    case emptyOutput
}

/// 没有设备端模型时的确定性实现。
///
/// 刻意不做“随机有趣”：回复由关键词 + 历史轮次决定，同一串输入永远得到同一句话，
/// 这样单测可以钉住具体文案，UI 测试也能稳定等到那条回复。
public final class ScriptedPersonaService: PersonaResponding {

    public let backendLabel = "脚本（设备端 AI 不可用）"
    public let usesOnDeviceModel = false

    private let name: String

    public init(name: String = "安娜丝塔夏") {
        self.name = name
    }

    public func reply(to prompt: String, history: [ChatMessage]) async throws -> String {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PersonaError.emptyOutput }

        if matches(text, ["你是谁", "名字", "叫什么", "介绍"]) {
            return "我是\(name)，冰原上的公主。你把我叫醒了，这里就是我的舞台。"
        }
        if matches(text, ["跳", "舞"]) {
            return "想看我跳舞？按下面那颗「跳舞」，我转一圈给你看。"
        }
        if matches(text, ["马车", "车"]) {
            return "那辆马车是父王送我的。想坐的话，按「马车」，我带你绕一圈。"
        }
        if matches(text, ["喜欢", "爱"]) {
            return "喜欢这个词，我留在冰原上很久没听到了。谢谢你。"
        }
        if matches(text, ["你好", "您好", "嗨", "在吗"]) {
            return "你好呀。我在这儿，一直都在。"
        }
        if matches(text, ["故事", "讲"]) {
            return "从前冰原上没有春天，直到有人愿意在这里停留一晚。你要听下去吗？"
        }
        if matches(text, ["再见", "拜拜", "走"]) {
            return "别走太快，舞台的灯还亮着。"
        }

        // 兜底：按"公主已经说过几句"轮换，保证多轮对话不会一直重复同一句。
        let princessTurns = history.filter { $0.speaker == .princess }.count
        let generic = [
            "你说的这句，我记住了。",
            "再多说一点吧，我想听清楚。",
            "冰原上很少有人这样和我说话。",
            "嗯，我在听。"
        ]
        return generic[princessTurns % generic.count]
    }

    private func matches(_ text: String, _ keywords: [String]) -> Bool {
        keywords.contains { text.contains($0) }
    }
}

/// 带降级的外壳：设备端模型“看起来可用”不等于“真的能生成”。
///
/// 实测（iOS 26 模拟器）：`SystemLanguageModel.availability` 返回 `.available`，
/// 但真正 `respond` 时报 `ModelManagerError 1026`（模型资产没下载下来）。
/// 所以必须在**调用失败**时也降级，不能只信 availability，更不能把原始错误糊到用户脸上。
public final class ResilientPersonaService: PersonaResponding {

    public private(set) var backendLabel: String
    public private(set) var usesOnDeviceModel: Bool

    private let primary: PersonaResponding?
    private let fallback: PersonaResponding
    private var primaryFailures = 0
    /// 连续失败这么多次就不再试了，免得每轮都白等一次超时。
    private let maxPrimaryFailures = 2

    public init(primary: PersonaResponding?, fallback: PersonaResponding) {
        self.primary = primary
        self.fallback = fallback
        self.backendLabel = primary?.backendLabel ?? fallback.backendLabel
        self.usesOnDeviceModel = primary?.usesOnDeviceModel ?? false
    }

    public func reply(to prompt: String, history: [ChatMessage]) async throws -> String {
        if let primary, primaryFailures < maxPrimaryFailures {
            do {
                let answer = try await primary.reply(to: prompt, history: history)
                backendLabel = primary.backendLabel
                usesOnDeviceModel = true
                return answer
            } catch {
                primaryFailures += 1
                backendLabel = "设备端模型本次不可用，已转脚本"
                usesOnDeviceModel = false
            }
        }
        let answer = try await fallback.reply(to: prompt, history: history)
        if primaryFailures > 0 { backendLabel = "脚本（设备端模型不可用）" }
        return answer
    }
}

/// 选后端：能用设备端模型就真用它，不能就退回脚本，并且把“为什么不能用”留在标签里。
public enum PersonaRouter {

    /// 最近一次装配时得到的说明，界面上直接展示，避免“以为在跑 AI、其实是脚本”。
    /// 只在装配阶段（主线程）写一次，读的人也不跨线程，所以这里标记为安全。
    nonisolated(unsafe) public private(set) static var lastResolutionNote: String = "尚未装配"

    @MainActor
    public static func makeDefault() -> PersonaResponding {
        let scripted = ScriptedPersonaService()
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch FoundationModelsPersona.availability() {
            case .available:
                lastResolutionNote = "设备端模型可用（Foundation Models），失败时自动转脚本"
                return ResilientPersonaService(primary: FoundationModelsPersona(), fallback: scripted)
            case let .unavailable(reason):
                lastResolutionNote = "设备端模型不可用：\(reason)"
            }
        } else {
            lastResolutionNote = "系统低于 iOS 26，没有设备端模型"
        }
        #else
        lastResolutionNote = "这个 SDK 没有 FoundationModels"
        #endif
        return scripted
    }
}
