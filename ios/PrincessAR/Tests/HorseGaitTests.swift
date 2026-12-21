//
//  HorseGaitTests.swift
//  PrincessAR-Tests
//
//  马匹步态是纯函数层：不碰 RealityKit，所以"停稳后腿有没有停"、
//  "对角步对不对"都能在模拟器里断言。
//

import XCTest
@testable import PrincessAR

final class HorseGaitTests: XCTestCase {

    private let geometry = HorseGeometry()

    func testZeroSpeedKeepsLegsStill() {
        // 停稳（速度为 0）时四条腿必须回零，否则马会在原地踏步。
        let pose = HorseGait.pose(distance: 3.4, speed: 0, geometry: geometry)
        XCTAssertEqual(pose, HorsePose.rest)
    }

    func testAmplitudeTracksSpeed() {
        XCTAssertEqual(HorseGait.amplitude(speed: 0, geometry: geometry), 0)
        // 半速 0.7 m/s 落在慢步区间，所以摆幅 = 幅度 × 0.5 × 慢步系数。
        let half = HorseGait.amplitude(speed: geometry.nominalSpeed / 2, geometry: geometry)
        XCTAssertEqual(HorseGait.gait(speed: geometry.nominalSpeed / 2, geometry: geometry), .walk)
        XCTAssertEqual(half, geometry.legAmplitude / 2 * geometry.walkAmplitudeFactor,
                       accuracy: 1e-5)
        // 小跑区间里半速（0.9 m/s，高于切档阈值）不带慢步系数。
        let trotHalfSpeed = geometry.walkTrotSpeed + (geometry.nominalSpeed - geometry.walkTrotSpeed) / 2
        let trotHalf = HorseGait.amplitude(speed: trotHalfSpeed, geometry: geometry)
        XCTAssertEqual(trotHalf, geometry.legAmplitude * (trotHalfSpeed / geometry.nominalSpeed),
                       accuracy: 1e-5)
        let full = HorseGait.amplitude(speed: geometry.nominalSpeed * 2, geometry: geometry)
        XCTAssertEqual(full, geometry.legAmplitude, accuracy: 1e-5,
                       "超过额定速度也不该放大到夸张")
    }

    func testTrotIsDiagonal() {
        // 小跑是"对角步"：左前与右后同相，右前与左后同相，且前后互为反相。
        for step in 0...10 {
            let distance = geometry.strideLength * Float(step) / 10
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            XCTAssertEqual(pose.legFrontLeft, pose.legRearRight, accuracy: 1e-6,
                           "左前与右后必须同相")
            XCTAssertEqual(pose.legFrontRight, pose.legRearLeft, accuracy: 1e-6,
                           "右前与左后必须同相")
            XCTAssertEqual(pose.legFrontLeft, -pose.legFrontRight, accuracy: 1e-5,
                           "两条前腿必须反相")
        }
    }

    func testStrideLengthClosesTheCycle() {
        // 走一个步幅距离，姿态应当回到起点（sin 的整周期）。
        let start = HorseGait.pose(distance: 0, speed: geometry.nominalSpeed, geometry: geometry)
        let oneStride = HorseGait.pose(distance: geometry.strideLength,
                                       speed: geometry.nominalSpeed, geometry: geometry)
        XCTAssertEqual(start.legFrontLeft, 0, accuracy: 1e-5)
        XCTAssertEqual(oneStride.legFrontLeft, 0, accuracy: 1e-4)
        XCTAssertEqual(oneStride.legFrontLeft, start.legFrontLeft, accuracy: 1e-4)
        // 四分之一个步幅处是 sin 的峰值，应当是摆到最大的时刻。
        let quarter = HorseGait.pose(distance: geometry.strideLength / 4,
                                     speed: geometry.nominalSpeed, geometry: geometry)
        XCTAssertEqual(abs(quarter.legFrontLeft), geometry.legAmplitude, accuracy: 1e-4)
    }

