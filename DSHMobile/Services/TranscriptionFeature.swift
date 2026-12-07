import Foundation
import SwiftUI
import AVFoundation
import Speech
import UIKit
import UniformTypeIdentifiers

// MARK: - TranscriptionFeature：系统 Speech 框架语音转写（自包含）
//
// 两种模式：
// 1. 实时识别：按键说话（push-to-talk），每次停止生成一段带时间戳的分段。
// 2. 音频文件：fileImporter 选音频，用 SFSpeechURLRecognitionRequest 转写，
//    优先采用引擎返回的逐段 timestamp，拿不到时回退成整段。
//
// 并发注意：Speech 与麦克风权限回调都在系统线程，统一用 DispatchQueue.main.async
// 回到主线程更新 @Published，避免 UI 更新线程错误。
// 只用系统框架；构造参数按声明顺序传递；视图拆成小的 @ViewBuilder 函数。

// MARK: - 时间格式化

enum TranscriptTime {
    static func text(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - 模型

struct TranscriptSegment: Identifiable, Codable, Hashable {
    var id: UUID
    var start: TimeInterval
    var end: TimeInterval
    var text: String

    init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval, text: String) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
    }
}

struct TranscriptDocument: Codable {
    var fullText: String
    var segments: [TranscriptSegment]
    var language: String
    var source: String
    var createdAt: Date

    init(fullText: String = "",
         segments: [TranscriptSegment] = [],
         language: String = "",
         source: String = "",
         createdAt: Date = Date()) {
        self.fullText = fullText
        self.segments = segments
        self.language = language
        self.source = source
        self.createdAt = createdAt
    }

    // 导出为带时间戳的纯文本
    var exportText: String {
        guard !segments.isEmpty else { return fullText }
        let lines = segments.map { "[\(TranscriptTime.text($0.start))] \($0.text)" }
        return lines.joined(separator: "\n")
    }

    mutating func append(segment: TranscriptSegment) {
        segments.append(segment)
        fullText = segments.map { $0.text }.joined(separator: "\n")
    }
}

// MARK: - 系统分享面板（导出文本）

struct TranscriptShareSheet: UIViewControllerRepresentable {
    let text: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // 无需更新
    }
}

// MARK: - 识别引擎

@MainActor
final class SpeechTranscriber: ObservableObject {
    @Published var document = TranscriptDocument()
    @Published var liveText: String = ""
    @Published private(set) var elapsed: TimeInterval = 0
    @Published var isRecording: Bool = false
    @Published var isBusy: Bool = false
    @Published var speechStatus: SFSpeechRecognizerAuthorizationStatus?
    @Published var micGranted: Bool = false
    @Published var errorMessage: String = ""
    @Published var mode: Int = 0 // 0 = 实时识别，1 = 音频文件

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()

    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var fileTask: SFSpeechRecognitionTask?
    private var hasTap = false
    private var documentStart: Date?
    private var segmentStart: Date?
    private var tickTask: Task<Void, Never>?
    private var scopedURL: URL?

    // MARK: 权限

