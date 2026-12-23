//
//  PurchaseCenter.swift
//  PrincessAR
//
//  内购的状态机。拆成两层：
//   - `StoreFront` 协议只负责"问价格 / 下单 / 恢复"，真机走 StoreKit 2，测试走假实现；
//   - `PurchaseCenter` 负责把结果翻译成用户能看懂的状态（已拥有 / 未配置 / 失败原因）。
//
//  为什么不用"直接调 StoreKit"就完事：CI 上没有 App Store Connect 商品，
//  `Product.products(for:)` 必然返回空数组。如果 UI 把"空"当成"加载中"，
//  用户会永远看到一个转圈——这正是要显式区分「未配置」的原因。
//

import Foundation
import StoreKit

public enum PurchaseOutcome: Equatable {
    case purchased
    case cancelled
    case pending
    case failed(String)
}

@MainActor
public protocol StoreFront {
    /// 商品在当前账号下可用的展示价（含货币符号）。查不到返回 nil。
    func displayPrice(for id: String) async -> String?
    func purchase(id: String) async -> PurchaseOutcome
    /// 当前已拥有的非消耗品 ID 与有效订阅 ID。
    func currentEntitlements() async -> Set<String>
}

/// 真机/真环境用的实现：StoreKit 2。
@MainActor
public final class StoreKitFront: StoreFront {

    public init() {}

    public func displayPrice(for id: String) async -> String? {
        do {
            let products = try await Product.products(for: [id])
            guard let product = products.first else { return nil }
            return product.displayPrice
        } catch {
            return nil
        }
    }

    public func purchase(id: String) async -> PurchaseOutcome {
        do {
            let products = try await Product.products(for: [id])
            guard let product = products.first else {
                return .failed("App Store 里没有这个商品（\(id)）")
            }
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    return .purchased
                case .unverified:
                    return .failed("交易校验未通过")
                }
            case .userCancelled:
                return .cancelled
            case .pending:
                return .pending
            @unknown default:
                return .failed("未知的购买结果")
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    public func currentEntitlements() async -> Set<String> {
        var owned: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                owned.insert(transaction.productID)
            }
        }
        return owned
    }
}

@MainActor
public final class PurchaseCenter: ObservableObject {

    public struct Row: Identifiable, Equatable {
        public let offer: StoreOffer
        public var price: String?
        public var owned: Bool
        public var id: String { offer.id }
    }

    @Published public private(set) var rows: [Row]
    @Published public private(set) var statusText: String = "正在连 App Store…"
    @Published public private(set) var isBusy = false
    /// 商品目录在 App Store 里查不到时为 true：界面要说实话，不能装作"在加载"。
    @Published public private(set) var catalogMissing = false
    /// 是否已经真的问过 App Store。没问过之前不能把占位价当成售价摆出来
    /// （截图 `ui-18` 就是这么露怯的：状态条还写着"还没连上"，列表里已经有 ¥68）。
    @Published public private(set) var hasLoadedCatalog = false

    private let front: StoreFront

    public init(front: StoreFront) {
        self.front = front
        self.rows = StoreCatalog.offers.map { Row(offer: $0, price: nil, owned: false) }
    }

    public convenience init() {
        self.init(front: StoreKitFront())
    }

    public func refresh() async {
        isBusy = true
        defer {
            isBusy = false
            hasLoadedCatalog = true
        }

        var priced = 0
        for index in rows.indices {
            let id = rows[index].offer.id
            let price = await front.displayPrice(for: id)
            rows[index].price = price
            if price != nil { priced += 1 }
        }
        let owned = await front.currentEntitlements()
        for index in rows.indices {
            rows[index].owned = owned.contains(rows[index].offer.id)
        }

        catalogMissing = priced == 0
        if catalogMissing {
            statusText = "App Store Connect 里还没有创建这 \(StoreCatalog.offers.count) 个商品，价格待上架后确认"
        } else if owned.isEmpty {
            statusText = "已连上 App Store，当前没有已购项目"
        } else {
            statusText = "已拥有 \(owned.count) 项"
        }
    }

    /// 没有真实报价的商品不给买：点下去只会得到一句"App Store 里没有这个商品"，
    /// 那不是用户的问题，不该让用户去踩。
    public func canBuy(_ row: Row) -> Bool {
        hasLoadedCatalog && !isBusy && row.price != nil && !row.owned
    }

    public func buy(_ id: String) async -> String {
        guard let row = rows.first(where: { $0.id == id }) else { return "没有这个商品" }
        isBusy = true
        defer { isBusy = false }

        switch await front.purchase(id: row.offer.id) {
        case .purchased:
            for index in rows.indices where rows[index].id == id {
                rows[index].owned = true
            }
            statusText = "已购买：\(row.offer.displayName)"
            return "已购买：\(row.offer.displayName)"
        case .cancelled:
            return "已取消，没有扣费"
        case .pending:
            return "交易待确认（家长控制或银行验证）"
        case .failed(let reason):
            statusText = "购买失败：\(reason)"
            return "购买失败：\(reason)"
        }
    }

    public func restore() async {
        isBusy = true
        defer { isBusy = false }
        let owned = await front.currentEntitlements()
        for index in rows.indices {
            rows[index].owned = owned.contains(rows[index].offer.id)
        }
        statusText = owned.isEmpty ? "没有可恢复的购买" : "已恢复 \(owned.count) 项"
    }

    /// 只展示两种价：App Store 给的真实价，或者"价格待确认"。
    /// 目录里的占位价永不单独出现在价格位——它只能出现在说明文字里当预期档位。
    public func priceText(for row: Row) -> String {
        if !hasLoadedCatalog { return "查询中…" }
        return row.price ?? "价格待确认"
    }
}
