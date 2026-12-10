import Foundation

// MARK: - 数据模型

/// 一条历史摘要记录
struct DocSummaryRecord: Codable, Identifiable {
    var id: UUID = UUID()
    var title: String
    var createdAt: Date
    var fullText: String
    var summary: String
    var bullets: [String]
    var keywords: [String]
    var wordCount: Int
    var sentenceCount: Int
    var level: String
    var usedAI: Bool
}

/// 摘要长度档位（短/中/长 对应 top-N 句数）
enum DocSummaryLength: String, CaseIterable, Codable, Identifiable {
    case short = "短"
    case medium = "中"
    case long = "长"

    var id: String { rawValue }

    var topN: Int {
        switch self {
        case .short: return 3
        case .medium: return 5
        case .long: return 8
        }
    }
}

/// 摘要结果
struct DocSummaryResult {
    var summary: String
    var bullets: [String]
    var keywords: [String]
    var wordCount: Int
    var sentenceCount: Int
    var usedAI: Bool
    var notice: String?
}

// MARK: - 核心逻辑

final class DocSummarizerCore {
    static let shared = DocSummarizerCore()
    private init() {}

    private let historyKey = "docsum_history_v1"

    /// 常见虚词（单字），用于切分与过滤
    private let stopChars: Set<Character> = [
        "的", "了", "和", "是", "在", "我", "你", "他", "她", "它",
        "这", "那", "有", "与", "及", "或", "但", "而", "就", "都",
        "也", "很", "被", "把", "从", "对", "为", "以", "之", "其",
        "中", "于", "并", "且", "若", "则", "等", "更", "最", "后",
        "前", "个", "些", "们", "上", "下", "里", "时", "会", "要",
        "可", "不", "无"
    ]

    /// 常见功能词（整词，不作为关键词）
    private let stopWords: Set<String> = [
        "我们", "你们", "他们", "这个", "那个", "这些", "那些", "因为",
        "所以", "但是", "如果", "可以", "没有", "一个", "一种", "已经",
        "还是", "或者", "以及", "对于", "关于", "通过", "进行", "自己",
        "什么", "怎么", "而且", "然后", "最后", "首先", "目前", "现在",
        "就是", "不是", "这样", "那样", "一下", "一些", "一直", "非常",
        "可能", "应该", "需要", "其实", "只是", "只有", "还有", "并且"
    ]

    /// 中英文句子结束标点
    private let breakChars: Set<Character> = [
        "。", "！", "？", "；", "!", "?", ";", "\n", "\r"
    ]

    // MARK: 主入口

    /// 生成摘要：可选 AI 增强；任何失败都优雅降级为本地抽取式摘要
    func summarize(text: String, length: DocSummaryLength, useAI: Bool) async -> DocSummaryResult {
        let local = localSummary(text: text, length: length)
        guard useAI else { return local }

        if var ai = await aiSummary(text: text, length: length) {
            ai.wordCount = local.wordCount
            ai.sentenceCount = local.sentenceCount
            return ai
        }

        var fallback = local
        fallback.notice = "AI 增强失败，已使用本地摘要结果"
        fallback.usedAI = false
        return fallback
    }

    // MARK: 本地抽取式摘要

    func localSummary(text: String, length: DocSummaryLength) -> DocSummaryResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentences = splitSentences(trimmed)
        let freq = keywordFrequency(trimmed)
        let keywords = freq.sorted { $0.value > $1.value }.prefix(6).map { $0.key }
        let ranked = rankSentences(sentences, freq: freq)

        let count = min(length.topN, ranked.count)
        let picked = Set(ranked.prefix(count).map { $0.sentence })
        let ordered = sentences.filter { picked.contains($0) }
        let summary = ordered.isEmpty ? "文本过短，无法生成摘要。" : ordered.joined(separator: " ")

        let bullets = ranked.prefix(min(5, ranked.count)).map { $0.sentence }
        let charCount = trimmed.filter { $0.isLetter || $0.isNumber }.count

