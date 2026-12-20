//
//  AudioFade.swift
//  PrincessAR
//
//  淡入淡出的纯数学层：给一段"从 A 到 B"的音量插值，和 `HorseGait`、
//  `CarriageMotion` 一样不依赖任何播放器，所以能在模拟器里逐点断言。
//

import Foundation

public enum AudioFade {

    /// §4.6 要的淡入淡出时长。0.6 s 够听出"渐起"，又不至于让人等。
    public static let duration: TimeInterval = 0.6

    /// 平滑曲线（smoothstep）。线性插值在两端听感上会"突然开始/突然断"，
    /// smoothstep 在 0 和 1 处斜率为 0，耳朵听到的是真正的渐入渐出。
    public static func curve(_ progress: Float) -> Float {
        let p = min(max(progress, 0), 1)
        return p * p * (3 - 2 * p)
    }

    /// progress 0…1 时，音量应该在 start 与 end 之间的哪个值。
    public static func volume(from start: Float, to end: Float, progress: Float) -> Float {
        let s = min(max(start, 0), 1)
        let e = min(max(end, 0), 1)
        return s + (e - s) * curve(progress)
    }
}
