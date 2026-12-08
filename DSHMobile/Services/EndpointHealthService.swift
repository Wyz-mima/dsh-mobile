import Foundation
import Network

// MARK: - 模型健康诊断 / 服务层
// 目标：对 App 内所有已配置的 API 端点（主 API、ApiProfile、自定义能力、本地推理服务）
// 做轻量探测，计算健康分与可用性，给出故障转移建议顺序。
// 纯系统框架实现（Foundation + Network），无第三方依赖。

// MARK: 健康等级

enum HealthLevel: String, Codable, Sendable {
    case unknown     // 从未探测
    case healthy     // 连通且延迟正常
    case degraded    // 可用但延迟高 / 偶发失败
    case unhealthy   // 连续失败或评分过低
    case disabled    // 用户关闭

    var label: String {
        switch self {
        case .unknown:   return "未探测"
        case .healthy:   return "健康"
        case .degraded:  return "降级"
        case .unhealthy: return "异常"
        case .disabled:  return "已停用"
        }
    }
}

// MARK: 被探测的端点

struct ProbeTarget: Identifiable, Codable, Hashable, Sendable {
    enum Source: String, Codable, Sendable {
        case apiProfile      // 主 API / ApiProfile
        case customEndpoint  // 自定义能力端点
        case localModel      // 导入模型的本地推理服务
    }

    let id: UUID
    var name: String
    var source: Source
    var baseURL: String
    var apiKey: String
    var model: String
    var probePath: String
    var enabled: Bool
    var detail: String

    // 注意：带默认值的参数按声明顺序放在末尾，调用时一律使用标签并按顺序传参。
    init(id: UUID, name: String, source: Source, baseURL: String,
         apiKey: String = "", model: String = "", probePath: String = "/models",
         enabled: Bool = true, detail: String = "") {
        self.id = id
        self.name = name
        self.source = source
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.probePath = probePath
        self.enabled = enabled
        self.detail = detail
    }

    // 拼出探针地址；只裁掉首尾斜杠，不破坏 http:// 中的分隔符。
    var resolvedURL: String {
        let base = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = probePath.isEmpty ? "/models" : probePath
        return base + (path.hasPrefix("/") ? path : "/" + path)
    }
}

// MARK: 单次探测结果

struct ProbeResult: Codable, Identifiable, Sendable {
    let id: UUID
    let targetID: UUID
    let at: Date
    let latencyMs: Int
    let statusCode: Int
    let success: Bool
    let reachable: Bool
    let error: String?

    init(id: UUID = UUID(), targetID: UUID, at: Date = Date(), latencyMs: Int,
         statusCode: Int, success: Bool, reachable: Bool, error: String? = nil) {
        self.id = id
        self.targetID = targetID
        self.at = at
        self.latencyMs = latencyMs
        self.statusCode = statusCode
        self.success = success
        self.reachable = reachable
        self.error = error
    }
}

// MARK: 探测策略

struct ProbeSettings: Codable, Sendable {
    var timeout: TimeInterval = 8          // 单次请求超时（秒）
    var slowLatencyMs: Int = 2000          // 超过该延迟视为降级
    var failureThreshold: Int = 3          // 连续失败达到该次数判为异常
    var autoFailover: Bool = true          // 是否展示并采用故障转移建议
    var probePath: String = "/models"      // 轻量探针路径（OpenAI 兼容服务普遍支持）
}

// MARK: 聚合健康记录

struct HealthRecord: Codable, Sendable {
    var score: Int = 0
    var level: HealthLevel = .unknown
    var totalProbes: Int = 0
    var successes: Int = 0
    var consecutiveFailures: Int = 0
    var avgLatencyMs: Int = 0
    var lastLatencyMs: Int = 0
    var lastStatusCode: Int = 0
    var lastError: String? = nil
    var lastProbe: Date? = nil
    var lastSuccess: Date? = nil
    var history: [ProbeResult] = []        // 最近 24 次，用于延迟趋势

    var availabilityText: String {
        guard totalProbes > 0 else { return "—" }
        return "\(successes)/\(totalProbes) · \(Int(Double(successes) / Double(totalProbes) * 100))%"
    }

    mutating func merge(_ result: ProbeResult, settings: ProbeSettings) {
        totalProbes += 1
        if result.success {
            successes += 1
            consecutiveFailures = 0
            lastSuccess = result.at
        } else {
            consecutiveFailures += 1
        }
        lastLatencyMs = result.latencyMs
        lastStatusCode = result.statusCode
        lastError = result.error
        lastProbe = result.at
        if result.success && result.latencyMs > 0 {
            // 指数平滑，避免单次抖动把评分打飞
            avgLatencyMs = avgLatencyMs == 0
                ? result.latencyMs
                : Int(Double(avgLatencyMs) * 0.7 + Double(result.latencyMs) * 0.3)
        }
        history.append(result)
        if history.count > 24 { history.removeFirst(history.count - 24) }
        recompute(settings: settings)
    }

