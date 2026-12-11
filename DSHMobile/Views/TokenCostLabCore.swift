import Foundation

// MARK: - 离线降级建议（文件级常量，避免 @Published 默认值在 init 中二次赋值）
private let tokenCostLabFallbackSuggestion = """
离线省钱建议（网络不可用时使用）：
• 精简 System Prompt，常可省 20%~40% 输入 token。
• 长对话只保留最近 N 轮，避免历史反复计费。
• 批量分类/抽取用低价模型，复杂推理再切高价模型。
• 用 max_tokens 限制输出长度，减少啰嗦回复。
• 缓存重复问题，命中即不再调用付费 API。
"""

// MARK: - 模型单价预设（单位：美元 / 每百万 token）
struct TokenCostLabPreset: Identifiable, Codable, Hashable {
    var id: String { name }
    var name: String
    var vendor: String
    var inputPrice: Double
    var outputPrice: Double

    static let defaults: [TokenCostLabPreset] = [
        TokenCostLabPreset(name: "GPT-4o", vendor: "OpenAI", inputPrice: 2.5, outputPrice: 10.0),
        TokenCostLabPreset(name: "GPT-4o mini", vendor: "OpenAI", inputPrice: 0.15, outputPrice: 0.6),
        TokenCostLabPreset(name: "Claude 3.5 Sonnet", vendor: "Anthropic", inputPrice: 3.0, outputPrice: 15.0),
        TokenCostLabPreset(name: "Claude 3.5 Haiku", vendor: "Anthropic", inputPrice: 0.8, outputPrice: 4.0),
        TokenCostLabPreset(name: "Gemini 1.5 Pro", vendor: "Google", inputPrice: 1.25, outputPrice: 5.0),
        TokenCostLabPreset(name: "DeepSeek V3", vendor: "DeepSeek", inputPrice: 0.27, outputPrice: 1.1),
        TokenCostLabPreset(name: "Qwen2.5 72B", vendor: "Alibaba", inputPrice: 0.4, outputPrice: 1.2)
    ]
}

// MARK: - 本地历史记录
struct TokenCostLabRecord: Identifiable, Codable, Hashable {
    var id: UUID
    var date: Date
    var textPreview: String
    var inputTokens: Int
    var outputTokens: Int
    var modelName: String
    var unitCost: Double

    init(id: UUID = UUID(),
         date: Date = Date(),
         textPreview: String,
         inputTokens: Int,
         outputTokens: Int,
         modelName: String,
         unitCost: Double) {
        self.id = id
        self.date = date
        self.textPreview = textPreview
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.modelName = modelName
        self.unitCost = unitCost
    }
}

// MARK: - 对比表数据行
struct TokenCostLabComparisonRow: Identifiable {
    var id: String { preset.name }
    let preset: TokenCostLabPreset
    let unitCost: Double
    let batchCost: Double
    let monthlyCost: Double
}

// MARK: - 匿名 API 响应结构（OpenAI chat/completions 兼容）
private struct TokenCostLabAPIResponse: Decodable {
    let choices: [TokenCostLabChoice]
}

private struct TokenCostLabChoice: Decodable {
    let message: TokenCostLabMessage
}

private struct TokenCostLabMessage: Decodable {
    let content: String
}

// MARK: - 核心逻辑
final class TokenCostLabCore: ObservableObject {
    // 输入区
    @Published var inputText: String = "把这段用户反馈按主题分类，并给出三条可执行的改进建议。"
    @Published var selectedPresetIndex: Int = 0
    @Published var estimatedOutputTokens: Int = 200
    @Published var batchRuns: Int = 100
    @Published var dailyRuns: Int = 10
    @Published var monthlyDays: Int = 30

    // 输出区
    @Published var records: [TokenCostLabRecord] = []
    @Published var aiSuggestion: String = tokenCostLabFallbackSuggestion
    @Published var isLoadingAI: Bool = false

    // 常量配置
    let presets: [TokenCostLabPreset] = TokenCostLabPreset.defaults
    private let storeKey = "TokenCostLab.records.v1"
    private let apiBase = "https://api.apisfreellm.com/v1/chat/completions"

    init() {
        loadRecords()
    }

    // MARK: 当前选中模型（越界保护）
    var selectedPreset: TokenCostLabPreset {
        let safeIndex = min(max(0, selectedPresetIndex), presets.count - 1)
        return presets[safeIndex]
    }

