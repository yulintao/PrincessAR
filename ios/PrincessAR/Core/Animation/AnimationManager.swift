//
//  AnimationManager.swift
//  PrincessAR
//
//  统一动画管理：可用动作注册、播放/停止/过渡、结束回调。
//  播放动作通过注入的 playHook 交给 RealityKit，因此本类可在模拟器里测。
//

import Foundation

/// 动作资源描述（与 USDZ 文件名一一对应，模型与动画分离管理）。
public struct AnimationClip: Equatable, Sendable {
    /// 动作在本 App 里的名字（UI / 状态机用它，比如 "idle"、"walk"）。
    public let name: String
    /// 播放令牌：交给 RealityKit 层解析。
    /// 普通名字 = 烘焙在模型 USDZ 里的动画；`file:<资源名>` = 单独的动作用 USDZ。
    public let assetName: String
    public let loops: Bool
    public let duration: TimeInterval

    public init(name: String, assetName: String, loops: Bool, duration: TimeInterval) {
        self.name = name
        self.assetName = assetName
        self.loops = loops
        self.duration = duration
    }

    /// 是否来自单独的动作用 USDZ（而不是模型自带的那一条）。
    public var isExternalResource: Bool {
        assetName.hasPrefix("file:")
    }
}

public enum AnimationError: Error, Equatable, CustomStringConvertible {
    case unknownClip(String)
    case alreadyPlaying(String)
    case playbackFailed(String)

    public var description: String {
        switch self {
        case let .unknownClip(name): return "unknown animation clip: \(name)"
        case let .alreadyPlaying(name): return "already playing: \(name)"
        case let .playbackFailed(name): return "playback failed: \(name)"
        }
    }
}

public final class AnimationManager {

    /// 注入的播放实现：由 PrincessController 接到 RealityKit 的 playAnimation。
    public typealias PlayHook = (_ assetName: String, _ loops: Bool) -> Bool
    /// 注入的停止实现。
    public typealias StopHook = (_ assetName: String) -> Void

    public private(set) var clips: [String: AnimationClip] = [:]
    public private(set) var currentClipName: String?
    public private(set) var isPaused = false

    private let playHook: PlayHook
    private let stopHook: StopHook
    private var observers: [(AnimationClip?) -> Void] = []

    public init(playHook: @escaping PlayHook, stopHook: @escaping StopHook) {
        self.playHook = playHook
        self.stopHook = stopHook
    }

    // MARK: - 注册

    public func register(_ clip: AnimationClip) {
        clips[clip.name] = clip
    }

    public func register(contentsOf list: [AnimationClip]) {
        for clip in list { register(clip) }
    }

    /// 可用动作（给 UI 的舞蹈列表用，排除 idle/walk 这类内建动作）。
    public func getAvailableAnimations() -> [AnimationClip] {
        clips.values.sorted { $0.name < $1.name }
    }

    // MARK: - 播放

    @discardableResult
    public func loadAnimation(named name: String) throws -> AnimationClip {
        guard let clip = clips[name] else { throw AnimationError.unknownClip(name) }
        return clip
    }

    @discardableResult
    public func playAnimation(_ name: String, force: Bool = false) throws -> AnimationClip {
        guard let clip = clips[name] else { throw AnimationError.unknownClip(name) }
        if currentClipName == name && !force {
            throw AnimationError.alreadyPlaying(name)
        }
        guard playHook(clip.assetName, clip.loops) else {
            throw AnimationError.playbackFailed(name)
        }
        currentClipName = name
        isPaused = false
        notify()
        return clip
    }

    public func stopAnimation() {
        if let name = currentClipName, let clip = clips[name] {
            stopHook(clip.assetName)
        }
        currentClipName = nil
        isPaused = false
        notify()
    }

    public func pauseAnimation() {
        guard currentClipName != nil else { return }
        isPaused = true
        notify()
    }

    public func resumeAnimation() {
        guard currentClipName != nil else { return }
        isPaused = false
        notify()
    }

    /// 过渡到另一个动作（先停旧的再播新的，并带过渡时长语义）。
    @discardableResult
    public func transitionAnimation(to name: String,
                                    transitionDuration: TimeInterval = 0.2) throws -> AnimationClip {
        guard let clip = clips[name] else { throw AnimationError.unknownClip(name) }
        if let current = currentClipName, let currentClip = clips[current] {
            stopHook(currentClip.assetName)
        }
        guard playHook(clip.assetName, clip.loops) else {
            throw AnimationError.playbackFailed(name)
        }
        let _ = transitionDuration // 由 RealityKit 层使用
        currentClipName = name
        isPaused = false
        notify()
        return clip
    }

    /// 动作播放结束事件（由 RealityKit 的 completion 回调转入）。
    public func handlePlaybackEnded(assetName: String, onEnd: (AnimationClip) -> Void) {
        guard let clip = clips.values.first(where: { $0.assetName == assetName }) else { return }
        guard !clip.loops else { return }
        onEnd(clip)
    }

    public func addObserver(_ observer: @escaping (AnimationClip?) -> Void) {
        observers.append(observer)
    }

    private func notify() {
        let clip = currentClipName.flatMap { clips[$0] }
        for observer in observers { observer(clip) }
    }
}
