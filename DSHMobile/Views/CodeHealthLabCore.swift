import Foundation
// CodeHealthLab 代码健康体检：模型 / 统计算法 / 本地持久化 / AI 点评降级
// 所有类型统一 CodeHealthLab 前缀，避免与主工程符号冲突。
enum CodeHealthLabLanguage: String, Codable, CaseIterable, Identifiable {
    case swift = "Swift"
    case python = "Python"
    case javascript = "JavaScript"
    case generic = "通用"
    var id: String { rawValue }
}
enum CodeHealthLabAIStatus: String { case idle, loading, success, degraded }
enum CodeHealthLabError: Error { case invalidURL, badStatus(Int), parseFailed }
struct CodeHealthLabNamingIssue: Identifiable, Codable, Hashable {
    var id: UUID
    var line: Int
    var detail: String
    init(id: UUID = UUID(), line: Int, detail: String) {
        self.id = id; self.line = line; self.detail = detail
    }
}
struct CodeHealthLabDuplicate: Identifiable, Codable, Hashable {
    var id: UUID
    var text: String
    var count: Int
    init(id: UUID = UUID(), text: String, count: Int) {
        self.id = id; self.text = text; self.count = count
    }
}
struct CodeHealthLabReport: Codable {
    var totalLines: Int
    var codeLines: Int
    var commentLines: Int
    var blankLines: Int
    var commentRatio: Double
    var longestFunctionName: String
    var longestFunctionLines: Int
    var cyclomaticComplexity: Int
    var namingIssues: [CodeHealthLabNamingIssue]
    var duplicateLines: [CodeHealthLabDuplicate]
    var healthScore: Int
    var improvements: [String]
    var generatedAt: Date
}
struct CodeHealthLabHistoryItem: Identifiable, Codable {
    var id: UUID
    var snippet: String
    var score: Int
    var language: CodeHealthLabLanguage
    var createdAt: Date
    init(id: UUID = UUID(), snippet: String, score: Int,
         language: CodeHealthLabLanguage, createdAt: Date = Date()) {
        self.id = id; self.snippet = snippet; self.score = score
        self.language = language; self.createdAt = createdAt
    }
}
// MARK: - 统计算法（纯 Foundation）
enum CodeHealthLabAnalyzer {
    static let sampleCode = """
    struct Demo {
        func calc(_ a: Int) -> Int {
            if a > 0 && a < 10 {
                return a
            } else { return 0 }
        }
    }
    """
    static func analyze(_ code: String, language: CodeHealthLabLanguage) -> CodeHealthLabReport {
        let lines = code.components(separatedBy: .newlines)
        let markers = commentMarkers(for: language)
        var blank = 0, comment = 0, codeLines = 0, inBlock = false
        for raw in lines {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { blank += 1; continue }
            if inBlock { comment += 1; if t.contains("*/") { inBlock = false }; continue }
            if t.hasPrefix("/*") { comment += 1; if !t.contains("*/") { inBlock = true }; continue }
            if markers.contains(where: { t.hasPrefix($0) }) { comment += 1 } else { codeLines += 1 }
        }
        var longestName = "—", longestLen = 0
        for (idx, raw) in lines.enumerated() {
            guard let sig = functionSignature(in: raw, language: language) else { continue }
            let len = functionBodyLength(lines, start: idx, language: language)
            if len > longestLen { longestLen = len; longestName = sig.name }
        }
        var complexity = 1
        let flows = ["if ", "for ", "while ", "guard ", "switch ", "case ", "catch ", "&&", "||", "where "]
        for raw in lines {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if markers.contains(where: { t.hasPrefix($0) }) { continue }
            for kw in flows { complexity += count(of: kw, in: raw) }
        }
        var naming: [CodeHealthLabNamingIssue] = []
        for (idx, raw) in lines.enumerated() {
            guard let sig = functionSignature(in: raw, language: language) else { continue }
            let name = sig.name
            if language == .python {
                if name.contains(where: { $0.isUppercase }) {
                    naming.append(CodeHealthLabNamingIssue(line: idx + 1, detail: "函数 \(name) 建议 snake_case"))
                }
            } else if let first = name.first, first.isUppercase {
                naming.append(CodeHealthLabNamingIssue(line: idx + 1, detail: "函数 \(name) 建议小驼峰"))
            } else if name.contains("_") {
                naming.append(CodeHealthLabNamingIssue(line: idx + 1, detail: "函数 \(name) 含下划线"))
            }
        }
        if naming.count > 20 { naming = Array(naming.prefix(20)) }
        var freq: [String: Int] = [:]
        for raw in lines {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.count < 8 { continue }
            if markers.contains(where: { t.hasPrefix($0) }) || t.hasPrefix("/*") { continue }
            freq[t, default: 0] += 1
        }
        let duplicates = freq.filter { $0.value > 1 }
            .map { CodeHealthLabDuplicate(text: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
        let ratio = Double(comment) / Double(max(codeLines, 1))
        var score = 100
        var tips: [String] = []
        if ratio < 0.1 { score -= 12; tips.append("注释率偏低（\(String(format: "%.0f", ratio * 100))%），建议补充注释。") }
        if complexity > 15 { score -= 22; tips.append("圈复杂度约 \(complexity)，偏高，建议拆分分支。") } else if complexity > 10 { score -= 12; tips.append("圈复杂度约 \(complexity)，可考虑简化分支。") }
        if longestLen > 60 { score -= 18; tips.append("函数「\(longestName)」约 \(longestLen) 行，建议拆分。") } else if longestLen > 35 { score -= 10; tips.append("函数「\(longestName)」约 \(longestLen) 行，略长。") }
        if !naming.isEmpty { score -= min(20, naming.count * 5); tips.append("发现 \(naming.count) 处命名不规范。") }
        if !duplicates.isEmpty { score -= min(15, duplicates.count * 5); tips.append("发现 \(duplicates.count) 组重复代码，建议抽取公共逻辑。") }
        if tips.isEmpty { tips.append("代码结构健康，暂未发现明显问题。") }
        score = max(0, min(100, score))
        return CodeHealthLabReport(totalLines: lines.count, codeLines: codeLines,
            commentLines: comment, blankLines: blank, commentRatio: ratio,
            longestFunctionName: longestName, longestFunctionLines: longestLen,
            cyclomaticComplexity: complexity, namingIssues: naming,
            duplicateLines: duplicates, healthScore: score,
            improvements: tips, generatedAt: Date())
    }
    private static func commentMarkers(for language: CodeHealthLabLanguage) -> [String] {
        switch language {
        case .swift, .javascript: return ["//"]
        case .python: return ["#"]
        case .generic: return ["//", "#"]
        }
    }
    private static func functionSignature(in line: String, language: CodeHealthLabLanguage) -> (name: String, indent: Int)? {
        let t = line.trimmingCharacters(in: .whitespaces)
        var keywords: [String]
        switch language {
        case .swift: keywords = ["func ", "init("]
        case .python: keywords = ["async def ", "def "]
        case .javascript: keywords = ["function "]
        case .generic: keywords = ["func ", "async def ", "def ", "function "]
        }
        for kw in keywords where t.hasPrefix(kw) {
            let name = identifier(from: String(t.dropFirst(kw.count)))
            if !name.isEmpty { return (name, indentation(of: line)) }
        }
        return nil
    }
    private static func identifier(from s: String) -> String {
        var out = ""
        for ch in s {
            if ch == "(" || ch == "{" || ch == ":" || ch == "<" || ch == " " || ch == "-" { break }
            out.append(ch)
        }
        return out
    }
    private static func indentation(of line: String) -> Int {
        var n = 0
        for ch in line {
            if ch == " " { n += 1 } else if ch == "\t" { n += 4 } else { break }
        }
        return n
    }
    private static func functionBodyLength(_ lines: [String], start: Int, language: CodeHealthLabLanguage) -> Int {
        guard start < lines.count else { return 0 }
        if language == .python {
            let base = indentation(of: lines[start])
            var length = 1, i = start + 1
            while i < lines.count {
                let raw = lines[i]
                if !raw.trimmingCharacters(in: .whitespaces).isEmpty, indentation(of: raw) <= base { break }
                length += 1; i += 1
            }
            return length
        }
        var depth = 0, seenOpen = false, length = 0, i = start
        while i < lines.count {
            length += 1
            for ch in lines[i] {
                if ch == "{" { depth += 1; seenOpen = true } else if ch == "}" { depth -= 1 }
            }
            if seenOpen && depth <= 0 { break }
            i += 1
        }
        return max(length, 1)
    }
    private static func count(of needle: String, in text: String) -> Int {
        if needle.isEmpty { return 0 }
        var n = 0
        var searchRange = text.startIndex..<text.endIndex
        while let found = text.range(of: needle, range: searchRange) {
            n += 1
            searchRange = found.upperBound..<text.endIndex
        }
        return n
    }
}
// MARK: - 核心控制器
final class CodeHealthLabCore: ObservableObject {
    @Published var sourceCode: String = CodeHealthLabAnalyzer.sampleCode
    @Published var language: CodeHealthLabLanguage = .swift
    @Published var report: CodeHealthLabReport? = nil
    @Published var aiReview: String = ""
    @Published var aiStatus: CodeHealthLabAIStatus = .idle
    @Published var isAnalyzing: Bool = false
    @Published var showingFileImporter: Bool = false
    @Published var errorMessage: String = ""
    @Published var history: [CodeHealthLabHistoryItem] = []
    private let historyKey = "CodeHealthLab.history.v1"; private let maxHistory = 30
    init() { loadHistory() }
    /// 仅重算指标，不写历史（语言切换 / 首次进入）
    func recompute() { report = CodeHealthLabAnalyzer.analyze(sourceCode, language: language) }
    /// 用户主动体检：重算并留痕
    func analyze() {
        isAnalyzing = true
        recompute()
        if let result = report { addHistory(from: result) }
        isAnalyzing = false
    }
    func loadCode(from url: URL) {
        guard url.startAccessingSecurityScopedResource() else {
            errorMessage = "无法访问所选文件。"; return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        do {
            sourceCode = try String(contentsOf: url, encoding: .utf8)
            analyze()
        } catch {
            errorMessage = "读取文件失败：\(error.localizedDescription)"
        }
    }
    func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([CodeHealthLabHistoryItem].self, from: data) else { return }
        var local = decoded
        if local.count > maxHistory { local = Array(local.prefix(maxHistory)) }
        history = local
    }
    private func persistHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        UserDefaults.standard.set(data, forKey: historyKey)
    }
    private func addHistory(from report: CodeHealthLabReport) {
        let item = CodeHealthLabHistoryItem(snippet: String(sourceCode.prefix(120)),
            score: report.healthScore, language: language)
        var local = history
        local.insert(item, at: 0)
        if local.count > maxHistory { local = Array(local.prefix(maxHistory)) }
        history = local
        persistHistory()
    }
    func removeHistoryItem(_ item: CodeHealthLabHistoryItem) {
        var local = history
        local.removeAll { $0.id == item.id }
        history = local
        persistHistory()
    }
    func clearHistory() {
        history = []
        persistHistory()
    }
    // MARK: 匿名 AI 点评，失败降级本地规则
    func requestAIReview() async {
        guard let current = report else { return }
        aiStatus = .loading
        aiReview = ""
        do {
            aiReview = try await fetchAIReview(code: sourceCode, report: current)
            aiStatus = .success
        } catch {
            aiReview = degradedReview(current)
            aiStatus = .degraded
        }
    }
    private func fetchAIReview(code: String, report: CodeHealthLabReport) async throws -> String {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            throw CodeHealthLabError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 12
        let prompt = "你是资深代码审查专家，请用中文简洁点评下面的代码，结合评分 \(report.healthScore)/100 与圈复杂度 \(report.cyclomaticComplexity)，给出三条可执行建议。\n\n代码：\n" + String(code.prefix(4000))
        let body: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": "你是代码审查助手，回答用中文，条理清晰。"],
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.3
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode < 200 || http.statusCode >= 300 {
            throw CodeHealthLabError.badStatus(http.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.isEmpty else {
            throw CodeHealthLabError.parseFailed
        }
        return content
    }
    private func degradedReview(_ report: CodeHealthLabReport) -> String {
        var lines: [String] = []
        lines.append("【本地规则点评 · 网络不可用已降级】")
        lines.append("综合评分 \(report.healthScore)/100：代码 \(report.codeLines) 行，注释率 \(String(format: "%.0f", report.commentRatio * 100))%，圈复杂度约 \(report.cyclomaticComplexity)。")
        lines.append("最长函数「\(report.longestFunctionName)」\(report.longestFunctionLines) 行；命名问题 \(report.namingIssues.count) 处；重复代码 \(report.duplicateLines.count) 组。")
        lines.append(report.healthScore >= 80 ? "整体结构清晰，继续保持注释与函数粒度平衡。" : "建议优先处理改进清单中的高风险项。")
        return lines.joined(separator: "\n")
    }
}
