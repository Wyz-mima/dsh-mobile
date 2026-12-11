import Foundation
import Combine
#if canImport(UIKit)
import UIKit
#endif
// DocGenLab 代码注释与文档生成器：模型 / 签名解析 / 多风格骨架 / 本地持久化 / AI 降级；所有类型统一前缀防冲突。

enum DocGenLabLanguage: String, Codable, CaseIterable, Identifiable {
    case swift = "Swift", python = "Python", javascript = "JavaScript"
    var id: String { rawValue }
    var suggestedStyle: DocGenLabDocStyle {
        switch self {
        case .swift: return .swiftDocC
        case .python: return .pythonDocstring
        case .javascript: return .jsdoc
        }
    }
}
enum DocGenLabDocStyle: String, Codable, CaseIterable, Identifiable {
    case swiftDocC = "Swift DocC", jsdoc = "JSDoc", pythonDocstring = "Python docstring"
    var id: String { rawValue }
    var caption: String {
        switch self {
        case .swiftDocC: return "/// 三斜线文档注释"
        case .jsdoc: return "/** ... */ 块注释"
        case .pythonDocstring: return "三引号文档字符串"
        }
    }
}
enum DocGenLabAIStatus: String { case idle, loading, success, degraded }
enum DocGenLabError: Error { case invalidURL, badStatus(Int), parseFailed }

struct DocGenLabParam: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var type: String
    init(id: UUID = UUID(), name: String, type: String) { self.id = id; self.name = name; self.type = type }
}
struct DocGenLabSignature: Codable {
    var functionName: String
    var params: [DocGenLabParam]
    var returnType: String?
    var isAsync: Bool
    var canThrow: Bool
    init(functionName: String = "", params: [DocGenLabParam] = [], returnType: String? = nil, isAsync: Bool = false, canThrow: Bool = false) {
        self.functionName = functionName; self.params = params; self.returnType = returnType; self.isAsync = isAsync; self.canThrow = canThrow
    }
}
struct DocGenLabHistoryItem: Identifiable, Codable {
    var id: UUID
    var functionName: String
    var language: DocGenLabLanguage
    var style: DocGenLabDocStyle
    var code: String
    var doc: String
    var isAI: Bool
    var createdAt: Date
    init(id: UUID = UUID(), functionName: String, language: DocGenLabLanguage, style: DocGenLabDocStyle, code: String, doc: String, isAI: Bool, createdAt: Date = Date()) {
        self.id = id; self.functionName = functionName; self.language = language; self.style = style; self.code = code; self.doc = doc; self.isAI = isAI; self.createdAt = createdAt
    }
}

