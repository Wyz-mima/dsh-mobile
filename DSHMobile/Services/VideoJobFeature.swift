import Foundation
import SwiftUI

// MARK: - VideoJobFeature：异步视频生成任务（自包含，零后端依赖）
//
// 设计要点：
// 1. 后端被抽象成两个可注入闭包：submit（提交）与 query（查询）。
//    默认提供纯本地的 mock 实现，因此本文件单独加入 target 就能编译、能演示。
//    接入真实服务时只需替换闭包，状态机与 UI 一行都不用改。
// 2. 状态机：pending → processing → succeeded / failed，另有 cancelled 终止态。
// 3. 任务列表用 UserDefaults + Codable 持久化，App 重启后可继续轮询未完成的任务。
// 4. 所有自定义构造参数按声明顺序传递，避免 SwiftUI 复杂表达式导致类型检查超时。

// MARK: - 状态机

enum VideoJobStatus: String, Codable {
    case pending
    case processing
    case succeeded
    case failed
    case cancelled

    var label: String {
        switch self {
        case .pending: return "排队中"
        case .processing: return "生成中"
        case .succeeded: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        }
    }

    var isTerminal: Bool {
        switch self {
        case .succeeded, .failed, .cancelled: return true
        case .pending, .processing: return false
        }
    }

    var symbol: String {
        switch self {
        case .pending: return "clock"
        case .processing: return "hourglass"
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .cancelled: return "minus.circle"
        }
    }
}

// MARK: - 模型

struct VideoJob: Identifiable, Codable {
    var id: String
    var remoteID: String
    var prompt: String
    var status: VideoJobStatus
    var progress: Double
    var statusText: String
    var resultURL: String
    var errorMessage: String
    var createdAt: Date
    var updatedAt: Date

    init(id: String = UUID().uuidString,
         remoteID: String = "",
         prompt: String,
         status: VideoJobStatus = .pending,
         progress: Double = 0,
         statusText: String = "",
         resultURL: String = "",
         errorMessage: String = "",
         createdAt: Date = Date(),
         updatedAt: Date = Date()) {
        self.id = id
        self.remoteID = remoteID
        self.prompt = prompt
        self.status = status
        self.progress = progress
        self.statusText = statusText
        self.resultURL = resultURL
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// 一次查询返回的快照。真实 API 解析后映射成这个结构即可。
struct VideoJobSnapshot {
    var status: VideoJobStatus
    var progress: Double
    var statusText: String
    var resultURL: String
    var errorMessage: String

    init(status: VideoJobStatus,
         progress: Double = 0,
         statusText: String = "",
         resultURL: String = "",
         errorMessage: String = "") {
        self.status = status
        self.progress = progress
        self.statusText = statusText
        self.resultURL = resultURL
        self.errorMessage = errorMessage
    }
}

// MARK: - 可注入后端

struct VideoJobBackend {
    // 提交任务，返回服务端任务 id
    var submit: (String) async throws -> String
    // 按任务 id 查询一次当前状态
    var query: (String) async throws -> VideoJobSnapshot

    init(submit: @escaping (String) async throws -> String,
         query: @escaping (String) async throws -> VideoJobSnapshot) {
        self.submit = submit
        self.query = query
    }
}

extension VideoJobBackend {
    /// 本地模拟：不联网。把提交时刻编码进任务 id，查询时按经过时间推算状态，
    /// 因此不需要任何共享可变状态，天然线程安全。
    static func mock(duration: TimeInterval = 12) -> VideoJobBackend {
        let submit: (String) async throws -> String = { _ in
            let stamp = String(format: "%.3f", Date().timeIntervalSince1970)
            return "mock-" + stamp
        }
        let query: (String) async throws -> VideoJobSnapshot = { remoteID in
            let prefix = "mock-"
            let raw = remoteID.hasPrefix(prefix) ? String(remoteID.dropFirst(prefix.count)) : ""
            let submitted = Double(raw) ?? Date().timeIntervalSince1970
            let elapsed = max(0, Date().timeIntervalSince1970 - submitted)
            let total = max(1, duration)
            let value = min(max(elapsed / total, 0), 1)
            // 模拟真实网络往返，让轮询进度可见
            try? await Task.sleep(nanoseconds: 150_000_000)
            if value < 0.15 {
                return VideoJobSnapshot(status: .pending,
                                        progress: value,
                                        statusText: "等待资源")
            } else if value < 1 {
                return VideoJobSnapshot(status: .processing,
                                        progress: value,
                                        statusText: "正在渲染 \(Int((value * 100).rounded()))%")
            }
            return VideoJobSnapshot(status: .succeeded,
                                    progress: 1,
                                    statusText: "生成完成",
                                    resultURL: "https://example.com/mock-video.mp4")
        }
        return VideoJobBackend(submit: submit, query: query)
    }
}

// MARK: - ViewModel

@MainActor
final class VideoJobStore: ObservableObject {
    @Published var jobs: [VideoJob] = []
    @Published var prompt: String = ""
    @Published var pollingInterval: Double = 2
    @Published var isSubmitting: Bool = false
    @Published var errorMessage: String = ""

    let backend: VideoJobBackend

    private let persistenceKey = "dsh.videojob.v1"
    private var pollTask: Task<Void, Never>?

    @MainActor
    init(backend: VideoJobBackend = VideoJobBackend.mock()) {
        self.backend = backend
        loadJobs()
    }

    // MARK: 提交

    func submit() async {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            errorMessage = "请输入提示词"
            return
        }
        isSubmitting = true
        errorMessage = ""
        prompt = ""

        let job = VideoJob(prompt: text)
        jobs.insert(job, at: 0)
        saveJobs()
        startPolling()

        do {
            let remoteID = try await backend.submit(text)
            guard let index = jobs.firstIndex(where: { $0.id == job.id }) else {
                isSubmitting = false
                return
            }
            jobs[index].remoteID = remoteID
            jobs[index].status = .processing
            jobs[index].statusText = "已提交，等待处理"
            jobs[index].updatedAt = Date()
            saveJobs()
        } catch {
            markFailed(id: job.id, message: "提交失败：\(error.localizedDescription)")
        }
        isSubmitting = false
    }

    // MARK: 轮询

    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let pending = self.jobs.filter { !$0.status.isTerminal && !$0.remoteID.isEmpty }
                if pending.isEmpty { break }
                for item in pending {
                    if Task.isCancelled { break }
                    await self.pollOnce(id: item.id)
                }
                let nanos = UInt64(max(0.5, self.pollingInterval) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
            }
            self.pollTask = nil
        }
    }

    private func pollOnce(id: String) async {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              !jobs[index].remoteID.isEmpty else { return }
        let remoteID = jobs[index].remoteID
        do {
            let snapshot = try await backend.query(remoteID)
            guard let current = jobs.firstIndex(where: { $0.id == id }) else { return }
            jobs[current].status = snapshot.status
            jobs[current].progress = min(max(snapshot.progress, 0), 1)
            jobs[current].statusText = snapshot.statusText
            jobs[current].errorMessage = snapshot.errorMessage
            if snapshot.status == .succeeded { jobs[current].progress = 1 }
            if !snapshot.resultURL.isEmpty { jobs[current].resultURL = snapshot.resultURL }
            jobs[current].updatedAt = Date()
            saveJobs()
        } catch {
            markFailed(id: id, message: "查询失败：\(error.localizedDescription)")
        }
    }

    // MARK: 管理

    func cancel(id: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              !jobs[index].status.isTerminal else { return }
        jobs[index].status = .cancelled
        jobs[index].statusText = "已取消"
        jobs[index].updatedAt = Date()
        saveJobs()
    }

    func delete(at offsets: IndexSet) {
        jobs.remove(atOffsets: offsets)
        saveJobs()
    }

    func clearCompleted() {
        jobs.removeAll { $0.status.isTerminal }
        saveJobs()
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func markFailed(id: String, message: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].status = .failed
        jobs[index].errorMessage = message
        jobs[index].updatedAt = Date()
        saveJobs()
    }

    // MARK: 持久化

    private func loadJobs() {
        guard let data = UserDefaults.standard.data(forKey: persistenceKey),
              let list = try? JSONDecoder().decode([VideoJob].self, from: data) else { return }
        jobs = list
    }

    private func saveJobs() {
        guard let data = try? JSONEncoder().encode(jobs) else { return }
        UserDefaults.standard.set(data, forKey: persistenceKey)
    }
}

