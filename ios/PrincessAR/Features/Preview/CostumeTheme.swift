import RealityKit
import UIKit

/// 换装：同一套网格、按子集语义换三套配色。
///
/// 低模（`PrincessAnastasiaPreview.usdz`）没有贴图，只有 36 个材质子集，
/// 所以"她的衣服好不好看"在运行时完全由配色决定。`PreviewPalette` 是"冰原"这一套，
/// 这里再给两套风格不同的：月光（紫银）、暖炉（红金）。三套都只改颜色，
/// 不动网格、不动骨骼，换装是瞬时的，不需要重新加载模型。
public enum CostumeTheme: Int, CaseIterable {
    case iceRealm = 0
    case moonlight = 1
    case ember = 2

    public var displayName: String {
        switch self {
        case .iceRealm: return "冰原"
        case .moonlight: return "月光"
        case .ember: return "暖炉"
        }
    }

    public var next: CostumeTheme {
        CostumeTheme(rawValue: (rawValue + 1) % CostumeTheme.allCases.count) ?? .iceRealm
    }

    /// 子集名 → 身体部位。必须"最长前缀优先"：
    /// `体饰` 是胸衣、`体` 是皮肤；`髮饰` 是发饰、`髮` 是头发；`裙饰` 是裙边、`裙` 是裙子。
    /// 直接 `hasPrefix` 逐条比会把胸衣认成皮肤。
    static func part(forSlotNamed name: String) -> Part? {
        let table: [(String, Part)] = [
            ("白目", .eyeWhite), ("目光", .iris), ("星目", .iris),
            ("睫眉", .brow), ("口舌", .mouth), ("齿", .teeth),
            ("照れ", .blush),
            ("前髪", .hair), ("髮饰", .hairOrnament), ("髮", .hair),
            ("头饰", .headOrnament), ("冰冠", .crown),
            ("体饰", .bodice),
            ("裙2内", .underSkirt), ("裙3", .underSkirt), ("裙1", .underSkirt),
            ("裙饰", .skirtTrim), ("裙", .skirt),
            ("毛领", .fur), ("披风", .cloak),
            ("饰", .gold),
            ("肌", .skin), ("体s", .skinShadow), ("体", .skin), ("颜", .skin),
            ("目", .iris)
        ]
        for (prefix, part) in table where name.hasPrefix(prefix) {
            return part
        }
        return nil
    }

    public enum Part {
        case skin, skinShadow, blush, brow, mouth, teeth, eyeWhite, iris
        case hair, hairOrnament, headOrnament, crown
        case bodice, skirt, skirtTrim, underSkirt, fur, cloak, gold
    }

    /// 场景调子：背景、地台、轮廓光。和配色一起切换，换装才像换了个舞台。
    var stagePalette: (background: UIColor, floor: UIColor, rim: UIColor) {
        switch self {
        case .iceRealm:
            return (UIColor(red: 0.055, green: 0.065, blue: 0.115, alpha: 1),
                    UIColor(white: 0.13, alpha: 1),
                    UIColor(red: 0.62, green: 0.78, blue: 1.00, alpha: 1))
        case .moonlight:
            return (UIColor(red: 0.09, green: 0.06, blue: 0.16, alpha: 1),
                    UIColor(red: 0.15, green: 0.12, blue: 0.20, alpha: 1),
                    UIColor(red: 0.78, green: 0.66, blue: 1.00, alpha: 1))
        case .ember:
            return (UIColor(red: 0.14, green: 0.055, blue: 0.04, alpha: 1),
                    UIColor(red: 0.20, green: 0.11, blue: 0.08, alpha: 1),
                    UIColor(red: 1.00, green: 0.72, blue: 0.42, alpha: 1))
        }
    }

