//
//  DanceCatalog.swift
//  PrincessAR
//
//  舞蹈清单：新增一个舞蹈 = 加一条 Dance 记录 + 放入对应的 USDZ/音频资源。
//  清单自身做一致性校验（id 唯一、资源命名非空），可在模拟器测试。
//

import Foundation

public struct Dance: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    /// 动画资源名（不含扩展名，对应 iOS 包内的 USDZ 动作）
    public let motionName: String
    /// 音乐资源名（不含扩展名）；为空表示无音乐
    public let musicName: String?
    /// 一个循环时长（秒），用于音频同步
    public let duration: TimeInterval
    public let loops: Bool

    public init(id: String, title: String, motionName: String,
                musicName: String? = nil, duration: TimeInterval,
                loops: Bool = false) {
        self.id = id
        self.title = title
        self.motionName = motionName
        self.musicName = musicName
        self.duration = duration
        self.loops = loops
    }
}

public enum DanceCatalogError: Error, Equatable, CustomStringConvertible {
    case emptyCatalog
    case duplicateID(String)
    case invalidEntry(String)

    public var description: String {
        switch self {
        case .emptyCatalog: return "dance catalog is empty"
        case let .duplicateID(id): return "duplicate dance id: \(id)"
        case let .invalidEntry(id): return "invalid dance entry: \(id)"
        }
    }
}

public struct DanceCatalog {
    public private(set) var dances: [Dance]

    public init(dances: [Dance]) throws {
        guard !dances.isEmpty else { throw DanceCatalogError.emptyCatalog }
        var seen = Set<String>()
        for dance in dances {
            guard !dance.id.isEmpty, !dance.title.isEmpty,
                  !dance.motionName.isEmpty, dance.duration > 0 else {
                throw DanceCatalogError.invalidEntry(dance.id)
            }
            guard seen.insert(dance.id).inserted else {
                throw DanceCatalogError.duplicateID(dance.id)
            }
        }
        self.dances = dances
    }

    public func dance(id: String) -> Dance? {
        dances.first { $0.id == id }
    }

    /// 默认动作：进入 idle 状态时使用。
    public static let idleClipName = "idle"

    /// MVP 内置清单。`motionName` 必须能在包里找到对应资源，否则播放时会报 unknownClip。
    public static func bundled() throws -> DanceCatalog {
        try DanceCatalog(dances: [
            Dance(id: "helltaker_like_1",
                  title: "Helltaker 风格舞蹈 · 慢版",
                  motionName: "Helltaker_like_dance_1min_1",
                  musicName: nil,
                  duration: 60.0,
                  loops: false),
            Dance(id: "helltaker_like_2",
                  title: "Helltaker 风格舞蹈 · 变奏",
                  motionName: "Helltaker_like_dance_1min_2",
                  musicName: nil,
                  duration: 60.0,
                  loops: false),
        ])
    }
}
