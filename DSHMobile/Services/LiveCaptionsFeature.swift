//  LiveCaptionsFeature.swift
//  DSHMobile · 实时双语字幕：模型 / SRT / 识别引擎（自包含，无第三方依赖）
//
//  只使用 Foundation / AVFoundation / Speech / SwiftUI / UniformTypeIdentifiers。
//  并发要点：识别回调在系统线程，先把结果拆成值类型，再 Task { @MainActor } 回主线程改状态；
//  AVAudioNode tap 闭包只捕获 @unchecked Sendable 的请求盒子，不捕获 self。

import Foundation
import AVFoundation
import Speech
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 字幕位置

enum CaptionPosition: String, CaseIterable, Identifiable {
    case top
    case middle
    case bottom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .top: return "顶部"
        case .middle: return "居中"
        case .bottom: return "底部"
        }
    }
}

// MARK: - 字幕样式

struct CaptionStyle {
    var fontSize: CGFloat = 22
    var showBackground = true
    var showTranslation = true
    var position: CaptionPosition = .bottom
}

// MARK: - 字幕行（Identifiable 供 ForEach / sheet(item:) 使用）

struct CaptionLine: Identifiable, Hashable {
    let id: UUID
    var start: TimeInterval
    var end: TimeInterval
    var original: String
    var translation: String?

    init(id: UUID = UUID(),
         start: TimeInterval,
         end: TimeInterval,
         original: String,
         translation: String? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.original = original
        self.translation = translation
    }
}

// MARK: - SRT 生成

enum CaptionSRT {
    static func stamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secondPart = total % 60
        let millis = max(0, min(999, Int((seconds - Double(total)) * 1000)))
        return String(format: "%02d:%02d:%02d,%03d", hours, minutes, secondPart, millis)
    }

    static func text(from lines: [CaptionLine]) -> String {
        guard !lines.isEmpty else { return "" }
        return lines.enumerated().map { index, line in
            let translated = line.translation ?? ""
            let body = translated.isEmpty ? line.original : "\(line.original)\n\(translated)"
            return "\(index + 1)\n\(stamp(line.start)) --> \(stamp(line.end))\n\(body)\n"
        }.joined(separator: "\n")
    }
}

// MARK: - 导出文档（FileDocument 满足 fileExporter；额外 Identifiable 兼容 item 版本）

struct CaptionDocument: FileDocument, Identifiable {
    let id: UUID
    var text: String

    init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }

    static var readableContentTypes: [UTType] { [.plainText] }

    init(configuration: ReadConfiguration) throws {
        id = UUID()
        text = String(data: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

// MARK: - tap 闭包安全盒子（不捕获 self，规避 Sendable 警告）

private final class CaptionRequestBox: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest

    init(_ request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        request.append(buffer)
    }
}

// MARK: - 识别引擎

@MainActor
final class CaptionEngine: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var liveText = ""
    @Published private(set) var lines: [CaptionLine] = []
    @Published var errorMessage = ""

    /// 翻译器由外部注入；返回 nil / 空串时显示占位文案。
    var translator: ((String) -> String)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var sessionStart = Date()
    private var timelineStart = Date()

    // MARK: 权限请求

    private func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func requestMicrophone() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: 生命周期

    func start() async {
        guard !isRunning else { return }
        errorMessage = ""
        guard await requestSpeechAuthorization() else {
            errorMessage = "未获得语音识别权限，请在设置中开启。"
            return
        }
        guard await requestMicrophone() else {
            errorMessage = "未获得麦克风权限，请在设置中开启。"
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "当前设备或网络暂不支持语音识别。"
            return
        }
        do {
            try startEngine(recognizer: recognizer)
        } catch {
            errorMessage = "启动识别失败：\(error.localizedDescription)"
            stop()
        }
    }

    private func startEngine(recognizer: SFSpeechRecognizer) throws {
        task?.cancel()
        task = nil
        request?.endAudio()
        request = nil

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        request = req
        let box = CaptionRequestBox(req)

        let node = audioEngine.inputNode
        let format = node.outputFormat(forBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            box.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()

        let now = Date()
        timelineStart = now
        sessionStart = now
        liveText = ""

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString ?? ""
            let isFinal = result?.isFinal ?? false
            let message = error?.localizedDescription
            Task { @MainActor [weak self] in
                self?.ingest(text: text, isFinal: isFinal, errorMessage: message)
            }
        }
        isRunning = true
    }

    func stop() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        if !liveText.isEmpty { commit(text: liveText) }
        liveText = ""
        isRunning = false
    }

    // MARK: 结果处理（已在主线程）

    private func ingest(text: String, isFinal: Bool, errorMessage: String?) {
        guard isRunning else { return }
        liveText = text
        if !text.isEmpty && (isFinal || errorMessage != nil) {
            commit(text: text)
        }
        liveText = ""
        if isFinal || errorMessage != nil {
            stop()
            if let errorMessage {
                self.errorMessage = "识别结束：\(errorMessage)"
            }
        }
    }

    private func commit(text: String) {
        let now = Date()
        let start = max(0, sessionStart.timeIntervalSince(timelineStart))
        let end = max(start + 0.1, now.timeIntervalSince(timelineStart))
        let translated = translator?(text)
        let line = CaptionLine(start: start, end: end, original: text, translation: translated)
        lines.append(line)
        sessionStart = now
    }

    func clearHistory() {
        lines.removeAll()
        let now = Date()
        timelineStart = now
        sessionStart = now
    }

    func remove(at offsets: IndexSet) {
        lines.remove(atOffsets: offsets)
    }

    // MARK: 展示辅助

    func translationText(for line: CaptionLine) -> String {
        if let text = line.translation, !text.isEmpty { return text }
        return "（译文占位，可注入翻译器）"
    }

    func translationPreview(for text: String) -> String {
        if let output = translator?(text), !output.isEmpty { return output }
        return "（译文占位，可注入翻译器）"
    }

    var srtText: String { CaptionSRT.text(from: lines) }
}