    // MARK: 本地 token 粗估：中文按 1 字≈1 token，其余按 4 字符≈1 token
    var inputTokens: Int {
        TokenCostLabCore.estimateTokens(inputText)
    }

    static func estimateTokens(_ text: String) -> Int {
        var cjkCount = 0
        var otherCount = 0
        for ch in text {
            if isCJK(ch) {
                cjkCount += 1
            } else {
                otherCount += 1
            }
        }
        let otherTokens = Int(ceil(Double(otherCount) / 4.0))
        return max(0, cjkCount + otherTokens)
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        let value = scalar.value
        return (0x4E00...0x9FFF).contains(value)   // 基本汉字
            || (0x3400...0x4DBF).contains(value)   // 扩展 A
            || (0x3000...0x303F).contains(value)   // 中文标点
            || (0xFF00...0xFFEF).contains(value)   // 全角字符
    }

    // MARK: 成本计算
    func unitCost(for preset: TokenCostLabPreset) -> Double {
        let inCost = Double(inputTokens) / 1_000_000.0 * preset.inputPrice
        let outCost = Double(max(0, estimatedOutputTokens)) / 1_000_000.0 * preset.outputPrice
        return inCost + outCost
    }

    func batchCost(for preset: TokenCostLabPreset) -> Double {
        unitCost(for: preset) * Double(max(0, batchRuns))
    }

    func monthlyCost(for preset: TokenCostLabPreset) -> Double {
        let times = max(0, dailyRuns) * max(0, monthlyDays)
        return unitCost(for: preset) * Double(times)
    }

    func buildComparisonRows() -> [TokenCostLabComparisonRow] {
        var rows: [TokenCostLabComparisonRow] = []
        for preset in presets {
            let row = TokenCostLabComparisonRow(
                preset: preset,
                unitCost: unitCost(for: preset),
                batchCost: batchCost(for: preset),
                monthlyCost: monthlyCost(for: preset)
            )
            rows.append(row)
        }
        return rows
    }

    // MARK: 本地持久化
    func saveCurrentEstimate() {
        let preset = selectedPreset
        let preview = String(inputText.prefix(40))
        let record = TokenCostLabRecord(
            textPreview: preview,
            inputTokens: inputTokens,
            outputTokens: max(0, estimatedOutputTokens),
            modelName: preset.name,
            unitCost: unitCost(for: preset)
        )
        var updated = records
        updated.insert(record, at: 0)
        if updated.count > 30 {
            updated = Array(updated.prefix(30))
        }
        records = updated
        persistRecords()
    }

    func deleteRecord(id: UUID) {
        var updated = records.filter { $0.id != id }
        records = updated
        persistRecords()
    }

    func clearAllRecords() {
        var empty: [TokenCostLabRecord] = []
        records = empty
        persistRecords()
    }

    private func persistRecords() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: storeKey)
    }

    private func loadRecords() {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let decoded = try? JSONDecoder().decode([TokenCostLabRecord].self, from: data) else { return }
        var loaded = decoded
        if loaded.count > 30 {
            loaded = Array(loaded.prefix(30))
        }
        records = loaded
    }

    // MARK: 匿名 AI 省钱建议（失败自动降级到本地预设）
    func requestAISuggestion() async {
        var loading = true
        isLoadingAI = loading
        defer {
            var finished = false
            isLoadingAI = finished
        }

        guard let url = URL(string: apiBase) else {
            applyFallback("接口地址不可用，已显示离线建议。")
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let preset = selectedPreset
        let prompt = """
        我在估算大模型使用成本：输入 \(inputTokens) token，输出 \(estimatedOutputTokens) token，批量 \(batchRuns) 次，每天 \(dailyRuns) 次。目标模型 \(preset.name)，单价为输入 \(preset.inputPrice) 美元/百万 token、输出 \(preset.outputPrice) 美元/百万 token。请给出 3 条具体可执行的省钱建议，总计不超过 100 字。
        """
        let body: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": "你是成本优化助手，回答简短且具体。"],
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.7
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            applyFallback()
            return
        }
        request.httpBody = httpBody

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(TokenCostLabAPIResponse.self, from: data)
            guard let content = decoded.choices.first?.message.content,
                  !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                applyFallback()
                return
            }
            var text = content
            aiSuggestion = text
        } catch {
            applyFallback()
        }
    }

    private func applyFallback(_ extra: String? = nil) {
        var result = tokenCostLabFallbackSuggestion
        if let extra {
            result = extra + "\n" + result
        }
        aiSuggestion = result
    }
}
