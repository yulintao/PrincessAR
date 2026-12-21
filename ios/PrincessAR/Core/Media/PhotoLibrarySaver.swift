//
//  PhotoLibrarySaver.swift
//  PrincessAR
//
//  "AR 合影"要把 ARView 的快照写进系统相册。真正的 Photos 访问藏在协议后面，
//  这样 ViewModel 的存取流程（成功 toast、失败提示）能在模拟器里跑测试，
//  不会因为 CI runner 上没相册权限就红。
//

import Foundation
import Photos
import UIKit

public protocol PhotoLibrarySaving: AnyObject {
    /// 把图片写入相册。回调在主线程之外，调用方要自己跳回主线程改 UI。
    func save(_ image: UIImage, completion: @escaping (Result<Void, Error>) -> Void)
}

public final class PhotoLibrarySaver: PhotoLibrarySaving {

    public init() {}

    public func save(_ image: UIImage, completion: @escaping (Result<Void, Error>) -> Void) {
        // 只申请 addOnly，避免顺手要到"读全部照片"的权限。
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion(.failure(PhotoLibraryError.permissionDenied(status: status.rawValue)))
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { success, error in
                if success {
                    completion(.success(()))
                } else {
                    completion(.failure(error ?? PhotoLibraryError.writeFailed))
                }
            }
        }
    }

    public enum PhotoLibraryError: Error, CustomStringConvertible {
        case permissionDenied(status: Int)
        case writeFailed

        public var description: String {
            switch self {
            case let .permissionDenied(status):
                return "相册权限被拒绝（status=\(status)）"
            case .writeFailed:
                return "写入相册失败"
            }
        }
    }
}
