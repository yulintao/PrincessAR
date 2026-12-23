//
//  CameraShot.swift
//  PrincessAR
//
//  舞台机位：全身 / 特写。
//
//  为什么单独做一档：这台预览舞台是"看不出眼睛好不好看"的机位——1.6 m 的人
//  在手机竖屏里只有几百像素高，眼睛占十几个像素，改虹膜颜色、加眼神光全看不出来。
//  特写机位把相机推到 0.85 m、抬到眉眼高度，脸占满画面，才谈得上"验收美观度"。
//  真机上同理：用户想看清楚她的脸，也得有个可以推近的镜头。
//

import Foundation

public enum CameraShot: Int, CaseIterable {
    case fullBody = 0
    case closeUp = 1

    public var displayName: String {
        switch self {
        case .fullBody: return "全身"
        case .closeUp: return "特写"
        }
    }

    public var next: CameraShot {
        CameraShot(rawValue: (rawValue + 1) % CameraShot.allCases.count) ?? .fullBody
    }
}