    func testLegsMoveWithDistanceNotWithTime() {
        // 同样的距离、不同的速度，相位必须一致——步态只跟"走了多远"绑。
        let slow = HorseGait.pose(distance: 0.8, speed: 0.4, geometry: geometry)
        let fast = HorseGait.pose(distance: 0.8, speed: geometry.nominalSpeed, geometry: geometry)
        let slowRatio = slow.legFrontLeft / max(slow.legFrontRight, 1e-6)
        let fastRatio = fast.legFrontLeft / max(fast.legFrontRight, 1e-6)
        XCTAssertEqual(slowRatio, fastRatio, accuracy: 1e-3,
                       "相位相同就应该是同一个摆动比例")
        XCTAssertLessThan(abs(slow.legFrontLeft), abs(fast.legFrontLeft),
                          "慢速时摆幅必须更小")
    }

    func testGaitSwitchesBetweenWalkAndTrot() {
        XCTAssertEqual(HorseGait.gait(speed: 0, geometry: geometry), .standing)
        XCTAssertEqual(HorseGait.gait(speed: geometry.walkTrotSpeed * 0.5,
                                      geometry: geometry), .walk)
        XCTAssertEqual(HorseGait.gait(speed: geometry.walkTrotSpeed,
                                      geometry: geometry), .trot)
        XCTAssertEqual(HorseGait.gait(speed: geometry.nominalSpeed,
                                      geometry: geometry), .trot)
    }

    func testWalkIsFourBeat() {
        // 慢步是四拍：四条腿在同一时刻不应当只有两种取值（那是对角步）。
        let speed = geometry.walkTrotSpeed * 0.5
        let pose = HorseGait.pose(distance: geometry.strideLength * 0.13,
                                  speed: speed, geometry: geometry)
        let angles = [pose.legFrontLeft, pose.legFrontRight,
                      pose.legRearLeft, pose.legRearRight].map { ($0 * 1000).rounded() / 1000 }
        XCTAssertEqual(Set(angles).count, 4, "四拍步四条腿相位必须两两不同：\(angles)")
        XCTAssertLessThan(abs(pose.legFrontLeft), geometry.legAmplitude,
                          "慢步摆幅要小于小跑")
    }

    func testKneeOnlyFoldsWhenLegSwingsForward() {
        // 抬蹄：腿向前摆的那半圈折膝，向后蹬地的半圈必须伸直，
        // 否则马蹄会一直悬空、像在滑行。
        for step in 0...11 {
            let distance = geometry.strideLength * Float(step) / 12
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            if pose.legFrontLeft > 1e-4 {
                XCTAssertLessThan(pose.kneeFrontLeft, -1e-4,
                                  "前摆时必须折膝（负角度）")
            } else if pose.legFrontLeft < -1e-4 {
                XCTAssertEqual(pose.kneeFrontLeft, 0, accuracy: 1e-6,
                               "后蹬时必须伸直")
            }
            XCTAssertLessThanOrEqual(pose.kneeFrontLeft, 1e-6)
            XCTAssertGreaterThanOrEqual(pose.kneeFrontLeft, -geometry.kneeAmplitude - 1e-5)
        }
    }

    func testHoofCancelsLegAndKneeRotation() {
        // 蹄子找平：蹄角 ≈ -(腿角 + 膝角) × 系数。所以"腿抬起来 + 膝折下去"
        // 两笔互相抵消，落地那一刻蹄面才接近水平，不会像斜插的帽子。
        for step in 0...11 {
            let distance = geometry.strideLength * Float(step) / 12
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            let expected = -(pose.legFrontLeft + pose.kneeFrontLeft) * geometry.hoofCompensation
            XCTAssertEqual(pose.hoofFrontLeft, expected, accuracy: 1e-5)
            let expectedRear = -(pose.legRearRight + pose.kneeRearRight) * geometry.hoofCompensation
            XCTAssertEqual(pose.hoofRearRight, expectedRear, accuracy: 1e-5)
        }
        // 站着不动时蹄角必须是 0（否则马站在地上蹄子还是歪的）。
        XCTAssertEqual(HorseGait.pose(distance: 1.2, speed: 0, geometry: geometry), HorsePose.rest)
    }

