//
//  RootView.swift
//  PrincessAR
//
//  主界面：AR 画面 + 悬浮 HUD。HUD 只占上下安全区，不遮挡公主主体。
//

import SwiftUI
import UIKit

public struct RootView: View {

    @StateObject private var viewModel = PrincessARViewModel()
    @StateObject private var purchaseCenter = PurchaseCenter()
    @State private var showsDancePicker = false
    @State private var showsChat = false
    @State private var showsShop = false
    @State private var showsOnboarding = OnboardingTips.shouldShow()

    public init() {}

    public var body: some View {
        ZStack {
            // 能跑 AR 就走 AR；跑不了的（模拟器、无 ARKit 机型）走预览舞台，
            // 否则用户只能看到一块黑板。
            // 用 `usesPreviewStage` 而不是静态 `isARSupported`：真机上 ARKit 是支持的，
            // 但相机权限没给时 AR 起不来——那种情况下必须让预览舞台顶上，
            // 否则用户看到的就是一块黑屏加一句"AR 不可用"。
            if viewModel.usesPreviewStage {
                PreviewStageView(viewModel: viewModel)
                    .ignoresSafeArea()
            } else {
                ARContainerView(viewModel: viewModel)
                    .ignoresSafeArea()
            }

            VStack {
                // 商店面板挂在状态条这一层：RootView 根层已经挂了对话 sheet，
                // 同一视图叠两个 .sheet 只有最后一个能弹，所以每个面板各找一个宿主视图。
                topStatus
                    .sheet(isPresented: $showsShop) {
                        ShopSheetView(center: purchaseCenter, isPresented: $showsShop)
                    }
                if viewModel.usesPreviewStage {
                    previewBadge
                    // 装载探针：CI 截图里能直接读到"卡在第几步、等了几秒"。
                    if viewModel.isPreviewMode && !viewModel.stageDiag.isEmpty {
                        Text(viewModel.stageDiag)
                            .font(.system(size: 9, weight: .regular, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 8)
                            .accessibilityIdentifier("stageDiag")
                    }
                }
                Spacer()
                if let toast = viewModel.toast {
                    toastBanner(toast)
                        .padding(.bottom, 6)
                }
                bottomControls
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .animation(.easeInOut(duration: 0.2), value: viewModel.toast)

            if viewModel.state == .loading {
                LoadingOverlay(message: viewModel.statusMessage)
            }

            if showsOnboarding {
                OnboardingOverlay {
                    showsOnboarding = false
                    OnboardingTips.markSeen()
                }
                .transition(.opacity)
            }
        }
        .alert("AR 暂时不可用",
               isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { presented in if !presented { viewModel.dismissError() } }),
               presenting: viewModel.errorMessage) { _ in
            Button("重试") { viewModel.resetScene() }
            Button("知道了", role: .cancel) { viewModel.dismissError() }
        } message: { message in
            Text(message)
        }
        // 两个 sheet 必须挂在不同的视图上：同一层连续链两个 .sheet，
        // 只有最后那个能弹出来（SwiftUI 的老毛病）。
        .sheet(isPresented: $showsChat) {
            ChatPanelView(viewModel: viewModel, isPresented: $showsChat)
        }
        // 上场就开始"她"的自主行为循环（1 Hz）：会自己张望、招手、转圈。
        .onAppear { viewModel.startCompanionLoop() }
        .onDisappear { viewModel.stopCompanionLoop() }        // 兜底：不管 sheet 里的 Button 有没有顺手 dismiss，只要选中项变了就收回去。
        // 之前 UI 测试拍到"选了舞蹈、清单还在"，就是这里缺一条硬保证。
        .onChange(of: viewModel.selectedDanceID) { _, _ in
            showsDancePicker = false
        }
    }

    private var topStatus: some View {
        HStack(spacing: 10) {
            Image(systemName: statusIcon)
                .font(.system(size: 14, weight: .semibold))
            Text(viewModel.statusMessage)
                .font(.system(size: 13, weight: .medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .foregroundStyle(.primary)
        .accessibilityIdentifier("statusBanner")
    }

    /// 预览模式说明：不能让人误以为这就是 AR 效果。
    /// 文案要区分原因：设备不支持 AR ≠ 相机权限没开。后者必须给一个能自己修的入口，
    /// 否则用户只看到"AR 不可用"，没有任何下一步。
    private var previewBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: "viewfinder")
                .font(.system(size: 12, weight: .semibold))
            Text(badgeText)
                .font(.system(size: 12, weight: .medium))
            if viewModel.previewReason == "相机权限未开启" {
                Button("去设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .accessibilityIdentifier("openCameraSettingsButton")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.6), in: Capsule())
        .foregroundStyle(.white)
        .accessibilityIdentifier("previewBadge")
    }

    private var badgeText: String {
        switch viewModel.previewReason {
        case "相机权限未开启": return "预览模式 · 相机未开启"
        case "此设备不支持 AR": return "预览模式 · 此设备不支持 AR"
        case "AR 会话未能启动": return "预览模式 · AR 未能启动"
        default: return "预览模式 · 非 AR 舞台"
        }
    }

    private var statusIcon: String {        switch viewModel.state {
        case .detecting: return "square.dashed"
        case .ready: return "hand.tap"
        case .dancing: return "music.note"
        case .error: return "exclamationmark.triangle"
        default: return "sparkles"
        }
    }

    private var bottomControls: some View {
        VStack(spacing: 12) {            if viewModel.isMusicEnabled {
                musicVolumeRow
            }
            // 七个入口横着一排放不下（截图里「重置」被切掉、「跳舞」贴边）。
            // 拆两排：常用四个在上，动作类三个在下。
            HStack(spacing: 14) {
                controlButton(systemName: "arrow.counterclockwise", label: "重置") {
                    viewModel.resetScene()
                }
                controlButton(systemName: viewModel.isMusicEnabled ? "speaker.wave.2.fill" : "speaker.slash",
                              label: "音乐") {
                    viewModel.toggleMusic()
                }
                controlButton(systemName: "camera.fill", label: "合影") {
                    viewModel.capturePhoto()
                }
                .disabled(viewModel.isSavingPhoto || viewModel.state == .loading)
                .accessibilityIdentifier("photoButton")
                controlButton(systemName: "list.bullet", label: "舞蹈") {
                    showsDancePicker = true
                }
            }

            HStack(spacing: 14) {
                // 三重身份：入场中=打断；已停稳=驱车（再往前挪一段）；其余=召唤入场。
                // 四段身份：入场中=打断；停稳=上车；上车后=驱车；驱车中=停车；其余=召唤。
                controlButton(systemName: "car.fill",
                              label: viewModel.isCarriageDriving ? "停车"
                                  : (viewModel.canBoardCarriage ? "上车"
                                      : (viewModel.canDriveCarriage ? "驱车" : "马车"))) {
                    if viewModel.state == .entering {
                        viewModel.abortEntrance(reason: "button abort")
                    } else if viewModel.isCarriageDriving {
                        viewModel.stopCarriageDrive()
                    } else if viewModel.canBoardCarriage {
                        viewModel.boardCarriage()
                    } else if viewModel.canDriveCarriage {
                        viewModel.driveCarriageForward()
                    } else {
                        viewModel.startEntrance()
                    }
                }
                .opacity(viewModel.canStartEntrance || viewModel.state == .entering
                         || viewModel.canBoardCarriage || viewModel.canDriveCarriage
                         || viewModel.isCarriageDriving ? 1 : 0.4)
                .disabled(!(viewModel.canStartEntrance || viewModel.state == .entering
                            || viewModel.canDriveCarriage || viewModel.isCarriageDriving))
                .accessibilityIdentifier("entranceButton")

                // AI 人物交互：设备端模型（iOS 26）可用就直接用，不可用退回脚本，
                // 但入口始终在——用户要的是"能和她说话"，不是"能看见一个开关"。
                controlButton(systemName: "bubble.left.and.bubble.right.fill", label: "对话") {
                    showsChat = true
                }
                .disabled(viewModel.state == .loading)
                .accessibilityIdentifier("chatButton")

                // 语音控制：麦克风开起来才亮，听到什么、听懂了什么也显示在下面。
                controlButton(systemName: viewModel.isListening ? "mic.fill" : "mic",
                              label: viewModel.isListening ? "在听" : "语音") {
                    viewModel.startVoiceControl()
                }
                .disabled(viewModel.state == .loading)
                .accessibilityIdentifier("voiceButton")

                // 换装：三套配色（冰原 / 月光 / 暖炉），只换颜色不换模型，点了立刻生效。
                controlButton(systemName: "paintpalette.fill",
                              label: "换装·\(viewModel.costumeTheme.displayName)") {
                    viewModel.cycleCostume()
                }
                .disabled(viewModel.state == .loading)
                .accessibilityIdentifier("costumeButton")
            }

            // 跳舞是主操作，单独占一整行：挤在小方格里容易点偏，
            // 而且它要承载「停止跳舞」这个反向状态，需要更宽的命中区域。
            Button {
                viewModel.toggleDance()
            } label: {
                Label(viewModel.state == .dancing ? "停止跳舞" : "跳舞",
                      systemImage: viewModel.state == .dancing ? "stop.fill" : "figure.dance")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .disabled(!(viewModel.state == .idle || viewModel.state == .dancing))
            .accessibilityIdentifier("danceButton")

            // 配饰、镜头与商店都是"次级入口"，合成一排细胶囊，不跟舞蹈抢地盘。
            HStack(spacing: 8) {
                Button {
                    viewModel.cycleAccessories()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "scissors").font(.system(size: 11, weight: .medium))
                        Text("配饰 · \(viewModel.accessoryLayout.title)")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .disabled(viewModel.state == .loading)
                .accessibilityIdentifier("accessoryButton")

                // 镜头：全身看身段、特写看脸。没有这一档，"眼睛改好了没有"根本看不见。
                Button {
                    viewModel.cycleCameraShot()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: viewModel.cameraShot == .closeUp
                              ? "person.crop.circle.fill" : "person.crop.rectangle")
                            .font(.system(size: 11, weight: .medium))
                        Text("镜头 · \(viewModel.cameraShot.displayName)")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .disabled(viewModel.state == .loading)
                .accessibilityIdentifier("cameraShotButton")

                // 运镜：景别只决定"看多近"，镜头语言还得靠"怎么过去"。
                // 一个按钮轮换推/拉/摇/移/升降/甩，先有运动，画面才不是截图。
                Button {
                    viewModel.cycleCameraMove()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "camera.filters").font(.system(size: 11, weight: .medium))
                        Text("运镜 · \(viewModel.cameraMoveName)")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .disabled(viewModel.state == .loading)
                .accessibilityIdentifier("cameraMoveButton")
                Button {
                    showsShop = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bag.fill").font(.system(size: 11, weight: .medium))
                        Text("商店 · \(StoreCatalog.displayCount)")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .accessibilityIdentifier("shopButton")
            }

            // 语音链路的状态：听到了什么、听懂了什么、为什么没听懂。
            // 不给这行字的话，"语音没反应"就只剩猜。
            if viewModel.isListening || !viewModel.voiceStatus.isEmpty || !viewModel.voiceTranscript.isEmpty {
                VStack(spacing: 2) {
                    if !viewModel.voiceTranscript.isEmpty {
                        Text("听到：\(viewModel.voiceTranscript)")
                            .font(.system(size: 11, weight: .medium))
                            .accessibilityIdentifier("voiceTranscript")
                    }
                    if !viewModel.voiceStatus.isEmpty {
                        Text(viewModel.voiceStatus)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("voiceStatus")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            }
        }
        // 舞蹈清单挂在这一层，和对话面板分属不同视图，两个 sheet 才能各自弹出。
        .sheet(isPresented: $showsDancePicker) {
            DancePickerView(viewModel: viewModel, isPresented: $showsDancePicker)
        }
    }

    /// 音乐音量：滑杆只在音乐开启时出现，避免 HUD 常态占地方（§4.6）。
    private var musicVolumeRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Slider(value: Binding(
                get: { Double(viewModel.musicVolume) },
                set: { viewModel.musicVolume = Float($0) }), in: 0...1)
                .frame(maxWidth: 200)
                .accessibilityIdentifier("musicVolumeSlider")
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }

    /// 两秒后自动消失的一句话，不占常驻 HUD 空间。
    private func toastBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
            Text(text).font(.system(size: 13, weight: .medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .accessibilityIdentifier("toastBanner")
    }

    private func controlButton(systemName: String, label: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemName).font(.system(size: 16, weight: .medium))
                Text(label).font(.system(size: 10, weight: .medium))
            }
            .frame(width: 52, height: 48)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

struct LoadingOverlay: View {
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(message).font(.system(size: 14))
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
