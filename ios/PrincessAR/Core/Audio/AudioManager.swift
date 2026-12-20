//
//  AudioManager.swift
//  PrincessAR
//
//  音乐与舞蹈同步播放。真实播放走 AVAudioPlayer，测试用 AudioPlaying 协议替身。
//

import AVFoundation
import Foundation

/// 可被替换的音频后端（测试注入 spy，AVAudioPlayer 只在生产实现里出现）。
public protocol AudioPlaying: AnyObject {
    func load(url: URL) throws
    func play() -> Bool
    func pause()
    func stop()
    func setVolume(_ volume: Float)
    var currentTime: TimeInterval { get set }
    var isPlaying: Bool { get }
    var duration: TimeInterval { get }
}

public final class AudioManager {

    public enum AudioError: Error, Equatable, CustomStringConvertible {
        case missingFile(String)
        case playFailed(String)
        case backendUnavailable
        case resumeBeforePlay

        public var description: String {
            switch self {
            case let .missingFile(name): return "audio file missing: \(name)"
            case let .playFailed(name): return "could not play: \(name)"
            case .backendUnavailable: return "audio backend unavailable"
            case .resumeBeforePlay: return "resume called before play"
            }
        }
    }

    private let makeBackend: () -> AudioPlaying?
    private var backend: AudioPlaying?
    private let bundle: Bundle
    /// 测试里关掉兑现计时器：直接调 `advanceFade(by:)` 推虚拟时间，
    /// 不依赖 RunLoop 真的转起来（CI 上跑 XCTest 时它不会转）。
    private let drivesFadesWithTimer: Bool
    public private(set) var currentTrack: String?

    /// 淡变状态。`pendingStop` 为真表示"淡到 0 就把后台停掉"。
    private struct Fade {
        var from: Float
        var to: Float
        var duration: TimeInterval
        var elapsed: TimeInterval
        var pendingStop: Bool
    }
    private var fade: Fade?
    private var fadeTimer: Timer?
    /// 后端当前的音量。后端接口只有 `setVolume`，读不回来，所以自己记。
    public private(set) var currentVolume: Float = 0

    public init(bundle: Bundle = .main,
                drivesFadesWithTimer: Bool = true,
                makeBackend: @escaping () -> AudioPlaying? = {
        return nil
    }) {
        self.bundle = bundle
        self.drivesFadesWithTimer = drivesFadesWithTimer
        self.makeBackend = makeBackend
    }

    /// 生产环境的构造器：每次换曲都新建一个后端实例。
    public static func live(bundle: Bundle = .main) -> AudioManager {
        AudioManager(bundle: bundle) { AVPlayerAdapter() }
    }

    /// 按名字找包内音频。同时试几种扩展名：本项目的音乐是程序合成的 `.wav`，
    /// 而外部素材常见 `.m4a`，写死一种会让"清单有名字、包里放不进去"变成运行时失败。
    public func playMusic(named name: String,
                          volume: Float? = nil,
                          fileExtensions: [String] = ["m4a", "wav", "mp3", "caf"]) throws {
        var resolved: URL?
        for ext in fileExtensions {
            if let url = bundle.url(forResource: name, withExtension: ext) {
                resolved = url
                break
            }
        }
        guard let url = resolved else {
            throw AudioError.missingFile(name)
        }
        try playMusic(url: url, volume: volume ?? storedVolume)
        currentTrack = name
    }

    /// 直接以 URL 播放（测试与外部资源用）。
    /// `fadeIn` 大于 0 时从静音起播再淡上去：AR 里突然蹦出满音量伴奏很吓人。
    public func playMusic(url: URL, volume: Float = 1.0,
                          fadeIn: TimeInterval = AudioFade.duration) throws {
        guard let backend = makeBackend() else { throw AudioError.backendUnavailable }
        backend.stop()
        try backend.load(url: url)
        cancelFade()
        let target = min(max(volume, 0), 1)
        backend.setVolume(fadeIn > 0 ? 0 : target)
        currentVolume = fadeIn > 0 ? 0 : target
        storedVolume = target
        guard backend.play() else { throw AudioError.playFailed(url.lastPathComponent) }
        self.backend = backend
        currentTrack = url.lastPathComponent
        if fadeIn > 0 {
            fadeVolume(to: target, duration: fadeIn)
        }
    }