    /// 某一套风格下的颜色。没列到的部位回落到 `PreviewPalette` 的原始颜色。
    func color(for part: Part) -> (red: Double, green: Double, blue: Double) {
        switch self {
        case .iceRealm:
            // 冰原就是原来那套；这里只在"按部位取色"时给代表色，
            // 真正上色走 `slotColor`，直接吃调色表里逐个子集的原值，不做近似。
            switch part {
            case .skin, .skinShadow, .blush: return (0.96, 0.82, 0.74)
            case .brow: return (0.14, 0.16, 0.28)
            case .mouth: return (0.84, 0.44, 0.50)
            case .teeth: return (0.99, 0.99, 0.99)
            case .eyeWhite: return (0.97, 0.98, 1.00)
            case .iris: return (0.10, 0.20, 0.45)
            case .hair: return (0.90, 0.93, 1.00)
            case .hairOrnament, .gold: return (0.95, 0.80, 0.42)
            case .headOrnament: return (0.60, 0.84, 1.00)
            case .crown: return (0.70, 0.91, 1.00)
            case .bodice: return (0.25, 0.35, 0.66)
            case .skirt: return (0.55, 0.72, 0.97)
            case .skirtTrim: return (0.33, 0.46, 0.78)
            case .underSkirt: return (0.08, 0.13, 0.32)
            case .fur: return (0.97, 0.98, 1.00)
            case .cloak: return (0.42, 0.55, 0.90)
            }
        case .moonlight:
            switch part {
            case .skin, .skinShadow, .blush: return (0.94, 0.86, 0.88)
            case .brow: return (0.20, 0.14, 0.28)
            case .mouth: return (0.78, 0.38, 0.52)
            case .teeth: return (0.99, 0.98, 1.00)
            case .eyeWhite: return (0.88, 0.86, 0.96)
            case .iris: return (0.42, 0.24, 0.62)
            case .hair: return (0.86, 0.82, 0.98)
            case .hairOrnament, .gold: return (0.88, 0.86, 0.96)
            case .headOrnament: return (0.74, 0.66, 0.92)
            case .crown: return (0.80, 0.72, 1.00)
            case .bodice: return (0.26, 0.18, 0.42)
            case .skirt: return (0.66, 0.58, 0.92)
            case .skirtTrim: return (0.52, 0.44, 0.80)
            case .underSkirt: return (0.20, 0.14, 0.36)
            case .fur: return (0.96, 0.94, 1.00)
            case .cloak: return (0.48, 0.40, 0.78)
            }
        case .ember:
            switch part {
            case .skin, .skinShadow, .blush: return (0.96, 0.80, 0.70)
            case .brow: return (0.28, 0.12, 0.10)
            case .mouth: return (0.86, 0.32, 0.30)
            case .teeth: return (0.99, 0.96, 0.92)
            case .eyeWhite: return (0.96, 0.88, 0.84)
            case .iris: return (0.62, 0.24, 0.12)
            case .hair: return (0.96, 0.86, 0.70)
            case .hairOrnament, .gold: return (1.00, 0.80, 0.40)
            case .headOrnament: return (0.92, 0.62, 0.28)
            case .crown: return (1.00, 0.72, 0.34)
            case .bodice: return (0.42, 0.11, 0.14)
            case .skirt: return (0.82, 0.32, 0.24)
            case .skirtTrim: return (0.66, 0.20, 0.18)
            case .underSkirt: return (0.30, 0.08, 0.11)
            case .fur: return (0.98, 0.92, 0.86)
            case .cloak: return (0.60, 0.18, 0.16)
            }
        }
    }

    /// 按子集名直接给出该套风格下的颜色；名字认不出来时回落到原调色表对应下标的颜色。
    /// 冰原这一套原样返回调色表的值，保证"默认外观"和之前逐像素一致——
    /// 唯一例外是眼白与瞳仁：调色表里眼白偏灰蓝、瞳仁偏浅，眼睛和肤色糊在一起，
    /// 截图上看像"没有眼睛"，所以这两格统一走 `color(for:)` 的高对比版本。
    func slotColor(name: String, index: Int) -> UIColor {
        let base = PreviewPalette.slots[index % PreviewPalette.slots.count].color
        guard let part = CostumeTheme.part(forSlotNamed: name) else { return base }
        if self == .iceRealm, part != .eyeWhite, part != .iris { return base }
        let c = color(for: part)
        return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
    }
}
