import XCTest
@testable import PrincessAR

/// 商店目录层：四个商品、ID 前缀、年订阅档位。这层不碰 StoreKit，纯数据。
final class StoreCatalogTests: XCTestCase {

    func testCatalogHasExactlyFourProductsWithTheNewPrefix() {
        XCTAssertEqual(StoreCatalog.offers.count, 4)
        for offer in StoreCatalog.offers {
            XCTAssertTrue(offer.id.hasPrefix(StoreCatalog.prefix),
                          "商品 ID 必须带新前缀：\(offer.id)")
        }
    }

    func testProductIDsAreUniqueAndLookupWorks() {
        XCTAssertEqual(Set(StoreCatalog.productIDs).count, 4)
        for id in StoreCatalog.productIDs {
            XCTAssertNotNil(StoreCatalog.offer(for: id))
        }
        XCTAssertNil(StoreCatalog.offer(for: "com.princessar.app.nope"))
    }

    func testYearlySubscriptionIsTheChinaMainlandTier() {
        let yearly = StoreCatalog.offer(for: StoreCatalog.prefix + "sub.yearly")
        XCTAssertNotNil(yearly)
        XCTAssertEqual(yearly?.kind, .autoRenewable)
        XCTAssertEqual(StoreCatalog.yearlyChinaMainlandPrice, 198)
        // 占位价必须跟档位一致，避免界面写着 198、声明写着 168。
        XCTAssertEqual(yearly?.placeholderPrice, "¥198/年")
    }

    func testMonthlyIsAutoRenewableAndBundlesAreOneTime() {
        XCTAssertEqual(StoreCatalog.offer(for: StoreCatalog.prefix + "sub.monthly")?.kind,
                       .autoRenewable)
        XCTAssertEqual(StoreCatalog.offer(for: StoreCatalog.prefix + "pro.full")?.kind,
                       .nonConsumable)
        XCTAssertEqual(StoreCatalog.offer(for: StoreCatalog.prefix + "costume.pack")?.kind,
                       .nonConsumable)
    }
}
