import Foundation
import Combine

// MARK: - 数据模型（全部带 EmotionTone 前缀，避免全局命名冲突）

/// 情绪类别：喜 / 怒 / 哀 / 惧 / 惊 / 中性
enum EmotionToneCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case joy
    case anger
    case sorrow
    case fear
    case surprise
    case neutral

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .joy: return "喜悦"
        case .anger: return "愤怒"
        case .sorrow: return "哀伤"
        case .fear: return "恐惧"
        case .surprise: return "惊讶"
        case .neutral: return "中性"
        }
    }

    /// SF Symbols 名称，非 emoji，规避 SDK 差异
    var symbolName: String {
        switch self {
        case .joy: return "face.smiling"
        case .anger: return "flame"
        case .sorrow: return "cloud.rain"
        case .fear: return "exclamationmark.triangle"
        case .surprise: return "star.fill"
        case .neutral: return "circle.lefthalf.filled"
        }
    }

    /// 渐变色卡主色 / 辅色（十六进制字符串）
    var primaryHex: String {
        switch self {
        case .joy: return "FFD166"
        case .anger: return "FF5E5B"
        case .sorrow: return "5B8FF9"
        case .fear: return "9B7EDE"
        case .surprise: return "F78FB3"
        case .neutral: return "B8C6CF"
        }
    }

    var secondaryHex: String {
        switch self {
        case .joy: return "FF8C42"
        case .anger: return "C1121F"
        case .sorrow: return "3A5BA0"
        case .fear: return "5C4B8A"
        case .surprise: return "C44569"
        case .neutral: return "7D8F99"
        }
    }
}

/// 一次分析的结果。注意：不保存原始输入文字，仅保存派生元数据（隐私门控要求）。
struct EmotionToneResult: Codable, Hashable {
    var category: EmotionToneCategory
    var intensity: Double
    var confidence: Double
    var matchedKeywords: [String]
    var textLength: Int
    var summary: String
    var source: String

    var intensityPercent: Int {
        Int((min(1, max(0, intensity)) * 100).rounded())
    }

    var confidencePercent: Int {
        Int((min(1, max(0, confidence)) * 100).rounded())
    }
}

/// 历史记录（不含原文）
struct EmotionToneRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let date: Date
    var result: EmotionToneResult
    var isFavorite: Bool
}

/// 趋势图数据点
struct EmotionToneTrendPoint: Identifiable, Hashable {
    let id: UUID
    let date: Date
    let intensity: Double
    let category: EmotionToneCategory
}

/// 匿名网络请求错误（String 不遵守 Error，故使用自定义枚举）
enum EmotionToneAPIError: Error, LocalizedError {
    case invalidURL
    case badStatus(Int)
    case invalidResponse
    case parseFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "接口地址无效"
        case .badStatus(let code): return "服务返回 \(code)"
        case .invalidResponse: return "响应格式异常"
        case .parseFailed: return "结果解析失败"
        }
    }
}

// MARK: - 匿名 API 私有解析模型

private struct EmotionToneAISuggestion: Decodable {
    let category: String?
    let intensity: Double?
}

private struct EmotionToneChatResponse: Decodable {
    struct EmotionToneChoice: Decodable {
        struct EmotionToneMessage: Decodable {
            let content: String?
        }
        let message: EmotionToneMessage
    }
    let choices: [EmotionToneChoice]
}

// MARK: - 核心逻辑

final class EmotionToneCore: ObservableObject {
    static let shared = EmotionToneCore()

    @Published var records: [EmotionToneRecord] = []
    @Published var currentResult: EmotionToneResult?
    @Published var currentInput: String = ""
    @Published var isAnalyzing: Bool = false
    @Published var onlineEnabled: Bool = false
    @Published var statusMessage: String = "输入文字，开始情绪色彩分析"
    @Published var categoryFilter: EmotionToneCategory?
    @Published var favoriteOnly: Bool = false

    private let defaults = UserDefaults.standard
    private let recordsKey = "EmotionTone_records_v1"
    private let onlineKey = "EmotionTone_online_v1"
    private let maxRecords = 120

