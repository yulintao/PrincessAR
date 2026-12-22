import AVFoundation
import Foundation
import Speech

/// 麦克风 → 文字。只负责"把听到的话交出去"，判断它是什么意思交给 `VoiceIntentParser`。
@MainActor
public protocol VoiceCommandListening: AnyObject {
    var isListening: Bool { get }
    func start(onTranscript: @escaping (String) -> Void,
               onFailure: @escaping (String) -> Void) throws
    func stop()
}

public enum VoiceControlError: LocalizedError {
    case recogniserUnavailable
    case noAudioInput
    case speechPermissionDenied

    public var errorDescription: String? {
        switch self {
        case .recogniserUnavailable:
            return "这台设备没有中文语音识别（模拟器通常没有）"
        case .noAudioInput:
            return "没有可用的麦克风输入"
        case .speechPermissionDenied:
            return "语音识别权限被拒绝，请在设置里打开"
        }
    }
}

/// Apple 自带 `SFSpeechRecognizer`（设备端优先，不联网也能听）。
///
/// 说明：模拟器没有麦克风，`AVAudioEngine.inputNode` 会直接抛错——这里如实上报，
/// 由 ViewModel 把它变成一句人话，而不是让按钮点下去毫无反应。
@MainActor
public final class SpeechVoiceCommandListener: VoiceCommandListening {

    private let recogniser = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var onTranscript: ((String) -> Void)?
    private var onFailure: ((String) -> Void)?

    public private(set) var isListening = false
    /// 最近一次识别到的整句，界面上直接显示，让用户知道"它到底听到了什么"。
    public private(set) var lastTranscript = ""

    public init() {}

    public func start(onTranscript: @escaping (String) -> Void,
                      onFailure: @escaping (String) -> Void) throws {
        guard !isListening else { return }
        self.onTranscript = onTranscript
        self.onFailure = onFailure

        guard let recogniser, recogniser.isAvailable else {
            throw VoiceControlError.recogniserUnavailable
        }
        guard SFSpeechRecognizer.authorizationStatus() != .denied else {
            throw VoiceControlError.speechPermissionDenied
        }

        let input = audioEngine.inputNode
        guard input.inputFormat(forBus: 0).sampleRate > 0 else {
            throw VoiceControlError.noAudioInput
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recogniser.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.request = request

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.inputFormat(forBus: 0)) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        task = recogniser.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    if !text.isEmpty, text != self.lastTranscript {
                        self.lastTranscript = text
                        self.onTranscript?(text)
                    }
                    if result.isFinal { self.stop() }
                }
                if let error, self.isListening {
                    self.onFailure?("识别中断：\(error.localizedDescription)")
                    self.stop()
                }
            }
        }
        isListening = true
    }

    public func stop() {
        guard isListening else { return }
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
    }

    /// 申请权限。首次使用时系统会弹窗；用户拒了就如实返回 false。
    public static func requestPermission() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speech else { return false }
        return await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}