// MARK: - View（body 保持短小，具体区块拆成 @ViewBuilder 小函数）

struct VideoJobView: View {
    @StateObject private var store: VideoJobStore
    @Environment(\.dismiss) private var dismiss

    @MainActor
    init(backend: VideoJobBackend = VideoJobBackend.mock()) {
        _store = StateObject(wrappedValue: VideoJobStore(backend: backend))
    }

    var body: some View {
        NavigationStack {
            List {
                promptSection
                controlSection
                jobsSection
            }
            .navigationTitle("视频生成任务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { store.clearCompleted() }
                }
            }
            .onAppear { store.startPolling() }
            .onDisappear { store.stopPolling() }
        }
    }

    // MARK: 区块

    @ViewBuilder
    private var promptSection: some View {
        Section("提示词") {
            TextEditor(text: $store.prompt)
                .frame(minHeight: 70)
            HStack {
                Button {
                    Task { await store.submit() }
                } label: {
                    Label("提交生成任务", systemImage: "video.badge.plus")
                }
                .disabled(store.isSubmitting)
                if store.isSubmitting {
                    ProgressView().scaleEffect(0.7)
                }
            }
        }
    }

    @ViewBuilder
    private var controlSection: some View {
        Section("轮询设置") {
            Picker("间隔", selection: $store.pollingInterval) {
                Text("1 秒").tag(1.0)
                Text("2 秒").tag(2.0)
                Text("5 秒").tag(5.0)
            }
            .pickerStyle(.segmented)
            if !store.errorMessage.isEmpty {
                Text(store.errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var jobsSection: some View {
        Section {
            if store.jobs.isEmpty {
                Text("还没有任务。提交后会出现在这里，并自动持续轮询。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.jobs) { job in
                    jobRow(job)
                }
                .onDelete { offsets in store.delete(at: offsets) }
            }
        } header: {
            Text("任务列表（\(store.jobs.count)）")
        }
    }

    @ViewBuilder
    private func jobRow(_ job: VideoJob) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(job.status.label, systemImage: job.status.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(statusColor(job.status))
                Spacer()
                Text("\(Int((job.progress * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(job.prompt)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            ProgressView(value: job.progress)
            if !job.statusText.isEmpty {
                Text(job.statusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !job.errorMessage.isEmpty {
                Text(job.errorMessage)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
            if !job.resultURL.isEmpty, let url = URL(string: job.resultURL) {
                Link("查看产物", destination: url)
                    .font(.caption)
            }
            if !job.status.isTerminal {
                Button("取消任务") { store.cancel(id: job.id) }
                    .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }

    private func statusColor(_ status: VideoJobStatus) -> Color {
        switch status {
        case .succeeded: return .green
        case .failed: return .red
        case .cancelled: return .gray
        case .pending, .processing: return .blue
        }
    }
}
