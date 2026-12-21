//
//  PhotoCaptureTests.swift
//  PrincessAR-Tests
//
//  "合影"的真实相册写入只能在真机上验，但它外层的流程（没画面时提示、
//  成功后 toast、失败后提示）是可以断言的。写相册的协议被替换成假实现。
//

import UIKit
import XCTest
@testable import PrincessAR

private final class FakePhotoSaver: PhotoLibrarySaving {
    var saved: [UIImage] = []
    var result: Result<Void, Error> = .success(())
    func save(_ image: UIImage, completion: @escaping (Result<Void, Error>) -> Void) {
        saved.append(image)
        completion(result)
    }
}

@MainActor
final class PhotoCaptureTests: XCTestCase {

    private func makeViewModel() -> (PrincessARViewModel, FakePhotoSaver) {
        let viewModel = PrincessARViewModel()
        let saver = FakePhotoSaver()
        viewModel.photoSaver = saver
        return (viewModel, saver)
    }

    private func onePixelImage() -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        return renderer.image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    func testCaptureWithoutSceneShowsHintInsteadOfSaving() {
        let (viewModel, saver) = makeViewModel()
        // 还没挂 ARView：snapshotProvider 为 nil。
        viewModel.capturePhoto()
        XCTAssertTrue(saver.saved.isEmpty, "没有画面时不得写入相册")
        XCTAssertEqual(viewModel.toast, "画面还没准备好，稍后再试")
        XCTAssertFalse(viewModel.isSavingPhoto)
    }

    func testCaptureSavesAndToasts() {
        let (viewModel, saver) = makeViewModel()
        let image = onePixelImage()
        viewModel.snapshotProvider = { completion in completion(image) }
        viewModel.capturePhoto()
        XCTAssertEqual(saver.saved.count, 1)
        XCTAssertEqual(saver.saved.first?.size, image.size)
        XCTAssertEqual(viewModel.toast, "已保存到相册")
        XCTAssertFalse(viewModel.isSavingPhoto, "回调后必须把 isSavingPhoto 关掉，否则按钮一直灰")
    }

    func testCaptureWithEmptySnapshotShowsHint() {
        // 快照失败（返回 nil）也要给提示，并且不能把按钮卡在 loading。
        let (viewModel, saver) = makeViewModel()
        viewModel.snapshotProvider = { completion in completion(nil) }
        viewModel.capturePhoto()
        XCTAssertTrue(saver.saved.isEmpty)
        XCTAssertEqual(viewModel.toast, "画面还没准备好，稍后再试")
        XCTAssertFalse(viewModel.isSavingPhoto)
    }

    func testCaptureFailureReportsReason() {
        struct Boom: Error, CustomStringConvertible { var description: String { "boom" } }
        let (viewModel, saver) = makeViewModel()
        saver.result = .failure(Boom())
        viewModel.snapshotProvider = { completion in completion(UIImage()) }
        viewModel.capturePhoto()
        XCTAssertEqual(viewModel.toast, "保存失败：boom")
        XCTAssertFalse(viewModel.isSavingPhoto)
    }

    func testToastSurvivesOnlyItsOwnLifetime() {
        // 新的 toast 必须顶掉旧的计时器，否则连续两次合影会各留一条。
        let viewModel = PrincessARViewModel()
        viewModel.showToast("第一条")
        viewModel.showToast("第二条")
        XCTAssertEqual(viewModel.toast, "第二条")
    }}
