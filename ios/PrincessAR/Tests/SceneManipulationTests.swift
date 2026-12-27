import XCTest
import simd
@testable import PrincessAR

/// 全 3D 操作层（§40）的契约测试。
/// 手势折算出来的位姿必须始终落在舞台可容纳的范围内，且缩放/角度不能越界。
final class SceneManipulationTests: XCTestCase {

    func testDragAddsDeltaToAnchorInsteadOfDrifting() {
        var m = SceneManipulator()
        m.beginDrag()
        m.drag(by: SIMD3<Float>(0.40, 0, 0.0))
        m.drag(by: SIMD3<Float>(0.80, 0, 0.0))
        // 第二次拖动仍是相对同一个锚点，所以是 0.80 而不是 1.20。
        XCTAssertEqual(m.state.position.x, 0.80, accuracy: 1e-5)
    }

    func testDragIsClampedToMaxRadius() {
        var m = SceneManipulator(limits: ManipulationLimits(minScale: 0.35, maxScale: 2.5,
                                                            minY: -0.15, maxY: 2.4, maxRadius: 2.0))
        m.beginDrag()
        m.drag(by: SIMD3<Float>(4.0, 0, 3.0))
        XCTAssertEqual(m.state.radius, 2.0, accuracy: 1e-4)
        XCTAssertLessThanOrEqual(m.state.scale, 2.5)
    }

    func testVerticalDragIsClampedBetweenFloorAndCeiling() {
        var m = SceneManipulator()
        m.beginDrag()
        m.drag(by: SIMD3<Float>(0, 5.0, 0))
        XCTAssertEqual(m.state.position.y, 2.4, accuracy: 1e-5)
        m.drag(by: SIMD3<Float>(0, -9.0, 0))
        XCTAssertEqual(m.state.position.y, -0.15, accuracy: 1e-5)
    }

    func testTwistKeepsYawInsideOneTurn() {
        var m = SceneManipulator()
        m.twist(by: Float.pi * 0.75)
        m.twist(by: Float.pi * 0.75)
        // 1.5π 越过 π 之后要折回到 -0.5π。
        XCTAssertEqual(m.state.yaw, -Float.pi * 0.5, accuracy: 1e-5)
        XCTAssertLessThanOrEqual(abs(m.state.yaw), Float.pi + 1e-4)
    }

    func testPinchIsClampedToScaleBounds() {
        var m = SceneManipulator()
        m.pinch(to: 6.0)
        XCTAssertEqual(m.state.scale, 2.5, accuracy: 1e-5)
        m.setScale(0.01)
        XCTAssertEqual(m.state.scale, 0.35, accuracy: 1e-5)
        m.pinch(to: -1.0)   // 非法倍率必须被忽略
        XCTAssertEqual(m.state.scale, 0.35, accuracy: 1e-5)
    }

    func testTransformMatrixCarriesPositionAndUniformScale() {
        var m = SceneManipulator()
        m.beginDrag()
        m.drag(by: SIMD3<Float>(1.0, 0.5, -0.5))
        m.twist(by: Float.pi * 0.5)
        m.pinch(to: 1.5)
        let t = m.state.transform
        XCTAssertEqual(t.columns.3.x, 1.0, accuracy: 1e-4)
        XCTAssertEqual(t.columns.3.y, 0.5, accuracy: 1e-4)
        XCTAssertEqual(t.columns.3.z, -0.5, accuracy: 1e-4)
        XCTAssertEqual(simd_length(SIMD3<Float>(t.columns.0.x, t.columns.0.y, t.columns.0.z)), 1.5, accuracy: 1e-4)
        XCTAssertEqual(simd_length(SIMD3<Float>(t.columns.1.x, t.columns.1.y, t.columns.1.z)), 1.5, accuracy: 1e-4)
    }

    func testResetRestoresInitialPose() {
        var m = SceneManipulator()
        m.beginDrag()
        m.drag(by: SIMD3<Float>(2.0, 0, 0))
        m.twist(by: 1.0)
        m.pinch(to: 2.0)
        m.reset(to: ManipulationState(position: SIMD3<Float>(0, 0.2, 0)))
        XCTAssertEqual(m.state.position, SIMD3<Float>(0, 0.2, 0))
        XCTAssertEqual(m.state.yaw, 0)
        XCTAssertEqual(m.state.scale, 1)
        XCTAssertFalse(m.isDragging)
    }

    func testSnapToFloorWritesHeightInsideLimits() {
        var m = SceneManipulator()
        m.snapToFloor(height: 0.37)
        XCTAssertEqual(m.state.position.y, 0.37, accuracy: 1e-5)
        m.snapToFloor(height: 9)
        XCTAssertEqual(m.state.position.y, 2.4, accuracy: 1e-5)
    }
}

/// 空间地图存档（§40）的读写测试：真文件 IO，落盘后能读回同一份位姿。
final class SpatialMapStoreTests: XCTestCase {

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("princessar-map-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testSaveThenLoadRoundTripKeepsPose() throws {
        let store = SpatialMapStore(directory: dir)
        XCTAssertFalse(store.hasSavedMap)

        var state = ManipulationState()
        state.position = SIMD3<Float>(0.4, 0.02, -0.3)
        state.yaw = 0.8
        state.scale = 1.2
        let meta = SpatialMapStore.metadata(anchorCount: 4, footprint: 6.5, state: state)
        XCTAssertTrue(store.save(payload: Data([0x01, 0x02, 0x03]), metadata: meta))

        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.metadata.anchorCount, 4)
        XCTAssertEqual(loaded.metadata.version, SpatialMapStore.currentVersion)
        XCTAssertEqual(loaded.metadata.princessPosition, [0.4, 0.02, -0.3])
        XCTAssertEqual(loaded.metadata.princessScale, 1.2, accuracy: 1e-6)
        XCTAssertEqual(loaded.payload.count, 3)

        store.clear()
        XCTAssertFalse(store.hasSavedMap)
        XCTAssertNil(store.load())
    }

    func testLoadRejectsOlderVersionOrEmptyPayload() throws {
        let store = SpatialMapStore(directory: dir)
        var meta = SpatialMapStore.metadata(anchorCount: 1, footprint: 1, state: ManipulationState())
        meta.version = SpatialMapStore.currentVersion - 1
        XCTAssertTrue(store.save(payload: Data([0x09]), metadata: meta))
        XCTAssertNil(store.load())

        // 空负载同样视为无效存档，避免用一张空地图把场景清空。
        let good = SpatialMapStore.metadata(anchorCount: 1, footprint: 1, state: ManipulationState())
        XCTAssertTrue(store.save(payload: Data(), metadata: good))
        XCTAssertNil(store.load())
    }
}
