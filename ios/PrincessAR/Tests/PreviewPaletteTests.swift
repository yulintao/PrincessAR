import XCTest
import UIKit
@testable import PrincessAR

/// 配色表不是"美术随手调"，它有两条硬约束：
/// 一是必须覆盖到网格的全部子集（36 个），否则没铺到的子集就是洋红；
/// 二是必须真的有层次（深蓝/冰蓝/金/银/肤），不能又退化成"一团白"。
final class PreviewPaletteTests: XCTestCase {

    func testPaletteCoversEverySubsetOfThePreviewMesh() {
        XCTAssertEqual(PreviewPalette.slots.count, PreviewPalette.expectedSlotCount,
                       "调色表条目数必须等于 usdz 里的 geomSubsets 数量，生成脚本与资产要对得上")
    }

    func testPaletteActuallyHasSeveralDistinctColours() {
        let distinct = Set(PreviewPalette.slots.map {
            String(format: "%.2f-%.2f-%.2f", $0.red, $0.green, $0.blue)
        })
        XCTAssertGreaterThanOrEqual(distinct.count, 8,
                                   "只有几种颜色就等于没有服装层次：\(distinct.count)")
    }

    func testGownIsDarkerThanTheIcePanelsSoTheLayersReadApart() {
        let gown = CostumeTheme.iceRealm.slotColor(name: "裙3_flat", index: 33)
        let panel = CostumeTheme.iceRealm.slotColor(name: "裙2_flat", index: 30)
        var gr: CGFloat = 0, gg: CGFloat = 0, gb: CGFloat = 0, ga: CGFloat = 0
        gown.getRed(&gr, green: &gg, blue: &gb, alpha: &ga)
        var pr: CGFloat = 0, pg: CGFloat = 0, pb: CGFloat = 0, pa: CGFloat = 0
        panel.getRed(&pr, green: &pg, blue: &pb, alpha: &pa)
        XCTAssertLessThan(gr + gg + gb, pr + pg + pb, "深色打底裙应该比冰蓝裙片更暗")
    }

    func testTrimIsGoldNotBlue() {
        let trim = CostumeTheme.iceRealm.slotColor(name: "饰_flat", index: 15)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        trim.getRed(&r, green: &g, blue: &b, alpha: &a)
        XCTAssertGreaterThan(r, b, "金饰的红分量应高于蓝分量，否则又变回蓝白一片")
    }
}
