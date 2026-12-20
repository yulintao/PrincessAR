//
//  PrincessAnimatorTests.swift
//  PrincessAR-Tests
//
//  独立动作 USDZ（`file:` 令牌）的解析与播放接线。
//  RealityKit 侧"真的动起来"只能在真机看，但"能解析出资源、能对模型下达播放请求"
//  可以在模拟器里验证，两者分开断言，避免把没验证的事说成已验证。
//

import XCTest
import RealityKit
@testable import PrincessAR

final class PrincessAnimatorTests: XCTestCase {

    private func loadModel() throws -> Entity {
        do {
            return try Entity.load(named: PrincessAssets.modelName, in: .main)
        } catch {
            throw XCTSkip("模型 \(PrincessAssets.modelName).usdz 不在 bundle 中：\(error)")
        }
    }

    func testFileTokenParsing() {
        XCTAssertEqual(RealityKitPrincessAnimator.externalResourceName(from: "file:PrincessAnastasiaIdle"),
                       "PrincessAnastasiaIdle")
        XCTAssertNil(RealityKitPrincessAnimator.externalResourceName(from: "file:"))
        XCTAssertNil(RealityKitPrincessAnimator.externalResourceName(from: "idle"))
        XCTAssertNil(RealityKitPrincessAnimator.externalResourceName(from: ""))
    }

    func testExternalClipsResolveToAnimations() throws {
        let animator = RealityKitPrincessAnimator(bundle: .main)
        let missing = animator.preloadExternalClips(named: PrincessAssets.externalClips)
        XCTAssertTrue(missing.isEmpty, "这些动作 USDZ 解析不出动画：\(missing)")
        for name in PrincessAssets.externalClips {
            XCTAssertNotNil(animator.externalAnimation(named: name),
                            "\(name) 应当能解析出一条动画")
        }
    }

    func testPlayingExternalClipOnModelSucceeds() throws {
        let model = try loadModel()
        let animator = RealityKitPrincessAnimator(entity: model, bundle: .main)
        for name in PrincessAssets.externalClips {
            guard animator.externalAnimation(named: name) != nil else {
                throw XCTSkip("\(name) 不在 bundle 中")
            }
            // 只断言"请求被接受"：动作文件与模型关节名逐个一致（离线校验过），
            // RealityKit 按节点名绑定，所以这条播放请求会落到模型的骨架上。
            XCTAssertTrue(animator.play(assetName: "file:\(name)", loops: true),
                          "\(name) 的播放请求被拒绝")
            animator.stop(assetName: "file:\(name)")
        }
    }

    func testEmptyAssetNameStopsAnimations() throws {
        let model = try loadModel()
        let animator = RealityKitPrincessAnimator(entity: model, bundle: .main)
        XCTAssertTrue(animator.play(assetName: "", loops: true),
                      "空令牌应当等价于回到静止姿态，而不是失败")
    }
}
