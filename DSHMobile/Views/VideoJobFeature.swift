import Foundation
import SwiftUI

// MARK: - 视频异步任务轮询（独立功能包，不改动工程原文件）
// 复用：CustomEndpoint（kind = .video）+ MediaAttachment + MediaDetector + MediaAttachmentView。
// 流程：POST 提交拿 job id → GET 轮询状态/进度 → 完成后产物转 video 附件回写。

enum VideoJobStatus: String {
    case queued, running, succeeded, failed, cancelled, unknown

    var label: String {
        switch self {
        case .queued: return "排队中"
        case .running: return "生成中"
        case .succeeded: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        case .unknown: return "处理中"
        }
    }

    var isTerminal: Bool {
        switch self {
        case .succeeded, .failed, .cancelled: return true
        default: return false
        }
    }
}

struct VideoJob {
    var id: String = ""
    var statusURL: String = ""
    var status: VideoJobStatus = .queued
    var statusText: String = ""
    var progress: Double = 0        // 0...1
    var attachments: [MediaAttachment] = []
    var error: String? = nil
}

enum VideoJobService {

    struct SubmitResult {
        var job = VideoJob()
        var error: String? = nil
    }

    // MARK: 提交任务
    static func submit(prompt: String, endpoint: CustomEndpoint) async -> SubmitResult {
        guard endpoint.kind == .video else { return SubmitResult(error: "请选择视频（video）端点") }
        guard let url = URL(string: endpoint.fullURL) else {
            return SubmitResult(error: "URL 无效：\(endpoint.fullURL)")
        }
        var body: [String: Any] = [
            "model": endpoint.model.isEmpty ? "sora-1" : endpoint.model,
            "prompt": prompt
        ]
        mergeExtra(endpoint.extraBody, into: &body)

        guard let json = try? JSONSerialization.data(withJSONObject: body) else {
            return SubmitResult(error: "请求体序列化失败")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !endpoint.apiKey.isEmpty { req.setValue("Bearer \(endpoint.apiKey)", forHTTPHeaderField: "Authorization") }
        req.httpBody = json
        req.timeoutInterval = 120

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                let msg = String(data: data, encoding: .utf8)?.prefix(300) ?? ""
                return SubmitResult(error: "HTTP \(http.statusCode) \(msg)")
            }
            var job = VideoJob()
            if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                apply(obj, to: &job)
            }
            if job.id.isEmpty && job.attachments.isEmpty {
                return SubmitResult(error: "响应里没找到任务 id 或视频产物")
            }
            if !job.attachments.isEmpty {
                job.status = .succeeded
                job.progress = 1
            }
            return SubmitResult(job: job)
        } catch {
            return SubmitResult(error: "网络错误：\(error.localizedDescription)")
        }
    }

    // MARK: 查询一次状态
    static func poll(job current: VideoJob, endpoint: CustomEndpoint) async -> VideoJob {
        var job = current
        guard let u = statusURL(for: job, endpoint: endpoint), let url = URL(string: u) else {
            job.error = "状态地址无效"
            job.status = .failed
            return job
        }
        var req = URLRequest(url: url)
        if !endpoint.apiKey.isEmpty { req.setValue("Bearer \(endpoint.apiKey)", forHTTPHeaderField: "Authorization") }
        req.timeoutInterval = 60
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                job.error = "HTTP \(http.statusCode)"
                return job
            }
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                job.error = "状态响应不是 JSON"
                return job
            }
            apply(obj, to: &job)
            if job.status == .succeeded && !job.attachments.isEmpty { job.progress = 1 }
        } catch {
            job.error = "网络错误：\(error.localizedDescription)"
        }
        return job
    }

    // MARK: 尽力取消任务（DELETE；部分服务用 POST /cancel，接入方可按服务端改）
    static func cancel(job: VideoJob, endpoint: CustomEndpoint) async {
        guard let u = statusURL(for: job, endpoint: endpoint), let url = URL(string: u) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        if !endpoint.apiKey.isEmpty { req.setValue("Bearer \(endpoint.apiKey)", forHTTPHeaderField: "Authorization") }
        req.timeoutInterval = 30
        _ = try? await URLSession.shared.data(for: req)
    }

    // MARK: - 内部工具

    private static func mergeExtra(_ raw: String, into body: inout [String: Any]) {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let d = raw.data(using: .utf8),
              let extra = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        // 这两个键是本地轮询配置，不发给服务端
        let reserved: Set<String> = ["status_path", "status_url"]
        for (k, v) in extra where !reserved.contains(k) { body[k] = v }
    }

    private static func statusURL(for job: VideoJob, endpoint: CustomEndpoint) -> String? {
        if !job.statusURL.isEmpty { return job.statusURL }
        guard !job.id.isEmpty else { return nil }
        var template = ""
        if let d = endpoint.extraBody.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
           let p = obj["status_path"] as? String, !p.isEmpty {
            template = p
        } else {
            let submitPath = endpoint.resolvedPath.hasPrefix("/") ? endpoint.resolvedPath : "/" + endpoint.resolvedPath
            template = submitPath + "/{id}"
        }
        let path = template.replacingOccurrences(of: "{id}", with: job.id)
        if path.hasPrefix("http://") || path.hasPrefix("https://") { return path }
        let base = endpoint.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return base + (path.hasPrefix("/") ? path : "/" + path)
    }

    private static func apply(_ obj: [String: Any], to job: inout VideoJob) {
        if job.id.isEmpty {
            job.id = firstString(in: obj, keys: ["id", "job_id", "task_id", "request_id", "taskId"]) ?? ""
        }
        if job.statusURL.isEmpty {
            job.statusURL = firstString(in: obj, keys: ["status_url", "poll_url", "check_url"]) ?? ""
        }
        if let s = firstString(in: obj, keys: ["status", "state"]) {
            job.status = parseStatus(s)
            job.statusText = s
        }
        if let p = firstNumber(in: obj, keys: ["progress", "percentage"]) {
            job.progress = p > 1 ? p / 100 : p
        }
        if let e = firstString(in: obj, keys: ["error", "error_message", "errorMessage", "detail"]) {
            job.error = e
            if job.status != .succeeded { job.status = .failed }
        }
        let found = MediaDetector.detect(fromJSON: obj)
        if !found.isEmpty {
            job.attachments = found
        } else if let u = firstURL(in: obj), !u.isEmpty {
            job.attachments = [MediaAttachment(kind: .video, url: u, alt: "视频产物")]
        } else if let b64 = firstBase64(in: obj), b64.count > 64 {
            job.attachments = [MediaAttachment(kind: .video, base64: b64,
                                               mime: "video/mp4", alt: "视频产物")]
        }
    }

    private static func parseStatus(_ raw: String) -> VideoJobStatus {
        let s = raw.lowercased()
        if s.contains("succ") || s.contains("complet") || s.contains("done") { return .succeeded }
        if s.contains("fail") || s.contains("error") { return .failed }
        if s.contains("cancel") { return .cancelled }
        if s.contains("queue") || s.contains("pending") || s.contains("wait") { return .queued }
        if s.contains("run") || s.contains("process") || s.contains("progress") { return .running }
        return .unknown
    }

    private static func firstString(in value: Any, keys: [String], depth: Int = 0) -> String? {
        guard depth < 12 else { return nil }
        if let dict = value as? [String: Any] {
            for k in keys { if let s = dict[k] as? String, !s.isEmpty { return s } }
            for (_, v) in dict { if let s = firstString(in: v, keys: keys, depth: depth + 1) { return s } }
        } else if let arr = value as? [Any] {
            for v in arr { if let s = firstString(in: v, keys: keys, depth: depth + 1) { return s } }
        }
        return nil
    }

    private static func firstNumber(in value: Any, keys: [String], depth: Int = 0) -> Double? {
        guard depth < 12 else { return nil }
        if let dict = value as? [String: Any] {
            for k in keys { if let n = dict[k] as? NSNumber { return n.doubleValue } }
            for (_, v) in dict { if let n = firstNumber(in: v, keys: keys, depth: depth + 1) { return n } }
        } else if let arr = value as? [Any] {
            for v in arr { if let n = firstNumber(in: v, keys: keys, depth: depth + 1) { return n } }
        }
        return nil
    }

    private static func firstURL(in value: Any, depth: Int = 0) -> String? {
        guard depth < 12 else { return nil }
        if let s = value as? String {
            return (s.hasPrefix("http://") || s.hasPrefix("https://") || s.hasPrefix("data:")) ? s : nil
        }
        if let dict = value as? [String: Any] {
            for k in ["url", "video_url", "output", "download_url", "file_url", "href", "link"] {
                if let s = dict[k] as? String, s.hasPrefix("http") || s.hasPrefix("data:") { return s }
            }
            for (_, v) in dict { if let u = firstURL(in: v, depth: depth + 1) { return u } }
        } else if let arr = value as? [Any] {
            for v in arr { if let u = firstURL(in: v, depth: depth + 1) { return u } }
        }
        return nil
    }

    private static func firstBase64(in value: Any, depth: Int = 0) -> String? {
        guard depth < 12 else { return nil }
        if let dict = value as? [String: Any] {
            for k in ["b64_json", "base64", "video_b64", "data"] {
                if let s = dict[k] as? String, s.count > 64, !s.hasPrefix("http") { return s }
            }
            for (_, v) in dict { if let b = firstBase64(in: v, depth: depth + 1) { return b } }
        } else if let arr = value as? [Any] {
            for v in arr { if let b = firstBase64(in: v, depth: depth + 1) { return b } }
        }
        return nil
    }
}

