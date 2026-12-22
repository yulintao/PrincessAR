import RealityKit
import XCTest

/// 低模资源本身的契约：文件在包里、RealityKit 能在主线程同步解码、尺寸是"一个人"。
///
/// 这条测试是"舞台空着"的第一道分界线：它红了 → 资源/打包的问题；
/// 它绿了但 UI 测试还是空台 → 问题在异步链路或落位，不在模型。
@MainActor
final class PreviewModelLoadTests: XCTestCase {

    func testLowPolyPreviewModelLoadsSynchronously() throws {
        let started = Date()
        let entity = try Entity.load(named: PreviewStageAssets.previewModelName, in: .main)
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let bounds = entity.visualBounds(relativeTo: nil)
        print("LOD load took \(ms) ms; extents = \(bounds.extents); center = \(bounds.center)")
        // 一个站着的人：纵向 1~3 m，横向不该是 0（0 说明网格是空的）。
        XCTAssertGreaterThan(bounds.extents.y, 0.5, "低模高度异常：\(bounds.extents)")
        XCTAssertGreaterThan(bounds.extents.x, 0.1, "低模宽度异常：\(bounds.extents)")
        XCTAssertFalse(entity.children.isEmpty, "低模里没有任何子节点，网格可能被导丢了")
    }
}

/// 只取常量，避免测试把整个 ViewModel 拉起来。
private enum PreviewStageAssets {
    static let previewModelName = "PrincessAnastasiaPreview"
}