        return DocSummaryResult(
            summary: summary,
            bullets: bullets,
            keywords: keywords,
            wordCount: charCount,
            sentenceCount: sentences.count,
            usedAI: false,
            notice: nil
        )
    }

    /// 按中英文标点切句
    private func splitSentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if breakChars.contains(ch) {
                let piece = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty { result.append(piece) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { result.append(tail) }
        return result
    }

    /// 简单分词：连续字母/数字成词；中文再取相邻双字并过滤虚词
    private func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var buffer = ""

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            let word = buffer
            if word.count >= 2 && !stopWords.contains(word) {
                tokens.append(word.lowercased())
            }
            let chars = Array(word)
            if chars.count >= 2 && chars.contains(where: isCJK) {
                var i = 0
                while i + 1 < chars.count {
                    let a = chars[i]
                    let b = chars[i + 1]
                    if !stopChars.contains(a) && !stopChars.contains(b) {
                        let bigram = String([a, b])
                        if !stopWords.contains(bigram) { tokens.append(bigram) }
                    }
                    i += 1
                }
            }
            buffer = ""
        }

        for ch in text {
            if ch.isLetter || ch.isNumber {
                buffer.append(ch)
            } else {
                flushBuffer()
            }
        }
        flushBuffer()
        return tokens
    }

    private func isCJK(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        let v = scalar.value
        return (v >= 0x4E00 && v <= 0x9FFF) || (v >= 0x3400 && v <= 0x4DBF)
    }

    /// 关键词词频统计
    private func keywordFrequency(_ text: String) -> [String: Int] {
        var freq: [String: Int] = [:]
        for token in tokenize(text) where token.count >= 2 {
            freq[token, default: 0] += 1
        }
        return freq
    }

    /// 句子打分：关键词覆盖率 + 位置加权，按长度归一化后排序
    private func rankSentences(_ sentences: [String], freq: [String: Int]) -> [(sentence: String, score: Double)] {
        let maxFreq = Double(freq.values.max() ?? 1)
        let total = Double(max(sentences.count, 1))
        return sentences.enumerated().map { index, sentence in
            let words = tokenize(sentence)
            var score = 0.0
            for word in words {
                if let f = freq[word] {
                    score += Double(f) / maxFreq
                }
            }
            score += (total - Double(index)) / total * 0.15
            if !words.isEmpty { score = score / sqrt(Double(words.count)) }
            return (sentence, score)
        }
        .sorted { $0.score > $1.score }
    }

    // MARK: AI 增强（失败返回 nil，由调用方降级）

    private func aiSummary(text: String, length: DocSummaryLength) async -> DocSummaryResult? {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15

        let prompt = "请用中文为下面的文本生成摘要，列出 3-5 条要点和 5 个关键词。" +
            "只返回 JSON，格式为 {\"summary\":\"摘要\",\"bullets\":[\"要点\"],\"keywords\":[\"关键词\"]}。\n\n\(text)"
        let body: [String: Any] = [
            "model": "free-ai",
            "messages": [["role": "user", "content": prompt]],
            "stream": false
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        request.httpBody = httpBody

        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }

        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let choices = root?["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else { return nil }

        return parseAIContent(content)
    }

    private func parseAIContent(_ raw: String) -> DocSummaryResult? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let firstBreak = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstBreak)...])
            }
            if let fence = text.range(of: "```", options: .backwards) {
                text = String(text[..<fence.lowerBound])
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let data = text.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let summary = obj["summary"] as? String, !summary.isEmpty {
            return DocSummaryResult(
                summary: summary,
                bullets: obj["bullets"] as? [String] ?? [],
                keywords: obj["keywords"] as? [String] ?? [],
                wordCount: 0,
                sentenceCount: 0,
                usedAI: true,
                notice: nil
            )
        }
        if text.isEmpty { return nil }
        return DocSummaryResult(
            summary: text,
            bullets: [],
            keywords: [],
            wordCount: 0,
            sentenceCount: 0,
            usedAI: true,
            notice: nil
        )
    }

    // MARK: 历史记录（UserDefaults + Codable）

    func loadHistory() -> [DocSummaryRecord] {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let list = try? JSONDecoder().decode([DocSummaryRecord].self, from: data) else { return [] }
        return list
    }

    func saveRecord(_ record: DocSummaryRecord) {
        var list = loadHistory()
        list.insert(record, at: 0)
        if list.count > 50 { list = Array(list.prefix(50)) }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    func deleteRecord(id: UUID) {
        var list = loadHistory()
        list.removeAll { $0.id == id }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    func clearHistory() {
        UserDefaults.standard.removeObject(forKey: historyKey)
    }
}