// MARK: - ViewModel（轮询在 MainActor 内用 Task + sleep，await 后回主线程更新）

@MainActor
final class VideoJobViewModel: ObservableObject {
    @Published var prompt = ""
    @Published var job: VideoJob?
    @Published var isPolling = false
    @Published var errorMessage = ""
    @Published var interval: Double = 3
    @Published var completionAttachments: [MediaAttachment] = []
    private var pollTask: Task<Void, Never>?

    func start(endpoint: CustomEndpoint) async {
        guard endpoint.kind == .video else { errorMessage = "请选择视频端点"; return }
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "请输入提示词"; return
        }
        errorMessage = ""
        completionAttachments = []
        let r = await VideoJobService.submit(prompt: prompt, endpoint: endpoint)
        if let e = r.error { errorMessage = e; return }
        var j = r.job
        job = j
        // 同步返回产物的服务直接收尾
        if !j.attachments.isEmpty || j.status == .succeeded {
            j.status = .succeeded
            j.progress = 1
            job = j
            completionAttachments = j.attachments
            return
        }
        startPolling(endpoint: endpoint)
    }

    private func startPolling(endpoint: CustomEndpoint) {
        pollTask?.cancel()
        isPolling = true
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                let nanos = UInt64(max(1, interval) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                guard !Task.isCancelled, var j = job else { break }
                j = await VideoJobService.poll(job: j, endpoint: endpoint)
                job = j
                if let e = j.error { errorMessage = e }
                if j.status.isTerminal {
                    if j.status == .succeeded && !j.attachments.isEmpty { completionAttachments = j.attachments }
                    break
                }
            }
            isPolling = false
        }
    }

    func stop(endpoint: CustomEndpoint) {
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
        if var j = job, j.status != .succeeded {
            j.status = .cancelled
            job = j
            Task { await VideoJobService.cancel(job: j, endpoint: endpoint) }
        }
    }

    func onDisappear() {
        pollTask?.cancel()
        pollTask = nil
        isPolling = false
    }
}