    func testHoofStaysFlatWhileStandingHalfOfTheStride() {
        // 后蹬半圈膝是伸直的，腿角最大 → 蹄角应当是正的（蹄尖压向地面），
        // 这样蹄面才不会跟着腿往前翘。
        let pose = HorseGait.pose(distance: geometry.strideLength * 0.75,
                                  speed: geometry.nominalSpeed, geometry: geometry)
        XCTAssertLessThan(pose.legFrontLeft, 0, "四分之三周期处前左腿应当在后蹬位置")
        XCTAssertEqual(pose.kneeFrontLeft, 0, accuracy: 1e-6)
        XCTAssertGreaterThan(pose.hoofFrontLeft, 0, "后蹬时蹄要找平，蹄尖向下")
    }

    func testHeadNodsTwicePerStride() {
        // 点头频率是腿的一倍（每落一次蹄点一次），且幅度按 headNodFactor 缩放。
        for step in 0...11 {
            let distance = geometry.strideLength * Float(step) / 12
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            let expected = HorseGait.amplitude(speed: geometry.nominalSpeed, geometry: geometry)
                * geometry.headNodFactor * sin(2 * HorseGait.phase(distance: distance, geometry: geometry))
            XCTAssertEqual(pose.head, expected, accuracy: 1e-5)
            XCTAssertLessThanOrEqual(abs(pose.head),
                                     geometry.legAmplitude * geometry.headNodFactor + 1e-5)
        }
    }

    // MARK: - 减速收步（HorseSpeedSmoother）

    func testBodyLiftBobsTwicePerStride() {
        // 马身上下起伏：一个步幅两拍，且只在向下沉（不会把马"抬离地面"）。
        var lows: [Float] = []
        for step in 0...40 {
            let distance = geometry.strideLength * Float(step) / 40
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            lows.append(pose.bodyLift)
            XCTAssertLessThanOrEqual(pose.bodyLift, 1e-6, "起伏只能向下沉")
            XCTAssertGreaterThanOrEqual(pose.bodyLift, -geometry.bodyBobAmplitude - 1e-6,
                                        "下沉幅度不能超过配置")
        }
        // 0、半步幅、整步幅处 abs(sin)=0，马身回到静止高度（不是最低点）。
        XCTAssertEqual(lows[0], 0, accuracy: 1e-5)
        XCTAssertEqual(lows[20], 0, accuracy: 1e-5)
        XCTAssertEqual(lows[40], 0, accuracy: 1e-5)
        // 四分之一、四分之三步幅是起伏峰值。
        XCTAssertEqual(lows[10], -geometry.bodyBobAmplitude, accuracy: 1e-4)
        XCTAssertEqual(lows[30], -geometry.bodyBobAmplitude, accuracy: 1e-4)
        // 一整个步幅内出现两个"最低点"，即两拍。
        let deep = lows.filter { $0 <= -geometry.bodyBobAmplitude + 1e-3 }
        XCTAssertGreaterThan(deep.count, 2, "一个步幅里要有两段贴到最低")
    }

    func testBodyLiftIsZeroWhileStandingAndScalesWithSpeed() {
        // 停稳时身体不该还在抖；半速时起伏幅度也跟着减半。
        XCTAssertEqual(HorseGait.pose(distance: 0, speed: 0, geometry: geometry).bodyLift, 0)
        let quarterDistance = geometry.strideLength / 4
        let full = HorseGait.pose(distance: quarterDistance, speed: geometry.nominalSpeed,
                                  geometry: geometry).bodyLift
        let trotHalf = geometry.walkTrotSpeed + (geometry.nominalSpeed - geometry.walkTrotSpeed) / 2
        let half = HorseGait.pose(distance: quarterDistance, speed: trotHalf,
                                  geometry: geometry).bodyLift
        XCTAssertLessThan(abs(half), abs(full) + 1e-5, "慢下来起伏要更小")
        XCTAssertGreaterThan(abs(half), 0.2 * abs(full), "但不能完全没有")
    }

