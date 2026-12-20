//
//  DanceCatalogTests.swift
//  PrincessAR-Tests
//
//  舞蹈清单的一致性校验：这类"加一条记录就崩"的配置最容易在三周后出问题。
//

import XCTest
@testable import PrincessAR

final class DanceCatalogTests: XCTestCase {

    func testBundledCatalogIsValid() throws {
        let catalog = try DanceCatalog.bundled()
        // 清单只列真正烘焙进 USDZ 的动作：目前只有 Helltaker 那一条。
        // 多加一条没有资源的舞蹈，等于给用户一个点了没反应的按钮。
        XCTAssertEqual(catalog.dances.count, 1)
        XCTAssertEqual(catalog.dances.first?.id, "helltaker_like_1")
        XCTAssertEqual(catalog.dances.first?.motionName, "Helltaker_like_dance_1min_1")
        // 音乐必须与实际打包的音频同名，否则点了舞蹈只有动作没有声音。
        XCTAssertEqual(catalog.dances.first?.musicName, PrincessAssets.danceMusic)
        XCTAssertNotNil(catalog.dance(id: "helltaker_like_1"))
        XCTAssertNil(catalog.dance(id: "missing"))
    }

    func testEmptyCatalogThrows() {
        XCTAssertThrowsError(try DanceCatalog(dances: [])) { error in
            XCTAssertEqual(error as? DanceCatalogError, .emptyCatalog)
        }
    }

    func testDuplicateIDThrows() {
        let dance = Dance(id: "dup", title: "A", motionName: "m", duration: 10)
        XCTAssertThrowsError(try DanceCatalog(dances: [dance, dance])) { error in
            XCTAssertEqual(error as? DanceCatalogError, .duplicateID("dup"))
        }
    }

    func testInvalidEntriesThrow() {
        let cases: [Dance] = [
            Dance(id: "", title: "A", motionName: "m", duration: 10),
            Dance(id: "x", title: "", motionName: "m", duration: 10),
            Dance(id: "y", title: "B", motionName: "", duration: 10),
            Dance(id: "z", title: "C", motionName: "m", duration: 0),
        ]
        for dance in cases {
            XCTAssertThrowsError(try DanceCatalog(dances: [dance]))
        }
    }

    func testDanceIDsAreUniqueAndMotionsNamedAfterAssets() throws {
        let catalog = try DanceCatalog.bundled()
        let ids = Set(catalog.dances.map(\.id))
        XCTAssertEqual(ids.count, catalog.dances.count)
        for dance in catalog.dances {
            XCTAssertFalse(dance.motionName.lowercased().hasSuffix(".usdz"),
                           "motionName must be the asset name without extension")
        }
    }
}
