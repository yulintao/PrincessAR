import UIKit

/// 预览舞台上公主的配色表。
///
/// 来源：`tools/usd_export/dump_palette.py` 按 `.usdz` 里**子集的顺序**导出各子集原名，
/// 再经 `tools/usd_export/make_preview_palette.py` 按子集名换成一条"冰原公主"的配色
/// （深蓝打底 / 冰蓝外裙 / 金饰 / 银发 / 冰晶冠）。
///
/// 为什么要这张表：资产本身几乎是单色的（冰蓝 + 白 + 肤），整身涂同一个颜色会
/// 变成"一团白"，看不出服装层次；而运行时拿不到子集名，只能按下标对应。
/// 顺序必须和 usdz 里的 `geomSubsets` 顺序一致，生成脚本保证这一点。
enum PreviewPalette {

    struct Slot {
        let name: String
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let roughness: CGFloat

        var color: UIColor {
            UIColor(red: red, green: green, blue: blue, alpha: 1)
        }
    }

    static let expectedSlotCount = 38

    static let slots: [Slot] = [
        Slot(name: "颜_flat", red: 0.960, green: 0.820, blue: 0.740, roughness: 0.60),
        Slot(name: "睫眉_flat", red: 0.140, green: 0.160, blue: 0.280, roughness: 0.60),
        Slot(name: "口舌_flat", red: 0.840, green: 0.440, blue: 0.500, roughness: 0.60),
        Slot(name: "齿_flat", red: 0.990, green: 0.990, blue: 0.990, roughness: 0.25),
        Slot(name: "白目_flat", red: 0.620, green: 0.700, blue: 0.840, roughness: 0.20),
        Slot(name: "目_flat", red: 0.160, green: 0.320, blue: 0.620, roughness: 0.15),
        Slot(name: "目光_flat", red: 1.000, green: 1.000, blue: 1.000, roughness: 0.60),
        Slot(name: "星目_flat", red: 1.000, green: 1.000, blue: 1.000, roughness: 0.60),
        Slot(name: "照れ_flat", red: 0.960, green: 0.680, blue: 0.680, roughness: 0.60),
        Slot(name: "前髪_flat", red: 0.920, green: 0.950, blue: 1.000, roughness: 0.60),
        Slot(name: "髮_flat", red: 0.900, green: 0.930, blue: 1.000, roughness: 0.60),
        Slot(name: "头饰_flat", red: 0.600, green: 0.840, blue: 1.000, roughness: 0.30),
        Slot(name: "头饰2_flat", red: 0.600, green: 0.840, blue: 1.000, roughness: 0.30),
        Slot(name: "饰_flat", red: 0.950, green: 0.800, blue: 0.420, roughness: 0.35),
        Slot(name: "体_flat", red: 0.960, green: 0.800, blue: 0.720, roughness: 0.60),
        Slot(name: "体s_flat", red: 0.900, green: 0.720, blue: 0.620, roughness: 0.60),
        Slot(name: "肌_flat", red: 0.960, green: 0.820, blue: 0.740, roughness: 0.60),
        Slot(name: "肌2_flat", red: 0.960, green: 0.820, blue: 0.740, roughness: 0.60),
        Slot(name: "体饰_flat", red: 0.250, green: 0.350, blue: 0.660, roughness: 0.60),
        Slot(name: "体饰2_flat", red: 0.250, green: 0.350, blue: 0.660, roughness: 0.60),
        Slot(name: "体饰3_flat", red: 0.250, green: 0.350, blue: 0.660, roughness: 0.60),
        Slot(name: "裙_flat", red: 0.330, green: 0.460, blue: 0.780, roughness: 0.70),
        Slot(name: "裙1_flat", red: 0.170, green: 0.250, blue: 0.520, roughness: 0.60),
        Slot(name: "裙2_flat", red: 0.550, green: 0.720, blue: 0.970, roughness: 0.60),
        Slot(name: "裙2内_flat", red: 0.300, green: 0.450, blue: 0.800, roughness: 0.60),
        Slot(name: "裙饰2_flat", red: 0.330, green: 0.460, blue: 0.780, roughness: 0.70),
        Slot(name: "裙饰3_flat", red: 0.330, green: 0.460, blue: 0.780, roughness: 0.70),
        Slot(name: "裙饰4_flat", red: 0.330, green: 0.460, blue: 0.780, roughness: 0.70),
        Slot(name: "裙饰5_flat", red: 0.330, green: 0.460, blue: 0.780, roughness: 0.70),
        Slot(name: "毛领_flat", red: 0.970, green: 0.980, blue: 1.000, roughness: 0.90),
        Slot(name: "毛领2_flat", red: 0.970, green: 0.980, blue: 1.000, roughness: 0.90),
        Slot(name: "裙饰1_flat", red: 0.330, green: 0.460, blue: 0.780, roughness: 0.70),
        Slot(name: "髮饰2_flat", red: 0.950, green: 0.800, blue: 0.420, roughness: 0.35),
        Slot(name: "髮饰_flat", red: 0.950, green: 0.800, blue: 0.420, roughness: 0.35),
        Slot(name: "裙3_flat", red: 0.080, green: 0.130, blue: 0.320, roughness: 0.60),
        Slot(name: "披风_flat", red: 0.420, green: 0.550, blue: 0.900, roughness: 0.55),
        Slot(name: "冰冠_flat", red: 0.700, green: 0.910, blue: 1.000, roughness: 0.25),
        Slot(name: "髮__flat", red: 0.900, green: 0.930, blue: 1.000, roughness: 0.60),
    ]
}
