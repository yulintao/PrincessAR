import XCTest
import simd
@testable import PrincessAR

/// 镜头这一档：全身看身段、特写看脸。
/// 这里的断言锁的是"特写机位必须真的靠近、真的对着脸"，而不是只有个标题变了。
final class CameraShotTests: XCTestCase {

    func testTwoShotsAndTheyCycleBack() {
        XCTAssertEqual(CameraShot.allCases.count, 2)
        XCTAssertEqual(CameraShot.fullBody.displayName, "全身")
        XCTAssertEqual(CameraShot.closeUp.displayName, "特写")
        XCTAssertEqual(CameraShot.fullBody.next, .closeUp)
        XCTAssertEqual(CameraShot.closeUp.next, .fullBody, "特写再点一次必须回到全身，不能卡住")
    }

    func testCloseUpIsMuchCloserAndAimedAtTheFace() {
        let full = PreviewStageLayout.cameraPosition
        let close = PreviewStageLayout.cameraCloseUpPosition

        // 全身机位离落位点 2.15 m（z 0.15 → -2.0）；特写必须贴近到 1 m 以内，
        // 否则"特写"只是把焦距变了一点，脸还是那一小坨。
        let fullDistance = abs(full.z - PreviewStageLayout.princessPosition.z)
        let closeDistance = abs(close.z - PreviewStageLayout.princessPosition.z)
        XCTAssertLessThan(closeDistance, 1.0, "特写机位不够近：\(closeDistance) m")
        XCTAssertLessThan(closeDistance, fullDistance / 2, "特写得比全身近一半以上")

        // 注视点必须在脸部高度（模型高 1.6 m，面部中心约 1.16 m），不是胸口也不是天花板。
        let lookAt = PreviewStageLayout.cameraCloseUpLookAt
        XCTAssertEqual(Double(lookAt.y), 1.15, accuracy: 0.06,
                       "特写的注视点没对准脸：y = \(lookAt.y)")
        // 相机的 y 也要落在脸附近，否则是"仰拍下巴"或"俯拍头顶"。
        XCTAssertEqual(Double(close.y), 1.18, accuracy: 0.10, "特写相机高度不在眉眼附近：\(close.y)")

        // 仍在公主正前方（x 居中对齐），不要歪到侧边去。
        XCTAssertEqual(close.x, PreviewStageLayout.princessPosition.x, accuracy: 0.02)
        XCTAssertEqual(lookAt.x, PreviewStageLayout.princessPosition.x, accuracy: 0.02)
    }

    @MainActor
    func testCyclingTheShotWithoutAPrincessStillExplainsItself() {
        let viewModel = PrincessARViewModel()
        XCTAssertEqual(viewModel.cameraShot, .fullBody)
        viewModel.cycleCameraShot()
        XCTAssertEqual(viewModel.cameraShot, .closeUp, "没有舞台也要先把机位切过去，按钮才有反馈")
        XCTAssertFalse(viewModel.toast?.isEmpty ?? true, "切机位必须有一句反馈")
    }
}
