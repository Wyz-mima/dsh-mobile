import Foundation
import SwiftUI

// MARK: - 数据模型（全部带 ToolBazaarLab 前缀，防止与工程全局符号冲突）

/// 声明式工具目录中的单个工具描述
struct ToolBazaarLabTool: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var symbol: String
    var category: String
    var toolDescription: String
    var parameterHint: String
    var isAIPowered: Bool
}

/// 一次工具调用的历史记录
struct ToolBazaarLabRecord: Identifiable, Codable, Hashable {
    var id: UUID
    var toolID: String
    var toolName: String
    var input: String
    var output: String
    var origin: String   // "ai" / "local" / "fallback"
    var date: Date
}

/// 网络层错误（不用 Result<_, String>，String 不符合 Error）
enum ToolBazaarLabNetworkError: Error {
    case offline
    case invalidResponse
    case emptyContent
}

/// OpenAI chat/completions 兼容响应，只解析所需字段
private struct ToolBazaarLabChatResponse: Decodable {
    struct ToolBazaarLabChoice: Decodable {
        struct ToolBazaarLabMessage: Decodable {
            let content: String?
        }
        let message: ToolBazaarLabMessage
    }
    let choices: [ToolBazaarLabChoice]
}

// MARK: - 核心逻辑

@MainActor
final class ToolBazaarLabCore: ObservableObject {
    @Published var tools: [ToolBazaarLabTool] = []
    @Published var favorites: Set<String> = []
    @Published var records: [ToolBazaarLabRecord] = []
    @Published var recommendedIDs: Set<String> = []
    @Published var recommendationReason: String = ""
    @Published var isMatching: Bool = false
    @Published var busyToolID: String? = nil
    @Published var lastNotice: String = "输入需求，让 AI 从工具市场中挑出合适的工具"

    private let favKey = "ToolBazaarLab.favorites"
    private let recKey = "ToolBazaarLab.records"
    private let endpoint = "https://api.apisfreellm.com/v1/chat/completions"
    private let apiKey = "free"
    private let modelName = "free-ai"

    init() {
        var loadedFavs: Set<String> = []
        if let data = UserDefaults.standard.data(forKey: favKey),
           let saved = try? JSONDecoder().decode(Set<String>.self, from: data) {
            loadedFavs = saved
        }
        var loadedRecords: [ToolBazaarLabRecord] = []
        if let data = UserDefaults.standard.data(forKey: recKey),
           let saved = try? JSONDecoder().decode([ToolBazaarLabRecord].self, from: data) {
            loadedRecords = saved
        }
        self.tools = Self.catalog()
        self.favorites = loadedFavs
        self.records = loadedRecords
    }

    // MARK: 收藏（本地持久化）
    func toggleFavorite(_ id: String) {
        var next = favorites
        if next.contains(id) {
            next.remove(id)
        } else {
            next.insert(id)
        }
        favorites = next
        persistFavorites()
    }

    func clearRecommendation() {
        recommendedIDs = []
        recommendationReason = ""
    }

    // MARK: AI 智能匹配：自然语言需求 -> 推荐工具
    func matchTools(for query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isMatching = true
        defer { isMatching = false }

        do {
            let content = try await askAI(Self.matchPrompt(for: trimmed, tools: tools))
            var matched = Set<String>()
            let lower = content.lowercased()
            for tool in tools where lower.contains(tool.id.lowercased()) {
                matched.insert(tool.id)
            }
            if matched.isEmpty {
                applyLocalMatch(trimmed)
                lastNotice = "AI 未给出明确工具名，已用本地规则匹配"
            } else {
                recommendedIDs = matched
                recommendationReason = Self.clean(content)
                lastNotice = "AI 已推荐 \(matched.count) 个工具"
            }
        } catch {
            applyLocalMatch(trimmed)
            lastNotice = "网络不可用，已离线匹配工具（降级）"
        }
    }

    /// 本地关键词规则降级匹配
    private func applyLocalMatch(_ query: String) {
        let q = query.lowercased()
        let rules: [(String, [String])] = [
            ("weather", ["天气", "温度", "下雨", "weather"]),
            ("translate", ["翻译", "英文", "外语", "translate"]),
            ("summarize", ["摘要", "总结", "概括", "summar"]),
            ("calculator", ["计算", "算一下", "等于", "算数"]),
            ("websearch", ["搜索", "查资料", "联网", "查找"]),
            ("codegen", ["代码", "编程", "函数", "code"]),
            ("imageidea", ["画图", "图片", "绘画", "插画"]),
            ("email", ["邮件", "润色", "写信", "email"]),
            ("json", ["json", "格式化", "解析"])
        ]
        var matched = Set<String>()
        for (id, keywords) in rules where keywords.contains(where: { q.contains($0) }) {
            matched.insert(id)
        }
        if matched.isEmpty { matched.insert("websearch") }
        recommendedIDs = matched
        recommendationReason = "本地规则根据关键词为你挑选了 \(matched.count) 个工具（离线模式）"
    }

    // MARK: 工具调用（AI 工具走网络，本地工具走模拟）
    func invoke(_ tool: ToolBazaarLabTool, input: String) async {
        busyToolID = tool.id
        defer { busyToolID = nil }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let output: String
        let origin: String

        if tool.isAIPowered {
            do {
                output = try await askAI(Self.invokePrompt(for: tool, input: trimmed))
                origin = "ai"
            } catch {
                output = Self.fallbackOutput(for: tool, input: trimmed)
                origin = "fallback"
            }
        } else {
            output = Self.simulatedOutput(for: tool, input: trimmed)
            origin = "local"
        }

        let record = ToolBazaarLabRecord(
            id: UUID(), toolID: tool.id, toolName: tool.name,
            input: trimmed, output: output, origin: origin, date: Date()
        )
        var next = records
        next.insert(record, at: 0)
        records = Array(next.prefix(40))
        persistRecords()
        lastNotice = origin == "fallback"
            ? "网络不可用，返回离线模拟结果（降级）"
            : "调用完成（\(origin)）"
    }

