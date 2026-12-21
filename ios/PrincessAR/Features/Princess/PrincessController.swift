//
//  PrincessController.swift
//  PrincessAR
//
//  公主实体：装载 / 卸载 / 待机 / 行走 / 舞蹈 / 旋转 / 缩放。
//  只操作自身 transform 与 AnimationManager，不做状态决策（那是 SceneStateMachine 的事）。
//

import Foundation
import RealityKit
import simd

@MainActor
public final class PrincessController {

    public enum ModelError: Error, Equatable, CustomStringConvertible {
        case modelMissing(String)
        case notLoaded
        case animationFailed(String)

        public var description: String {
            switch self {
            case let .modelMissing(name): return "model not found in bundle: \(name)"
            case .notLoaded: return "princess model is not loaded"
            case let .animationFailed(name): return "animation failed: \(name)"
            }
        }
    }

    public private(set) var entity: Entity?
    public private(set) var modelName: String
    public private(set) var baseScale: SIMD3<Float> = .one

    private let animationManager: AnimationManager
    private let animator: RealityKitPrincessAnimator

    /// 旋转/缩放的上限，避免用户把公主转丢或缩没。
    public let minimumScaleFactor: Float = 0.5
    public let maximumScaleFactor: Float = 2.0

    public init(modelName: String,
                animationManager: AnimationManager,
                animator: RealityKitPrincessAnimator = RealityKitPrincessAnimator(),
                initialEntity: Entity? = nil) {
        self.modelName = modelName
        self.animationManager = animationManager
        self.animator = animator
        if let initialEntity {
            self.entity = initialEntity
            self.baseScale = initialEntity.transform.scale
            animator.entity = initialEntity
        }
    }

    // MARK: - 装载

    public func loadModel(bundle: Bundle = .main) async throws -> Entity {
        do {
            let loaded = try Entity.load(named: modelName, in: bundle)
            loaded.name = "princess"
            entity = loaded
            animator.entity = loaded
            baseScale = loaded.transform.scale
            return loaded
        } catch {
            throw ModelError.modelMissing(modelName)
        }
    }

    /// 后台解码版本的装载。10.7 MB / 772 关节的 USDZ 在主线程同步解码会把界面卡住几十秒
    /// （模拟器上尤其明显：点什么都"没反应"）。预览舞台走这条。
    ///
    /// 踩过的两个坑，别再来一遍：
    /// 1. `Entity.loadAsync(named:in:)` 返回的是 Combine 的 `LoadRequest`，不是 async 函数，
    ///    直接 await it 会拿到 LoadRequest 本身（编译报 `has no member 'name'`）。
    /// 2. 也不能把同步的 `Entity.load` 丢到 DispatchQueue.global：RealityKit 内部用
    ///    `dispatch_assert_queue(main)` 断言，后台线程调用直接 EXC_BREAKPOINT 崩掉
    ///    （03.19.24 PM 那份 crash log 就是这么来的）。
    /// 唯一正确的路子是让它自己的 LoadRequest 去解码，再把第一个元素取出来。
    public func loadModelAsync(bundle: Bundle = .main) async throws -> Entity {
        try await loadModelAsync(named: modelName, bundle: bundle)
    }

    /// 指定资源名的异步装载（预览舞台用低模，路径和上面完全一样，只是换了文件）。
    public func loadModelAsync(named name: String, bundle: Bundle = .main) async throws -> Entity {
        let request = Entity.loadAsync(named: name, in: bundle)
        var iterator = request.values.makeAsyncIterator()
        guard let loaded = try await iterator.next() else {
            throw ModelError.modelMissing(name)
        }
        loaded.name = "princess"
        entity = loaded
        animator.entity = loaded
        baseScale = loaded.transform.scale
        return loaded
    }

    public func unloadModel() {
        animationManager.stopAnimation()
        entity?.removeFromParent()
        entity = nil
        animator.entity = nil
    }

    /// 预装载独立的动作 USDZ（idle / walk）。返回装载失败的资源名，空表示全部就绪。
    @discardableResult
    public func preloadExternalClips() -> [String] {
        animator.preloadExternalClips(named: PrincessAssets.externalClips)
    }

    // MARK: - 动作

    @discardableResult
    public func playIdle() throws -> AnimationClip {
        guard entity != nil else { throw ModelError.notLoaded }
        return try animationManager.playAnimation("idle", force: true)
    }

    @discardableResult
    public func playWalk() throws -> AnimationClip {
        guard entity != nil else { throw ModelError.notLoaded }
        return try animationManager.playAnimation("walk", force: true)
    }

    @discardableResult
    public func playDance(_ name: String) throws -> AnimationClip {
        guard entity != nil else { throw ModelError.notLoaded }
        do {
            return try animationManager.transitionAnimation(to: name)
        } catch {
            throw ModelError.animationFailed(name)
        }
    }

    public func stopDance() {
        animationManager.stopAnimation()
    }

    // MARK: - 变换

    /// 绕自身 Y 轴旋转。传入增量弧度，内部累加，避免与手势冲突。
    public func rotate(by radians: Float) {
        guard let entity else { return }
        let delta = simd_quatf(angle: radians, axis: [0, 1, 0])
        entity.transform.rotation = simd_normalize(delta * entity.transform.rotation)
    }

    /// 等比缩放（相对初始比例夹紧）。
    public func scale(to factor: Float) {
        guard let entity else { return }
        let clamped = min(max(factor, minimumScaleFactor), maximumScaleFactor)
        entity.transform.scale = baseScale * clamped
    }

    /// 恢复初始朝向与尺寸（重置按钮）。
    public func resetTransform() {
        guard let entity else { return }
        var transform = entity.transform
        transform.rotation = simd_quatf(angle: 0, axis: [0, 1, 0])
        transform.scale = baseScale
        entity.transform = transform
    }

    public var currentScaleFactor: Float {
        guard let entity, baseScale.x != 0 else { return 1 }
        return entity.transform.scale.x / baseScale.x
    }
}
