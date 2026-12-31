//
//  PrincessBoarding.swift
//  PrincessAR
//
//  用户新诉求："人可以正常走动到马车上，步子要匀称正常"。
//  上一版只有"下车"：马车开到跟前，公主从车门滑出来回到原点，全程脚不落地也没方向。
//  这一版补"上车"：从原点走到车门外侧站定，再踏上踏板进车厢。
//
//  这里只放纯几何/时间逻辑，方便单测；真正驱动实体在 ViewModel 里。
//

import Foundation
import simd

public enum PrincessBoarding {

    /// 默认步速（米/秒）。固定步速而不是固定时长：距离远近不同，
    /// 用固定时长就会出现"走近处慢悠悠、走远处小跑"的忽快忽慢。
    public static let walkSpeed: Float = 0.50

    /// 走到车门前的时长（秒）：距离 ÷ 步速，夹在 1.0…2.6 s 之间。
    public static func walkDuration(forDistance distance: Float) -> Float {
        min(2.6, max(1.0, distance / max(walkSpeed, 0.05)))
    }

    /// 平地上的两点距离（忽略高度）。
    public static func flatDistance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        simd_length(SIMD2<Float>(b.x - a.x, b.z - a.z))
    }

    /// 抬脚踏上踏板的时长。短一点，是"一步跨上去"，不是慢慢浮起来。
    public static let liftDuration: Float = 0.35

    /// 站在车门外侧、离门多远。太近会穿进门框，太远又够不着踏板。
    public static let standGap: Float = 0.34

    /// 车厢地板高度：车轮直径的一半再扣一点，正好是踏板上沿。
    public static func floorHeight(_ geometry: CarriageGeometry) -> Float {
        max(0.12, geometry.wheelRadius * 2 * geometry.carriageScale * 0.72)
    }

    /// 上车后往车厢里再走进去的内缩距离。只站在门口会变成"人贴在车厢外壁上"，
    /// 截图里就是她半个身子挂在车后。
    public static let cabinInset: Float = 0.20

    /// 车厢内的落点：从门中心沿"人→车"方向内缩。
    public static func cabinPoint(door: SIMD3<Float>,
                                  carCenter: SIMD3<Float>,
                                  home: SIMD3<Float>) -> SIMD3<Float> {
        let outside = standPoint(door: door, carCenter: carCenter, home: home)
        let dir = SIMD3<Float>(door.x - outside.x, 0, door.z - outside.z)
        let inward = simd_length(dir) > 1e-4 ? simd_normalize(dir) : SIMD3<Float>(0, 0, 0)
        return SIMD3<Float>(door.x + inward.x * cabinInset, home.y, door.z + inward.z * cabinInset)
    }
    /// 踏板进深（米）。人站在门上，但仍往外让出这一小段，绝不和车壁相交。
    public static let stepDepth: Float = 0.08

    /// 上车后的落点。
    ///
    /// 为什么不是 `cabinPoint`（往车厢里内缩 0.20 m）：车厢是**实心几何体**，
    /// 模型里没有可进入的内部空间。把她塞进去，箱壁就会把她下半身切掉——
    /// 这正是 `ui-26` 那帧"人站在车厢里、腿不见"的原因。
    /// 所以落点放在门外踏板前方（`standGap + stepDepth`），只按踏板上沿抬高，
    /// 观感是"一步踏上马车"，而且永远不会被几何体切开。
    public static func boardedPoint(door: SIMD3<Float>,
                                    carCenter: SIMD3<Float>,
                                    home: SIMD3<Float>) -> SIMD3<Float> {
        let outside = standPoint(door: door, carCenter: carCenter, home: home)
        var outward = SIMD3<Float>(outside.x - door.x, 0, outside.z - door.z)
        if simd_length(outward) < 1e-4 {
            outward = SIMD3<Float>(home.x - door.x, 0, home.z - door.z)
        }
        let dir = simd_length(outward) > 1e-4 ? simd_normalize(outward) : SIMD3<Float>(0, 0, 1)
        return SIMD3<Float>(outside.x + dir.x * stepDepth, home.y, outside.z + dir.z * stepDepth)
    }
    /// 车门外的站立点：从门中心沿"车→人"的水平外向推 `standGap`，
    /// 高度仍落在地面（上台阶是后一段）。
    public static func standPoint(door: SIMD3<Float>,
                                  carCenter: SIMD3<Float>,
                                  home: SIMD3<Float>) -> SIMD3<Float> {
        var outward = SIMD3<Float>(door.x - carCenter.x, 0, door.z - carCenter.z)
        if simd_length(outward) < 1e-4 {
            // 门正好落在车身中心（资源里门贴在侧面中间），退化成"朝公主那边"。
            outward = SIMD3<Float>(home.x - carCenter.x, 0, home.z - carCenter.z)
        }
        let dir = simd_length(outward) > 1e-4 ? simd_normalize(outward) : SIMD3<Float>(0, 0, 1)
        return SIMD3<Float>(door.x + dir.x * standGap, home.y, door.z + dir.z * standGap)
    }

    /// 朝向：模型正面朝 −Z，所以"看向 d"的偏航是 atan2(dx, −dz)。
    /// 之前下车那版根本没写朝向，人一边平移一边保持正面朝镜头，看着像飘。
    public static func facingYaw(lookingAt target: SIMD3<Float>,
                                 from origin: SIMD3<Float>) -> Float {
        let d = target - origin
        if simd_length(SIMD2<Float>(d.x, d.z)) < 1e-4 { return 0 }
        return atan2(d.x, -d.z)
    }

    /// 缓入缓出：起步不窜、到点不撞门。
    public static func progress(_ t: Float) -> Float {
        let clamped = min(max(t, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }

    /// 行走中的位置。`lift` 只在最后一段抬起来，走路时脚一直在地面。
    public static func position(start: SIMD3<Float>,
                                end: SIMD3<Float>,
                                up: Float,
                                progress: Float) -> SIMD3<Float> {
        let p = self.progress(progress)
        return SIMD3<Float>(start.x + (end.x - start.x) * p,
                            start.y + (end.y - start.y) * p + up,
                            start.z + (end.z - start.z) * p)
    }
}
