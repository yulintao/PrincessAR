//
//  CameraChoreography.swift
//  PrincessAR
//
//  场次镜头谱：把"这段戏该怎么拍"写成一串镜头，而不是让用户一个个点运镜。
//
//  为什么需要这一层：导演层（`CameraDirector`）解决的是"一个镜头怎么动"，
//  但真正的镜头语言是**镜头之间的关系**——远景交代场地、摇镜去找来路、
//  推近确认情绪、环绕露出关系、拉远收尾。单个运镜再准，串不起来还是散的。
//  所以这里按场次（入场 / 上车 / 驱车 / 跳舞）给出镜头序列：
//  每个镜头 = 景别（看多近）+ 运镜（怎么过去）+ 停留（停多久）。
//
//  纯值、无定时器：序列能被单测逐条核对，真正的播放交给 `CameraRig`。
//

import Foundation

/// 场次节拍：App 里发生的四段戏。
enum CameraBeat: String, CaseIterable {
    case entrance   // 马车入场
    case board      // 走到车边、踏板上车
    case drive      // 驱车前行
    case dance      // 跳舞

    var displayName: String {
        switch self {
        case .entrance: return "入场"
        case .board: return "上车"
        case .drive: return "驱车"
        case .dance: return "起舞"
        }
    }
}

/// 一个镜头：景别 + 运镜 + 停留。
struct ShotSetup: Equatable {
    var framing: CameraFraming
    /// 从这一档景别出发的运镜；nil 表示"这一镜就是静止的定场"。
    var move: CameraMoveKind?
    /// 运镜播完后的停留秒数。0 表示立刻切下一镜（硬切，用于节奏快的段落）。
    var hold: TimeInterval
    /// 这一镜把机位重锚到哪（新的"主体点"）。
    /// 公主走到车边之后，机位还钉在原点，她就会被挤到画面边缘、马车被右缘裁掉——
    /// 补上「跟」的唯一办法就是让主体点跟着她走。
    var focus: SIMD3<Float>?

    init(_ framing: CameraFraming, _ move: CameraMoveKind? = nil,
         hold: TimeInterval = 0.6, focus: SIMD3<Float>? = nil) {
        self.framing = framing
        self.move = move
        self.hold = max(0, hold)
        self.focus = focus
    }
}

/// 一条镜头序列的回放状态。推进与结束判断都在这里，测试不用碰 UI。
struct CameraSequence {
    var shots: [ShotSetup]
    private(set) var index: Int = 0

    init(_ shots: [ShotSetup]) {
        self.shots = shots
    }

    var current: ShotSetup? { shots.indices.contains(index) ? shots[index] : nil }
    var isFinished: Bool { index >= shots.count }
    /// 还有几镜没拍（含当前这一镜）。
    var remaining: Int { max(0, shots.count - index) }

    mutating func advance() { index += 1 }
}

enum CameraChoreography {

    /// 四段戏各自的镜头谱。
    ///
    /// 编排原则（按镜头顺序，不按功能罗列）：
    /// 1. **先交代，再靠近**——每段都以远景或全景起幅，观众先知道"人在哪、车在哪"；
    /// 2. **动要有目的**——摇镜是"去找"（找马车来路、找车头方向），环绕是"给关系"
    ///    （人与车门、裙摆与地台），升降是"换视角"而不是为了炫技；
    /// 3. **收在人的脸上**——每段收尾落到中景或近景，情绪才有着落点。
    static func shots(for beat: CameraBeat, focus: SIMD3<Float>? = nil) -> [ShotSetup] {
        switch beat {
        case .entrance:
            // 远景起幅 → 摇向左（车从左后方来）→ 推成中景落在她身上。
            return [
                ShotSetup(.wide, .panLeft, hold: 0.5),
                ShotSetup(.wide, .pushIn, hold: 0.4),
                ShotSetup(.full, .orbit, hold: 0.6),
                ShotSetup(.medium, nil, hold: 1.0)
            ]
        case .board:
            // 环绕给"她与车门"的关系 → 中景跟她的步子 → 退成全景看整车。
            return [
                ShotSetup(.full, .orbit, hold: 0.3),
                ShotSetup(.medium, nil, hold: 1.4, focus: focus),
                ShotSetup(.medium, .pullOut, hold: 0.5, focus: focus)
            ]
        case .drive:
            // 拉远交代"车马要走" → 摇向车头方向 → 升起看整条车道 → 切回她身上收尾。
            // 最后一镜是刻意的：车走了，人留在原地，情绪才落在她脸上而不是空景上。
            return [
                ShotSetup(.full, .pullOut, hold: 0.3),
                ShotSetup(.wide, .panRight, hold: 0.7, focus: focus),
                ShotSetup(.wide, .craneUp, hold: 1.0, focus: focus),
                ShotSetup(.medium, nil, hold: 0.8, focus: focus)
            ]
        case .dance:
            // 环绕看裙摆与地台 → 升到中景换视角 → 推成近景收在表情上。
            return [
                ShotSetup(.full, .orbit, hold: 0.2),
                ShotSetup(.medium, .craneUp, hold: 0.3),
                ShotSetup(.closeUp, .pushIn, hold: 0.8)
            ]
        }
    }

    /// 整段时长（运镜 + 停留）。给"这一镜大概多久"的预估和单测用。
    static func duration(of beat: CameraBeat, director: CameraDirector = CameraDirector()) -> TimeInterval {
        shots(for: beat).reduce(0) { total, shot in
            total + (planDuration(shot, director: director) ?? 0) + shot.hold
        }
    }

    /// 这一镜的运镜时长；没有运镜或这一档到头了就是 0。
    static func planDuration(_ shot: ShotSetup,
                             director: CameraDirector = CameraDirector()) -> TimeInterval? {
        guard let move = shot.move, let plan = director.plan(move, from: shot.framing) else { return nil }
        return plan.duration
    }
}