// MARK: - View

struct VideoJobView: View {
    let endpoints: [CustomEndpoint]
    let onComplete: ([MediaAttachment]) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = VideoJobViewModel()
    @State private var endpointID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section("提示词") {
                    TextEditor(text: $model.prompt).frame(minHeight: 80)
                }
                Section("视频端点") {
                    if endpoints.isEmpty {
                        Text("没有可用的视频端点，请先在「能力」里添加 video 端点。")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Picker("端点", selection: $endpointID) {
                            ForEach(endpoints) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                }
                Section("任务状态") {
                    if let j = model.job {
                        HStack {
                            Label(j.status.label, systemImage: j.status == .succeeded ? "checkmark.circle.fill" : "hourglass")
                            Spacer()
                            Text("\(Int((j.progress * 100).rounded()))%").font(.caption).foregroundStyle(.secondary)
                        }
                        ProgressView(value: j.progress)
                        if !j.statusText.isEmpty {
                            Text(j.statusText).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if let e = j.error { Text(e).font(.caption).foregroundStyle(.red) }
                        ForEach(j.attachments) { att in MediaAttachmentView(att: att) }
                    } else {
                        Text("尚未提交任务").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !model.errorMessage.isEmpty {
                    Section { Text(model.errorMessage).font(.caption).foregroundStyle(.red) }
                }
                Section("轮询间隔") {
                    Picker("间隔", selection: $model.interval) {
                        Text("2 秒").tag(2.0)
                        Text("3 秒").tag(3.0)
                        Text("5 秒").tag(5.0)
                    }.pickerStyle(.segmented)
                }
            }
            .navigationTitle("视频生成任务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    if model.isPolling {
                        Button("取消任务") {
                            guard let ep = endpoints.first(where: { $0.id == endpointID }) else { return }
                            model.stop(endpoint: ep)
                        }
                    } else {
                        Button("生成") {
                            guard let ep = endpoints.first(where: { $0.id == endpointID }) else { return }
                            Task { await model.start(endpoint: ep) }
                        }.disabled(endpointID == nil || model.prompt.isEmpty)
                    }
                }
            }
            .onChange(of: model.completionAttachments) { _, atts in
                if !atts.isEmpty { onComplete(atts) }
            }
            .onDisappear { model.onDisappear() }
        }
    }
}
