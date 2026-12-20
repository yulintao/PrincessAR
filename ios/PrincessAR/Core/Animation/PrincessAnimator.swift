//
//  PrincessAnimator.swift
//  PrincessAR
//
//  把 AnimationManager 的抽象播放请求翻译成 RealityKit 的实际播放。
//  单独拆出来，让 AnimationManager 保持可测试（不需要真机/真实模型）。
//
//  播放令牌（AnimationClip.assetName）有两种写法的原因：
//    * `idle` / `Helltaker_like_dance_1min_1` 这类名字 = 动画烘焙在模型 USDZ 内，
//      靠名字在 availableAnimations 里找。
//    * `file:PrincessAnastasiaIdle` = 独立的动作 USDZ。Blender 的 USD 导出器
//      一个物体只写一条动画，而 RealityKit 给动画起的是通用名
//      （实测 "global scene animation"/"default subtree animation"），
//      所以多段动作没法靠名字在同一文件里挑。分开装是正确的做法（对应
//      PROJECT_SPEC §4.2「模型与动画资源分离」）。动作文件与模型的关节路径
//      逐个一致（validate_usd.py --joints-from 校验过），RealityKit 才能按名字绑定。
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
    public let bundle: Bundle

    /// 独立动作 USDZ 的解析结果缓存：这些文件一旦装载就不再变化，
    /// 反复 Entity.load 会在每次切动作时卡一帧。
    private var externalClips: [String: AnimationResource] = [:]

    public init(entity: Entity? = nil, bundle: Bundle = .main) {
        self.entity = entity
        self.bundle = bundle
    }

    /// `file:` 前缀表示"这条动作在单独的 USDZ 里"。
    public static let externalPrefix = "file:"

    static func externalResourceName(from token: String) -> String? {
        guard token.hasPrefix(externalPrefix) else { return nil }
        let name = String(token.dropFirst(externalPrefix.count))
        return name.isEmpty ? nil : name
    }

    public func availableAssetNames() -> [String] {
        entity?.availableAnimations.compactMap(\.name) ?? []
    }

    public func play(assetName: String, loops: Bool) -> Bool {
        guard let entity else { return false }
        // 空 assetName = "回到静止姿态"，不是失败。
        if assetName.isEmpty {
            entity.stopAllAnimations()
            return true
        }
        let resource: AnimationResource?
        if let external = Self.externalResourceName(from: assetName) {
            resource = externalAnimation(named: external)
        } else {
            resource = Self.findAnimation(named: assetName, on: entity)
        }
        guard let resource else { return false }
        entity.playAnimation(resource, transitionDuration: 0.2, startsPaused: false)
        return true
    }

    public func stop(assetName: String) {
        entity?.stopAllAnimations()
    }

    /// 装载一条独立动作 USDZ，取它唯一的那条动画。
    public func externalAnimation(named resourceName: String) -> AnimationResource? {
        if let cached = externalClips[resourceName] { return cached }
        guard let clipEntity = try? Entity.load(named: resourceName, in: bundle) else { return nil }
        guard let animation = clipEntity.availableAnimations.first else { return nil }
        externalClips[resourceName] = animation
        return animation
    }

    /// 预装载所有独立动作，避免第一次切 idle 时在 AR 画面里掉帧。
    @discardableResult
    public func preloadExternalClips(named names: [String]) -> [String] {
        var missing: [String] = []
        for name in names where externalAnimation(named: name) == nil {
            missing.append(name)
        }
        return missing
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