    func testBodyPitchLeansForwardWithSpeedAndNeverLifts() {
        // 拉车时整段躯干前低后高：满速时俯仰角 = −最大幅度（叠加摆动后最多 −1.25 倍），
        // 永远为负（不会"仰头"），静止时归零。
        XCTAssertEqual(HorseGait.pose(distance: 0, speed: 0, geometry: geometry).bodyPitch, 0)
        var minimum: Float = 0
        for step in 0...40 {
            let distance = geometry.strideLength * Float(step) / 40
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            XCTAssertLessThanOrEqual(pose.bodyPitch, 1e-6, "俯仰只能低头，不能仰头")
            minimum = min(minimum, pose.bodyPitch)
        }
        XCTAssertGreaterThanOrEqual(minimum,
                                    -geometry.bodyPitchAmplitude * (1 + geometry.bodyPitchBobFactor) - 1e-5,
                                    "低头幅度不能超过幅度 × (1 + 摆动系数)")
        // 半个步幅处 sin(p) = 0，只剩速度那部分低头。
        let half = HorseGait.pose(distance: geometry.strideLength / 2,
                                  speed: geometry.nominalSpeed, geometry: geometry)
        XCTAssertEqual(half.bodyPitch, -geometry.bodyPitchAmplitude, accuracy: 1e-4)
    }

    func testBodyPitchShrinksWithSpeed() {
        // 走慢时不该像全速那样使劲低头。
        let quarterDistance = geometry.strideLength / 4
        let full = HorseGait.pose(distance: quarterDistance, speed: geometry.nominalSpeed,
                                  geometry: geometry).bodyPitch
        let trotHalf = geometry.walkTrotSpeed + (geometry.nominalSpeed - geometry.walkTrotSpeed) / 2
        let half = HorseGait.pose(distance: quarterDistance, speed: trotHalf,
                                  geometry: geometry).bodyPitch
        XCTAssertLessThan(abs(half), abs(full) + 1e-5, "慢下来低头要更少")
        XCTAssertGreaterThan(abs(half), 0.2 * abs(full), "但仍要看得见")
    }

    func testManeLagsBehindTheNeck() {
        // 鬃毛是次级运动：不是 `sin(p)` 而是 `sin(p − lag)`，所以它到峰值更晚。
        XCTAssertEqual(HorseGait.pose(distance: 0, speed: 0, geometry: geometry).mane, 0,
                       "停稳时鬃毛不能自己晃")
        var manePeakIndex = -1
        var neckPeakIndex = -1
        var manePeak: Float = -1
        var neckPeak: Float = -1
        let samples = 60
        for step in 0...samples {
            let distance = geometry.strideLength * Float(step) / Float(samples)
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            if pose.mane > manePeak { manePeak = pose.mane; manePeakIndex = step }
            if pose.neck > neckPeak { neckPeak = pose.neck; neckPeakIndex = step }
            XCTAssertLessThanOrEqual(abs(pose.mane),
                                     geometry.maneAmplitude + 1e-5, "鬃毛幅度不能超过配置")
        }
        XCTAssertGreaterThan(manePeakIndex, neckPeakIndex, "鬃毛必须比脖子晚到峰值")
    }

    func testManeScalesWithSpeed() {
        // 慢走时鬃毛也几乎不甩，跑起来才看得见。
        let quarterDistance = geometry.strideLength / 4
        let full = abs(HorseGait.pose(distance: quarterDistance, speed: geometry.nominalSpeed,
                                      geometry: geometry).mane)
        let trotHalf = geometry.walkTrotSpeed + (geometry.nominalSpeed - geometry.walkTrotSpeed) / 2
        let half = abs(HorseGait.pose(distance: quarterDistance, speed: trotHalf,
                                      geometry: geometry).mane)
        XCTAssertLessThan(half, full + 1e-5, "慢下来鬃毛摆动要更小")
        XCTAssertGreaterThan(half, 0.2 * full, "但不能完全没有")
    }

