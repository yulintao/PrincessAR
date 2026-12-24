"""Turn the subset colour dump into the palette the iOS preview stage paints with.

The asset itself is nearly monochrome (ice blue / white / skin), which reads as
"one flat costume" on a phone screen. This script keeps the subset ORDER from the
usdz (that is the order RealityKit builds the mesh parts in) but assigns each
subset a curated costume colour, so the bodice, overskirt, trims, crown and hair
are visually distinct layers instead of one pale mass.

Usage:
    python tools/usd_export/make_preview_palette.py \
        --json assets/intermediate/reports/preview_palette.json \
        --swift ios/PrincessAR/Features/Preview/PreviewPalette.swift
"""

from __future__ import annotations

import argparse
import json
import os

# 冰原公主的配色方案：深蓝打底、冰蓝外裙、金饰、银发、冰晶冠。
# 键是子集名（PMX 材质名），按"最长前缀优先"匹配。
COSTUME = {
    "白发": [0.90, 0.93, 1.00],
    "毛领": [0.97, 0.98, 1.00],
    "披风": [0.42, 0.55, 0.90],
    "冰冠": [0.70, 0.91, 1.00],
    "头饰": [0.60, 0.84, 1.00],
    "髮饰": [0.95, 0.80, 0.42],
    "发饰": [0.95, 0.80, 0.42],
    "饰": [0.95, 0.80, 0.42],
    "裙2内": [0.30, 0.45, 0.80],
    "裙2": [0.55, 0.72, 0.97],
    "裙3": [0.08, 0.13, 0.32],
    "裙1": [0.17, 0.25, 0.52],
    "裙": [0.33, 0.46, 0.78],
    "体饰": [0.25, 0.35, 0.66],
    "体s": [0.90, 0.72, 0.62],
    "体": [0.96, 0.80, 0.72],
    "肌": [0.96, 0.82, 0.74],
    "颜": [0.96, 0.82, 0.74],
    "照れ": [0.96, 0.68, 0.68],
    # 眼睛：过去"目光"整片纯白 → 屏幕上就是两个空洞的白块。改成：
    # 白目=干净的白、目=深蓝虹膜、目光=盖住整只眼的浅蓝虹膜釉、星目=一点高光。
    "目光": [0.42, 0.60, 0.95],
    "星目": [0.98, 0.99, 1.00],
    "白目": [0.97, 0.98, 1.00],
    "目": [0.10, 0.26, 0.68],
    "睫眉": [0.14, 0.16, 0.28],
    "齿": [0.99, 0.99, 0.99],
    "口舌": [0.84, 0.44, 0.50],
    "髮": [0.90, 0.93, 1.00],
    "髪": [0.90, 0.93, 1.00],
    "前髪": [0.92, 0.95, 1.00],
}

ROUGHNESS = {
    "冰冠": 0.25,
    "头饰": 0.30,
    "髮饰": 0.35,
    "发饰": 0.35,
    "饰": 0.35,
    "目": 0.12,
    "白目": 0.18,
    "目光": 0.18,
    "星目": 0.10,
    "齿": 0.25,
    "毛领": 0.90,
    "披风": 0.55,
    "裙": 0.70,
}


def pick(name: str):
    """Longest-prefix match so 裙2内 beats 裙2 beats 裙."""
    stripped = name.replace("_flat", "")
    best = None
    for key in COSTUME:
        if stripped.startswith(key) and (best is None or len(key) > len(best)):
            best = key
    if best is None:
        return [0.90, 0.92, 0.97], 0.6
    return COSTUME[best], ROUGHNESS.get(best, 0.6)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--json", required=True)
    parser.add_argument("--swift", required=True)
    args = parser.parse_args()

    with open(args.json, encoding="utf-8") as fh:
        payload = json.load(fh)

    lines = []
    for index, entry in enumerate(payload["entries"]):
        colour, roughness = pick(entry["subset"])
        r, g, b = colour
        lines.append(
            f"        Slot(name: \"{entry['subset']}\", "
            f"red: {r:.3f}, green: {g:.3f}, blue: {b:.3f}, roughness: {roughness:.2f}),"
        )

    swift = f'''import UIKit

/// 预览舞台上公主的配色表。
///
/// 来源：`tools/usd_export/dump_palette.py` 按 `.usdz` 里**子集的顺序**导出各子集原名，
/// 再经 `tools/usd_export/make_preview_palette.py` 按子集名换成一条"冰原公主"的配色
/// （深蓝打底 / 冰蓝外裙 / 金饰 / 银发 / 冰晶冠）。
///
/// 为什么要这张表：资产本身几乎是单色的（冰蓝 + 白 + 肤），整身涂同一个颜色会
/// 变成"一团白"，看不出服装层次；而运行时拿不到子集名，只能按下标对应。
/// 顺序必须和 usdz 里的 `geomSubsets` 顺序一致，生成脚本保证这一点。
enum PreviewPalette {{

    struct Slot {{
        let name: String
        let red: CGFloat
        let green: CGFloat
        let blue: CGFloat
        let roughness: CGFloat

        var color: UIColor {{
            UIColor(red: red, green: green, blue: blue, alpha: 1)
        }}
    }}

    static let expectedSlotCount = {len(payload["entries"])}

    static let slots: [Slot] = [
{chr(10).join(lines)}
    ]
}}
'''
    os.makedirs(os.path.dirname(os.path.abspath(args.swift)), exist_ok=True)
    with open(args.swift, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(swift)
    print(f"[palette] wrote {len(lines)} slots -> {args.swift}")


if __name__ == "__main__":
    main()


