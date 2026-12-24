import XCTest
@testable import PrincessAR

/// 预览资产必须已经"去过冠、上过色"：真机/模拟器截图里最刺眼的两条毛病——
/// 头顶还立着一圈冰晶、眼睛是两个空洞白块——都发生在**预览**这条链路上，
/// 而不是 AR 主资产。这里把结论钉成断言，防止以后再用旧流程重建预览。
final class PreviewAssetCleanTests: XCTestCase {

    private var slotNames: [String] { PreviewPalette.slots.map { $0.name } }

    func testHeadOrnamentsAreGoneFromThePreviewAsset() {
        for name in slotNames {
            XCTAssertFalse(name.hasPrefix("冰冠"), "预览资产里还有冰冠子集：\(name)")
            XCTAssertFalse(name.hasPrefix("头饰"), "预览资产里还有头饰子集：\(name)")
            XCTAssertFalse(name.hasPrefix("裙饰1"), "裙饰1 也属于要删掉的晶簇：\(name)")
            XCTAssertFalse(name.hasPrefix("裙饰3"), "裙饰3 也属于要删掉的晶簇：\(name)")
        }
    }

    func testTheEyeHighlightIsNotPureWhiteAnyMore() {
        guard let highlight = PreviewPalette.slots.first(where: { $0.name.hasPrefix("目光") }) else {
            return XCTFail("调色表里没有 目光 子集，眼睛会变成空洞")
        }
        XCTAssertLessThan(highlight.red, 0.8,
                          "目光 整片纯白就是那两个白球；现在应该是浅蓝虹膜釉")
        XCTAssertGreaterThan(highlight.blue, highlight.red,
                             "虹膜釉必须偏蓝，否则眼睛没有神")
    }

    func testTheIrisIsBlueAndDarkerThanTheHighlight() {
        guard let iris = PreviewPalette.slots.first(where: { $0.name.hasPrefix("目_") }),
              let highlight = PreviewPalette.slots.first(where: { $0.name.hasPrefix("目光") })
        else { return XCTFail("调色表缺 目 或 目光") }
        XCTAssertGreaterThan(iris.blue, iris.red, "虹膜必须是蓝色系")
        XCTAssertLessThan(iris.red + iris.green + iris.blue,
                          highlight.red + highlight.green + highlight.blue,
                          "虹膜要比高光暗，眼睛才有纵深")
    }
}