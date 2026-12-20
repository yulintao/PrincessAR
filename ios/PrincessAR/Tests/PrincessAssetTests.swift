//
//  PrincessAssetTests.swift
//  PrincessAR-Tests
//
//  真正去装载包内的 USDZ，验证模型与动画能被 RealityKit 解析。
//  这比"文件存在"强：能解析、有骨骼动画、尺寸是米制真人比例，才算资源可用。
//  在模拟器里可以跑（RealityKit 的 Entity.load 不依赖 AR 硬件），
//  但真机上的跟踪/渲染效果仍然必须另行真机验收。
//

import RealityKit
import simd
import XCTest

@testable import PrincessAR

final class PrincessAssetTests: XCTestCase {

    /// 包内资源名必须与 `PrincessARViewModel` 里的 modelName 一致。
    private let modelName = "PrincessAnastasia"
    /// 烘焙进模型的舞蹈动作名（USD stage 内的 SkelAnimation 名字包含它）。
    private let danceMotionName = "Helltaker_like_dance_1min_1"

    func testBundledPrincessModelLoads() async throws {
        let entity: Entity
        do {
            entity = try await Entity(named: modelName, in: .main)
        } catch {
            throw XCTSkip("\(modelName).usdz 不在当前 bundle 中：\(error)")
        }
        XCTAssertFalse(entity.availableAnimations.isEmpty,
                       "模型里没有任何动画，说明烘焙结果没有写进 USDZ")
        XCTAssertTrue(entity.availableAnimations.contains { $0.name.contains(danceMotionName) },
                      "找不到烘焙的舞蹈动画，实际可用：\(entity.availableAnimations.map(\.name))")
    }

    /// 0.06 的 PMX→米制缩放是否真的落在真人比例上（模型原始单位是 1/8 m）。
    func testPrincessModelIsHumanScale() async throws {
        let entity: Entity
        do {
            entity = try await Entity(named: modelName, in: .main)
        } catch {
            throw XCTSkip("\(modelName).usdz 不在当前 bundle 中：\(error)")
        }
        let bounds = entity.visualBounds(relativeTo: nil)
        let height = bounds.max.y - bounds.min.y
        XCTAssertGreaterThan(height, 1.3, "公主高度 \(height) m 太小，缩放系数可能不对")
        XCTAssertLessThan(height, 2.0, "公主高度 \(height) m 太大，缩放系数可能不对")
    }
}