    func requestPermissions() {
        // 系统回调不在主线程，必须切回主线程再更新 UI 状态
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                self?.speechStatus = status
            }
        }
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                self?.micGranted = granted
            }
        }
    }

    // MARK: 实时识别

    func startLive() {
        guard !isRecording else { return }
        errorMessage = ""

        guard speechStatus == .authorized else {
            errorMessage = "请先授权语音识别权限"
            return
        }
        guard micGranted else {
            errorMessage = "请先授权麦克风权限"
            return
        }
        guard let recognizer = recognizer, recognizer.isAvailable else {
            errorMessage = "当前区域不支持语音识别，或识别器暂不可用"
            return
        }

        // 清理上一次可能残留的任务
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        fileTask?.cancel()
        fileTask = nil

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "音频会话失败：\(error.localizedDescription)"
            return
        }

        if documentStart == nil { documentStart = Date() }
        segmentStart = Date()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        recognitionRequest = request
        liveText = ""

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }
        hasTap = true

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            teardownAudio()
            errorMessage = "启动麦克风失败：\(error.localizedDescription)"
            return
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            DispatchQueue.main.async {
                if let result = result {
                    self.liveText = result.bestTranscription.formattedString
                    if result.isFinal {
                        self.finishLiveSegment(text: self.liveText)
                        return
                    }
                }
                if let error = error {
                    self.errorMessage = "识别中断：\(error.localizedDescription)"
                    self.teardownAudio()
                }
            }
        }

        isRecording = true
        startTicker()
    }

    /// 用户点「停止」：结束音频流，保留 recognitionTask 等待最终回调由 finishLiveSegment 收尾
    func stopLive() {
        guard isRecording else { return }
        recognitionRequest?.endAudio()
        isRecording = false
        stopTicker()
        if hasTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        if audioEngine.isRunning { audioEngine.stop() }
    }

    private func finishLiveSegment(text raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = documentStart ?? Date()
        let start = segmentStart?.timeIntervalSince(base) ?? 0
        let end = max(start + 0.3, Date().timeIntervalSince(base))
        if !text.isEmpty {
            let segment = TranscriptSegment(id: UUID(), start: start, end: end, text: text)
            document.append(segment: segment)
            if document.source.isEmpty { document.source = "实时识别" }
            if document.language.isEmpty { document.language = "zh-CN" }
        }
        liveText = ""
        teardownAudio()
    }

    // MARK: 音频文件转写

    func transcribeFile(url: URL) {
        guard speechStatus == .authorized else {
            errorMessage = "请先授权语音识别权限"
            return
        }
        guard let recognizer = recognizer, recognizer.isAvailable else {
            errorMessage = "识别器不可用"
            return
        }

        let accessed = url.startAccessingSecurityScopedResource()
        scopedURL = accessed ? url : nil

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.taskHint = .dictation

        errorMessage = ""
        isBusy = true
        document = TranscriptDocument()
        fileTask?.cancel()

        fileTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            DispatchQueue.main.async {
                if let error = error {
                    self.isBusy = false
                    self.errorMessage = "识别失败：\(error.localizedDescription)"
                    self.releaseScopedURL()
                    return
                }
                guard let result = result, result.isFinal else { return }

                let transcription = result.bestTranscription
                let full = transcription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                var segments: [TranscriptSegment] = []
                for item in transcription.segments {
                    let text = item.substring.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty {
                        let segment = TranscriptSegment(id: UUID(),
                                                        start: item.timestamp,
                                                        end: item.timestamp + item.duration,
                                                        text: text)
                        segments.append(segment)
                    }
                }
                if segments.isEmpty && !full.isEmpty {
                    let estimated = max(1, Double(full.count) * 0.25)
                    let segment = TranscriptSegment(id: UUID(), start: 0, end: estimated, text: full)
                    segments.append(segment)
                }

                self.document = TranscriptDocument(fullText: full,
                                                   segments: segments,
                                                   language: recognizer.locale.identifier,
                                                   source: "音频文件",
                                                   createdAt: Date())
                self.isBusy = false
                self.releaseScopedURL()
            }
        }
    }

    // MARK: 清理

    func clearTranscript() {
        document = TranscriptDocument()
        liveText = ""
        errorMessage = ""
    }

    func cancelAll() {
        recognitionTask?.cancel()
        fileTask?.cancel()
        teardownAudio()
        isBusy = false
        releaseScopedURL()
    }

    private func teardownAudio() {
        if hasTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        if audioEngine.isRunning { audioEngine.stop() }
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false
        stopTicker()
    }

    private func releaseScopedURL() {
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
    }

    private func startTicker() {
        stopTicker()
        tickTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if let start = self.segmentStart {
                    self.elapsed = Date().timeIntervalSince(start)
                }
            }
        }
    }

    private func stopTicker() {
        tickTask?.cancel()
        tickTask = nil
    }
}

