import XCTest
@testable import PrincessAR

/// AR 全精度资产的子集表，必须和资产本身对得上。
/// 这张表存在的唯一理由：预览低模 33 个子集、AR 全量 34 个，顺序还不同——
/// 用错表就是"换装把裙边涂成皮肤"，而且只有真机才看得出来。
final class ARSubsetPaletteTests: XCTestCase {
    func testTableLengthMatchesTheAsset() {
        XCTAssertEqual(ARSubsetPalette.names.count, ARSubsetPalette.expectedSlotCount)
        XCTAssertFalse(ARSubsetPalette.names.contains("冰冠"), "晶冠已经从资产里删掉，表里不该再有它")
        XCTAssertFalse(ARSubsetPalette.names.contains("头饰"), "头饰已经从资产里删掉，表里不该再有它")
    }

    func testTableSizeDiffersFromThePreviewLOD() {
        XCTAssertNotEqual(ARSubsetPalette.names.count, PreviewPalette.slots.count,
                          "两张表一样长就说明有人在抄预览表，AR 换装会错位")
    }

    func testEveryNameMapsToAPart() {
        for name in ARSubsetPalette.names {
            XCTAssertNotNil(CostumeTheme.part(forSlotNamed: name),
                            "\(name) 认不出部位，换装时它不会跟着变色")
        }
    }

    func testEyeAndSkirtPartsAreRight() {
        let parts = ARSubsetPalette.names.compactMap { CostumeTheme.part(forSlotNamed: $0) }
        XCTAssertTrue(parts.contains(.eyeWhite))
        XCTAssertTrue(parts.contains(.iris))
        XCTAssertTrue(parts.contains(.skirt))
    }
}