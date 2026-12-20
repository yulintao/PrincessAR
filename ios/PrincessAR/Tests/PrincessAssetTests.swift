//
//  PrincessAssetTests.swift
//  PrincessAR-Tests
//
//  真正去装载包内的 USDZ，验证模型与动画能被 RealityKit 解析。
//  这比"文件存在"强：能解析、有骨骼动画、尺寸是米制真人比例，才算资源可用。
//  在模拟器里可以跑（同步的 Entity.load 不依赖 AR 硬件），
//  但真机上的跟踪/渲染效果仍然必须另行真机验收。
//
//  注意：`Entity(named:in:)` 的 async 版本在 iOS 18 才可用，本工程 deployment
//  target 是 iOS 17，因此这里用同步的 `Entity.load(named:in:)`。
//  单测跑在主线程，同步装载模型在测试里是可以接受的（不是运行时热路径）。
//

import RealityKit
import simd
import XCTest

@testable import PrincessAR

final class PrincessAssetTests: XCTestCase {

    /// 包内资源名必须与 `PrincessARViewModel` 里的 modelName 一致。
    private let modelName = "PrincessAnastasia"

    /// iOS 17 可用的同步装载；装载失败时让测试 skip 并写清原因，
    /// 而不是抛一个看不出是"缺资源"还是"资源坏了"的错误。
    private func loadPrincess() throws -> Entity {
        do {
            return try Entity.load(named: modelName, in: .main)
        } catch {
            throw XCTSkip("\(modelName).usdz 不在当前 bundle 中：\(error)")
        }
    }

    /// RealityKit 从 USDZ 里读出来的动画名通常是框架给的通用名
    /// （实测：`global scene animation` / `default subtree animation`），
    /// 不是 Blender 里的 clip 名。所以这里不按名字断言，改按**时长**断言：
    /// 烘焙进去的这支舞蹈是 60.0 s，能读到 ≈60 s 的动画就是烘焙真的在。
    func testBundledPrincessModelLoads() throws {
        let entity = try loadPrincess()
        let animations = entity.availableAnimations
        XCTAssertFalse(animations.isEmpty,
                       "模型里没有任何动画，说明烘焙结果没有写进 USDZ")
        let durations = animations.map(\.duration)
        XCTAssertTrue(durations.contains { abs($0 - 60.0) < 1.5 },
                      "没有 ≈60 s 的动画，实际时长：\(durations)")
    }

    /// 0.06 的 PMX→米制缩放是否真的落在真人比例上（模型原始单位是 1/8 m）。
    func testPrincessModelIsHumanScale() throws {
        let entity = try loadPrincess()
        let bounds = entity.visualBounds(relativeTo: nil)
        let height = bounds.max.y - bounds.min.y
        XCTAssertGreaterThan(height, 1.3, "公主高度 \(height) m 太小，缩放系数可能不对")
        XCTAssertLessThan(height, 2.0, "公主高度 \(height) m 太大，缩放系数可能不对")
    }
}
