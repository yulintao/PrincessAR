//
//  PreviewStageView.swift
//  PrincessAR
//
//  预览舞台：给"没有 ARKit 的设备"（模拟器、个别机型）一块能看见人的舞台。
//
//  为什么要有它：
//  1. 用户视角——之前不支持 AR 的设备上，App 只给一块黑板加一句"AR 不可用"，
//     等于什么都没看到。这里用非 AR 的 RealityKit 场景把公主立起来：
//     能看、能转、能缩放、能「合影」存相册。
//  2. 验收视角——CI 的模拟器截图之前只能证明"界面画出来了"，因为相机流是黑的。
//     有了这块舞台，截图里才真的有公主，才谈得上"模型能加载、能渲染"。
//
//  这不是 AR，也不冒充 AR：画面上会明确标"预览模式"，真机 AR 路径完全不受影响。

import RealityKit
import SwiftUI
import UIKit

/// 舞台的几何契约。抽成纯数值，方便单测核对"公主站在台上、相机看得见"。
public struct PreviewStageLayout {

    /// 公主落位点：正对相机、位于原点平面（脚底 y = 0）。
    public static let princessPosition = SIMD3<Float>(0, 0, -2.0)
    /// 相机高度：略高于公主胸口，俯角看向身体中部。
    /// z 从 0.55 收到 0.15：原来她在画面里只占一半高度，头顶一大片空背景，
    /// 像"站在远处的小人"；拉近之后头和脚都在画面里，脸也看得清。
    public static let cameraPosition = SIMD3<Float>(0, 1.02, 0.15)
    /// 相机注视点：公主身体中部（身高 1.6 m 的一半略上）。
    public static let cameraLookAt = SIMD3<Float>(0, 0.86, -2.0)
    /// 地台尺寸（米）：足够大，避免边缘露馅。
    public static let floorSize: Float = 8.0
    /// 地台中心：和公主同一 z，保证脚底正好踩在台面上。
    public static let floorCenter = SIMD3<Float>(0, 0, -2.0)
    /// 主光方向（从相机右上方打向公主）。
    public static let keyLightDirection = SIMD3<Float>(-0.4, -0.8, 0.6)

    /// 特写机位：脸上那一块要占满画面，才看得出眼睛是不是好看。
    /// 全身机位离她 2.15 m，眼睛在屏幕上只有十几像素，"改配色"根本看不见效果。
    /// 特写机位推到 0.85 m、抬到眉眼高度（模型 1.6 m，面部中心约 1.16 m）。
    public static let cameraCloseUpPosition = SIMD3<Float>(0, 1.18, -1.15)
    public static let cameraCloseUpLookAt = SIMD3<Float>(0, 1.15, -2.0)
}

public struct PreviewStageView: UIViewRepresentable {

    @ObservedObject private var viewModel: PrincessARViewModel

    public init(viewModel: PrincessARViewModel) {
        self.viewModel = viewModel
    }

    public func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)

        MainActor.assumeIsolated {
            // 复用和 AR 同一条链路：场景根锚点、快照回调、公主控制器都照旧，
            // 这样「合影」「重置」这些 HUD 动作在预览里也一样能用。
            viewModel.attachScene(arView)
        }

        // createScene 会把背景设成相机流——非 AR 模式下那就是一片纯黑。必须改回纯色。
        arView.environment.background = .color(UIColor(red: 0.055, green: 0.065, blue: 0.115, alpha: 1))

        PreviewStageBuilder.build(in: arView)
        PreviewStageBuilder.stageLook(arView, theme: viewModel.costumeTheme)
        context.coordinator.attach(to: arView, viewModel: viewModel)

        Task { @MainActor in
            await viewModel.startPreviewStage()
        }
        return arView
    }

    public func updateUIView(_ uiView: ARView, context: Context) {}

    public func makeCoordinator() -> Coordinator { Coordinator() }

    /// 手势和 AR 版一致：平移转、捏合缩放，仲裁仍交给 ViewModel。
    public final class Coordinator: NSObject {
        private weak var arView: ARView?
        private weak var viewModel: PrincessARViewModel?
        private var lastPanTranslation: CGFloat = 0

        func attach(to arView: ARView, viewModel: PrincessARViewModel) {
            self.arView = arView
            self.viewModel = viewModel
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.maximumNumberOfTouches = 1
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            arView.addGestureRecognizer(pan)
            arView.addGestureRecognizer(pinch)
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
                    viewModel.beginGesture(.scale)
                case .changed:
                    viewModel.handleScale(multiplier: scale)
                case .ended, .cancelled, .failed:
                    viewModel.endGesture()
                default:
                    break
                }
                recognizer.scale = 1
            }
        }
    }
}

