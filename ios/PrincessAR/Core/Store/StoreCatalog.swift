//
//  StoreCatalog.swift
//  PrincessAR
//
//  内购商品目录。App 本体免费，四个商品：一次买断、服饰扩展包、月订阅、年订阅。
//  这里只声明"有哪些商品、卖什么"，价格与可用性一律以 App Store 返回为准，
//  代码里不带任何硬编码的"最终售价"——真正的价格只能在 App Store Connect 里配。
//

import Foundation

public enum StoreProductKind: String, Codable {
    case nonConsumable
    case autoRenewable
}

public struct StoreOffer: Identifiable, Equatable {
    public let id: String
    public let displayName: String
    public let detail: String
    public let kind: StoreProductKind
    /// 兜底展示价：只在 App Store 查不到商品时用于占位，界面必须同时标明"价格待确认"。
    public let placeholderPrice: String

    public init(id: String, displayName: String, detail: String,
                kind: StoreProductKind, placeholderPrice: String) {
        self.id = id
        self.displayName = displayName
        self.detail = detail
        self.kind = kind
        self.placeholderPrice = placeholderPrice
    }
}

public enum StoreCatalog {
    /// 商品 ID 统一前缀。用户明确要求"商品 ID 用新前缀"，不要沿用旧工程里的 bundle 前缀。
    public static let prefix = "com.princessar.app."

    public static let offers: [StoreOffer] = [
        StoreOffer(id: prefix + "pro.full",
                   displayName: "完整版",
                   detail: "一次买断，解锁后续追加的动作与服饰扩展",
                   kind: .nonConsumable,
                   placeholderPrice: "¥68"),
        StoreOffer(id: prefix + "costume.pack",
                   displayName: "服饰扩展包",
                   detail: "追加的配色与配饰（当前版本内容仍在扩充中）",
                   kind: .nonConsumable,
                   placeholderPrice: "¥28"),
        StoreOffer(id: prefix + "sub.monthly",
                   displayName: "月度订阅",
                   detail: "按月续订，订阅期内持续解锁扩展内容",
                   kind: .autoRenewable,
                   placeholderPrice: "¥25/月"),
        StoreOffer(id: prefix + "sub.yearly",
                   displayName: "年度订阅",
                   detail: "按年续订，中国大陆档位为人民币 198 元",
                   kind: .autoRenewable,
                   placeholderPrice: "¥198/年")
    ]

    public static var productIDs: [String] { offers.map(\.id) }

    public static func offer(for id: String) -> StoreOffer? {
        offers.first { $0.id == id }
    }

    /// 年订阅的中国大陆档位。这里只用于文案与测试断言，不参与实际扣费。
    public static let yearlyChinaMainlandPrice = 198

    public static var displayCount: String { "\(offers.count) 个内购商品" }
}
