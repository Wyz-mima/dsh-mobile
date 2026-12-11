import Foundation

// MARK: - 数据模型（全部带 FactCheckLab 前缀，防止顶层符号冲突）

/// 单条子声明的可信度结论
enum FactCheckLabVerdict: String, Codable {
    case supported
    case mixed
    case uncertain
    case refuted

    var displayName: String {
        switch self {
        case .supported: return "较为可信"
        case .mixed: return "部分属实"
        case .uncertain: return "证据不足"
        case .refuted: return "疑点较大"
        }
    }

    var scoreHint: Double {
        switch self {
        case .supported: return 0.90
        case .mixed: return 0.60
        case .uncertain: return 0.45
        case .refuted: return 0.15
        }
    }
}

/// 一条被拆解并评级后的子声明
struct FactCheckLabClaim: Codable, Identifiable {
    var id: UUID = UUID()
    var text: String
    var verdict: FactCheckLabVerdict
    var confidence: Double
    var reason: String
}

/// 一次核查的历史记录，用于本地持久化
struct FactCheckLabRecord: Codable, Identifiable {
    var id: UUID = UUID()
    var createdAt: Date
    var input: String
    var claims: [FactCheckLabClaim]
    var overallScore: Double
    var fromAI: Bool
}

/// 本次结论来源
enum FactCheckLabSource: String {
    case ai = "AI 联网分析"
    case local = "本地规则分析"
}

/// 模块内部错误，避免 Result<_, String> 的非法写法
enum FactCheckLabError: Error {
    case invalidURL
    case badStatus
    case badFormat
}

// MARK: - AI 响应解析用的中间结构（与领域模型分离，容错更强）

private struct FactCheckLabClaimDTO: Decodable {
    let text: String
    let verdict: String
    let confidence: Double
    let reason: String
}

private struct FactCheckLabClaimListDTO: Decodable {
    let claims: [FactCheckLabClaimDTO]
}

// MARK: - 核心逻辑

@MainActor
final class FactCheckLabCore: ObservableObject {
    @Published var inputText: String = ""
    @Published var claims: [FactCheckLabClaim] = []
    @Published var records: [FactCheckLabRecord] = FactCheckLabCore.restoreRecords()
    @Published var overallScore: Double = 0
    @Published var isLoading: Bool = false
    @Published var statusMessage: String = "输入一段声明，开始核查"
    @Published var lastSource: FactCheckLabSource = .local

    private static let storageKey = "FactCheckLab.records.v1"
    private static let maxHistory = 50

    /// 从 UserDefaults 恢复历史，作为属性默认值调用，避免在 init 里改 @Published
    private static func restoreRecords() -> [FactCheckLabRecord] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([FactCheckLabRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    // MARK: 对外入口

    /// 主流程：先尝试匿名 AI，任何失败都降级到本地规则分析
    func analyze(_ rawText: String) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            statusMessage = "请先输入要核查的声明"
            return
        }

        isLoading = true
        statusMessage = "正在请求 AI 拆解声明…"

        do {
            let content = try await requestAIAnalysis(text)
            let dtos = try parseClaims(from: content)
            guard !dtos.isEmpty else { throw FactCheckLabError.badFormat }
            let mapped = dtos.map { dto -> FactCheckLabClaim in
                FactCheckLabClaim(
                    text: dto.text,
                    verdict: verdict(from: dto.verdict),
                    confidence: clamped(dto.confidence),
                    reason: dto.reason
                )
            }
            applyResult(claims: mapped, input: text, fromAI: true)
        } catch {
            let local = localAnalyze(text)
            applyResult(claims: local, input: text, fromAI: false)
            statusMessage = "网络或解析失败，已降级为本地规则分析"
        }
    }

    /// 点击历史记录时回填结果区
    func display(record: FactCheckLabRecord) {
        claims = record.claims
        overallScore = record.overallScore
        inputText = record.input
        lastSource = record.fromAI ? .ai : .local
        statusMessage = "已载入历史核查记录"
        isLoading = false
    }

    func clearHistory() {
        records = []
        persist()
        statusMessage = "历史记录已清空"
    }

    func applySample(_ sample: String) {
        inputText = sample
        statusMessage = "已填入示例声明"
    }

    var scorePercent: Int {
        Int((max(0, min(1, overallScore))) * 100)
    }

    // MARK: 网络层（async/await，超时 20 秒）

