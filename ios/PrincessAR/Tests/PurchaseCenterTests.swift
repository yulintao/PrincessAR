import XCTest
@testable import PrincessAR

/// 假的 StoreFront：不碰网络，用来把 PurchaseCenter 的状态机跑满。
@MainActor
final class FakeStoreFront: StoreFront {
    var prices: [String: String]
    var outcomes: [String: PurchaseOutcome]
    var owned: Set<String>
    private(set) var purchaseCalls: [String] = []

    init(prices: [String: String] = [:],
         outcomes: [String: PurchaseOutcome] = [:],
         owned: Set<String> = []) {
        self.prices = prices
        self.outcomes = outcomes
        self.owned = owned
    }

    func displayPrice(for id: String) async -> String? { prices[id] }

    func purchase(id: String) async -> PurchaseOutcome {
        purchaseCalls.append(id)
        let outcome = outcomes[id] ?? .failed("没有这个商品")
        if outcome == .purchased { owned.insert(id) }
        return outcome
    }

    func currentEntitlements() async -> Set<String> { owned }
}

@MainActor
final class PurchaseCenterTests: XCTestCase {

    func testPlaceholderPriceIsNeverShownAsAPriceBeforeTheStoreAnswers() async {
        // ui-18 的教训：状态条还写着"还没连上 App Store"，价格位已经摆出 ¥68。
        // 没问过商店之前，价格位只能是"查询中…"，且不能让人点购买。
        let center = PurchaseCenter(front: FakeStoreFront(prices: [StoreCatalog.prefix + "pro.full": "¥68.00"]))
        for row in center.rows {
            XCTAssertEqual(center.priceText(for: row), "查询中…")
            XCTAssertFalse(center.canBuy(row))
        }
        XCTAssertFalse(center.hasLoadedCatalog)

        await center.refresh()
        XCTAssertTrue(center.hasLoadedCatalog)
        // 有真实报价的那一行才允许买。
        XCTAssertTrue(center.canBuy(center.rows[0]))
        XCTAssertFalse(center.canBuy(center.rows[1]))
    }

    func testUnpricedRowsSayPricePendingNotPlaceholder() async {
        let center = PurchaseCenter(front: FakeStoreFront())
        await center.refresh()
        for row in center.rows {
            XCTAssertEqual(center.priceText(for: row), "价格待确认",
                           "占位价 \(row.offer.placeholderPrice) 不该出现在价格位")
            XCTAssertFalse(center.canBuy(row))
        }
    }

    func testMissingCatalogIsReportedInsteadOfSpinning() async {
        // CI 与本地都没有 App Store Connect 商品：这里必须落到"价格待确认"，
        // 而不是把空价格当成"还在加载"永远转圈。
        let center = PurchaseCenter(front: FakeStoreFront())
        await center.refresh()

        XCTAssertTrue(center.catalogMissing)
        XCTAssertTrue(center.statusText.contains("还没有创建"))
        for row in center.rows {
            XCTAssertNil(row.price)
            XCTAssertEqual(center.priceText(for: row), "价格待确认")
        }
    }

    func testPricesComeFromTheStoreWhenProductsExist() async {
        let front = FakeStoreFront(prices: [
            StoreCatalog.prefix + "pro.full": "¥68.00",
            StoreCatalog.prefix + "sub.yearly": "¥198.00"
        ])
        let center = PurchaseCenter(front: front)
        await center.refresh()

        XCTAssertFalse(center.catalogMissing)
        XCTAssertEqual(center.priceText(for: center.rows[0]), "¥68.00")
        XCTAssertEqual(center.priceText(for: center.rows[3]), "¥198.00")
        XCTAssertEqual(center.statusText, "已连上 App Store，当前没有已购项目")
    }

    func testSuccessfulPurchaseMarksTheRowOwned() async {
        let id = StoreCatalog.prefix + "pro.full"
        let front = FakeStoreFront(prices: [id: "¥68.00"], outcomes: [id: .purchased])
        let center = PurchaseCenter(front: front)
        await center.refresh()

        let message = await center.buy(id)
        XCTAssertEqual(message, "已购买：完整版")
        XCTAssertTrue(center.rows[0].owned)
        XCTAssertEqual(front.purchaseCalls, [id])
    }

    func testCancelledPurchaseSaysNoCharge() async {
        let id = StoreCatalog.prefix + "costume.pack"
        let center = PurchaseCenter(front: FakeStoreFront(outcomes: [id: .cancelled]))
        await center.refresh()

        let message = await center.buy(id)
        XCTAssertEqual(message, "已取消，没有扣费")
        XCTAssertFalse(center.rows[1].owned)
    }

    func testPendingPurchaseIsNotTreatedAsOwned() async {
        let id = StoreCatalog.prefix + "sub.yearly"
        let center = PurchaseCenter(front: FakeStoreFront(outcomes: [id: .pending]))
        await center.refresh()

        let message = await center.buy(id)
        XCTAssertTrue(message.contains("待确认"))
        XCTAssertFalse(center.rows[3].owned)
    }

    func testFailureSurfacesTheReason() async {
        let id = StoreCatalog.prefix + "sub.monthly"
        let center = PurchaseCenter(front: FakeStoreFront(outcomes: [id: .failed("网络不通")]))
        await center.refresh()

        let message = await center.buy(id)
        XCTAssertEqual(message, "购买失败：网络不通")
        XCTAssertTrue(center.statusText.contains("网络不通"))
    }

    func testRestoreRecoversExistingEntitlements() async {
        let owned: Set<String> = [StoreCatalog.prefix + "pro.full",
                                  StoreCatalog.prefix + "sub.yearly"]
        let center = PurchaseCenter(front: FakeStoreFront(owned: owned))
        await center.refresh()

        XCTAssertTrue(center.rows[0].owned)
        XCTAssertTrue(center.rows[3].owned)
        XCTAssertFalse(center.rows[1].owned)

        await center.restore()
        XCTAssertEqual(center.statusText, "已恢复 2 项")
    }

    func testUnknownProductIsRejectedWithoutCallingTheStore() async {
        let front = FakeStoreFront()
        let center = PurchaseCenter(front: front)
        let message = await center.buy("com.princessar.app.unknown")
        XCTAssertEqual(message, "没有这个商品")
        XCTAssertTrue(front.purchaseCalls.isEmpty)
    }
}
