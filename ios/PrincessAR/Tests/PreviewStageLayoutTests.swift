import XCTest
@testable import PrincessAR

/// 预览舞台的几何契约测试。
///
/// 目的很朴素：保证"相机真的看得见公主、公主真的站在台上"。
/// 这几个数一旦被谁改坏（比如相机贴脸、公主跑到相机背后、地台跑到脚上方），
/// 截图又会变成一片黑或一张糊墙，而且 CI 里肉眼看不出原因。
final class PreviewStageLayoutTests: XCTestCase {

    func testPrincessStandsInFrontOfCamera() {
        let delta = PreviewStageLayout.princessPosition - PreviewStageLayout.cameraPosition
        // RealityKit 相机看向 -Z，公主必须在相机前方且不贴脸。
        XCTAssertLessThan(delta.z, -1.2, "公主没有站到相机前方至少 1.2 m")
        XCTAssertLessThan(abs(delta.x), 0.2, "公主左右偏离相机中线太多")
    }

    func testPrincessFeetRestOnFloor() {
        XCTAssertEqual(PreviewStageLayout.princessPosition.y, 0, accuracy: 0.001,
                       "公主脚下不在地台高度上，会悬空或陷进台里")
        XCTAssertEqual(PreviewStageLayout.floorCenter.y, 0, accuracy: 0.001)
        XCTAssertEqual(PreviewStageLayout.floorCenter.z, PreviewStageLayout.princessPosition.z, accuracy: 0.001,
                       "地台中心和公主不在同一深度，正对相机时会露出台子边缘")
    }

    func testCameraFramesWholeBody() {
        // 公主高约 1.6 m，相机应当落在身体中段偏上，注视点略低于自身。
        let camera = PreviewStageLayout.cameraPosition
        XCTAssertGreaterThan(camera.y, 0.7, "相机太低，会拍成仰视的腿部特写")
        XCTAssertLessThan(camera.y, 1.6, "相机高过公主头顶，会拍成俯视")
        XCTAssertLessThan(PreviewStageLayout.cameraLookAt.y, camera.y,
                          "注视点不低于相机，说明镜头没往下压")
    }

    func testFloorIsBigEnoughForFraming() {
        let half = PreviewStageLayout.floorSize / 2
        XCTAssertGreaterThan(half, 2.5, "地台太小，一缩放就到边了")
        XCTAssertGreaterThan(half, abs(PreviewStageLayout.princessPosition.x) + 1.0)
    }

    func testKeyLightComesFromAbove() {
        XCTAssertLessThan(PreviewStageLayout.keyLightDirection.y, 0,
                          "主光方向朝上，脸会变成黑的")
        XCTAssertLessThan(abs(PreviewStageLayout.keyLightDirection.z), 1.0)
    }
}
