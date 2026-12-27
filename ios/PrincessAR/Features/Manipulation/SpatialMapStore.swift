//
//  SpatialMapStore.swift
//  PrincessAR
//
//  参照 PICO 的「空间地图」能力：把一次 AR 会话的空间锚点固化成可复用的存档，
//  下次进入同一空间时可以恢复公主、马匹与马车的位置，不必重新摆放。
//  这一层只负责落盘 / 读取 / 版本校验，不依赖 ARKit，便于在单测里跑真文件 IO。
//

import Foundation

/// 一份空间地图的元信息。
struct SpatialMapMetadata: Codable, Equatable {
    /// 存档格式版本，读取时低于当前版本则丢弃重建。
    var version: Int
    /// 生成时间（Unix 秒）。
    var createdAt: TimeInterval
    /// 场景里已识别的锚点数量（公主 / 马 / 车 / 地面）。
    var anchorCount: Int
    /// 场景包围盒的对角线长度，用来判断“还是不是同一个房间”。
    var footprint: Float
    /// 公主在这一空间里的位姿。
    var princessPosition: [Float]
    var princessYaw: Float
    var princessScale: Float
}

/// 空间地图读写器。
struct SpatialMapStore {
    static let currentVersion = 1
    static let fileName = "princessar.spatialmap"

    var directory: URL
    private let fileManager: FileManager

    init(directory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let directory {
            self.directory = directory
        } else {
            let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.directory = base.appendingPathComponent("PrincessAR", isDirectory: true)
        }
    }

    var fileURL: URL {
        directory.appendingPathComponent(Self.fileName, isDirectory: false)
    }

    var hasSavedMap: Bool {
        fileManager.fileExists(atPath: fileURL.path)
    }

    /// 写入地图负载与元信息。返回是否成功。
    @discardableResult
    func save(payload: Data, metadata: SpatialMapMetadata) -> Bool {
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try payload.write(to: fileURL, options: .atomic)
            let metaURL = fileURL.appendingPathExtension("meta.json")
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(metadata).write(to: metaURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// 读取地图负载；版本不匹配或文件缺失时返回 nil。
    func load() -> (payload: Data, metadata: SpatialMapMetadata)? {
        guard let payload = try? Data(contentsOf: fileURL),
              let metaData = try? Data(contentsOf: fileURL.appendingPathExtension("meta.json")),
              let metadata = try? JSONDecoder().decode(SpatialMapMetadata.self, from: metaData),
              metadata.version == Self.currentVersion,
              !payload.isEmpty else {
            return nil
        }
        return (payload, metadata)
    }

    func clear() {
        try? fileManager.removeItem(at: fileURL)
        try? fileManager.removeItem(at: fileURL.appendingPathExtension("meta.json"))
    }

    /// 生成元信息的便捷入口。
    static func metadata(anchorCount: Int,
                         footprint: Float,
                         state: ManipulationState,
                         now: TimeInterval = Date().timeIntervalSince1970) -> SpatialMapMetadata {
        SpatialMapMetadata(
            version: currentVersion,
            createdAt: now,
            anchorCount: anchorCount,
            footprint: footprint,
            princessPosition: [state.position.x, state.position.y, state.position.z],
            princessYaw: state.yaw,
            princessScale: state.scale
        )
    }
}
