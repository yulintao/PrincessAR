//
//  AnimationManagerTests.swift
//  PrincessAR-Tests
//
//  统一动画管理的行为契约：注册、播放、互斥、停止、过渡。
//

import XCTest
@testable import PrincessAR

final class AnimationManagerTests: XCTestCase {

    private final class Recorder {
        var plays: [(String, Bool)] = []
        var stops: [String] = []
        var playResult = true
    }

    private func makeManager(_ recorder: Recorder) -> AnimationManager {
        AnimationManager(
            playHook: { name, loops in
                recorder.plays.append((name, loops))
                return recorder.playResult
            },
            stopHook: { name in recorder.stops.append(name) }
        )
    }

    func testRegisterAndList() throws {
        let recorder = Recorder()
        let manager = makeManager(recorder)
        manager.register(AnimationClip(name: "idle", assetName: "idle", loops: true, duration: 2))
        manager.register(AnimationClip(name: "dance", assetName: "dance_asset", loops: false, duration: 60))
        let names = manager.getAvailableAnimations().map(\.name)
        XCTAssertEqual(names, ["dance", "idle"])
    }

    func testPlayUnknownClipThrows() {
        let manager = makeManager(Recorder())
        XCTAssertThrowsError(try manager.playAnimation("nope")) { error in
            XCTAssertEqual(error as? AnimationError, .unknownClip("nope"))
        }
    }

    func testPlaySetsCurrentAndRecordsHook() throws {
        let recorder = Recorder()
        let manager = makeManager(recorder)
        manager.register(AnimationClip(name: "dance", assetName: "dance_asset", loops: false, duration: 60))
        let clip = try manager.playAnimation("dance")
        XCTAssertEqual(clip.assetName, "dance_asset")
        XCTAssertEqual(manager.currentClipName, "dance")
        XCTAssertEqual(recorder.plays.count, 1)
        XCTAssertEqual(recorder.plays.first?.0, "dance_asset")
        XCTAssertEqual(recorder.plays.first?.1, false)
    }

    func testPlayingSameClipTwiceThrowsUnlessForced() throws {
        let manager = makeManager(Recorder())
        manager.register(AnimationClip(name: "idle", assetName: "idle", loops: true, duration: 2))
        _ = try manager.playAnimation("idle")
        XCTAssertThrowsError(try manager.playAnimation("idle")) { error in
            XCTAssertEqual(error as? AnimationError, .alreadyPlaying("idle"))
        }
        XCTAssertNoThrow(try manager.playAnimation("idle", force: true))
    }

    func testPlaybackFailureSurfaces() {
        let recorder = Recorder()
        recorder.playResult = false
        let manager = makeManager(recorder)
        manager.register(AnimationClip(name: "dance", assetName: "dance_asset", loops: false, duration: 60))
        XCTAssertThrowsError(try manager.playAnimation("dance")) { error in
            XCTAssertEqual(error as? AnimationError, .playbackFailed("dance"))
        }
        XCTAssertNil(manager.currentClipName)
    }

    func testStopClearsStateAndCallsHook() throws {
        let recorder = Recorder()
        let manager = makeManager(recorder)
        manager.register(AnimationClip(name: "dance", assetName: "dance_asset", loops: false, duration: 60))
        _ = try manager.playAnimation("dance")
        manager.stopAnimation()
        XCTAssertNil(manager.currentClipName)
        XCTAssertEqual(recorder.stops, ["dance_asset"])
    }

    func testPauseResumeOnlyWhenPlaying() throws {
        let manager = makeManager(Recorder())
        manager.register(AnimationClip(name: "idle", assetName: "idle", loops: true, duration: 2))
        manager.pauseAnimation()
        XCTAssertFalse(manager.isPaused)

        _ = try manager.playAnimation("idle")
        manager.pauseAnimation()
        XCTAssertTrue(manager.isPaused)
        manager.resumeAnimation()
        XCTAssertFalse(manager.isPaused)
    }

    func testTransitionStopsPreviousThenPlays() throws {
        let recorder = Recorder()
        let manager = makeManager(recorder)
        manager.register(AnimationClip(name: "idle", assetName: "idle", loops: true, duration: 2))
        manager.register(AnimationClip(name: "dance", assetName: "dance_asset", loops: false, duration: 60))
        _ = try manager.playAnimation("idle")
        let clip = try manager.transitionAnimation(to: "dance", transitionDuration: 0.3)
        XCTAssertEqual(clip.name, "dance")
        XCTAssertEqual(recorder.stops, ["idle"])
        XCTAssertEqual(manager.currentClipName, "dance")
    }

    func testObserverSeesClipChanges() throws {
        let manager = makeManager(Recorder())
        manager.register(AnimationClip(name: "idle", assetName: "idle", loops: true, duration: 2))
        var observed: [String?] = []
        manager.addObserver { clip in observed.append(clip?.name) }
        _ = try manager.playAnimation("idle")
        manager.stopAnimation()
        XCTAssertEqual(observed, ["idle", nil])
    }

    func testPlaybackEndedOnlyForNonLoopingClips() {
        let manager = makeManager(Recorder())
        manager.register(AnimationClip(name: "dance", assetName: "dance_asset", loops: false, duration: 60))
        manager.register(AnimationClip(name: "idle", assetName: "idle", loops: true, duration: 2))
        var ended: [String] = []
        manager.handlePlaybackEnded(assetName: "dance_asset") { ended.append($0.name) }
        manager.handlePlaybackEnded(assetName: "idle") { ended.append($0.name) }
        XCTAssertEqual(ended, ["dance"])
    }
}
