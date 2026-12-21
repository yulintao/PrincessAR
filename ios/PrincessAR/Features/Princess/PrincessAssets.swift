//
//  PrincessAssets.swift
//  PrincessAR
//
//  包里资源名的唯一出處。改文件名只改这里，避免 ViewModel / 测试 / 清单
//  各写一份字符串然后悄悄对不上。
//
//  资源与生成方式：
//    PrincessAnastasia.usdz      PMX → Blender → USDZ（含 60 s 舞蹈动画）
//    PrincessAnastasiaIdle.usdz  只含骨骼 + 2 s 呼吸循环（程序生成）
//    PrincessAnastasiaWalk.usdz  只含骨骼 + 1 s 步态循环（程序生成）
//    ice_princess_theme.wav      60 s 环境音乐（程序合成）
//    Carriage.usdz               马车积木模型（节点可独立旋转：4 轮 + 车门）
//

import Foundation

public enum PrincessAssets {

    /// 带骨骼与舞蹈的完整模型。
    public static let modelName = "PrincessAnastasia"

    /// 预览舞台用的低模（8,349 三角 / 1.33 MB，无骨骼）。
    ///
    /// 为什么单独做一个：完整模型 83,493 三角 / 772 关节，在 iOS 模拟器上
    /// RealityKit 解码超过 120 s（CI 计时日志为证），预览舞台会长时间只有地台。
    /// 真机 AR 仍然用全精度的 `modelName`，这里只服务于"没有 ARKit 的设备"。
    public static let previewModelName = "PrincessAnastasiaPreview"

    /// 独立的待机动作 USDZ（无网格，只驱动同一套骨骼）。
    public static let idleClip = "PrincessAnastasiaIdle"
    /// 独立的行走动作 USDZ。
    public static let walkClip = "PrincessAnastasiaWalk"
    /// 与舞蹈同步播放的音乐。
    public static let danceMusic = "ice_princess_theme"
    /// 马车入场用的积木模型（driving 在 CarriageController 里）。
    public static let carriageModel = "Carriage"

    public static let idleDuration: TimeInterval = 2.0
    public static let walkDuration: TimeInterval = 1.0

    /// 需要预装载的独立动作文件（不预装载会在第一次切动作时掉帧）。
    public static let externalClips = [idleClip, walkClip]
}