    mutating func recompute(settings: ProbeSettings) {
        guard totalProbes > 0 else {
            score = 0; level = .unknown; return
        }
        var value = 100
        value -= consecutiveFailures * 25
        if avgLatencyMs > settings.slowLatencyMs { value -= 20 }
        if avgLatencyMs > settings.slowLatencyMs * 2 { value -= 20 }
        let rate = Double(successes) / Double(totalProbes)
        value -= Int((1.0 - rate) * 30)
        score = max(0, min(100, value))

        if consecutiveFailures >= settings.failureThreshold || score < 40 {
            level = .unhealthy
        } else if score < 70 || avgLatencyMs > settings.slowLatencyMs {
            level = .degraded
        } else {
            level = .healthy
        }
    }
}

// MARK: 持久化快照

struct HealthSnapshot: Codable, Sendable {
    var records: [String: HealthRecord] = [:]   // key = target.id.uuidString，JSON key 用 String 最稳
    var settings = ProbeSettings()
    var lastSweep: Date? = nil
}

// MARK: 故障转移建议条目

struct FailoverEntry: Identifiable, Sendable {
    let id: UUID
    let rank: Int
    let name: String
    let level: HealthLevel
    let score: Int
    let latencyMs: Int
    let reason: String
}

// MARK: - 轻量探针（非隔离，任务组内并发执行）

struct EndpointProbe {
    // 只发一个 GET 探针：验证 DNS / TLS / 鉴权 / 服务存活，不产生生成 token 费用。
    static func probe(_ target: ProbeTarget, timeout: TimeInterval) async -> ProbeResult {
        let started = Date()
        guard let url = URL(string: target.resolvedURL),
              let scheme = url.scheme?.lowercased(), scheme.hasPrefix("http") else {
            return ProbeResult(targetID: target.id, latencyMs: 0, statusCode: 0,
                               success: false, reachable: false, error: "地址无效或不是 http(s)")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = max(1, timeout)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        if !target.apiKey.isEmpty {
            req.setValue("Bearer \(target.apiKey)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            let ms = max(0, Int(Date().timeIntervalSince(started) * 1000))
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            // 2xx 与 429（限流）都说明服务活着；429 由业务侧重试，不算宕机。
            let ok = (200..<300).contains(code) || code == 429
            return ProbeResult(targetID: target.id, latencyMs: ms, statusCode: code,
                               success: ok, reachable: code != 0,
                               error: ok ? nil : "HTTP \(code)：请检查 Key / 探针路径")
        } catch {
            let ms = max(0, Int(Date().timeIntervalSince(started) * 1000))
            return ProbeResult(targetID: target.id, latencyMs: ms, statusCode: 0,
                               success: false, reachable: false,
                               error: error.localizedDescription)
        }
    }

    static func probeAll(_ targets: [ProbeTarget], timeout: TimeInterval) async -> [ProbeResult] {
        await withTaskGroup(of: ProbeResult.self) { group in
            for t in targets {
                group.addTask { await probe(t, timeout: timeout) }
            }
            var out: [ProbeResult] = []
            for await r in group { out.append(r) }
            return out
        }
    }
}

// MARK: - 网络可达性（离线时展示上次结果，不误报为服务故障）

final class NetworkReachability: ObservableObject {
    @Published var isConnected = false
    @Published var interfaceText = "检测中…"

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "dsh.health.reachability")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            let text: String
            if !connected {
                text = "离线"
            } else if path.usesInterfaceType(.wifi) {
                text = "Wi-Fi"
            } else if path.usesInterfaceType(.cellular) {
                text = "蜂窝网络"
            } else if path.usesInterfaceType(.wiredEthernet) {
                text = "以太网"
            } else {
                text = "其他网络"
            }
            // @Published 必须在主线程更新，SwiftUI 才能正确刷新。
            DispatchQueue.main.async {
                self?.isConnected = connected
                self?.interfaceText = text
            }
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}

// MARK: - 健康服务（主线程发布，UserDefaults 持久化）

@MainActor
final class EndpointHealthService: ObservableObject {
    @Published var snapshot: HealthSnapshot
    @Published var isProbing = false
    @Published var lastSweepError: String? = nil

    let reachability = NetworkReachability()

    private let storeKey = "dsh_endpoint_health_v1"
    // 主设置里的 baseURL 没有 UUID，用固定 ID 保证记录稳定。
    private let primaryTargetID = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()

    init() {
        if let data = UserDefaults.standard.data(forKey: storeKey),
           let decoded = try? JSONDecoder().decode(HealthSnapshot.self, from: data) {
            snapshot = decoded
        } else {
            snapshot = HealthSnapshot()
        }
    }

    var settings: ProbeSettings {
        get { snapshot.settings }
        set { snapshot.settings = newValue; persist() }
    }

