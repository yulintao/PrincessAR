//
//  OnboardingTips.swift
//  PrincessAR
//
//  首次启动的一次性引导：三条手势说明，点"开始"后写入 UserDefaults，
//  之后不再出现。文案与真实手势一一对应，不吹没做的功能。
//

import Foundation
import SwiftUI

public struct OnboardingStep: Identifiable, Equatable {
    public let id: String
    public let systemImage: String
    public let title: String
    public let detail: String

    public init(id: String, systemImage: String, title: String, detail: String) {
        self.id = id
        self.systemImage = systemImage
        self.title = title
        self.detail = detail
    }
}

public enum OnboardingTips {

    /// 记住"看过引导"的键。带版本号，改版引导时可以换键重来一次。
    public static let seenKey = "com.princessar.onboarding.seen.v1"

    public static let steps: [OnboardingStep] = [
        OnboardingStep(id: "place", systemImage: "hand.tap",
                       title: "点地面放置公主",
                       detail: "先缓慢左右移动手机扫描桌面或地板，出现平面后轻点一下，公主就站在那儿了。"),
        OnboardingStep(id: "orbit", systemImage: "hand.draw",
                       title: "左右拖动环绕，双指缩放",
                       detail: "单指横向拖动可以把公主转到侧面看，双指捏合调整大小。"),
        OnboardingStep(id: "carriage", systemImage: "car.fill",
                       title: "叫一辆马车",
                       detail: "点下方「马车」，马车会从远处驶来、开门，公主下车走到你面前。")
    ]

    /// 是否还该显示引导。默认参数取 standard，测试里换成独立 suite。
    public static func shouldShow(defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: seenKey)
    }

    public static func markSeen(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: seenKey)
    }

    public static func reset(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: seenKey)
    }
}
