//
//  PreviewStageError.swift
//  PrincessAR
//
//  预览舞台的"拒绝"要有名字。状态机拒绝迁移时如果不抛，界面就停在
//  "正在把公主立到舞台上…"，而所有按钮都是灰的——用户只会觉得点了没反应。
//

import Foundation

public enum PreviewStageError: Error, CustomStringConvertible {

    case transitionRefused(from: SceneState, to: SceneState)

    public var description: String {
        switch self {
        case .transitionRefused(let from, let to):
            return "场景状态不允许 \(from) → \(to)"
        }
    }
}
