//
//  PrincessControllerTests.swift
//  PrincessAR-Tests
//
//  变换与动作契约。用空的 RealityKit Entity 做替身，不需要真实模型。
//

import RealityKit
import simd
import XCTest
@testable import PrincessAR

@MainActor
final class PrincessControllerTests: XCTestCase {

    private func makeController(withEntity: Bool = true) -> (PrincessController, AnimationManager) {
        var plays: [String] = []
        let manager = AnimationManager(
            playHook: { name, _ in plays.append(name); return true },
            stopHook: { _ in }
        )
        manager.register(AnimationClip(name: "idle", assetName: "idle", loops: true, duration: 2))
        manager.register(AnimationClip(name: "dance_a", assetName: "dance_a_asset", loops: false, duration: 60))
        let animator = RealityKitPrincessAnimator()
        let controller = PrincessController(modelName: "TestPrincess",
                                            animationManager: manager,
                                            animator: animator,
                                            initialEntity: withEntity ? Entity() : nil)
        return (controller, manager)
    }

    func testPlayIdleRequiresLoadedModel() {
        let (controller, _) = makeController(withEntity: false)
        XCTAssertThrowsError(try controller.playIdle()) { error in
            XCTAssertEqual(error as? PrincessController.ModelError, .notLoaded)
        }
    }

    func testScaleIsClamped() {
        let (controller, _) = makeController()
        controller.scale(to: 0.1)
        XCTAssertEqual(controller.currentScaleFactor, 0.5, accuracy: 0.001)
        controller.scale(to: 99)
        XCTAssertEqual(controller.currentScaleFactor, 2.0, accuracy: 0.001)
        controller.scale(to: 1.0)
        XCTAssertEqual(controller.currentScaleFactor, 1.0, accuracy: 0.001)
    }

    func testRotationAccumulatesAroundYAxis() {
        let (controller, _) = makeController()
        controller.rotate(by: .pi / 2)
        XCTAssertNotNil(controller.entity)
        let rotation = controller.entity?.transform.rotation ?? simd_quatf(angle: 0, axis: [0, 1, 0])
        XCTAssertEqual(abs(rotation.axis.y), 1.0, accuracy: 0.001)
        XCTAssertEqual(abs(rotation.angle), .pi / 2, accuracy: 0.01)

        controller.rotate(by: .pi / 2)
        let total = controller.entity?.transform.rotation.angle ?? 0
        XCTAssertEqual(abs(total), .pi, accuracy: 0.05)
    }

    func testResetTransformRestoresScaleAndRotation() {
        let (controller, _) = makeController()
        controller.scale(to: 1.8)
        controller.rotate(by: .pi / 3)
        controller.resetTransform()
        XCTAssertEqual(controller.currentScaleFactor, 1.0, accuracy: 0.001)
        XCTAssertEqual(abs(controller.entity?.transform.rotation.angle ?? 0), 0, accuracy: 0.001)
    }

    func testPlayDanceTransitionsThroughAnimationManager() throws {
        let (controller, manager) = makeController()
        let clip = try controller.playDance("dance_a")
        XCTAssertEqual(clip.name, "dance_a")
        XCTAssertEqual(manager.currentClipName, "dance_a")
    }

    func testPlayDanceOfUnknownClipSurfacesError() {
        let (controller, _) = makeController()
        XCTAssertThrowsError(try controller.playDance("nope")) { error in
            XCTAssertEqual(error as? PrincessController.ModelError, .animationFailed("nope"))
        }
    }

    func testUnloadRemovesEntityAndStopsAnimation() throws {
        let (controller, manager) = makeController()
        _ = try controller.playDance("dance_a")
        controller.unloadModel()
        XCTAssertNil(controller.entity)
        XCTAssertNil(manager.currentClipName)
    }
}