// MARK: - View（body 保持短小，区块拆成小函数）

struct TranscriptionView: View {
    @StateObject private var transcriber: SpeechTranscriber
    @Environment(\.dismiss) private var dismiss
    @State private var showImporter = false
    @State private var showShare = false
    @State private var fileName: String = ""

    @MainActor
    init() {
        _transcriber = StateObject(wrappedValue: SpeechTranscriber())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                modePicker
                contentSection
                Divider()
                resultSection
            }
            .navigationTitle("语音转写")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { transcriber.clearTranscript() }
                }
            }
            .onAppear { transcriber.requestPermissions() }
            .onDisappear { transcriber.cancelAll() }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [UTType.audio]) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        fileName = url.lastPathComponent
                        Task { @MainActor in
                            transcriber.transcribeFile(url: url)
                        }
                    }
                case .failure(let error):
                    Task { @MainActor in
                        transcriber.errorMessage = "选择失败：\(error.localizedDescription)"
                    }
                }
            }
            .sheet(isPresented: $showShare) {
                TranscriptShareSheet(text: transcriber.document.exportText)
            }
        }
    }

    // MARK: 区块

    @ViewBuilder
    private var modePicker: some View {
        Picker("模式", selection: $transcriber.mode) {
            Text("实时识别").tag(0)
            Text("音频文件").tag(1)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var contentSection: some View {
        if let status = transcriber.speechStatus {
            if status == .denied || status == .restricted {
                Text("语音识别权限未开启，请在「设置 > 隐私与安全性 > 语音识别」中允许。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding()
            } else if status != .authorized {
                Button("请求语音识别权限") { transcriber.requestPermissions() }
                    .padding()
            } else if transcriber.mode == 0 {
                liveSection
            } else {
                fileSection
            }
        } else {
            ProgressView("正在检查权限…").padding()
        }
    }

    @ViewBuilder
    private var liveSection: some View {
        VStack(spacing: 10) {
            Button {
                if transcriber.isRecording {
                    transcriber.stopLive()
                } else {
                    transcriber.startLive()
                }
            } label: {
                Label(transcriber.isRecording ? "停止并生成分段" : "开始实时识别",
                      systemImage: transcriber.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                    .font(.headline)
                    .foregroundStyle(transcriber.isRecording ? .red : .blue)
            }
            .buttonStyle(.plain)

            if transcriber.isRecording {
                HStack(spacing: 6) {
                    ProgressView().scaleEffect(0.6)
                    Text("正在聆听 \(TranscriptTime.text(transcriber.elapsed))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !transcriber.liveText.isEmpty {
                Text(transcriber.liveText)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            }

            if !transcriber.micGranted {
                Button("请求麦克风权限") { transcriber.requestPermissions() }
                    .font(.caption)
            }
            if !transcriber.errorMessage.isEmpty {
                Text(transcriber.errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var fileSection: some View {
        VStack(spacing: 10) {
            Button {
                showImporter = true
            } label: {
                Label(fileName.isEmpty ? "选择音频并转写" : fileName,
                      systemImage: "folder.circle")
            }
            if transcriber.isBusy {
                ProgressView("正在转写音频…")
            }
            if !transcriber.errorMessage.isEmpty {
                Text(transcriber.errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("转写结果（\(transcriber.document.segments.count) 段）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !transcriber.document.exportText.isEmpty {
                    Button {
                        UIPasteboard.general.string = transcriber.document.exportText
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    .font(.caption)
                    Button {
                        showShare = true
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                    .font(.caption)
                }
            }

            if transcriber.document.segments.isEmpty {
                Text("识别后，这里按时间戳分段显示。可以复制全文或导出文本。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(transcriber.document.segments) { segment in
                            segmentRow(segment)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func segmentRow(_ segment: TranscriptSegment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(TranscriptTime.text(segment.start))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.blue)
                .frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(segment.text)
                    .font(.subheadline)
                Text("至 \(TranscriptTime.text(segment.end))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}
