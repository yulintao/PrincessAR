import XCTest
@testable import PrincessAR

/// 配饰层：把"穿不穿"从"什么颜色"里拆出来。
/// 三套配色 × 四档配饰 = 十二种搭配，这是用户说的"太单调"的正面解法。
final class AccessoryStyleTests: XCTestCase {

    func testFourPresetsAndTheyCycleBackToAllOn() {
        XCTAssertEqual(AccessoryLayout.count, 4)
        var layout = AccessoryLayout.all
        XCTAssertEqual(layout.title, "全开")
        XCTAssertTrue(layout.hidden.isEmpty)

        var titles: [String] = [layout.title]
        for _ in 1..<AccessoryLayout.count {
            layout = layout.next
            titles.append(layout.title)
        }
        XCTAssertEqual(titles, ["全开", "无披风", "无披风·无毛领", "素装"])

        // 第四档再点一次必须回到全开，不能卡在"素装"出不来。
        XCTAssertEqual(layout.next.title, "全开")
    }

    func testHiddenSetIsCumulative() {
        XCTAssertEqual(AccessoryLayout(index: 1).hidden, [.cloak])
        XCTAssertEqual(AccessoryLayout(index: 2).hidden, [.cloak, .fur])
        // 冰冠与头饰已经在资产层删掉了，素装收的是剩下的发饰。
        XCTAssertEqual(AccessoryLayout(index: 3).hidden,
                       [.cloak, .fur, .hairOrnament])
    }

    func testOnlyAccessoriesCanBeHiddenNeverTheBody() {
        let bare = AccessoryLayout(index: 3)
        // 素装也得穿着裙子、露着脸：藏错部位就成了"人没了"。
        for part in [CostumeTheme.Part.skin, .bodice, .skirt, .skirtTrim, .underSkirt,
                     .hair, .eyeWhite, .iris, .eyeHighlight, .brow, .mouth, .teeth,
                     .blush, .skinShadow] {
            XCTAssertFalse(bare.isHidden(part), "\(part) 不是配饰，不该被素装藏掉")
        }
        XCTAssertTrue(bare.isHidden(.cloak))
        XCTAssertTrue(bare.isHidden(.fur))
        XCTAssertTrue(bare.isHidden(.hairOrnament))
    }

    func testPartsMapToTheRightAccessory() {
        XCTAssertEqual(CostumeTheme.Part.cloak.accessory, .cloak)
        XCTAssertEqual(CostumeTheme.Part.fur.accessory, .fur)
        XCTAssertEqual(CostumeTheme.Part.hairOrnament.accessory, .hairOrnament)
        XCTAssertNil(CostumeTheme.Part.skirt.accessory)
        XCTAssertNil(CostumeTheme.Part.skin.accessory)
        XCTAssertEqual(Accessory.allCases.count, 3, "冰冠/头饰删掉后只剩三层配件")
    }

    @MainActor
    func testCycleWithoutAPrincessStillExplainsItself() {
        let viewModel = PrincessARViewModel()
        XCTAssertEqual(viewModel.accessoryLayout.title, "全开")
        viewModel.cycleAccessories()
        XCTAssertEqual(viewModel.accessoryLayout.title, "无披风",
                       "没有模型也要先把搭配切过去，界面才有反馈")
        XCTAssertTrue((viewModel.toast ?? "").contains("还没"),
                      "没有模型时必须说清为什么没生效：\(viewModel.toast ?? "(nil)")")
    }

    @MainActor
    func testCostumeAndAccessoriesAreIndependentDimensions() {
        let viewModel = PrincessARViewModel()
        viewModel.cycleCostume()          // 冰原 → 月光
        viewModel.cycleAccessories()      // 全开 → 无披风
        XCTAssertEqual(viewModel.costumeTheme, .moonlight, "换配色不该顺带把配饰复位")
        XCTAssertEqual(viewModel.accessoryLayout.title, "无披风", "换配饰不该顺带把配色复位")
    }
}