    func testTailTipLagsAndLiftsWithThePitch() {
        // 尾梢两件事：比根段更晚到峰值；抬头角由俯仰耦合，且低头时向上。
        let rest = HorseGait.pose(distance: 0, speed: 0, geometry: geometry)
        XCTAssertEqual(rest.tailTip, 0)
        XCTAssertEqual(rest.tailDroop, 0)

        var tipPeakIndex = -1
        var rootPeakIndex = -1
        var tipPeak: Float = -1
        var rootPeak: Float = -1
        let samples = 60
        for step in 0...samples {
            let distance = geometry.strideLength * Float(step) / Float(samples)
            let pose = HorseGait.pose(distance: distance, speed: geometry.nominalSpeed,
                                      geometry: geometry)
            if pose.tailTip > tipPeak { tipPeak = pose.tailTip; tipPeakIndex = step }
            if pose.tail > rootPeak { rootPeak = pose.tail; rootPeakIndex = step }
            XCTAssertLessThanOrEqual(abs(pose.tailTip), geometry.tailTipAmplitude + 1e-5,
                                     "尾梢摆幅不能超过配置")
        }
        XCTAssertGreaterThan(tipPeakIndex, rootPeakIndex, "尾梢必须比根段晚到峰值")
    }

    func testTailDroopIsDrivenByTheBodyPitch() {
        // 俯仰 → 尾梢抬角的耦合必须是一条直线：droop = −pitch × 系数。
        for speed in [geometry.walkTrotSpeed, geometry.nominalSpeed] {
            for step in 0...8 {
                let distance = geometry.strideLength * Float(step) / 8
                let pose = HorseGait.pose(distance: distance, speed: speed, geometry: geometry)
                XCTAssertEqual(pose.tailDroop,
                               -pose.bodyPitch * geometry.tailDroopCoupling, accuracy: 1e-5,
                               "尾梢抬起必须只由俯仰决定")
                XCTAssertGreaterThan(pose.tailDroop, 0, "低头时尾梢应当向上")
            }
        }
    }

    func testEarsFlickIndependentlyAndRarely() {
        // 耳朵不是正弦：一个周期里只有很窄的一段有值，观感才是"抽一下"。
        let width = geometry.earFlickWidth
        let leftPeak = HorseGait.earFlick(time: width / 2, offset: 0, geometry: geometry)
        XCTAssertEqual(leftPeak, geometry.earFlickAmplitude, accuracy: 1e-5, "脉冲顶点应是满幅")
        // 同一时刻右耳（相位偏移 0.75 s）还在静默。
        let rightAtLeftPeak = HorseGait.earFlick(time: width / 2,
                                                offset: geometry.earFlickOffsetRight,
                                                geometry: geometry)
        XCTAssertEqual(rightAtLeftPeak, 0, "两只耳朵不能同时抽")

        // 一个周期里"在动"的比例必须很小（脉宽 0.16 s / 周期 1.9 s）。
        var active = 0
        let samples = 190
        for step in 0..<samples {
            let t = Float(step) / Float(samples) * geometry.earFlickPeriod
            if HorseGait.earFlick(time: t, offset: 0, geometry: geometry) > 1e-4 { active += 1 }
        }
        XCTAssertLessThan(Float(active) / Float(samples), 0.15, "耳朵不能一直在抖")

        // 周期性：t 与 t + period 完全一样（否则时间推进久了会漂）。
        for step in 0...10 {
            let t = Float(step) * 0.13
            XCTAssertEqual(HorseGait.earFlick(time: t, offset: 0, geometry: geometry),
                           HorseGait.earFlick(time: t + geometry.earFlickPeriod,
                                              offset: 0, geometry: geometry),
                           accuracy: 1e-5)
        }
    }

