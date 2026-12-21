//
//  PrincessARViewModelTests.swift
//  PrincessAR-Tests
//
//  ViewModel 里"不需要 ARView 就能验"的两块：进入条件与音量记忆。
//  AR 会话、实体放置必须真机，不在这里假装验证。
//

import XCTest
@testable import PrincessAR

@MainActor
final class PrincessARViewModelTests: XCTestCase {

    func testEntranceRequiresPlacedPrincess() {
        let viewModel = PrincessARViewModel()
        XCTAssertEqual(viewModel.stateMachine.state, .loading)
        XCTAssertFalse(viewModel.canStartEntrance, "还没放置就不该能叫马车")

        _ = viewModel.stateMachine.transition(to: .detecting, reason: "test")
        _ = viewModel.stateMachine.transition(to: .ready, reason: "test")
        XCTAssertFalse(viewModel.canStartEntrance, "ready 阶段还没放置，马车不该出发")

        _ = viewModel.stateMachine.transition(to: .placed, reason: "test")
        _ = viewModel.stateMachine.transition(to: .idle, reason: "test")
        XCTAssertTrue(viewModel.canStartEntrance)
    }

    func testEntranceCannotRunTwiceAtOnce() {
        let viewModel = PrincessARViewModel()
        _ = viewModel.stateMachine.transition(to: .detecting, reason: "test")
        _ = viewModel.stateMachine.transition(to: .ready, reason: "test")
        _ = viewModel.stateMachine.transition(to: .placed, reason: "test")
        _ = viewModel.stateMachine.transition(to: .idle, reason: "test")

        _ = viewModel.stateMachine.transition(to: .entering, reason: "entrance")
        XCTAssertFalse(viewModel.canStartEntrance, "入场进行中不能再叫一次")
    }

    func testAbortClearsTheHorseSpeed() {
        // 打断后马速平滑器必须清零：否则下一次入场第一帧还带着上一轮的残速，
        // 马一出现就在原地跑（这是纯粹的 ViewModel 状态，不需要 ARView）。
        let viewModel = PrincessARViewModel()
        viewModel.horseSmoother.reset()
        _ = viewModel.horseSmoother.step(targetSpeed: 1.4, dt: 1.0 / 60)
        XCTAssertGreaterThan(viewModel.horseSmoother.speed, 0)

        _ = viewModel.entranceMachine.start()
        viewModel.abortEntrance(reason: "test")
        XCTAssertEqual(viewModel.horseSmoother.speed, 0, accuracy: 1e-6)
    }

    func testMusicVolumeIsRememberedEvenWithoutPlayback() {
        let viewModel = PrincessARViewModel()
        viewModel.musicVolume = 0.35
        XCTAssertEqual(viewModel.audioManager.storedVolume, 0.35, accuracy: 1e-5,
                       "调音量要写进后端记忆，否则下次播放会跳回 1.0")
        viewModel.musicVolume = 1.7
        XCTAssertEqual(viewModel.audioManager.storedVolume, 1.0, accuracy: 1e-5,
                       "音量上限夹到 1.0")
        viewModel.musicVolume = -0.2
        XCTAssertEqual(viewModel.audioManager.storedVolume, 0, accuracy: 1e-5,
                       "音量下限夹到 0")
    }

    func testStatusMessageCoversEveryState() {
        for state in [SceneState.loading, .detecting, .ready, .placed,
                      .idle, .dancing, .entering, .error] {
            XCTAssertFalse(PrincessARViewModel.message(for: state).isEmpty,
                           "\(state) 没有用户可读的状态文案")
        }
    }
}
