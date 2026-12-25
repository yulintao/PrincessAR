import XCTest
@testable import PrincessAR

/// 眼睛这一条打了三个回合才走通：
/// 1. PMX 自带的 白目/目/目光/星目 四张卡片没贴图 → 被调色成白片，屏幕上两个空洞；
/// 2. 于是 `tools/usd_export/graft_eyes.py` 删卡片、塞真眼球（巩膜/角膜环/虹膜/瞳孔/高光）；
/// 3. 新几何体必须复用**原有**材质槽，否则子集数一变，按下标套色的调色表就整体错位。
///
/// 这个测试守的是第 3 条：只要眼睛那四个子集还在、槽数还是 33，颜色就认得对。
final class PrincessEyeGeometryTests: XCTestCase {

    private var slotNames: [String] { PreviewPalette.slots.map { $0.name } }

    func testPaletteStillHasThirtyThreeSlots() {
        XCTAssertEqual(PreviewPalette.slots.count, PreviewPalette.expectedSlotCount)
        XCTAssertEqual(PreviewPalette.expectedSlotCount, 33,
                       "预览资产是 33 个子集；眼球是塞进原有槽位的，不该多出一槽")
    }

    func testAllFourEyeSubsetsSurviveTheGraft() {
        for expected in ["白目", "目_", "目光", "星目"] {
            XCTAssertTrue(slotNames.contains(where: { $0.hasPrefix(expected) }),
                          "眼球接上之后 \(expected) 子集不能消失，否则调色表下标会整体前移")
        }
    }

    func testSubsetsAreInAssetOrderNotSorted() {
        // 调色表是"按下标认部位"，顺序必须与 usdz 的 geomSubsets 一致。
        // 脸在最前、毛发与服饰在后，是这台资产固定的顺序；如果哪天被人手改成字典序，
        // 换装就会把裙边涂成皮肤色。
        guard let first = slotNames.first, let hairIndex = slotNames.firstIndex(where: { $0.hasPrefix("髮_") })
        else { return XCTFail("调色表结构不对") }
        XCTAssertTrue(first.hasPrefix("颜"), "第一个子集应该是脸，实际是 \(first)")
        XCTAssertGreaterThan(hairIndex, 0)
    }
}
