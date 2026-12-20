//
//  AudioManagerTests.swift
//  PrincessAR-Tests
//
//  音乐控制与动画同步。用 AudioPlaying 替身避免在 CI 上真的出声。
//

import XCTest
@testable import PrincessAR

final class AudioManagerTests: XCTestCase {

    final class StubBackend: AudioPlaying {
        var loadedURL: URL?
        var playCount = 0
        var pauseCount = 0
        var stopCount = 0
        var volume: Float = 0
        var currentTime: TimeInterval = 0
        var isPlaying = false
        var duration: TimeInterval = 60
        var loadError: Error?

        func load(url: URL) throws {
            if let loadError { throw loadError }
            loadedURL = url
        }

        func play() -> Bool {
            playCount += 1
            isPlaying = true
            return true
        }

        func pause() {
            pauseCount += 1
            isPlaying = false
        }

        func stop() {
            stopCount += 1
            isPlaying = false
        }

        func setVolume(_ volume: Float) { self.volume = volume }
    }

    private func temporaryAudioFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")
        try Data("silence".utf8).write(to: url)
        return url
    }

    func testPlayWiresBackendAndTrack() throws {
        let backend = StubBackend()
        let manager = AudioManager(bundle: .main) { backend }
        let url = try temporaryAudioFile()
        try manager.playMusic(url: url, volume: 0.5)
        XCTAssertEqual(backend.loadedURL, url)
        XCTAssertEqual(backend.volume, 0.5)
        XCTAssertEqual(backend.playCount, 1)
        XCTAssertTrue(manager.isPlaying)
        XCTAssertEqual(manager.currentTrack, url.lastPathComponent)
    }

    func testPauseResumeStop() throws {
        let backend = StubBackend()
        let manager = AudioManager(bundle: .main) { backend }
        try manager.playMusic(url: try temporaryAudioFile())
        // playMusic 会先 stop() 掉上一首（同一个 backend 实例可能正在播别的曲子）。
        XCTAssertEqual(backend.stopCount, 1, "playMusic 应先停掉上一次播放")
        manager.pauseMusic()
        XCTAssertEqual(backend.pauseCount, 1)
        try manager.resumeMusic()
        XCTAssertEqual(backend.playCount, 2)
        manager.stopMusic()
        XCTAssertEqual(backend.stopCount, 2)
        XCTAssertNil(manager.currentTrack)
        XCTAssertFalse(manager.isPlaying)
    }

    func testResumeBeforePlayThrows() {
        let manager = AudioManager(bundle: .main) { StubBackend() }
        XCTAssertThrowsError(try manager.resumeMusic()) { error in
            XCTAssertEqual(error as? AudioManager.AudioError, .resumeBeforePlay)
        }
    }

    func testMissingBackendThrows() throws {
        let manager = AudioManager(bundle: .main) { nil }
        XCTAssertThrowsError(try manager.playMusic(url: try temporaryAudioFile())) { error in
            XCTAssertEqual(error as? AudioManager.AudioError, .backendUnavailable)
        }
    }

    func testMissingNamedFileThrows() {
        let manager = AudioManager(bundle: .main) { StubBackend() }
        XCTAssertThrowsError(try manager.playMusic(named: "no_such_music")) { error in
            XCTAssertEqual(error as? AudioManager.AudioError, .missingFile("no_such_music"))
        }
    }

    func testSynchronizeAudioSnapsWhenDrifting() throws {
        let backend = StubBackend()
        let manager = AudioManager(bundle: .main) { backend }
        try manager.playMusic(url: try temporaryAudioFile())
        backend.currentTime = 0
        manager.synchronizeAudio(progress: 0.5, duration: 60)
        XCTAssertEqual(backend.currentTime, 30, accuracy: 0.001)
        // 偏差在 0.1 秒内不修正
        backend.currentTime = 30.05
        manager.synchronizeAudio(progress: 0.5, duration: 60)
        XCTAssertEqual(backend.currentTime, 30.05, accuracy: 0.001)
        // 进度越界会被夹紧
        manager.synchronizeAudio(progress: 2.0, duration: 60)
        XCTAssertEqual(backend.currentTime, 60, accuracy: 0.001)
        manager.synchronizeAudio(progress: -1.0, duration: 60)
        XCTAssertEqual(backend.currentTime, 0, accuracy: 0.001)
    }
}