    private func requestAIAnalysis(_ text: String) async throws -> String {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            throw FactCheckLabError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")

        let system = "你是事实核查助手。把用户声明拆成不超过5条可独立核查的子声明，逐条给出可信度评级(supported/mixed/uncertain/refuted)、0到1的confidence和简短理由。仅输出JSON：{\"claims\":[{\"text\":\"\",\"verdict\":\"\",\"confidence\":0,\"reason\":\"\"}]}，不要输出其它文字。"
        let payload: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": text]
            ],
            "temperature": 0.2
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            throw FactCheckLabError.badStatus
        }
        return try extractContent(from: data)
    }

    /// 从 OpenAI 兼容响应中取出 content 字符串，兼容 content 为字符串或分片数组
    private func extractContent(from data: Data) throws -> String {
        let obj = try JSONSerialization.jsonObject(with: data)
        guard let dict = obj as? [String: Any],
              let choices = dict["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw FactCheckLabError.badFormat
        }
        if let content = message["content"] as? String, !content.isEmpty {
            return content
        }
        if let parts = message["content"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            if !joined.isEmpty { return joined }
        }
        throw FactCheckLabError.badFormat
    }

    /// 从可能带 Markdown 围栏的文本中截取首个花括号包裹的 JSON
    private func parseClaims(from content: String) throws -> [FactCheckLabClaimDTO] {
        guard let start = content.firstIndex(of: "{"),
              let end = content.lastIndex(of: "}"),
              start < end else {
            throw FactCheckLabError.badFormat
        }
        let json = String(content[start...end])
        guard let data = json.data(using: .utf8) else {
            throw FactCheckLabError.badFormat
        }
        return try JSONDecoder().decode(FactCheckLabClaimListDTO.self, from: data).claims
    }

    // MARK: 容错映射与本地降级

    private func clamped(_ value: Double) -> Double {
        if value.isNaN { return 0.5 }
        return max(0, min(1, value))
    }

    private func verdict(from raw: String) -> FactCheckLabVerdict {
        switch raw.lowercased() {
        case "supported", "true", "支持", "可信": return .supported
        case "refuted", "false", "反驳", "不实": return .refuted
        case "uncertain", "unknown", "不确定", "未知": return .uncertain
        default: return .mixed
        }
    }

    /// 无网络时的关键词规则分析，保证界面永远有内容
    private func localAnalyze(_ text: String) -> [FactCheckLabClaim] {
        let parts = text.components(separatedBy: CharacterSet(charactersIn: "。！？；.!?;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else {
            return [FactCheckLabClaim(
                text: text,
                verdict: .uncertain,
                confidence: 0.4,
                reason: "本地规则：内容过短，无法拆分核查。"
            )]
        }

        let hedges = ["据称", "据说", "可能", "或许", "大概", "传闻", "网传", "疑似", "有人说"]
        let absolutes = ["一定", "绝对", "必然", "百分之百", "证实", "确凿", "铁证"]

        return parts.map { sentence in
            let hasHedge = hedges.contains { sentence.contains($0) }
            let hasAbsolute = absolutes.contains { sentence.contains($0) }
            var result: FactCheckLabVerdict = .uncertain
            var confidence = 0.5
            var reason = "本地规则：未命中明显信号，暂按中性处理。"

            if hasHedge {
                result = .uncertain
                confidence = 0.35
                reason = "本地规则：含“据称/可能”等模糊措辞，证据强度不足。"
            } else if hasAbsolute {
                result = .mixed
                confidence = 0.62
                reason = "本地规则：含绝对化表述，建议交叉验证。"
            } else if sentence.count >= 20 {
                result = .supported
                confidence = 0.7
                reason = "本地规则：陈述具体且无模糊词，暂按较可信处理。"
            }
            return FactCheckLabClaim(
                text: sentence,
                verdict: result,
                confidence: confidence,
                reason: reason
            )
        }
    }

    // MARK: 结果落库

    private func applyResult(claims newClaims: [FactCheckLabClaim], input: String, fromAI: Bool) {
        claims = newClaims
        let sum = newClaims.reduce(0.0) { $0 + $1.confidence }
        overallScore = newClaims.isEmpty ? 0 : sum / Double(newClaims.count)
        inputText = input
        lastSource = fromAI ? .ai : .local
        isLoading = false
        if fromAI { statusMessage = "AI 分析完成，共拆解 \(newClaims.count) 条子声明" }

        let record = FactCheckLabRecord(
            createdAt: Date(),
            input: input,
            claims: newClaims,
            overallScore: overallScore,
            fromAI: fromAI
        )
        var list = records
        list.insert(record, at: 0)
        if list.count > Self.maxHistory {
            list = Array(list.prefix(Self.maxHistory))
        }
        records = list
        persist()
    }
}