// MARK: - 签名解析与骨架生成（纯 Foundation）
enum DocGenLabParser {
    static let sampleCode = """
    func calculateTotal(price: Double, quantity: Int, taxRate: Double) -> Double {
        let subtotal = price * Double(quantity)
        return subtotal * (1 + taxRate)
    }
    """
    static func parseSignature(_ code: String, language: DocGenLabLanguage) -> DocGenLabSignature {
        switch language {
        case .swift: return parseSwift(code)
        case .python: return parsePython(code)
        case .javascript: return parseJavaScript(code)
        }
    }
    private static func parseSwift(_ code: String) -> DocGenLabSignature {
        guard let line = findLine(code, keywords: ["func "]) else { return DocGenLabSignature(functionName: "function") }
        let body = String(line.dropFirst(5)); let name = identifier(in: body)
        guard let open = body.firstIndex(of: "(") else { return DocGenLabSignature(functionName: name) }
        let close = matchingParen(body, start: open) ?? body.endIndex
        return DocGenLabSignature(functionName: name,
            params: swiftParams(String(body[body.index(after: open)..<close])),
            returnType: returnType(in: body, after: close, marker: "->"),
            isAsync: body.contains("async"), canThrow: body.contains("throws") || body.contains("rethrows"))
    }
    private static func swiftParams(_ text: String) -> [DocGenLabParam] {
        var result: [DocGenLabParam] = []
        for part in splitTopLevel(text) where !part.isEmpty {
            guard let colon = part.firstIndex(of: ":") else {
                result.append(DocGenLabParam(name: part, type: "Any")); continue
            }
            let left = String(part[..<colon]).trimmingCharacters(in: .whitespaces)
            var right = String(part[part.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if let eq = right.firstIndex(of: "=") { right = String(right[..<eq]).trimmingCharacters(in: .whitespaces) }
            let name = left.split(separator: " ").last.map(String.init) ?? left
            result.append(DocGenLabParam(name: name, type: right.isEmpty ? "Any" : right))
        }
        return result
    }
    private static func parsePython(_ code: String) -> DocGenLabSignature {
        guard let line = findLine(code, keywords: ["def ", "async def "]) else { return DocGenLabSignature(functionName: "function") }
        var body = line
        if body.hasPrefix("async def ") { body = String(body.dropFirst(10)) }
        else if body.hasPrefix("def ") { body = String(body.dropFirst(4)) }
        let name = identifier(in: body)
        guard let open = body.firstIndex(of: "(") else { return DocGenLabSignature(functionName: name) }
        let close = matchingParen(body, start: open) ?? body.endIndex
        return DocGenLabSignature(functionName: name,
            params: pythonParams(String(body[body.index(after: open)..<close])),
            returnType: returnType(in: body, after: close, marker: "->"), isAsync: line.hasPrefix("async"))
    }
    private static func pythonParams(_ text: String) -> [DocGenLabParam] {
        var result: [DocGenLabParam] = []
        for part in splitTopLevel(text) where !part.isEmpty {
            var p = part
            while p.hasPrefix("*") { p = String(p.dropFirst()) }
            if p == "self" || p == "cls" { continue }
            var name = p; var type = "Any"
            if let colon = p.firstIndex(of: ":") {
                name = String(p[..<colon]).trimmingCharacters(in: .whitespaces)
                var tp = String(p[p.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if let eq = tp.firstIndex(of: "=") { tp = String(tp[..<eq]).trimmingCharacters(in: .whitespaces) }
                type = tp.isEmpty ? "Any" : tp
            } else if let eq = p.firstIndex(of: "=") { name = String(p[..<eq]).trimmingCharacters(in: .whitespaces) }
            result.append(DocGenLabParam(name: name, type: type))
        }
        return result
    }
    private static func parseJavaScript(_ code: String) -> DocGenLabSignature {
        guard let line = findLine(code, keywords: ["function ", "const ", "let ", "var "]) else { return DocGenLabSignature(functionName: "function") }
        guard let open = line.firstIndex(of: "(") else { return DocGenLabSignature(functionName: "function") }
        var left = String(line[..<open]).trimmingCharacters(in: .whitespaces)
        for prefix in ["function ", "const ", "let ", "var "] where left.hasPrefix(prefix) {
            left = String(left.dropFirst(prefix.count))
        }
        if let eq = left.firstIndex(of: "=") { left = String(left[..<eq]).trimmingCharacters(in: .whitespaces) }
        let name = left.split(separator: " ").last.map(String.init) ?? left
        let close = matchingParen(line, start: open) ?? line.endIndex
        return DocGenLabSignature(functionName: name.isEmpty ? "function" : name,
            params: jsParams(String(line[line.index(after: open)..<close])))
    }
    private static func jsParams(_ text: String) -> [DocGenLabParam] {
        var result: [DocGenLabParam] = []
        for part in splitTopLevel(text) where !part.isEmpty {
            var name = part
            if let eq = part.firstIndex(of: "=") { name = String(part[..<eq]).trimmingCharacters(in: .whitespaces) }
            result.append(DocGenLabParam(name: name, type: "any"))
        }
        return result
    }
    private static func findLine(_ code: String, keywords: [String]) -> String? {
        for raw in code.components(separatedBy: .newlines) {
            let t = raw.trimmingCharacters(in: .whitespaces)
            for kw in keywords where t.hasPrefix(kw) { return t }
        }
        return nil
    }
    private static func identifier(in text: String) -> String {
        var out = ""
        for ch in text { if ch == "(" || ch == "<" || ch == ":" || ch == " " || ch == "{" { break }; out.append(ch) }
        return out.isEmpty ? "function" : out
    }
    private static func matchingParen(_ text: String, start: String.Index) -> String.Index? {
        var depth = 0; var i = start
        while i < text.endIndex {
            if text[i] == "(" { depth += 1 } else if text[i] == ")" { depth -= 1; if depth == 0 { return i } }
            i = text.index(after: i)
        }
        return nil
    }
    private static func returnType(in text: String, after index: String.Index, marker: String) -> String? {
        guard let range = text.range(of: marker, range: index..<text.endIndex) else { return nil }
        var tail = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        for cut in ["{", " //", "#"] { if let p = tail.range(of: cut) { tail = String(tail[..<p.lowerBound]).trimmingCharacters(in: .whitespaces) } }
        return tail.isEmpty ? nil : tail
    }
    private static func splitTopLevel(_ text: String) -> [String] {
        var parts: [String] = []; var depth = 0; var current = ""
        for ch in text {
            if ch == "(" || ch == "[" || ch == "<" { depth += 1 }
            if ch == ")" || ch == "]" || ch == ">" { depth = max(0, depth - 1) }
            if ch == "," && depth == 0 { parts.append(current.trimmingCharacters(in: .whitespaces)); current = "" } else { current.append(ch) }
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { parts.append(tail) }
        return parts
    }
    static func skeleton(_ sig: DocGenLabSignature, style: DocGenLabDocStyle) -> String {
        switch style {
        case .swiftDocC:
            var lines = ["/// <#函数摘要#>", "///"]
            if !sig.params.isEmpty {
                lines.append("/// - Parameters:")
                for p in sig.params { lines.append("///   - \(p.name): <#\(p.type) 参数说明#>") }
            }
            if sig.returnType != nil { lines.append("/// - Returns: <#返回值说明#>") }
            if sig.canThrow { lines.append("/// - Throws: <#可能抛出的错误#>") }
            return lines.joined(separator: "\n")
        case .jsdoc:
            var lines = ["/**", " * <#函数摘要#>"]
            for p in sig.params { lines.append(" * @param {\(p.type)} \(p.name) - <#参数说明#>") }
            lines.append(" * @returns {\(sig.returnType ?? "void")} <#返回值说明#>"); lines.append(" */")
            return lines.joined(separator: "\n")
        case .pythonDocstring:
            var lines = ["\"\"\"", "<#函数摘要#>", ""]
            if !sig.params.isEmpty {
                lines.append("Args:")
                for p in sig.params { lines.append("    \(p.name) (\(p.type)): <#参数说明#>") }
                lines.append("")
            }
            lines.append("Returns:"); lines.append("    \(sig.returnType ?? "None"): <#返回值说明#>"); lines.append("\"\"\"")
            return lines.joined(separator: "\n")
        }
    }
}

// MARK: - 核心控制器
final class DocGenLabCore: ObservableObject {
    @Published var sourceCode: String = DocGenLabParser.sampleCode
    @Published var language: DocGenLabLanguage = .swift
    @Published var style: DocGenLabDocStyle = .swiftDocC
    @Published var signature: DocGenLabSignature = DocGenLabParser.parseSignature(DocGenLabParser.sampleCode, language: .swift)
    @Published var generatedDoc: String = DocGenLabParser.skeleton(
        DocGenLabParser.parseSignature(DocGenLabParser.sampleCode, language: .swift), style: .swiftDocC)
    @Published var aiDoc: String = ""
    @Published var aiStatus: DocGenLabAIStatus = .idle
    @Published var isGenerating: Bool = false
    @Published var history: [DocGenLabHistoryItem] = []
    @Published var notice: String = ""
    private let historyKey = "DocGenLab.history.v1"
    private let maxHistory = 30

    var displayedDoc: String { aiDoc.isEmpty ? generatedDoc : aiDoc }
    init() { loadHistory() }

    func regenerate() {
        let parsed = DocGenLabParser.parseSignature(sourceCode, language: language)
        signature = parsed; generatedDoc = DocGenLabParser.skeleton(parsed, style: style)
        aiDoc = ""; aiStatus = .idle
    }
    func generateLocal() { regenerate(); addHistory(isAI: false); notice = "已生成本地文档骨架" }
    func applySuggestedStyle() { style = language.suggestedStyle; regenerate() }
    func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let decoded = try? JSONDecoder().decode([DocGenLabHistoryItem].self, from: data) else { return }
        history = Array(decoded.prefix(maxHistory))
    }
    private func persistHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        UserDefaults.standard.set(data, forKey: historyKey)
    }
    private func addHistory(isAI: Bool) {
        let item = DocGenLabHistoryItem(functionName: signature.functionName, language: language, style: style,
            code: String(sourceCode.prefix(400)), doc: displayedDoc, isAI: isAI)
        var local = history
        local.insert(item, at: 0)
        if local.count > maxHistory { local = Array(local.prefix(maxHistory)) }
        history = local; persistHistory()
    }
    func removeHistoryItem(_ item: DocGenLabHistoryItem) {
        var local = history
        local.removeAll { $0.id == item.id }
        history = local; persistHistory()
    }
    func clearHistory() { history = []; persistHistory() }
    func restore(_ item: DocGenLabHistoryItem) {
        sourceCode = item.code; language = item.language; style = item.style
        generatedDoc = item.doc; signature = DocGenLabParser.parseSignature(item.code, language: item.language)
        aiDoc = ""; aiStatus = .idle; notice = "已恢复「\(item.functionName)」"
    }
    func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text; notice = "已复制到剪贴板"
        #else
        notice = "当前平台不支持剪贴板"
        #endif
    }
    func requestAIDoc() async {
        guard !sourceCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { notice = "请先粘贴函数代码"; return }
        isGenerating = true; aiStatus = .loading; aiDoc = ""
        do {
            var text = try await fetchAIDoc(code: sourceCode, signature: signature, style: style)
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw DocGenLabError.parseFailed }
            aiDoc = text; aiStatus = .success; notice = "AI 文档已生成"
        } catch {
            aiDoc = generatedDoc; aiStatus = .degraded; notice = "网络不可用，已套用本地模板"
        }
        addHistory(isAI: aiStatus == .success); isGenerating = false
    }
    private func fetchAIDoc(code: String, signature: DocGenLabSignature, style: DocGenLabDocStyle) async throws -> String {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else { throw DocGenLabError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 12
        let paramsText = signature.params.map { $0.name }.joined(separator: ", ")
        let prompt = ["请为下面的函数生成高质量的 \(style.rawValue) 风格文档注释。",
            "函数名：\(signature.functionName)，参数：\(paramsText)。",
            "只输出注释块本身，不要解释、不要 Markdown 代码围栏。", "", String(code.prefix(4000))
        ].joined(separator: "\n")
        let messages = [["role": "system", "content": "你是资深工程师，擅长编写清晰规范的代码文档注释。"],
            ["role": "user", "content": prompt]]
        let body: [String: Any] = ["model": "free-ai", "messages": messages, "temperature": 0.3]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode < 200 || http.statusCode >= 300 {
            throw DocGenLabError.badStatus(http.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]], let first = choices.first,
              let message = first["message"] as? [String: Any], let content = message["content"] as? String else {
            throw DocGenLabError.parseFailed
        }
        return content
    }
}
