//
//  FoundationModelsPersona.swift
//  PrincessAR
//
//  真的调用 iOS 端 AI：Apple 的 Foundation Models（设备端大模型，iOS 26+）。
//  不联网、不把对话内容送出设备——这一点对“和角色说话”尤其重要。
//

#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// 设备端模型的薄封装。整个类型只在 iOS 26 及以上可用；
/// 调用点必须先过 `availability()`，不要在不可用的设备上硬初始化会话。
@available(iOS 26.0, *)
public final class FoundationModelsPersona: PersonaResponding {

    public enum Availability: Equatable {
        case available
        case unavailable(String)
    }

    public let backendLabel = "设备端模型（Foundation Models）"
    public let usesOnDeviceModel = true

    private let model: SystemLanguageModel
    private var session: LanguageModelSession?

    public init(model: SystemLanguageModel = .default) {
        self.model = model
    }

    /// 模型在这台设备上到底能不能用。模拟器通常返回不可用（没有 Apple Intelligence）。
    public static func availability() -> Availability {
        let model = SystemLanguageModel.default
        if case .available = model.availability { return .available }
        // UnavailableReason 的具体枚举随系统版本变化，这里只做人类可读的落地，
        // 不假装能区分每一种原因。
        return .unavailable(String(describing: model.availability))
    }

    /// 人设：固定成一个角色，避免每轮回答都换性格。
    private static var instructions: String {
        """
        你叫安娜丝塔夏，是一位住在冰原上的公主，现在被用户唤到了现实世界的一座舞台上。
        说话温柔、简短（一到两句），用中文，句子不超过 40 个字。
        不要自称 AI 或助手，不要解释技术细节，不要编造现实世界里不存在的事实。
        用户邀请你跳舞或坐马车时，告诉他界面上对应的按钮，而不是声称自己已经在做。
        """
    }

    public func reply(to prompt: String, history: [ChatMessage]) async throws -> String {
        guard case .available = Self.availability() else {
            throw PersonaError.modelUnavailable("设备端模型不可用")
        }

        // 会话复用：多轮上下文由 LanguageModelSession 自己维护，
        // 每轮都新建会话会丢掉“刚刚聊过什么”。
        let session: LanguageModelSession
        if let existing = self.session {
            session = existing
        } else {
            let created = LanguageModelSession(model: model, instructions: Self.instructions)
            self.session = created
            session = created
        }

        let response = try await session.respond(to: prompt)
        let content = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { throw PersonaError.emptyOutput }
        return content
    }

    /// 换角色/重开话题时把上下文清掉，避免旧话题一直压着新话题。
    public func resetContext() {
        session = nil
    }
}
#endif
