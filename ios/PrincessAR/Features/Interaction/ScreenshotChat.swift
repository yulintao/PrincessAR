//
//  ScreenshotChat.swift
//  PrincessAR
//
//  仿 Vidu 3 的「截图 + 提问」对话：把当前 AR/预览画面截下来当对话的第一条输入，
//  再追加文字问题，走多模态对话。这里只做模型、裁剪、提示词与落盘，不绑定具体服务商。
//

import Foundation
import UIKit
import RealityKit

/// 一条对话。
struct ScreenshotChatTurn: Identifiable, Equatable {
    enum Role: String, Equatable {
        case user
        case assistant
    }

    var id: UUID
    var role: Role
    var text: String
    /// 该轮附带的截图文件名（仅用户轮可能带）。
    var imageName: String?
    var createdAt: Date

    init(id: UUID = UUID(), role: Role, text: String, imageName: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.imageName = imageName
        self.createdAt = createdAt
    }
}

/// 对话历史（有上限，避免长会话吃内存）。
struct ScreenshotChatHistory {
    static let maxTurns = 24

    private(set) var turns: [ScreenshotChatTurn] = []

    mutating func append(_ turn: ScreenshotChatTurn) {
        turns.append(turn)
        if turns.count > Self.maxTurns {
            turns.removeFirst(turns.count - Self.maxTurns)
        }
    }

    mutating func clear() {
        turns.removeAll()
    }

    var isEmpty: Bool { turns.isEmpty }

    /// 最近几轮，喂给模型时用。
    func recent(_ count: Int = 6) -> [ScreenshotChatTurn] {
        Array(turns.suffix(count))
    }
}

/// 提示词构造：Vidu 3 的做法是「先让模型把图看明白，再回答问题」。
enum ScreenshotChatPrompt {
    static func system() -> String {
        """
        你是 PrincessAR 里的公主同伴。用户会给你一张当前 AR 舞台的截图。
        回答时先用一句话说清你在画面里看到的（谁、什么姿态、什么服饰、马车和马在什么位置），
        再针对用户的问题作答；看不到的部分直接说看不到，不要编造。
        语气亲切、简洁，不超过 4 句。
        """
    }

    static func user(question: String, costume: String?, stage: String?) -> String {
        var parts: [String] = ["这是我刚截的画面。"]
        if let costume, !costume.isEmpty { parts.append("当前服饰：\(costume)。") }
        if let stage, !stage.isEmpty { parts.append("当前场景：\(stage)。") }
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append(trimmed.isEmpty ? "帮我看看现在的样子怎么样？" : trimmed)
        return parts.joined()
    }
}

/// 截图 → PNG 数据（缩放后再编码，控制上传体积与内存）。
@MainActor
enum StageSnapshot {

    static func image(from arView: ARView) async -> UIImage? {
        await withCheckedContinuation { continuation in
            arView.snapshot(saveToHDR: false) { image in
                continuation.resume(returning: image)
            }
        }
    }

    static func pngData(from image: UIImage, maxWidth: CGFloat = 720) -> Data? {
        let width = image.size.width
        let scale = width > maxWidth ? maxWidth / width : 1
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.pngData()
    }

    static func pngData(from arView: ARView, maxWidth: CGFloat = 720) async -> Data? {
        guard let image = await image(from: arView) else { return nil }
        return pngData(from: image, maxWidth: maxWidth)
    }
}

/// 截图文件存储（对话历史里只存文件名，图放沙盒）。
struct ScreenshotStore {
    var directory: URL
    private let fileManager: FileManager

    init(directory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let directory {
            self.directory = directory
        } else {
            let base = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.directory = base.appendingPathComponent("PrincessAR/Shots", isDirectory: true)
        }
    }

    @discardableResult
    func save(_ data: Data, name: String = "shot-\(Int(Date().timeIntervalSince1970)).png") -> String? {
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    func load(_ name: String) -> Data? {
        try? Data(contentsOf: directory.appendingPathComponent(name))
    }

    func clear() {
        try? fileManager.removeItem(at: directory)
    }
}
