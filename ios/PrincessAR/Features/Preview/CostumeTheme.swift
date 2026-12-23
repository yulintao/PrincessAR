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
            ("白目", .eyeWhite), ("目光", .eyeHighlight), ("星目", .eyeHighlight),
            ("睫眉", .brow), ("口舌", .mouth), ("齿", .teeth),
            ("照れ", .blush),
            ("前髪", .hair), ("髮饰", .hairOrnament), ("髮", .hair),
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
        case skin, skinShadow, blush, brow, mouth, teeth, eyeWhite, iris, eyeHighlight
        case hair, hairOrnament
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

    /// 某一套风格下的颜色。三套都从这里取，未列到的部位回落到 `PreviewPalette` 的兜底色。
    func color(for part: Part) -> (red: Double, green: Double, blue: Double) {
        switch self {
        case .iceRealm:
            switch part {
            case .skin, .skinShadow, .blush: return (0.96, 0.82, 0.74)
            case .brow: return (0.20, 0.22, 0.34)
            case .mouth: return (0.84, 0.44, 0.50)
            case .teeth: return (0.99, 0.99, 0.99)
            case .eyeWhite: return (0.98, 0.99, 1.00)
            case .iris: return (0.16, 0.42, 0.86)
            case .eyeHighlight: return (0.99, 1.00, 1.00)
            case .hair: return (0.90, 0.93, 1.00)
            case .hairOrnament, .gold: return (0.95, 0.80, 0.42)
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
            case .brow: return (0.26, 0.20, 0.34)
            case .mouth: return (0.78, 0.38, 0.52)
            case .teeth: return (0.99, 0.98, 1.00)
            case .eyeWhite: return (0.92, 0.90, 0.98)
            case .iris: return (0.55, 0.36, 0.86)
            case .eyeHighlight: return (1.00, 0.98, 1.00)
            case .hair: return (0.86, 0.82, 0.98)
            case .hairOrnament, .gold: return (0.88, 0.86, 0.96)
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
            case .brow: return (0.32, 0.16, 0.12)
            case .mouth: return (0.86, 0.32, 0.30)
            case .teeth: return (0.99, 0.96, 0.92)
            case .eyeWhite: return (0.97, 0.91, 0.87)
            case .iris: return (0.86, 0.42, 0.18)
            case .eyeHighlight: return (1.00, 0.99, 0.97)
            case .hair: return (0.96, 0.86, 0.70)
            case .hairOrnament, .gold: return (1.00, 0.80, 0.40)
            case .bodice: return (0.42, 0.11, 0.14)
            case .skirt: return (0.82, 0.32, 0.24)
            case .skirtTrim: return (0.66, 0.20, 0.18)
            case .underSkirt: return (0.30, 0.08, 0.11)
            case .fur: return (0.98, 0.92, 0.86)
            case .cloak: return (0.60, 0.18, 0.16)
            }
        }
    }

    /// 部位的材质手感：金属度、粗糙度、是否"不受光"。
    ///
    /// 为什么单靠颜色不够：这套 LOD 里没有贴图，眼睛就是几块平色面片，
    /// 深蓝虹膜 + 深色睫毛在手机屏幕上会糊成"两条黑杠"。没有贴图能救，
    /// 但材质能救一半——
    /// - 虹膜用"低粗糙 + 轻微金属"接住主光，眼球上真的会出现一枚跟着视角走的高光点；
    /// - `目光/星目` 这两个子集本来就是原模型的高光面片，用 **Unlit**（不受光、满色直出）
    ///   才会真的亮。上一版想写 `emissiveColor` 是错的：`SimpleMaterial` 没有这个成员，
    ///   CI 直接 `error: value of type 'SimpleMaterial' has no member 'emissiveColor'`。
    func sheen(for part: Part) -> (metallic: Bool, roughness: Float, unlit: Bool) {
        switch part {
        case .iris:
            return (true, 0.08, false)
        case .eyeHighlight:
            return (false, 0.0, true)
        case .eyeWhite:
            return (false, 0.10, false)
        case .teeth:
            return (false, 0.18, false)
        case .mouth:
            return (false, 0.22, false)
        case .hair:
            return (false, 0.35, false)
        case .gold, .hairOrnament:
            return (true, 0.28, false)
        default:
            return (false, 0.55, false)
        }
    }

    /// 按子集名直接给出该套风格下的颜色；名字认不出来时回落到原调色表对应下标的颜色。
    ///
    /// 三套（包括冰原）都走 `color(for:)` 的部位表，不再直接返回调色表的逐子集原值。
    /// 原因：调色表是从模型材质平均色烘出来的，原模型本身是近乎全白的冰蓝裙子，
    /// 直接吃原值等于"三套都是白的"，而这正是最初"衣服太单调"的由来；
    /// 部位表才是这套观感的设计值，也和换装三套的语义一致。
    /// 调色表只负责"有几个子集、叫什么名字"，以及认不出的子集的兜底颜色。
    func slotColor(name: String, index: Int) -> UIColor {
        let base = PreviewPalette.slots[index % PreviewPalette.slots.count].color
        guard let part = CostumeTheme.part(forSlotNamed: name) else { return base }
        let c = color(for: part)
        return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
    }
}