    func testEarsStillFlickWhenTheHorseStandsStill() {
        // 站住时四条腿必须归零，但耳朵照样会抽——马不是雕塑。
        let resting = HorseGait.pose(distance: 0, speed: 0, geometry: geometry, time: 0.08)
        XCTAssertEqual(resting.legFrontLeft, 0)
        XCTAssertEqual(resting.tail, 0)
        XCTAssertGreaterThan(resting.earLeft, 0, "静止时耳朵仍应抽动")
        XCTAssertEqual(resting.earRight, 0)

        // t=1.4 s 时左耳（周期内 1.4 s）和右耳（1.4+0.75=2.15 → 0.25 s）都过了脉宽，两只都静默。
        let quiet = HorseGait.pose(distance: 0, speed: 0, geometry: geometry, time: 1.4)
        XCTAssertEqual(quiet.earLeft, 0)
        XCTAssertEqual(quiet.earRight, 0)
    }

    func testSmootherApproachesTargetMonotonically() {
        // 加速段：每帧都往上走、绝不越过目标，1 秒后基本贴住目标速度。
        var smoother = HorseSpeedSmoother(tau: 0.35)
        let target: Float = 1.4
        var previous: Float = 0
        var frames = 0
        while frames < 60 {
            let value = smoother.step(targetSpeed: target, dt: 1.0 / 60)
            XCTAssertGreaterThanOrEqual(value, previous)
            XCTAssertLessThanOrEqual(value, target + 1e-5)
            previous = value
            frames += 1
        }
        XCTAssertGreaterThan(previous, target * 0.9, "1 秒后应基本达到目标速度")
    }

    func testSmootherSettlesToZeroAfterFourTau() {
        // 到站：目标速度变 0 之后，4 个时间常数（约 1.4 s）内必须收干净，
        // 否则马车停住了、腿还在小幅度抽搐。
        var smoother = HorseSpeedSmoother(speed: 1.4, tau: 0.35)
        var elapsed: Float = 0
        while elapsed < 4 * smoother.tau {
            smoother.step(targetSpeed: 0, dt: 1.0 / 60)
            elapsed += 1.0 / 60
        }
        XCTAssertLessThan(smoother.speed, 0.05, "4τ 后残余速度应小于 0.05 m/s")
        // 并且这一份残余速度算出来的摆幅已经小到看不出来。
        let amplitude = HorseGait.amplitude(speed: smoother.speed, geometry: geometry)
        XCTAssertLessThan(amplitude, geometry.legAmplitude * 0.05)
    }

    func testBrakingDoesNotSnapTheLegs() {
        // 减速时逐帧算姿态：任意两帧之间前左腿的角度变化不得超过 0.15 rad，
        // 否则观感就是"腿被硬拽了一下"。60 fps、1.4 → 0 m/s 的整段减速都查。
        var smoother = HorseSpeedSmoother(speed: 1.4, tau: 0.35)
        var distance: Float = 0
        var previousLeg: Float = 0
        var frames = 0
        while frames < 120 {
            let speed = smoother.step(targetSpeed: 0, dt: 1.0 / 60)
            distance += speed / 60
            let pose = HorseGait.pose(distance: distance, speed: speed, geometry: geometry)
            XCTAssertLessThan(abs(pose.legFrontLeft - previousLeg), 0.15,
                              "第 \(frames) 帧腿角跳变过大：\(previousLeg) → \(pose.legFrontLeft)")
            previousLeg = pose.legFrontLeft
            frames += 1
        }
    }

    func testSmootherResetClearsSpeed() {
        // 重来一轮入场时不能带着上一轮的残速，否则马一出现就在跑。
        var smoother = HorseSpeedSmoother(speed: 1.2)
        smoother.reset()
        XCTAssertEqual(smoother.speed, 0)
        XCTAssertEqual(smoother.step(targetSpeed: 0, dt: 0), 0, "dt 为 0 时不得推进")
    }
}