    public func pauseMusic() {
        backend?.pause()
    }

    public func resumeMusic() throws {
        guard let backend else { throw AudioError.resumeBeforePlay }
        _ = backend.play()
    }

    public func stopMusic() {
        cancelFade()
        backend?.stop()
        currentVolume = 0
        currentTrack = nil
    }

    /// 运行中调音量（UI 滑杆）。
    /// 没在播的时候也要记住这个值，否则下一次 `playMusic` 会用默认 1.0 覆盖掉用户的选择。
    /// 滑杆是"直接改"，不带淡变——拖动时每帧都在改，再叠一层淡变反而迟钝。
    public func setVolume(_ volume: Float) {
        cancelFade()
        let clamped = min(max(volume, 0), 1)
        storedVolume = clamped
        currentVolume = clamped
        backend?.setVolume(clamped)
    }

    // MARK: - 淡入淡出（§4.6）

    public var isFading: Bool { fade != nil }

    /// 从当前音量平滑过渡到 `target`。
    public func fadeVolume(to target: Float, duration: TimeInterval = AudioFade.duration) {
        let end = min(max(target, 0), 1)
        guard duration > 0, backend != nil else {
            setVolume(end)
            return
        }
        fade = Fade(from: currentVolume, to: end, duration: duration,
                    elapsed: 0, pendingStop: false)
        scheduleFadeTimer()
    }

    /// 淡出到 0 再停掉。用于"关掉音乐"这类操作：直接 stop 会"啪"一声断掉。
    public func fadeOutAndStop(duration: TimeInterval = AudioFade.duration) {
        guard backend != nil else {
            stopMusic()
            return
        }
        guard duration > 0 else { stopMusic(); return }
        fade = Fade(from: currentVolume, to: 0, duration: duration,
                    elapsed: 0, pendingStop: true)
        scheduleFadeTimer()
    }

    /// 推一帧淡变（内部 API，测试直接调它推进虚拟时间）。
    func advanceFade(by delta: TimeInterval) {
        guard var state = fade else { return }
        state.elapsed += max(delta, 0)
        let progress = Float(min(state.elapsed / state.duration, 1))
        let volume = AudioFade.volume(from: state.from, to: state.to, progress: progress)
        backend?.setVolume(volume)
        currentVolume = volume
        if progress >= 1 {
            fade = nil
            stopFadeTimer()
            if state.pendingStop {
                backend?.stop()
                currentVolume = 0
                currentTrack = nil
            } else {
                storedVolume = state.to
            }
            return
        }
        fade = state
    }

    private func scheduleFadeTimer() {
        guard drivesFadesWithTimer else { return }
        stopFadeTimer()
        let step: TimeInterval = 1.0 / 30
        fadeTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            self?.advanceFade(by: step)
        }
    }

    private func stopFadeTimer() {
        fadeTimer?.invalidate()
        fadeTimer = nil
    }

    private func cancelFade() {
        fade = nil
        stopFadeTimer()
    }

    public private(set) var storedVolume: Float = 1.0

    /// 把音乐时间轴对齐到动画进度（0...1），用于舞蹈循环对拍。
    public func synchronizeAudio(progress: Double, duration: TimeInterval) {
        guard let backend, duration > 0 else { return }
        let target = min(max(progress, 0), 1) * duration
        if abs(backend.currentTime - target) > 0.1 {
            backend.currentTime = target
        }
    }

    public var isPlaying: Bool { backend?.isPlaying ?? false }
}

/// 生产后端：包一层 AVAudioPlayer。
final class AVPlayerAdapter: NSObject, AudioPlaying {
    private var player: AVAudioPlayer?

    func load(url: URL) throws {
        player = try AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay()
    }

    func play() -> Bool {
        player?.play() ?? false
    }

    func pause() { player?.pause() }
    func stop() { player?.stop(); player = nil }
    func setVolume(_ volume: Float) { player?.volume = volume }

    var currentTime: TimeInterval {
        get { player?.currentTime ?? 0 }
        set { player?.currentTime = newValue }
    }

    var isPlaying: Bool { player?.isPlaying ?? false }
    var duration: TimeInterval { player?.duration ?? 0 }
}
