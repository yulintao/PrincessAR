//
//  PrincessAnimator.swift
//  PrincessAR
//
//  把 AnimationManager 的抽象播放请求翻译成 RealityKit 的实际播放。
//  单独拆出来，让 AnimationManager 保持可测试（不需要真机/真实模型）。
//

import Foundation
import RealityKit

public protocol PrincessAnimating: AnyObject {
    func play(assetName: String, loops: Bool) -> Bool
    func stop(assetName: String)
    func availableAssetNames() -> [String]
}

public final class RealityKitPrincessAnimator: PrincessAnimating {

    public weak var entity: Entity?

    public init(entity: Entity? = nil) {
        self.entity = entity
    }

    public func availableAssetNames() -> [String] {
        entity?.availableAnimations.compactMap(\.name) ?? []
    }

    public func play(assetName: String, loops: Bool) -> Bool {
        guard let entity else { return false }
        // 空 assetName = "回到静止姿态"，不是失败：真人公主模型里只有舞蹈动画，
        // idle 就是停止播放后的 rest pose。
        if assetName.isEmpty {
            entity.stopAllAnimations()
            return true
        }
        guard let resource = Self.findAnimation(named: assetName, on: entity) else { return false }
        entity.playAnimation(resource, transitionDuration: 0.2, startsPaused: false)
        return true
    }

    public func stop(assetName: String) {
        entity?.stopAllAnimations()
    }

    /// RealityKit 里动画名通常是 "clipName" 或 "armature/clipName"，这里做包含匹配。
    static func findAnimation(named name: String, on entity: Entity) -> AnimationResource? {
        entity.availableAnimations.first { resource in
            // AnimationResource.name 在 iOS 17 SDK 里是 String?，必须先解包。
            guard let resourceName = resource.name else { return false }
            return resourceName == name
                || resourceName.hasSuffix("/\(name)")
                || resourceName.contains(name)
        }
    }
}
