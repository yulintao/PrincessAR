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
    public private(set) var currentTrack: String?

    public init(bundle: Bundle = .main, makeBackend: @escaping () -> AudioPlaying? = {
        return nil
    }) {
        self.bundle = bundle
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
    public func playMusic(url: URL, volume: Float = 1.0) throws {
        guard let backend = makeBackend() else { throw AudioError.backendUnavailable }
        backend.stop()
        try backend.load(url: url)
        backend.setVolume(volume)
        storedVolume = volume
        guard backend.play() else { throw AudioError.playFailed(url.lastPathComponent) }
        self.backend = backend
        currentTrack = url.lastPathComponent
    }

    public func pauseMusic() {
        backend?.pause()
    }

    public func resumeMusic() throws {
        guard let backend else { throw AudioError.resumeBeforePlay }
        _ = backend.play()
    }

    public func stopMusic() {
        backend?.stop()
        currentTrack = nil
    }

    /// 运行中调音量（UI 滑杆）。
    /// 没在播的时候也要记住这个值，否则下一次 `playMusic` 会用默认 1.0 覆盖掉用户的选择。
    public func setVolume(_ volume: Float) {
        storedVolume = min(max(volume, 0), 1)
        backend?.setVolume(storedVolume)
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
