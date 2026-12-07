import Foundation
import SwiftUI
import AVFoundation
import CoreMedia
import UIKit
import UniformTypeIdentifiers

// MARK: - Whisper 长音频转写 + 时间戳分段（独立功能包，不改动工程原文件）
// 复用：CustomEndpoint（kind = .whisper）+ MediaAttachment + FileAttachmentService + MediaDetector（响应兜底）。
// 上传走 multipart/form-data；解析 verbose_json 的 segments，无分段时按标点合成伪时间轴。

struct TranscriptSegment: Identifiable, Hashable {
    let id: UUID
    var start: Double
    var end: Double
    var text: String
    init(id: UUID = UUID(), start: Double, end: Double, text: String) {
        self.id = id; self.start = start; self.end = end; self.text = text
    }
}

struct TranscriptionResult {
    var text: String = ""
    var segments: [TranscriptSegment] = []
    var language: String = ""
    var duration: Double = 0
    var error: String? = nil
}

enum TranscriptionService {

    static func transcribe(audioData: Data,
                           fileName: String,
                           mime: String,
                           endpoint: CustomEndpoint) async -> TranscriptionResult {
        guard endpoint.kind == .whisper else {
            return TranscriptionResult(error: "请选择语音识别（whisper）端点")
        }
        guard let url = URL(string: endpoint.fullURL) else {
            return TranscriptionResult(error: "URL 无效：\(endpoint.fullURL)")
        }

        let boundary = "----DSHAsr\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }

        field("model", endpoint.model.isEmpty ? "whisper-1" : endpoint.model)
        field("response_format", "verbose_json")
        field("timestamp_granularities[]", "segment")

        // extraBody 标量字段合并（language / prompt / temperature 等）
        if !endpoint.extraBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let d = endpoint.extraBody.data(using: .utf8),
           let extra = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            for (k, v) in extra {
                if let s = v as? String { field(k, s) }
                else if let n = v as? NSNumber {
                    let isBool = String(cString: n.objCType) == "c"
                    field(k, isBool ? (n.boolValue ? "true" : "false") : n.stringValue)
                } else if let json = try? JSONSerialization.data(withJSONObject: v),
                          let s = String(data: json, encoding: .utf8) { field(k, s) }
            }
        }

        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        body.append(audioData)
        body.append(Data("\r\n".utf8))
        body.append(Data("--\(boundary)--\r\n".utf8))

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !endpoint.apiKey.isEmpty { req.setValue("Bearer \(endpoint.apiKey)", forHTTPHeaderField: "Authorization") }
        req.httpBody = body
        req.timeoutInterval = 600   // 长音频识别较慢

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                let msg = String(data: data, encoding: .utf8)?.prefix(300) ?? ""
                return TranscriptionResult(error: "HTTP \(http.statusCode) \(msg)")
            }
            var result = TranscriptionResult()
            if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                result.text = (obj["text"] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if result.text.isEmpty {
                    result.text = firstString(in: obj, keys: ["transcript", "result", "output"]) ?? ""
                }
                result.language = obj["language"] as? String ?? ""
                result.duration = (obj["duration"] as? NSNumber)?.doubleValue ?? 0

                if let arr = obj["segments"] as? [[String: Any]] {
                    for d in arr {
                        let start = (d["start"] as? NSNumber)?.doubleValue ?? 0
                        let end = (d["end"] as? NSNumber)?.doubleValue ?? (start + 1)
                        let t = (d["text"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                        if !t.isEmpty { result.segments.append(TranscriptSegment(start: start, end: end, text: t)) }
                    }
                }
                if result.segments.isEmpty, let arr = obj["words"] as? [[String: Any]] {
                    for d in arr {
                        let start = (d["start"] as? NSNumber)?.doubleValue ?? 0
                        let end = (d["end"] as? NSNumber)?.doubleValue ?? (start + 0.5)
                        let t = (d["word"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                        if !t.isEmpty { result.segments.append(TranscriptSegment(start: start, end: end, text: t)) }
                    }
                }
                if result.segments.isEmpty {
                    result.segments = synthesizeSegments(text: result.text, duration: result.duration)
                }
                if let e = firstString(in: obj, keys: ["error", "error_message"]) {
                    result.error = e
                }
            } else if let plain = String(data: data, encoding: .utf8), !plain.isEmpty {
                // 纯文本接口兜底
                result.text = plain.trimmingCharacters(in: .whitespacesAndNewlines)
                result.segments = synthesizeSegments(text: result.text, duration: 0)
            }
            return result
        } catch {
            return TranscriptionResult(error: "网络错误：\(error.localizedDescription)")
        }
    }

    // 把连续文本按句/长度切成带估计时间轴的段落，便于长音频分段展示与回放
    private static func synthesizeSegments(text: String, duration: Double) -> [TranscriptSegment] {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        var parts = clean.components(separatedBy: CharacterSet(charactersIn: "。！？!?\n."))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts.count <= 1 {
            let chars = Array(clean)
            parts = stride(from: 0, to: chars.count, by: 80).map { i in
                String(chars[i..<min(i + 80, chars.count)])
            }
        }
        let total = max(duration, Double(parts.count) * 2)
        let per = total / Double(parts.count)
        var cursor = 0.0
        var out: [TranscriptSegment] = []
        for p in parts {
            out.append(TranscriptSegment(start: cursor, end: cursor + per, text: p))
            cursor += per
        }
        return out
    }

    private static func firstString(in value: Any, keys: [String], depth: Int = 0) -> String? {
        guard depth < 10 else { return nil }
        if let dict = value as? [String: Any] {
            for k in keys { if let s = dict[k] as? String, !s.isEmpty { return s } }
            for (_, v) in dict { if let s = firstString(in: v, keys: keys, depth: depth + 1) { return s } }
        } else if let arr = value as? [Any] {
            for v in arr { if let s = firstString(in: v, keys: keys, depth: depth + 1) { return s } }
        }
        return nil
    }
}

// MARK: - ViewModel

@MainActor
final class TranscriptionViewModel: ObservableObject {
    @Published var audio: MediaAttachment?
    @Published var fileName = ""
    @Published var isBusy = false
    @Published var errorMessage = ""
    @Published var result: TranscriptionResult?
    @Published var player: AVPlayer?
    @Published var playingSegmentID: UUID?

    private var localAudioURL: URL?

    func loadAudio(from url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let r = await FileAttachmentService.from(url: url)
        guard let att = r.attachment, att.kind == .audio else {
            errorMessage = r.error ?? "请选择音频文件"
            return
        }
        audio = att
        fileName = att.name.isEmpty ? url.lastPathComponent : att.name
        errorMessage = ""
        result = nil
        stopPlayback()
        localAudioURL = nil
        if let data = Data(base64Encoded: att.base64), !data.isEmpty {
            let ext = (fileName as NSString).pathExtension.lowercased()
            let name = "dsh-asr-\(UUID().uuidString)" + (ext.isEmpty ? ".m4a" : "." + ext)
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            if (try? data.write(to: tmp)) != nil { localAudioURL = tmp }
        }
    }

    func transcribe(endpoint: CustomEndpoint) async {
        guard endpoint.kind == .whisper else { errorMessage = "请选择语音识别端点"; return }
        guard let att = audio, let data = Data(base64Encoded: att.base64), !data.isEmpty else {
            errorMessage = "音频数据无效，请重新选择文件"; return
        }
        isBusy = true; errorMessage = ""; result = nil
        defer { isBusy = false }
        let r = await TranscriptionService.transcribe(
            audioData: data,
            fileName: fileName.isEmpty ? "audio.m4a" : fileName,
            mime: att.mime.isEmpty ? "audio/mpeg" : att.mime,
            endpoint: endpoint)
        if let e = r.error { errorMessage = e } else { result = r }
    }

    func play(segment: TranscriptSegment) {
        guard let u = localAudioURL else { errorMessage = "本地音频不可用"; return }
        if player == nil { player = AVPlayer(url: u) }
        player?.seek(to: CMTime(seconds: max(0, segment.start), preferredTimescale: 600),
                     toleranceBefore: .zero, toleranceAfter: .zero)
        player?.play()
        playingSegmentID = segment.id
        let target = segment.id
        Task { @MainActor in
            let length = max(0.2, segment.end - segment.start)
            try? await Task.sleep(nanoseconds: UInt64(length * 1_000_000_000))
            if playingSegmentID == target {
                player?.pause()
                playingSegmentID = nil
            }
        }
    }

    func stopPlayback() {
        player?.pause()
        player = nil
        playingSegmentID = nil
    }

    static func timeText(_ t: Double) -> String {
        let total = max(0, Int(t))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - View

struct TranscriptionView: View {
    let endpoints: [CustomEndpoint]
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = TranscriptionViewModel()
    @State private var showImporter = false
    @State private var endpointID: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Form {
                    Section("音频文件") {
                        Button { showImporter = true } label: {
                            Label(model.fileName.isEmpty ? "选择长音频文件" : model.fileName,
                                  systemImage: "waveform.circle")
                        }
                        if let att = model.audio {
                            Text("大小 \(att.base64.count / 1024) KB · \(att.mime)")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Section("识别端点") {
                        if endpoints.isEmpty {
                            Text("没有可用的语音识别端点，请先在「能力」里添加 whisper 端点。")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Picker("端点", selection: $endpointID) {
                                ForEach(endpoints) { Text($0.name).tag(Optional($0.id)) }
                            }
                        }
                    }
                    if !model.errorMessage.isEmpty {
                        Section { Text(model.errorMessage).font(.caption).foregroundStyle(.red) }
                    }
                }
                .frame(maxHeight: 260)

                if let r = model.result {
                    HStack {
                        Text("共 \(r.segments.count) 段")
                            .font(.caption).foregroundStyle(.secondary)
                        if !r.language.isEmpty { Text("· \(r.language)").font(.caption).foregroundStyle(.secondary) }
                        if r.duration > 0 { Text("· \(TranscriptionViewModel.timeText(r.duration))").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button {
                            UIPasteboard.general.string = r.text
                        } label: { Label("复制全文", systemImage: "doc.on.doc") }
                        .font(.caption).buttonStyle(.plain).foregroundStyle(.blue)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(r.segments) { seg in
                                Button { model.play(segment: seg) } label: {
                                    HStack(alignment: .top, spacing: 10) {
                                        Text(TranscriptionViewModel.timeText(seg.start))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.blue)
                                            .frame(width: 44, alignment: .leading)
                                        Text(seg.text).font(.subheadline)
                                            .foregroundStyle(model.playingSegmentID == seg.id ? .blue : .primary)
                                        Spacer(minLength: 0)
                                        Image(systemName: model.playingSegmentID == seg.id ? "pause.circle" : "play.circle")
                                            .foregroundStyle(.blue)
                                    }
                                    .padding(10)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                } else if model.isBusy {
                    Spacer()
                    ProgressView("识别中…")
                    Spacer()
                } else {
                    Spacer()
                    Text("选择音频并转写后，这里按时间戳分段显示；点任意段可从该时刻播放。")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Spacer()
                }
            }
            .navigationTitle("音频转写")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        guard let ep = endpoints.first(where: { $0.id == endpointID }) else { return }
                        Task { await model.transcribe(endpoint: ep) }
                    } label: {
                        if model.isBusy { ProgressView().scaleEffect(0.7) } else { Text("转写") }
                    }.disabled(endpointID == nil || model.audio == nil || model.isBusy)
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio]) { result in
                switch result {
                case .success(let urls):
                    Task { @MainActor in
                        for u in urls { await model.loadAudio(from: u) }
                    }
                case .failure(let e):
                    model.errorMessage = "选择失败：\(e.localizedDescription)"
                }
            }
            .onDisappear { model.stopPlayback() }
        }
    }
}
