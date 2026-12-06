import Foundation
import AVFoundation
import Speech

// 语音能力：中文语音识别（输入）+ 语音合成（朗读回答）
@MainActor
final class SpeechService: NSObject, ObservableObject {
    static let shared = SpeechService()

    @Published var isListening = false
    @Published var transcript = ""
    @Published var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = .notDetermined
    @Published var speechError = ""

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    // 请求语音识别权限
    func requestAuth() async {
        let status = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        authorizationStatus = status
        if status != .authorized {
            speechError = "语音识别未授权，去设置里打开"
        }
    }

    // 开始听写，边听边回调最新文本
    func startListening(onUpdate: @escaping (String) -> Void) {
        guard !isListening else { return }
        speechError = ""
        if authorizationStatus == .notDetermined {
            Task { await requestAuth() }
        }
        guard authorizationStatus == .authorized else {
            speechError = "未获得语音识别权限"
            return
        }
        guard let recognizer = recognizer, recognizer.isAvailable else {
            speechError = "语音识别当前不可用"
            return
        }

        do {
            try startEngine(recognizer: recognizer, onUpdate: onUpdate)
        } catch {
            speechError = "启动语音失败：\(error.localizedDescription)"
            stopListening()
        }
    }

    private func startEngine(recognizer: SFSpeechRecognizer, onUpdate: @escaping (String) -> Void) throws {
        // 停掉上一次
        task?.cancel(); task = nil
        let node = audioEngine.inputNode

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        // 有条件时尝试端侧识别（iOS 13+，不支持会自动回退云端）
        if #available(iOS 13.0, *) { req.requiresOnDeviceRecognition = false }
        request = req

        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
        audioEngine.prepare()
        try audioEngine.start()

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                if let result = result {
                    let text = result.bestTranscription.formattedString
                    self.transcript = text
                    onUpdate(text)
                }
                if error != nil || (result?.isFinal ?? false) {
                    self.stopListening()
                }
            }
        }
        isListening = true
    }

    func stopListening() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        isListening = false
    }

    // TTS：按句朗读，支持中途停止
    func speak(_ text: String, rate: Float = 0.5) {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let cleaned = cleanForSpeech(text)
        // 按句子切分，逐句朗读，长文本更自然
        let sentences = cleaned.components(separatedBy: CharacterSet(charactersIn: "。！？!?\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for s in sentences {
            let utterance = AVSpeechUtterance(string: s)
            utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN") ?? AVSpeechSynthesisVoice(language: "zh-Hans")
            utterance.rate = rate
            utterance.pitchMultiplier = 1.0
            synthesizer.speak(utterance)
        }
    }

    func stopSpeaking() { synthesizer.stopSpeaking(at: .immediate) }
    var isSpeaking: Bool { synthesizer.isSpeaking }

    private func cleanForSpeech(_ s: String) -> String {
        var t = s
        // 去掉 markdown 标记、代码块围栏、链接语法
        t = t.replacingOccurrences(of: "```", with: "")
        t = t.replacingOccurrences(of: "**", with: "")
        t = t.replacingOccurrences(of: "__", with: "")
        t = t.replacingOccurrences(of: "#", with: "")
        // 去掉行内图片/链接的 URL 部分，保留文字
        if let re = try? NSRegularExpression(pattern: "\\[([^\\]]+)\\]\\([^)]*\\)", options: []) {
            let ns = t as NSString
            t = re.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: ns.length), withTemplate: "$1")
        }
        return t
    }
}

extension SpeechService: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {}
}
