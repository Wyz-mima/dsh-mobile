import Foundation
import SwiftUI
// 全部类型带 StreamRenderLab 前缀，避免与工程全局符号冲突
enum StreamRenderLabMode: String, Codable, CaseIterable, Identifiable {
    case character, word, batch
    var id: String { rawValue }
    var name: String { self == .character ? "逐字" : self == .word ? "逐词" : "批量" }
}
enum StreamRenderLabPhase: String {
    case idle, thinking, streaming, paused, interrupted, degraded, completed
    var label: String { Self.labels[self] ?? rawValue }
    private static let labels: [StreamRenderLabPhase: String] = [
        .idle: "待机", .thinking: "思考中", .streaming: "流式输出", .paused: "已暂停",
        .interrupted: "已打断", .degraded: "降级完成", .completed: "已完成"
    ]
}
struct StreamRenderLabConfig: Codable, Hashable {
    var mode: StreamRenderLabMode = .word; var tokensPerSecond: Double = 22; var batchSize: Int = 6
    var firstTokenDelayMs: Int = 400; var showThinking: Bool = true; var thinkingSpeedMultiplier: Double = 2.2
    var useLiveAPI: Bool = false
    var userPrompt: String = "请用 Markdown 写一段关于「流式渲染」的简短技术说明，包含标题、列表和行内代码 `token`。"
}
struct StreamRenderLabStats: Codable, Hashable {
    var firstTokenLatencyMs: Int = 0; var elapsedMs: Int = 0; var emittedTokens: Int = 0
    var throughput: Double = 0; var maxGapMs: Int = 0
}
struct StreamRenderLabTokenEvent: Identifiable, Hashable { var id: Int; var gapMs: Int }
struct StreamRenderLabRunRecord: Identifiable, Codable, Hashable {
    var id: UUID = UUID(); var mode: StreamRenderLabMode; var tokensPerSecond: Double
    var ttftMs: Int; var throughput: Double; var tokens: Int; var completed: Bool; var date: Date = Date()
}
enum StreamRenderLabNetworkError: Error { case badURL, badStatus(Int), emptyContent }
private struct StreamRenderLabDeltaEnvelope: Decodable {
    struct StreamRenderLabChoice: Decodable {
        struct StreamRenderLabDelta: Decodable { let content: String? }
        let delta: StreamRenderLabDelta
    }
    let choices: [StreamRenderLabChoice]
}
@MainActor
final class StreamRenderLabCore: ObservableObject {
    @Published var config = StreamRenderLabConfig()
    @Published var phase: StreamRenderLabPhase = .idle
    @Published var targetText = ""; @Published var renderedText = ""; @Published var thinkingText = ""
    @Published var stats = StreamRenderLabStats()
    @Published var tokenTimeline: [StreamRenderLabTokenEvent] = []
    @Published var runHistory: [StreamRenderLabRunRecord] = []
    @Published var notice = "调整参数后点击「开始」运行一次渲染实验"
    private var pipelineTask: Task<Void, Never>?
    private var pendingTokens: [String] = []
    private var producerFinished = false
    private var runStartDate: Date?
    private var lastTokenAt: Date?
    private var answerTokens = 0
    private var maxGapMs = 0
    private var interrupted = false
    private var paused = false
    private var fallbackUsed = false
    private var finalized = false
    private let defaults: UserDefaults
    private static let configKey = "StreamRenderLab.config.v1"
    private static let historyKey = "StreamRenderLab.history.v1"
    private let endpoint = "https://api.apisfreellm.com/v1/chat/completions"
    private let apiKey = "free"
    private let modelName = "free-ai"
    static let demoMarkdown = """
    # 流式渲染实验室
    这是一段**本地演示文本**，无网络时驱动渲染管线。
    - 可调 token 速率，观察首字延迟变化
    - 可切换逐字 / 逐词 / 批量模式
    - 行内代码 `token` 会被增量高亮
    点击「重放」可用同一文本复现实验。
    """
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var cfg = StreamRenderLabConfig()
        if let d = defaults.data(forKey: Self.configKey),
           let decoded = try? JSONDecoder().decode(StreamRenderLabConfig.self, from: d) { cfg = decoded }
        self.config = cfg
        var hist: [StreamRenderLabRunRecord] = []
        if let d = defaults.data(forKey: Self.historyKey),
           let decoded = try? JSONDecoder().decode([StreamRenderLabRunRecord].self, from: d) { hist = decoded }
        self.runHistory = hist; self.targetText = Self.demoMarkdown
    }
    // MARK: 公开操作
    func start() {
        pipelineTask?.cancel()
        pipelineTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.startPipeline()
        }
    }
    func replay() { start() }
    func pauseResume() {
        guard phase == .streaming || phase == .thinking || phase == .paused else { return }
        paused.toggle(); phase = paused ? .paused : .streaming
        notice = paused ? "已暂停，可随时继续或打断" : "已继续输出"
    }
    func interrupt() {
        guard phase == .streaming || phase == .thinking || phase == .paused else { return }
        interrupted = true; paused = false; pipelineTask?.cancel()
        finalizeNow(completed: false)
    }
    func reset() {
        pipelineTask?.cancel()
        interrupted = true; pendingTokens.removeAll(); producerFinished = true
        renderedText = ""; thinkingText = ""; tokenTimeline = []
        stats = StreamRenderLabStats(); phase = .idle
        notice = "已重置，可重新开始实验"
    }
    func saveConfig() {
        guard let data = try? JSONEncoder().encode(config) else { return }
        defaults.set(data, forKey: Self.configKey); notice = "渲染配置已保存到本机"
    }
    func clearHistory() {
        runHistory = []
        guard let data = try? JSONEncoder().encode(runHistory) else { return }
        defaults.set(data, forKey: Self.historyKey); notice = "运行历史已清空"
    }
    // MARK: 渲染管线
    private func startPipeline() async {
        prepareRun()
        if config.showThinking {
            phase = .thinking
            let units = Self.tokenize(Self.thinkingSample(for: config.userPrompt), mode: config.mode, batchSize: max(1, config.batchSize))
            for unit in units {
                if interrupted { break }
                await waitWhilePaused()
                if interrupted { break }
                thinkingText += unit
                await sleepMs(Self.delayMs(for: config.tokensPerSecond * config.thinkingSpeedMultiplier))
            }
        }
        if interrupted { finalizeNow(completed: false); return }
        phase = .streaming
        let producer = Task { @MainActor in
            if self.config.useLiveAPI { await self.produceLive() } else { await self.produceLocal() }
            self.producerFinished = true
        }
        let consumer = Task { @MainActor in
            await self.drainTokens(); await producer.value
            self.finalizeNow(completed: !self.fallbackUsed)
        }
        await consumer.value
    }
    private func prepareRun() {
        pendingTokens.removeAll(); producerFinished = false; fallbackUsed = false
        interrupted = false; paused = false; finalized = false
        renderedText = ""; thinkingText = ""; tokenTimeline = []
        stats = StreamRenderLabStats(); answerTokens = 0; maxGapMs = 0; lastTokenAt = nil
        runStartDate = Date()
        notice = config.useLiveAPI ? "正在连接匿名流式 API…" : "正在运行本地模拟流…"
    }
    private func produceLocal() async {
        let tokens = Self.tokenize(targetText, mode: config.mode, batchSize: config.batchSize)
        for token in tokens {
            if interrupted { return }
            pendingTokens.append(token)
        }
    }
    private func produceLive() async {
        do {
            try await streamAPIIntoQueue()
        } catch {
            if interrupted { return }
            fallbackUsed = true
            notice = "实时流失败（\(error.localizedDescription)），已切换到本地演示流"
            targetText = Self.demoMarkdown
            let tokens = Self.tokenize(Self.demoMarkdown, mode: config.mode, batchSize: config.batchSize)
            for token in tokens {
                if interrupted { return }
                pendingTokens.append(token)
            }
        }
    }
    private func drainTokens() async {
        var first = true
        while true {
            if interrupted { return }
            if paused { await sleepMs(40); continue }
            if pendingTokens.isEmpty {
                if producerFinished { return }
                await sleepMs(12); continue
            }
            let token = pendingTokens.removeFirst()
            if first {
                if config.firstTokenDelayMs > 0 { await sleepMs(config.firstTokenDelayMs) }
                first = false
            }
            recordToken(token)
            await pace()
        }
    }
    private func recordToken(_ token: String) {
        let now = Date()
        if let last = lastTokenAt {
            let gap = Int(now.timeIntervalSince(last) * 1000)
            maxGapMs = max(maxGapMs, gap)
            if tokenTimeline.count < 48 {
                tokenTimeline.append(StreamRenderLabTokenEvent(id: answerTokens, gapMs: gap))
            }
        }
        lastTokenAt = now
        if answerTokens == 0 {
            stats.firstTokenLatencyMs = max(0, Int(now.timeIntervalSince(runStartDate ?? now) * 1000))
        }
        answerTokens += 1; renderedText += token; stats.emittedTokens = answerTokens
    }
    private func pace() async {
        let base = Self.delayMs(for: config.tokensPerSecond)
        await sleepMs(Int(Double(base) * Double.random(in: 0.85...1.15)))
    }
    private func waitWhilePaused() async { while paused && !interrupted { await sleepMs(40) } }
    private func finalizeNow(completed: Bool) {
        guard !finalized else { return }
        finalized = true
        let elapsed = Int((runStartDate.map { Date().timeIntervalSince($0) } ?? 0) * 1000)
        stats.elapsedMs = elapsed; stats.maxGapMs = maxGapMs
        stats.throughput = elapsed > 0 ? Double(answerTokens) / Double(elapsed) * 1000 : 0
        if interrupted {
            phase = .interrupted; notice = "已打断：保留已渲染的 \(answerTokens) 个 token"
        } else if fallbackUsed {
            phase = .degraded; notice = "降级完成：本地文本渲染了 \(answerTokens) 个 token"
        } else {
            phase = completed ? .completed : .interrupted
            if completed { notice = "渲染完成：\(answerTokens) 个 token，首字 \(stats.firstTokenLatencyMs)ms" }
        }
        let record = StreamRenderLabRunRecord(mode: config.mode, tokensPerSecond: config.tokensPerSecond,
            ttftMs: stats.firstTokenLatencyMs, throughput: stats.throughput,
            tokens: answerTokens, completed: phase == .completed)
        runHistory.insert(record, at: 0)
        if runHistory.count > 8 { runHistory = Array(runHistory.prefix(8)) }
        guard let data = try? JSONEncoder().encode(runHistory) else { return }
        defaults.set(data, forKey: Self.historyKey)
    }
    // MARK: 网络：async/await + SSE 增量解析
    private func streamAPIIntoQueue() async throws {
        guard let url = URL(string: endpoint) else { throw StreamRenderLabNetworkError.badURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept"); request.timeoutInterval = 20
        let body: [String: Any] = [
            "model": modelName,
            "messages": [
                ["role": "system", "content": "你是简洁的中文技术写作者，请用 Markdown 输出。"],
                ["role": "user", "content": config.userPrompt]
            ],
            "temperature": 0.4, "stream": true
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (asyncBytes, response) = try await URLSession.shared.bytes(from: request)
        if let http = response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            throw StreamRenderLabNetworkError.badStatus(http.statusCode)
        }
        var buffer = ""
        let decoder = JSONDecoder()
        for try await byte in asyncBytes {
            if interrupted { return }
            buffer.append(Character(UnicodeScalar(byte)))
            while let newline = buffer.firstIndex(of: "\n") {
                let line = String(buffer[..<newline])
                buffer.removeSubrange(...newline)
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("data:") else { continue }
                let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { return }
                guard let data = payload.data(using: .utf8),
                      let envelope = try? decoder.decode(StreamRenderLabDeltaEnvelope.self, from: data),
                      let delta = envelope.choices.first?.delta.content,
                      !delta.isEmpty else { continue }
                for unit in Self.tokenize(delta, mode: config.mode, batchSize: config.batchSize) {
                    if interrupted { return }
                    pendingTokens.append(unit)
                }
            }
        }
        if pendingTokens.isEmpty { throw StreamRenderLabNetworkError.emptyContent }
    }
    // MARK: 工具方法
    private static func delayMs(for tps: Double) -> Int { max(4, Int(1000.0 / max(1, tps))) }
    private func sleepMs(_ ms: Int) async {
        guard ms > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
    }
    private static func thinkingSample(for prompt: String) -> String {
        let brief = prompt.count > 16 ? String(prompt.prefix(16)) + "…" : prompt
        return "思考：先理解「\(brief)」，再决定分段结构与 Markdown 语法；输出时逐 token 推进，最后统计首字延迟与吞吐。"
    }
    private static func tokenize(_ text: String, mode: StreamRenderLabMode, batchSize: Int) -> [String] {
        switch mode {
        case .character:
            return text.map { String($0) }
        case .word:
            var result: [String] = []
            var word = ""
            for ch in text {
                if ch == " " || ch == "\n" || ch == "\t" {
                    if !word.isEmpty { result.append(word); word = "" }
                    if let last = result.indices.last, result[last].allSatisfy({ $0 == " " || $0 == "\n" || $0 == "\t" }) { result[last].append(ch) } else { result.append(String(ch)) }
                } else { word.append(ch) }
            }
            if !word.isEmpty { result.append(word) }
            return result
        case .batch:
            let chars = Array(text)
            let size = max(1, batchSize)
            var result: [String] = []
            var index = 0
            while index < chars.count {
                let end = min(index + size, chars.count)
                result.append(String(chars[index..<end]))
                index = end
            }
            return result
        }
    }
}
