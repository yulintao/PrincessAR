import XCTest
import UIKit
@testable import PrincessAR

/// 换装的第一层：子集名到底被认成哪个部位，三套风格是不是真的不同。
/// 这一层不需要渲染，所以模拟器上也能稳定跑。
final class CostumeThemeTests: XCTestCase {

    func testSubsetNamesAreClassifiedByLongestPrefix() {
        // 这些成对的名字最容易认错：`体饰` 如果先匹配 `体`，胸衣就变成了皮肤色。
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "体饰_flat"), .bodice)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "体_flat"), .skin)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "髮饰_flat"), .hairOrnament)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "髮__flat"), .hair)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "裙饰1_flat"), .skirtTrim)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "裙3_flat"), .underSkirt)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "裙2_flat"), .skirt)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "白目_flat"), .eyeWhite)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "目_flat"), .iris)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "冰冠_flat"), .crown)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "毛领_flat"), .fur)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "披风_flat"), .cloak)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "睫眉_flat"), .brow)
        XCTAssertEqual(CostumeTheme.part(forSlotNamed: "齿_flat"), .teeth)
    }

    func testEveryThemePaintsAllThirtySixSlotsWithVariety() {
        for theme in CostumeTheme.allCases {
            var colors = Set<String>()
            for (index, slot) in PreviewPalette.slots.enumerated() {
                let color = theme.slotColor(name: slot.name, index: index)
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                XCTAssertTrue(color.getRed(&r, green: &g, blue: &b, alpha: &a),
                              "\(theme.displayName) 在 \(slot.name) 上取不到 RGB")
                colors.insert(String(format: "%.2f-%.2f-%.2f", r, g, b))
            }
            XCTAssertGreaterThanOrEqual(colors.count, 8,
                                        "\(theme.displayName) 只有 \(colors.count) 种颜色，看着还会是一团")
        }
    }

    func testThemesActuallyDifferOnTheDress() {
        let ice = CostumeTheme.iceRealm.slotColor(name: "裙3_flat", index: 33)
        let moon = CostumeTheme.moonlight.slotColor(name: "裙3_flat", index: 33)
        let ember = CostumeTheme.ember.slotColor(name: "裙3_flat", index: 33)
        XCTAssertNotEqual(ice, moon, "月光的内裙必须和冰原不同")
        XCTAssertNotEqual(moon, ember, "暖炉的内裙必须和月光不同")

        // 暖炉是"红多蓝少"，冰原是"蓝多红少"——这是肉眼能直接判的差异。
        var er: CGFloat = 0, eg: CGFloat = 0, eb: CGFloat = 0, ea: CGFloat = 0
        ember.getRed(&er, green: &eg, blue: &eb, alpha: &ea)
        XCTAssertGreaterThan(er, eb, "暖炉的内裙应该是暖色")
        var ir: CGFloat = 0, ig: CGFloat = 0, ib: CGFloat = 0, ia: CGFloat = 0
        ice.getRed(&ir, green: &ig, blue: &ib, alpha: &ia)
        XCTAssertGreaterThan(ib, ir, "冰原的内裙应该是冷色")
    }

    func testIceThemeMatchesTheOriginalPaletteExceptTheEyes() {
        // 默认外观不能因为"加换装"而变：冰原除眼白/瞳仁（为了看清眼睛而提高对比）外，
        // 必须原样返回调色表的值。
        for (index, slot) in PreviewPalette.slots.enumerated() {
            let part = CostumeTheme.part(forSlotNamed: slot.name)
            if part == .eyeWhite || part == .iris { continue }
            XCTAssertEqual(CostumeTheme.iceRealm.slotColor(name: slot.name, index: index),
                           slot.color,
                           "冰原第 \(index) 个子集（\(slot.name)）的颜色被改动了")
        }
    }

    func testEyesAreHigherContrastThanThePalette() {
        // 调色表的眼白偏灰蓝、瞳仁偏浅，眼睛在截图里会消失。这两格必须更白/更深。
        let white = CostumeTheme.iceRealm.slotColor(name: "白目_flat", index: 4)
        var wr: CGFloat = 0, wg: CGFloat = 0, wb: CGFloat = 0, wa: CGFloat = 0
        white.getRed(&wr, green: &wg, blue: &wb, alpha: &wa)
        XCTAssertGreaterThan(wr, 0.9, "眼白不够白，和肤色糊在一起")

        let iris = CostumeTheme.iceRealm.slotColor(name: "目_flat", index: 5)
        var ir: CGFloat = 0, ig: CGFloat = 0, ib: CGFloat = 0, ia: CGFloat = 0
        iris.getRed(&ir, green: &ig, blue: &ib, alpha: &ia)
        XCTAssertLessThan(ir, 0.2, "瞳仁不够深，远看就是一双空眼")
    }

    func testEachThemeHasItsOwnStageMood() {
        var backgrounds = Set<String>()
        for theme in CostumeTheme.allCases {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            theme.stagePalette.background.getRed(&r, green: &g, blue: &b, alpha: &a)
            backgrounds.insert(String(format: "%.2f-%.2f-%.2f", r, g, b))
        }
        XCTAssertEqual(backgrounds.count, 3, "三套的舞台背景必须各不相同，否则换装像加了层滤镜")
    }

    func testCyclingWrapsAfterThree() {
        XCTAssertEqual(CostumeTheme.iceRealm.next, .moonlight)
        XCTAssertEqual(CostumeTheme.moonlight.next, .ember)
        XCTAssertEqual(CostumeTheme.ember.next, .iceRealm)
        XCTAssertEqual(CostumeTheme.allCases.count, 3)
    }

    @MainActor
    func testCycleWithoutAPrincessSaysWhy() {
        let viewModel = PrincessARViewModel()
        XCTAssertEqual(viewModel.costumeTheme, .iceRealm)
        viewModel.cycleCostume()
        XCTAssertEqual(viewModel.costumeTheme, .moonlight, "配色应该先切过去，界面才有反馈")
        XCTAssertTrue((viewModel.toast ?? "").contains("还没"),
                      "没有模型时必须说清楚为什么没换到衣服：\(viewModel.toast ?? "(nil)")")
    }
}
