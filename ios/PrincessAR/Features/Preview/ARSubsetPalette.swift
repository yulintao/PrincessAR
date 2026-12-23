import Foundation

/// 真机 AR 那份全精度资产的材质子集表。
///
/// 为什么要单独一张表：AR 走 PrincessAnastasia.usdz（772 关节、34 个子集），
/// 预览舞台走 PrincessAnastasiaPreview.usdz（无骨骼、33 个子集）。两张表
/// **数量不同、顺序也不同**——旧代码拿预览表的下标去认 AR 资产的名字，
/// 从第 12 个子集开始整体错位，于是"换装"在真机上把裙边涂成皮肤色。
///
/// 顺序 = USDZ 里 geomSubset 的顺序 = RealityKit model.materials 的下标，
/// 由 tools/usd_export/probe_eyes.py 从资产里读出，改资产必须同步重新生成。
public enum ARSubsetPalette {
    public static let expectedSlotCount = 34

    public static let names: [String] = [
        "颜",
        "颜2",
        "睫眉",
        "口舌",
        "齿",
        "白目",
        "目",
        "目光",
        "星目",
        "照れ",
        "前髪",
        "髮",
        "饰",
        "体",
        "体s",
        "肌",
        "肌2",
        "体饰",
        "体饰2",
        "体饰3",
        "裙",
        "裙1",
        "裙2",
        "裙2内",
        "裙饰2",
        "裙饰4",
        "裙饰5",
        "毛领",
        "毛领2",
        "髮饰2",
        "髮饰",
        "裙3",
        "披风",
        "髮_"
    ]
}