/// 场景搭建：地台 + 背幕 + 相机 + 三盏灯。全部按 `PreviewStageLayout` 的数值摆。
enum PreviewStageBuilder {

    @MainActor
    static func build(in arView: ARView) {
        // 千万别在这里 `arView.scene.anchors.removeAll()`：
        // `attachScene` 刚建的 `PrincessAR.root` 会被一起删掉，而 ARSceneManager 仍持有它，
        // 于是公主被 `attach` 进一个已经不在场景里的锚点——地台照常渲染，人彻底不出现。
        let root = AnchorEntity(world: .zero)
        root.name = "Preview.root"

        // 地台：给公主一个能"站住"的参照，不然悬空看着像贴纸。
        var floorMaterial = SimpleMaterial(color: UIColor(white: 0.13, alpha: 1), isMetallic: false)
        floorMaterial.roughness = .float(0.85)
        let floor = ModelEntity(mesh: .generatePlane(width: PreviewStageLayout.floorSize,
                                                     depth: PreviewStageLayout.floorSize),
                                materials: [floorMaterial])
        floor.name = "Preview.floor"
        floor.position = PreviewStageLayout.floorCenter

        // 相机：非 AR 模式下必须自己放一台，否则没有视点。
        let camera = Entity()
        camera.name = "Preview.camera"
        camera.components.set(PerspectiveCameraComponent())
        camera.position = PreviewStageLayout.cameraPosition
        camera.look(at: PreviewStageLayout.cameraLookAt,
                    from: PreviewStageLayout.cameraPosition,
                    relativeTo: nil)

        // 灯：一盏主光塑造轮廓，一盏补光把正面提亮，不然 PBR 材质会脏成一片。
        let keyLight = Entity()
        keyLight.name = "Preview.keyLight"
        keyLight.components.set(DirectionalLightComponent(color: .white, intensity: 2600))
        keyLight.look(at: PreviewStageLayout.princessPosition,
                      from: PreviewStageLayout.keyLightDirection * -3,
                      relativeTo: nil)

        let fillLight = Entity()
        fillLight.name = "Preview.fillLight"
        fillLight.components.set(DirectionalLightComponent(color: .white, intensity: 900))
        fillLight.look(at: PreviewStageLayout.princessPosition,
                       from: [-2.0, 1.6, 1.5],
                       relativeTo: nil)

        root.addChild(floor)

        // 背幕：一块立在远处的渐变板。之前背景是纯色，人物边缘和背景没有分离感，
        // 看着像贴在色块上；一块带竖向渐变的背幕能立刻把画面读成"舞台"。
        let backdrop = ModelEntity(
            mesh: .generatePlane(width: 9.0, depth: 5.5),
            materials: [SimpleMaterial(color: .black, isMetallic: false)]
        )
        backdrop.name = "Preview.backdrop"
        backdrop.position = SIMD3<Float>(0, 1.6, -6.5)
        // 平面默认朝 +Y，绕 X 轴转 90° 把它立起来正对相机。
        backdrop.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))

        // 接地阴影：两个被压扁的球，从上方看就是同心圆。
        // 教训一：`UnlitMaterial` + 带 alpha 的贴图在 iOS 17 上默认走不透明混合，
        // 上一版直接把一块 1.25 m 的黑方块铺在脚下；用 SimpleMaterial 的半透明颜色才真的会混合。
        // 教训二：第一版半径 0.62 m（直径 1.24 m）比人还宽，整块地台被压成一个大黑椭圆，
        // 还盖住了 HUD。脚只有 0.3 m 宽，阴影就该是脚踝尺度——现在收到 0.30/0.18 m。
        let shadowOuter = ModelEntity(
            mesh: .generateSphere(radius: 0.30),
            materials: [SimpleMaterial(color: UIColor(white: 0, alpha: 0.24), isMetallic: false)]
        )
        shadowOuter.name = "Preview.shadow.outer"
        shadowOuter.scale = SIMD3<Float>(1, 0.004, 1)
        shadowOuter.position = SIMD3<Float>(PreviewStageLayout.princessPosition.x, 0.008,
                                            PreviewStageLayout.princessPosition.z)
        let shadowInner = ModelEntity(
            mesh: .generateSphere(radius: 0.18),
            materials: [SimpleMaterial(color: UIColor(white: 0, alpha: 0.22), isMetallic: false)]
        )
        shadowInner.name = "Preview.shadow.inner"
        shadowInner.scale = SIMD3<Float>(1, 0.004, 1)
        shadowInner.position = SIMD3<Float>(PreviewStageLayout.princessPosition.x, 0.012,
                                            PreviewStageLayout.princessPosition.z)

        // 轮廓光：从背后偏侧打过来，勾出发梢/披风的边。
        // 只靠正面两盏灯时，银发和浅色裙片会糊成一片，看不出材质层次。
        let rimLight = Entity()
        rimLight.name = "Preview.rimLight"
        rimLight.components.set(DirectionalLightComponent(
            color: UIColor(red: 0.62, green: 0.78, blue: 1.00, alpha: 1),
            intensity: 1400
        ))
        rimLight.look(at: PreviewStageLayout.princessPosition,
                      from: SIMD3<Float>(1.8, 2.2, -0.6),
                      relativeTo: nil)

        root.addChild(backdrop)
        root.addChild(shadowOuter)
        root.addChild(shadowInner)
        root.addChild(rimLight)
        root.addChild(camera)
        root.addChild(keyLight)
        root.addChild(fillLight)
        arView.scene.addAnchor(root)
    }

    /// 把导演层算出来的机位写进舞台相机：位置 + 注视点一起给，
    /// 这样"摇"与"移"的差别（转视线 / 转机位）在画面上才是真的。
    @MainActor
    static func apply(_ pose: CameraPose, to arView: ARView) {
        guard case .nonAR = arView.cameraMode else { return }
        guard let camera = arView.scene.findEntity(named: "Preview.camera") else { return }
        camera.position = pose.position
        camera.look(at: pose.lookAt, from: pose.position, relativeTo: nil)
    }
    /// 把相机推近/拉回。只看姿势和镜头，不动模型，所以切换是瞬时的。
    ///
    /// 为什么要有这个：眼睛有没有变好看，全身机位根本判不出来——1.6 m 的人在
    /// 手机上只有几百像素高，眼睛不到十来个像素。特写机位是唯一能"肉眼验收"的入口，
    /// 也是真机上用户最想用的那个"看看她的脸"的动作。
    @MainActor
    static func focus(_ arView: ARView, closeUp: Bool) {
        // 真机 AR 的相机由 ARKit 驱动，不能挪；只改预览舞台的相机。
        guard case .nonAR = arView.cameraMode else { return }
        guard let camera = arView.scene.findEntity(named: "Preview.camera") else { return }
        let position = closeUp ? PreviewStageLayout.cameraCloseUpPosition
                               : PreviewStageLayout.cameraPosition
        let lookAt = closeUp ? PreviewStageLayout.cameraCloseUpLookAt
                             : PreviewStageLayout.cameraLookAt
        camera.position = position
        camera.look(at: lookAt, from: position, relativeTo: nil)
    }

    /// 舞台整体随配色换调子：背景、地台、轮廓光都跟着主题走。    /// 只换衣服不换场景时，三套配色在同一个深蓝背景里会显得"只是换了个滤镜"；
    /// 让环境一起变，换装才像真的换了个场景。
    @MainActor
    static func stageLook(_ arView: ARView, theme: CostumeTheme) {
        // 只在预览舞台里改：真机 AR 的背景是相机流，不能被涂成纯色。
        guard case .nonAR = arView.cameraMode else { return }
        let look = theme.stagePalette
        arView.environment.background = .color(look.background)

        if let floor = arView.scene.findEntity(named: "Preview.floor") as? ModelEntity {
            var material = SimpleMaterial(color: look.floor, isMetallic: false)
            material.roughness = .float(0.88)
            floor.model?.materials = [material]
        }
        if let rim = arView.scene.findEntity(named: "Preview.rimLight") {
            rim.components.set(DirectionalLightComponent(color: look.rim, intensity: 1400))
        }
        if let backdrop = arView.scene.findEntity(named: "Preview.backdrop") as? ModelEntity {
            // 背幕上浅下深、另一端掺主题亮色：人物上半身有对比、脚下有暗部，
            // 轮廓光和头发才能从背景里"浮"出来。背幕用 Unlit，不吃灯光，纯粹当背景板。
            let top = look.background.blended(with: look.rim, ratio: 0.35)
            let bottom = look.background.blended(with: .black, ratio: 0.55)
            if let texture = backdropTexture(top: top, bottom: bottom) {
                var material = UnlitMaterial()
                material.color = .init(tint: .white, texture: MaterialParameters.Texture(texture))
                backdrop.model?.materials = [material]
            }
        }
    }

    /// 生成竖向线性渐变的贴图，给背幕用。RealityKit 的 SimpleMaterial 只有单色，
    /// 想要"舞台灯打在背景上"的观感就得自己烘一张图。
    private static func backdropTexture(top: UIColor, bottom: UIColor, size: CGFloat = 512) -> TextureResource? {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { context in
            let cg = context.cgContext
            let colors = [top.cgColor, bottom.cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: colors,
                                            locations: [0, 1]) else { return }
            cg.drawLinearGradient(gradient,
                                  start: CGPoint(x: size / 2, y: 0),
                                  end: CGPoint(x: size / 2, y: size),
                                  options: [])
        }
        guard let cgImage = image.cgImage else { return nil }
        return try? TextureResource.generate(from: cgImage, options: .init(semantic: .color))
    }

    /// 低模是一个"只有网格、没有贴图"的 usdc（`make_preview_lod.py` 把贴图压掉了，
    /// 一并把材质引用也断掉了）。RealityKit 遇到解析不了的贴图会整块不出像素——
    /// 舞台上看不见人，就是这个原因。
    ///
    /// 但整身涂同一个珍珠白也不行：这个网格带 36 个材质子集（脸/发/裙/披风…），
    /// 一色铺满就成了一团白，服装层次全没了。所以按下标套 `PreviewPalette`：
    /// 深蓝打底、冰蓝外裙、金饰、银发、冰晶冠。
    @MainActor
    static func costumeLook(_ entity: Entity, theme: CostumeTheme = .iceRealm,
                            layout: AccessoryLayout = .all) {
        applyCostume(to: entity, theme: theme, layout: layout)
    }

    /// 兜底：调色表对不上时至少保证"人不是洋红一团"。
    @MainActor
    static func solidify(_ entity: Entity) {
        var pearl = SimpleMaterial(color: UIColor(red: 0.93, green: 0.90, blue: 0.97, alpha: 1),
                                   isMetallic: false)
        pearl.roughness = .float(0.55)
        apply(pearl, to: entity)
    }

    @MainActor
    private static func applyCostume(to entity: Entity, theme: CostumeTheme,
                                     layout: AccessoryLayout) {
        if var model = entity.components[ModelComponent.self] {
            let slots = materialSlotCount(model.mesh)
            if slots > 0 {
                // 真机 AR 走全精度资产（34 个子集），预览舞台走低模（33 个），
                // 两张表的顺序不同：拿预览表的下标去认 AR 的名字，从第 12 个
                // 子集起整体错位，换装就会把裙边涂成皮肤色。按数量先选表。
                let slotNames: [String] = slots == ARSubsetPalette.names.count
                    ? ARSubsetPalette.names
                    : PreviewPalette.slots.map { $0.name }
                // 不管资产自带几颗材质，一律按调色表重铺：资产本身几乎单色，
                // 直接用就是"一团白"，看不出裙/披风/饰件的层次。
                // 子集名按最长前缀认部位，换装时只换颜色、不换网格，所以是瞬时的。
                // 显式写 RealityKit.Material：裸 `Material` 在这个文件里会因为
                // 别的同名类型而 ambiguous（CI 已经这么红过一次）。
                model.materials = (0..<slots).map { index -> RealityKit.Material in
                    let slotName = slotNames[index % slotNames.count]
                    let part = CostumeTheme.part(forSlotNamed: slotName)
                    // 收起来的配饰不换色，直接压成 alpha 0：地台阴影同理，
                    // 半透明颜色在 iOS 17 上是会真的混合的，贴图 alpha 才不会。
                    if let part, layout.isHidden(part) {
                        return invisibleMaterial()
                    }
                    let color = theme.slotColor(name: slotName, index: index)
                    // 颜色之外再给部位一份"手感"：虹膜的低粗糙金属、眼神光的不受光直出。
                    // 没有贴图的模型上，这一层比颜色更能救眼睛。
                    let sheen = part.map { theme.sheen(for: $0) }
                        ?? (metallic: false, roughness: 0.55, unlit: false)
                    // 眼神光用 UnlitMaterial：不受光照、颜色满值直出，在暗虹膜旁边就是一枚亮点。
                    // 别指望 SimpleMaterial 写自发光——它连 emissiveColor 都没有（编译期就报 no member）。
                    if sheen.unlit {
                        return UnlitMaterial(color: color)
                    }
                    var material = SimpleMaterial(color: color, isMetallic: sheen.metallic)
                    material.roughness = .float(sheen.roughness)
                    return material
                }
                entity.components.set(model)
            }
        }
        for child in entity.children {
            applyCostume(to: child, theme: theme, layout: layout)
        }
    }

    /// 完全透明的材质。不能复用同一个实例：RealityKit 的材质是值类型包装，
    /// 但同一份配置铺到多个子集时共用实例容易牵一发动全身，这里每次新建。
    @MainActor
    static func invisibleMaterial() -> SimpleMaterial {
        SimpleMaterial(color: UIColor(white: 0, alpha: 0), isMetallic: false)
    }

    /// 落位后回头核对：到底有几个网格、几个真的换成了 `SimpleMaterial`。
    /// 截图里出现"脸是珍珠白、身上是洋红"这种分裂时，光看代码猜不出哪一层没换到。
    @MainActor
    static func materialAudit(_ entity: Entity) -> String {
        var models = 0
        var simple = 0
        var textured = 0
        var slots = 0
        var walker: (Entity) -> Void = { _ in }
        walker = { node in
            if let model = node.components[ModelComponent.self] {
                models += 1
                slots += materialSlotCount(model.mesh)
                if model.materials.allSatisfy({ $0 is SimpleMaterial }) { simple += 1 }
                if model.materials.contains(where: { $0 is PhysicallyBasedMaterial }) { textured += 1 }
            }
            node.children.forEach(walker)
        }
        walker(entity)
        return "paint:\(models)model/\(simple)simple/\(slots)slots/\(textured)pbr"
    }

    @MainActor
    private static func apply(_ material: SimpleMaterial, to entity: Entity) {
        if var model = entity.components[ModelComponent.self] {
            // 一个网格可能带几十个材质子集（脸/发/裙/披风…）。只给一个材质时，
            // RealityKit 会把没分到材质的子集画成洋红——"脸白、身上洋红"就是这么来的。
            // 所以按子集数量铺满同一颗材质。
            let parts = max(1, materialSlotCount(model.mesh))
            model.materials = Array(repeating: material, count: parts)
            entity.components.set(model)
        }
        for child in entity.children { apply(material, to: child) }
    }

    /// 网格里一共几个材质子集/分片。
    @MainActor
    private static func materialSlotCount(_ mesh: MeshResource) -> Int {
        var count = 0
        for model in mesh.contents.models {
            count += model.parts.count
        }
        return count
    }
}

extension UIColor {
    /// 在 RGB 空间里按比例混进另一种颜色。用来从主题背景色推出背幕的上下两端。
    func blended(with other: UIColor, ratio: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t = min(max(ratio, 0), 1)
        return UIColor(red: r1 + (r2 - r1) * t,
                       green: g1 + (g2 - g1) * t,
                       blue: b1 + (b2 - b1) * t,
                       alpha: a1 + (a2 - a1) * t)
    }
}
