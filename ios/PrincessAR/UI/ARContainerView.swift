//
//  ARContainerView.swift
//  PrincessAR
//
//  ARView 的 SwiftUI 容器 + 手势桥接。手势只上报意图，仲裁在 ViewModel 里。
//

import ARKit
import RealityKit
import SwiftUI

public struct ARContainerView: UIViewRepresentable {

    @ObservedObject private var viewModel: PrincessARViewModel

    public init(viewModel: PrincessARViewModel) {
        self.viewModel = viewModel
    }

    public func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        arView.session.delegate = nil
        // 会话由 ARSessionController 统一管理：关掉 ARView 的自动配置。
        MainActor.assumeIsolated {
            viewModel.attachScene(arView)
            Task { await viewModel.start() }
        }
        context.coordinator.attach(to: arView, viewModel: viewModel)
        return arView
    }

    public func updateUIView(_ uiView: ARView, context: Context) {}

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public final class Coordinator: NSObject {
        private weak var arView: ARView?
        private weak var viewModel: PrincessARViewModel?
        private var lastPanTranslation: CGFloat = 0
        private var pinchBaseFactor: CGFloat = 1

        func attach(to arView: ARView, viewModel: PrincessARViewModel) {
            self.arView = arView
            self.viewModel = viewModel

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.maximumNumberOfTouches = 1
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            tap.require(toFail: pan)
            pan.require(toFail: pinch)

            arView.addGestureRecognizer(tap)
            arView.addGestureRecognizer(pan)
            arView.addGestureRecognizer(pinch)
        }

        @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let arView, let viewModel else { return }
            let point = recognizer.location(in: arView)
            Task { @MainActor in viewModel.handleTap(at: point) }
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let arView, let viewModel else { return }
            let translation = recognizer.translation(in: arView).x
            let delta = translation - lastPanTranslation

            Task { @MainActor in
                switch recognizer.state {
                case .began:
                    viewModel.beginGesture(.rotation)
                case .changed:
                    viewModel.handleRotation(deltaRadians: delta * 0.01)
                case .ended, .cancelled, .failed:
                    lastPanTranslation = 0
                    viewModel.endGesture()
                default:
                    break
                }
            }
            lastPanTranslation = translation
        }

        @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let viewModel else { return }
            let scale = recognizer.scale
            Task { @MainActor in
                switch recognizer.state {
                case .began:
                    pinchBaseFactor = 1
                    viewModel.beginGesture(.scale)
                case .changed:
                    viewModel.handleScale(multiplier: scale)
                    pinchBaseFactor = 1
                case .ended, .cancelled, .failed:
                    pinchBaseFactor = 1
                    viewModel.endGesture()
                default:
                    break
                }
            }
            recognizer.scale = 1
        }
    }
}
