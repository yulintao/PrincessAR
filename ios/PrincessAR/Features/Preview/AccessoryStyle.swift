//
//  AccessoryStyle.swift
//  PrincessAR
//
//  配饰层：披风 / 毛领 / 发饰。换装换的是颜色，配饰换的是"穿不穿"——
//  这两个维度乘起来才有搭配感，光有三套配色还是"同一件衣服刷三种漆"。
//
//  冰冠与头饰已从资产层删掉（`make_preview_lod.py --drop 头饰,裙饰1,裙饰3,冰冠`）：
//  那两件在低模上没有贴图，只会变成一簇尖刺状的黑角，站在头上比没有更难看。
//  所以这里的可切换配件是剩下的三层，档位仍是四档。
//

import Foundation

public enum Accessory: String, CaseIterable, Identifiable {
    case cloak
    case fur
    case hairOrnament

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cloak: return "披风"
        case .fur: return "毛领"
        case .hairOrnament: return "发饰"
        }
    }

    /// 这个配饰对应调色表里的哪些部位。收起来时这些部位的材质整块压成透明。
    public var parts: [CostumeTheme.Part] {
        switch self {
        case .cloak: return [.cloak]
        case .fur: return [.fur]
        case .hairOrnament: return [.hairOrnament]
        }
    }
}

public struct AccessoryLayout: Equatable {

    public let index: Int

    private static let table: [(title: String, hidden: Set<Accessory>)] = [
        ("全开", []),
        ("无披风", [.cloak]),
        ("无披风·无毛领", [.cloak, .fur]),
        ("素装", [.cloak, .fur, .hairOrnament])
    ]

    public static let all = AccessoryLayout(index: 0)

    public var hidden: Set<Accessory> { Self.table[index].hidden }
    public var title: String { Self.table[index].title }

    public var next: AccessoryLayout {
        AccessoryLayout(index: (index + 1) % Self.table.count)
    }

    /// 这套搭配要不要把某个部位藏起来。
    public func isHidden(_ part: CostumeTheme.Part) -> Bool {
        guard let accessory = part.accessory else { return false }
        return hidden.contains(accessory)
    }

    public static var count: Int { table.count }
}

extension CostumeTheme.Part {
    /// 部位 → 配饰。皮肤、裙、五官这些不是配饰，返回 nil（永远不藏）。
    public var accessory: Accessory? {
        switch self {
        case .cloak: return .cloak
        case .fur: return .fur
        case .hairOrnament: return .hairOrnament
        default: return nil
        }
    }
}
