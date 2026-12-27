//
//  SpatialMapCapture.swift
//  PrincessAR
//
//  ARKit 侧的「空间地图」能力：把当前会话的世界地图存档，下次在同一空间里恢复锚点；
//  同时按设备能力打开 LiDAR 场景网格，做网格级 3D 摆放与遮挡。
//  参考 PICO 空间地图的做法：网格 + 世界地图 + 持久锚点，缺一不可。
//

import Foundation
import ARKit

@available(iOS 13.0, *)
enum SpatialMapCapture {

    enum CaptureError: Error {
        case notReady
        case archiveFailed
    }

    /// 抓取当前会话的世界地图并序列化为可落盘的 Data。
    static func capture(from session: ARSession) async throws -> Data {
        let map: ARWorldMap = try await withCheckedThrowingContinuation { continuation in
            session.getCurrentWorldMap { worldMap, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let worldMap {
                    continuation.resume(returning: worldMap)
                } else {
                    continuation.resume(throwing: CaptureError.notReady)
                }
            }
        }
        do {
            return try NSKeyedArchiver.archivedData(withRootObject: map, requiringSecureCoding: true)
        } catch {
            throw CaptureError.archiveFailed
        }
    }

    /// 从存档恢复世界地图。
    static func restore(from data: Data) throws -> ARWorldMap {
        let object = try NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: data)
        guard let map = object else { throw CaptureError.notReady }
        return map
    }

    /// 设备是否支持 LiDAR 场景网格（网格 3D 摆放 + 实体遮挡的前提）。
    static var supportsSceneMesh: Bool {
        ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
    }

    /// 按能力给配置开网格重建；老设备（无 LiDAR）保持平面检测，不降级功能。
    static func applyBestSceneUnderstanding(to configuration: ARWorldTrackingConfiguration) {
        configuration.planeDetection = [.horizontal, .vertical]
        if supportsSceneMesh {
            configuration.sceneReconstruction = .meshWithClassification
            configuration.environmentTexturing = .automatic
        }
    }
}