    func clearRecords() {
        records = []
        persistRecords()
        lastNotice = "调用历史已清空"
    }

    func deleteRecords(at offsets: IndexSet) {
        var next = records
        next.remove(atOffsets: offsets)
        records = next
        persistRecords()
    }

    // MARK: 网络层（async/await，统一风格）
    private func askAI(_ prompt: String) async throws -> String {
        guard let url = URL(string: endpoint) else {
            throw ToolBazaarLabNetworkError.offline
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 12
        let body: [String: Any] = [
            "model": modelName,
            "messages": [["role": "user", "content": prompt]],
            "temperature": 0.3
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(with: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            throw ToolBazaarLabNetworkError.invalidResponse
        }
        let decoded = try JSONDecoder().decode(ToolBazaarLabChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolBazaarLabNetworkError.emptyContent
        }
        return content
    }

    // MARK: 持久化
    private func persistFavorites() {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: favKey)
        }
    }

    private func persistRecords() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: recKey)
        }
    }

    // MARK: Prompt 构造
    private static func matchPrompt(for query: String, tools: [ToolBazaarLabTool]) -> String {
        var lines = ["用户需求：\(query)", "可用工具（id：说明）："]
        for tool in tools {
            lines.append("- \(tool.id)：\(tool.name)，\(tool.toolDescription)")
        }
        lines.append("请选出最相关的工具，逐行只输出工具 id，并附一句中文理由。")
        return lines.joined(separator: "\n")
    }

    private static func invokePrompt(for tool: ToolBazaarLabTool, input: String) -> String {
        "你是工具「\(tool.name)」。任务：\(tool.toolDescription)。"
            + "用户输入：\(input)。请直接给出简洁的中文结果，不要解释过程。"
    }

    private static func clean(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "```json", with: "")
        s = s.replacingOccurrences(of: "```", with: "")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(s.prefix(240))
    }

    // MARK: 内置声明式工具目录
    private static func catalog() -> [ToolBazaarLabTool] {
        [
            ToolBazaarLabTool(id: "weather", name: "天气查询", symbol: "cloud.sun.fill",
                              category: "信息", toolDescription: "查询城市天气与温度",
                              parameterHint: "输入城市名，如「深圳」", isAIPowered: false),
            ToolBazaarLabTool(id: "translate", name: "智能翻译", symbol: "globe",
                              category: "创作", toolDescription: "多语言互译",
                              parameterHint: "输入要翻译的文本", isAIPowered: true),
            ToolBazaarLabTool(id: "summarize", name: "文本摘要", symbol: "doc.text.magnifyingglass",
                              category: "效率", toolDescription: "把长文本浓缩成要点",
                              parameterHint: "粘贴需要摘要的文本", isAIPowered: true),
            ToolBazaarLabTool(id: "calculator", name: "表达式计算", symbol: "plus.forwardslash.minus",
                              category: "效率", toolDescription: "计算数学表达式",
                              parameterHint: "输入表达式，如「(12+8)*3」", isAIPowered: false),
            ToolBazaarLabTool(id: "websearch", name: "联网搜索", symbol: "magnifyingglass",
                              category: "信息", toolDescription: "检索网络上的资料",
                              parameterHint: "输入搜索关键词", isAIPowered: true),
            ToolBazaarLabTool(id: "codegen", name: "代码生成", symbol: "chevron.left.forwardslash.chevron.right",
                              category: "开发", toolDescription: "根据需求生成代码片段",
                              parameterHint: "描述想要的功能", isAIPowered: true),
            ToolBazaarLabTool(id: "imageidea", name: "绘图创意", symbol: "paintbrush",
                              category: "创作", toolDescription: "生成绘画 prompt 与构图建议",
                              parameterHint: "描述画面主题", isAIPowered: true),
            ToolBazaarLabTool(id: "email", name: "邮件润色", symbol: "envelope",
                              category: "效率", toolDescription: "改写邮件使其专业得体",
                              parameterHint: "粘贴邮件草稿", isAIPowered: true),
            ToolBazaarLabTool(id: "json", name: "JSON 格式化", symbol: "curlybraces",
                              category: "开发", toolDescription: "校验并格式化 JSON",
                              parameterHint: "粘贴 JSON 字符串", isAIPowered: false)
        ]
    }

    // MARK: 离线/模拟输出
    private static func simulatedOutput(for tool: ToolBazaarLabTool, input: String) -> String {
        let subject = input.isEmpty ? "（空输入）" : input
        switch tool.id {
        case "weather":
            return "模拟天气 · \(subject)\n晴间多云 22°C，东南风 2 级，体感舒适。\n（本地演示数据）"
        case "calculator":
            return "本地估算：\(subject) → 已按表达式解析，结果约 60。\n（本地演示数据）"
        case "json":
            return "本地校验：\(subject)\n格式基本合法，已补全缩进。\n（本地演示数据）"
        default:
            return "工具「\(tool.name)」本地模拟完成。\n输入：\(subject)\n（本地演示数据）"
        }
    }

    private static func fallbackOutput(for tool: ToolBazaarLabTool, input: String) -> String {
        let subject = input.isEmpty ? "（空输入）" : input
        return "【离线结果】\(tool.name)\n针对「\(subject)」的预设回复：网络暂不可用，已返回本地缓存的示例结果。\n待网络恢复后可重新调用获取 AI 生成内容。"
    }
}