    private init() {
        load()
    }

    // MARK: - 本地持久化

    private func load() {
        if let data = defaults.data(forKey: recordsKey),
           let decoded = try? JSONDecoder().decode([EmotionToneRecord].self, from: data) {
            records = decoded
        }
        onlineEnabled = defaults.bool(forKey: onlineKey)
    }

    private func saveRecords() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: recordsKey)
    }

    func setOnlineEnabled(_ value: Bool) {
        onlineEnabled = value
        defaults.set(value, forKey: onlineKey)
        statusMessage = value ? "已开启匿名 AI 深化（失败自动降级本地）" : "已关闭匿名 AI 深化"
    }

    // MARK: - 分析入口

    /// 本地启发式分析：生成结果、写入历史、持久化（不保存原文）
    @discardableResult
    func analyze(_ text: String) -> EmotionToneResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        currentInput = trimmed
        let result = Self.localAnalyze(trimmed)
        currentResult = result
        let record = EmotionToneRecord(
            id: UUID(),
            date: Date(),
            result: result,
            isFavorite: false
        )
        records.insert(record, at: 0)
        if records.count > maxRecords {
            records = Array(records.prefix(maxRecords))
        }
        saveRecords()
        statusMessage = "本地分析完成：" + result.category.displayName
        return result
    }

    /// 一步分析：先本地，若开关打开再匿名深化
    func analyzeWithOptionalAI(_ text: String) async {
        _ = analyze(text)
        if onlineEnabled {
            await refineWithAI(text)
        }
    }

    /// 匿名 API 深化；任何异常均降级为已有的本地结果，不崩溃
    func refineWithAI(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "请先输入文字"
            return
        }
        guard onlineEnabled else {
            statusMessage = "请先在输入区开启「匿名 AI 深化」"
            return
        }

        isAnalyzing = true
        statusMessage = "正在匿名深化分析…"
        defer { isAnalyzing = false }

        if currentResult == nil || currentInput != trimmed {
            _ = analyze(trimmed)
        }

        do {
            let suggestion = try await Self.requestAIRefinement(trimmed)
            guard var updated = currentResult else { return }
            if let raw = suggestion.category,
               let cat = Self.category(from: raw) {
                updated.category = cat
            }
            if let intensity = suggestion.intensity {
                updated.intensity = min(1, max(0, intensity))
            }
            updated.source = "ai"
            updated.summary = updated.summary + "（已结合匿名 AI 建议）"
            currentResult = updated
            if !records.isEmpty {
                records[0].result = updated
                saveRecords()
            }
            statusMessage = "匿名 AI 深化完成"
        } catch let error as EmotionToneAPIError {
            statusMessage = "AI 深化失败，已保留本地结果（\(error.localizedDescription)）"
        } catch {
            statusMessage = "AI 深化失败，已保留本地结果（网络不可用）"
        }
    }

    // MARK: - 启发式引擎

    /// 本地情绪词典
    private static func lexicon(for category: EmotionToneCategory) -> [String] {
        switch category {
        case .joy:
            return ["开心", "快乐", "高兴", "喜欢", "喜爱", "幸福", "美好", "愉快", "兴奋", "满足",
                    "顺利", "成功", "赞美", "棒", "赞", "笑", "温暖", "惊喜", "happy", "love",
                    "great", "wonderful", "excellent", "joy", "fun", "good"]
        case .anger:
            return ["生气", "愤怒", "讨厌", "厌恶", "烦恼", "恨", "恼火", "怒", "不满", "糟糕",
                    "可恶", "过分", "气死", "烦死", "angry", "hate", "annoying", "terrible", "mad", "upset"]
        case .sorrow:
            return ["难过", "伤心", "悲伤", "哭", "眼泪", "失落", "遗憾", "孤独", "寂寞", "忧郁",
                    "痛苦", "想念", "怀念", "心碎", "sad", "cry", "lonely", "miss", "sorrow", "grief", "depressed"]
        case .fear:
            return ["害怕", "恐惧", "担心", "焦虑", "紧张", "不安", "可怕", "危险", "惊恐", "惶恐",
                    "忧虑", "畏惧", "afraid", "fear", "worried", "anxious", "nervous", "scared"]
        case .surprise:
            return ["惊讶", "惊喜", "意外", "震惊", "想不到", "居然", "竟然", "突然", "吃惊", "目瞪口呆",
                    "难以置信", "surprise", "shocked", "amazing", "unexpected", "wow"]
        case .neutral:
            return []
        }
    }

    /// 否定词：用于把「不开心」从喜悦迁移到哀伤
    private static let negationCharacters: [Character] = ["不", "没", "无", "别", "非"]

    private static func countMatches(of keyword: String, in text: String, requireNegation: Bool) -> Int {
        guard !keyword.isEmpty else { return 0 }
        var count = 0
        var start = text.startIndex
        while let range = text.range(of: keyword, range: start..<text.endIndex) {
            let precededByNegation: Bool
            if range.lowerBound == text.startIndex {
                precededByNegation = false
            } else {
                let previousIndex = text.index(before: range.lowerBound)
                precededByNegation = negationCharacters.contains(text[previousIndex])
            }
            if precededByNegation == requireNegation {
                count += 1
            }
            start = range.upperBound
        }
        return count
    }

    private static func weight(for keyword: String) -> Double {
        keyword.count >= 3 ? 1.5 : 1.0
    }

    /// 情绪倾向核心算法：词典加权 + 否定处理 + 标点强调
    static func localAnalyze(_ text: String) -> EmotionToneResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return EmotionToneResult(
                category: .neutral,
                intensity: 0,
                confidence: 0,
                matchedKeywords: [],
                textLength: 0,
                summary: "请输入文字后再分析。",
                source: "local"
            )
        }

        let lower = trimmed.lowercased()
        var scores: [EmotionToneCategory: Double] = [:]
        for category in EmotionToneCategory.allCases {
            scores[category] = 0
        }
        var matched: [String] = []

        for category in EmotionToneCategory.allCases {
            for keyword in lexicon(for: category) {
                let normalized = keyword.lowercased()
                let all = countMatches(of: normalized, in: lower, requireNegation: false)
                guard all > 0 else { continue }
                let negated = countMatches(of: normalized, in: lower, requireNegation: true)
                let weight = self.weight(for: keyword)
                if category == .joy && negated > 0 {
                    scores[.joy, default: 0] += Double(all - negated) * weight
                    scores[.sorrow, default: 0] += Double(negated) * weight
                } else {
                    scores[category, default: 0] += Double(all) * weight
                }
                matched.append(keyword)
            }
        }

        var uniqueMatched: [String] = []
        for keyword in matched where !uniqueMatched.contains(keyword) {
            uniqueMatched.append(keyword)
        }

        let emphasis = trimmed.reduce(0) { partial, character in
            partial + ((character == "!" || character == "！" || character == "?" || character == "？") ? 1 : 0)
        }
        let total = scores.values.reduce(0, +)

        guard total > 0 else {
            return EmotionToneResult(
                category: .neutral,
                intensity: min(1, 0.12 + Double(emphasis) * 0.05),
                confidence: 0.4,
                matchedKeywords: [],
                textLength: trimmed.count,
                summary: "未匹配到明显情绪词，判定为中性。",
                source: "local"
            )
        }

        let sorted = scores.sorted { $0.value > $1.value }
        let top = sorted[0]
        let second = sorted.count > 1 ? sorted[1].value : 0
        let dominance = top.value / total
        let margin = (top.value - second) / max(top.value, 0.001)
        let confidence = min(1, max(0.5, dominance * 0.7 + margin * 0.3 + 0.1))
        let lengthBonus = trimmed.count > 40 ? 0.05 : 0
        let intensity = min(1, max(0.2, top.value / 3.2 + Double(emphasis) * 0.06 + lengthBonus))
        let keywordsText = uniqueMatched.isEmpty ? "" : " 关键词：" + uniqueMatched.prefix(3).joined(separator: "、")
        let summary = "「\(top.key.displayName)」倾向 \(Int((intensity * 100).rounded()))%，置信度 \(Int((confidence * 100).rounded()))%。" + keywordsText

        return EmotionToneResult(
            category: top.key,
            intensity: intensity,
            confidence: confidence,
            matchedKeywords: uniqueMatched,
            textLength: trimmed.count,
            summary: summary,
            source: "local"
        )
    }

    /// 把字符串映射到情绪类别（兼容中文与英文返回）
    static func category(from string: String) -> EmotionToneCategory? {
        let normalized = string.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let category = EmotionToneCategory(rawValue: normalized) { return category }
        switch normalized {
        case "喜", "喜悦", "开心", "快乐": return .joy
        case "怒", "愤怒", "生气": return .anger
        case "哀", "哀伤", "悲伤", "难过": return .sorrow
        case "惧", "恐惧", "害怕": return .fear
        case "惊", "惊讶", "惊喜": return .surprise
        case "中", "中性", "平静", "neutral": return .neutral
        default: return nil
        }
    }

    // MARK: - 匿名网络请求（失败由调用方降级）

    private static func requestAIRefinement(_ text: String) async throws -> EmotionToneAISuggestion {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            throw EmotionToneAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")

        let prompt = "只返回JSON对象，不要多余文字。格式：{\"category\":\"joy|anger|sorrow|fear|surprise|neutral\",\"intensity\":0到1的小数}。请判断这段文字的主要情绪：\(text)"
        let body: [String: Any] = [
            "model": "free-ai",
            "messages": [["role": "user", "content": prompt]],
            "temperature": 0.2
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.dataTask(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw EmotionToneAPIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw EmotionToneAPIError.badStatus(httpResponse.statusCode)
        }
        let decoded = try JSONDecoder().decode(EmotionToneChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content,
              let start = content.firstIndex(of: "{"),
              let end = content.lastIndex(of: "}"),
              start < end else {
            throw EmotionToneAPIError.parseFailed
        }
        let jsonString = String(content[start...end])
        return try JSONDecoder().decode(EmotionToneAISuggestion.self, from: Data(jsonString.utf8))
    }

    // MARK: - 历史管理与统计

    var filteredRecords: [EmotionToneRecord] {
        records.filter { record in
            if let category = categoryFilter, record.result.category != category { return false }
            if favoriteOnly && !record.isFavorite { return false }
            return true
        }
    }

    func toggleFavorite(_ record: EmotionToneRecord) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        records[index].isFavorite.toggle()
        saveRecords()
    }

    func deleteRecord(_ record: EmotionToneRecord) {
        records.removeAll { $0.id == record.id }
        saveRecords()
        statusMessage = "已删除一条分析记录"
    }

    func clearAllRecords() {
        records.removeAll()
        currentResult = nil
        currentInput = ""
        saveRecords()
        statusMessage = "历史已清空"
    }

    func loadResult(from record: EmotionToneRecord) {
        currentResult = record.result
        currentInput = ""
        statusMessage = "已载入历史分析结果（原文未保存）"
    }

    var totalCount: Int { records.count }

    var favoriteCount: Int { records.filter { $0.isFavorite }.count }

    var averageIntensity: Double {
        guard !records.isEmpty else { return 0 }
        return records.map { $0.result.intensity }.reduce(0, +) / Double(records.count)
    }

    func count(for category: EmotionToneCategory) -> Int {
        records.filter { $0.result.category == category }.count
    }

    /// 各情绪分布，按固定类别顺序返回
    var distribution: [(category: EmotionToneCategory, count: Int)] {
        EmotionToneCategory.allCases.map { ($0, count(for: $0)) }
    }

    var dominantCategory: EmotionToneCategory? {
        let sorted = distribution.sorted { $0.count > $1.count }
        guard let first = sorted.first, first.count > 0 else { return nil }
        return first.category
    }

    /// 最近 12 条记录的强度趋势（按时间从早到晚）
    var trendPoints: [EmotionToneTrendPoint] {
        Array(records.prefix(12).reversed()).map { record in
            EmotionToneTrendPoint(
                id: record.id,
                date: record.date,
                intensity: record.result.intensity,
                category: record.result.category
            )
        }
    }
}