    // MARK: 从现有 AppSettings 汇总被探测目标（不重复造配置 UI）

    func targets(from app: AppSettings) -> [ProbeTarget] {
        var out: [ProbeTarget] = []

        for p in app.apiProfiles where p.enabled && !p.baseURL.isEmpty {
            out.append(ProbeTarget(id: p.id, name: p.displayName, source: .apiProfile,
                                   baseURL: p.baseURL, apiKey: p.apiKey, model: p.model,
                                   probePath: snapshot.settings.probePath,
                                   detail: p.model.isEmpty ? "主 API" : p.model))
        }
        let hasActiveProfile = app.apiProfiles.contains { $0.id == app.activeApiID && $0.enabled }
        if app.apiProfiles.isEmpty || !hasActiveProfile {
            out.append(ProbeTarget(id: primaryTargetID, name: "主 API（设置中的基础地址）",
                                   source: .apiProfile, baseURL: app.baseURL, apiKey: app.apiKey,
                                   model: app.model, probePath: snapshot.settings.probePath,
                                   detail: app.model))
        }
        for e in app.endpoints where e.enabled && !e.baseURL.isEmpty {
            out.append(ProbeTarget(id: e.id, name: e.name, source: .customEndpoint,
                                   baseURL: e.baseURL, apiKey: e.apiKey, model: e.model,
                                   probePath: snapshot.settings.probePath,
                                   detail: e.kind.label))
        }
        if app.useLocalModel {
            for m in app.localModels where !m.endpoint.isEmpty {
                out.append(ProbeTarget(id: m.id, name: "本地 · \(m.name)", source: .localModel,
                                       baseURL: m.endpoint, apiKey: m.apiKey, model: m.modelID,
                                       probePath: snapshot.settings.probePath,
                                       detail: "本地推理服务"))
            }
        }
        return out
    }

    func record(for id: UUID) -> HealthRecord? { snapshot.records[id.uuidString] }

    // MARK: 探测

    func probeAll(_ targets: [ProbeTarget]) async {
        guard !isProbing else { return }
        isProbing = true
        lastSweepError = nil
        defer { isProbing = false }
        guard !targets.isEmpty else { return }

        let results = await EndpointProbe.probeAll(targets, timeout: snapshot.settings.timeout)
        for r in results {
            var rec = snapshot.records[r.targetID.uuidString] ?? HealthRecord()
            rec.merge(r, settings: snapshot.settings)
            snapshot.records[r.targetID.uuidString] = rec
        }
        snapshot.lastSweep = Date()
        persist()
    }

    func probe(_ target: ProbeTarget) async {
        let r = await EndpointProbe.probe(target, timeout: snapshot.settings.timeout)
        var rec = snapshot.records[target.id.uuidString] ?? HealthRecord()
        rec.merge(r, settings: snapshot.settings)
        snapshot.records[target.id.uuidString] = rec
        persist()
    }

    // MARK: 故障转移建议

    func failoverOrder(for targets: [ProbeTarget]) -> [FailoverEntry] {
        let ranked: [(target: ProbeTarget, rec: HealthRecord)] = targets.map { t in
            (t, snapshot.records[t.id.uuidString] ?? HealthRecord())
        }
        .sorted { a, b in
            if a.rec.level != b.rec.level { return levelRank(a.rec.level) > levelRank(b.rec.level) }
            if a.rec.score != b.rec.score { return a.rec.score > b.rec.score }
            let la = a.rec.lastLatencyMs == 0 ? Int.max : a.rec.lastLatencyMs
            let lb = b.rec.lastLatencyMs == 0 ? Int.max : b.rec.lastLatencyMs
            return la < lb
        }
        return ranked.enumerated().map { index, item in
            FailoverEntry(id: item.target.id, rank: index + 1, name: item.target.name,
                          level: item.rec.level, score: item.rec.score,
                          latencyMs: item.rec.lastLatencyMs, reason: reason(for: item.rec))
        }
    }

    private func levelRank(_ level: HealthLevel) -> Int {
        switch level {
        case .healthy: return 4
        case .degraded: return 3
        case .unknown: return 2
        case .unhealthy: return 1
        case .disabled: return 0
        }
    }

    private func reason(for rec: HealthRecord) -> String {
        if rec.totalProbes == 0 { return "尚未探测" }
        if rec.consecutiveFailures >= snapshot.settings.failureThreshold {
            return "连续失败 \(rec.consecutiveFailures) 次"
        }
        if rec.lastLatencyMs > snapshot.settings.slowLatencyMs { return "延迟偏高" }
        return rec.level.label
    }

    // MARK: 记录管理

    func clearHistory() {
        snapshot.records.removeAll()
        snapshot.lastSweep = nil
        persist()
    }

    func clearHistory(for id: UUID) {
        snapshot.records.removeValue(forKey: id.uuidString)
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }
}
