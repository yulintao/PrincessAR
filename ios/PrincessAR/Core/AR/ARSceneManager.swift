//
//  ARSceneManager.swift
//  PrincessAR
//
//  场景与锚点管理：建场景、加/删锚点、重置。
//  场景根锚点只在这里创建，避免多个锚点互相漂移。
//

import ARKit
import Foundation
import RealityKit

@MainActor
public final class ARSceneManager {

    public private(set) weak var arView: ARView?
    /// 场景根节点：公主、马车（P3）都挂在它下面，保持同一世界原点。
    public private(set) var rootAnchor: AnchorEntity?
    public private(set) var anchors: [AnchorEntity] = []

    /// `nonisolated`：ViewModel 的 init 是同步非隔离的，默认参数里要能构造它。
    /// 这里只写存储属性的默认值，不碰 ARView，因此不需要主线程。
    public nonisolated init() {}

    public func createScene(in arView: ARView) {
        self.arView = arView
        arView.scene.anchors.removeAll()
        anchors.removeAll()
        let root = AnchorEntity(world: .zero)
        root.name = "PrincessAR.root"
        arView.scene.addAnchor(root)
        rootAnchor = root
        arView.environment.background = .cameraFeed()
    }

    @discardableResult
    public func addAnchor(_ anchor: AnchorEntity) -> AnchorEntity {
        arView?.scene.addAnchor(anchor)
        anchors.append(anchor)
        return anchor
    }

    public func removeAnchor(_ anchor: AnchorEntity) {
        arView?.scene.removeAnchor(anchor)
        anchors.removeAll { $0 === anchor }
    }

    /// 场景重置：删掉所有业务锚点，只保留根节点。
    public func resetScene() {
        guard let arView, let rootAnchor else { return }
        for anchor in anchors where anchor !== rootAnchor {
            arView.scene.removeAnchor(anchor)
        }
        anchors = [rootAnchor]
        for child in rootAnchor.children {
            child.removeFromParent()
        }
    }

    /// 挂载到根锚点（坐标系稳定，公主不会跟随相机）。
    public func attach(_ entity: Entity) {
        rootAnchor?.addChild(entity)
    }
}
