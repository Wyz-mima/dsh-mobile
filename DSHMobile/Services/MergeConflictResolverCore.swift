import Foundation

// MARK: - 决策模型

/// 单个冲突块的处理决定；关联值随 Codable 合成一并持久化。
enum MCRDecision: Codable, Equatable {
    case unresolved, ours, theirs, both
    case manual(String)

    var isResolved: Bool {
        switch self { case .unresolved: return false; default: return true }
    }
    var shortLabel: String {
        switch self {
        case .unresolved: return "未解决"
        case .ours: return "Ours"
        case .theirs: return "Theirs"
        case .both: return "两者保留"
        case .manual: return "手动编辑"
        }
    }
}

// MARK: - 冲突块与文档分段

/// 一个 `<<<<<<< ... ======= ... >>>>>>> ...` 区间的解析结果。
struct MCRConflictBlock: Identifiable, Codable, Equatable {
    let id: String
    let order: Int
    var oursLabel: String
    var theirsLabel: String
    var oursLines: [String]
    var theirsLines: [String]
    var contextBefore: [String]
    var contextAfter: [String]

    var title: String { "冲突 #\(order)" }
    var contextSummary: String {
        let b = contextBefore.suffix(1).joined(separator: " ")
        let a = contextAfter.prefix(1).joined(separator: " ")
        if b.isEmpty && a.isEmpty { return "（无上下文）" }
        if b.isEmpty { return "之后: \(a)" }
        if a.isEmpty { return "之前: \(b)" }
        return "之前: \(b) 之后: \(a)"
    }
}

/// 文档按原文顺序切成普通文本段与冲突块段。
enum MCRSegment: Codable, Equatable {
    case text(String)
    case conflict(MCRConflictBlock)
}

struct MCRParsedDocument {
    var segments: [MCRSegment] = []
    var warnings: [String] = []
    var conflicts: [MCRConflictBlock] {
        segments.compactMap {
            switch $0 { case .conflict(let b): return b; case .text(_): return nil }
        }
    }
}

// MARK: - 逐行状态机解析器

private enum MCRParseState { case outside, ours, theirs }

enum MCRParser {
    static func parse(_ text: String) -> MCRParsedDocument {
        var doc = MCRParsedDocument()
        let lines: [String] = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).replacingOccurrences(of: "\r", with: "") }
        var state: MCRParseState = .outside
        var current: MCRConflictBlock? = nil
        var conflictIndex = 0
        var pendingText: [String] = []

        func flushText() {
            for line in pendingText { doc.segments.append(.text(line)) }
            pendingText.removeAll()
        }
        func closeBlock() {
            if let block = current {
                doc.segments.append(.conflict(block))
                current = nil
            }
        }

        for (offset, line) in lines.enumerated() {
            let n = offset + 1
            switch state {
            case .outside:
                if trimmed(line).hasPrefix("<<<<<<<") {
                    conflictIndex += 1
                    flushText()
                    current = MCRConflictBlock(
                        id: "c\(conflictIndex)", order: conflictIndex,
                        oursLabel: label(after: "<<<<<<<", in: line, fallback: "HEAD"),
                        theirsLabel: "theirs", oursLines: [], theirsLines: [],
                        contextBefore: [], contextAfter: []
                    )
                    state = .ours
                } else {
                    pendingText.append(line)
                }
            case .ours:
                if trimmed(line).hasPrefix("=======") {
                    state = .theirs
                } else if trimmed(line).hasPrefix(">>>>>>>") {
                    doc.warnings.append("第 \(n) 行：冲突块缺少 ======= 分隔符，已按结束处理")
                    closeBlock()
                    state = .outside
                } else {
                    current?.oursLines.append(line)
                }
            case .theirs:
                if trimmed(line).hasPrefix(">>>>>>>") {
                    current?.theirsLabel = label(after: ">>>>>>>", in: line, fallback: "branch")
                    closeBlock()
                    state = .outside
                } else {
                    current?.theirsLines.append(line)
                }
            }
        }

        if state != .outside {
            doc.warnings.append("文本末尾存在未闭合的冲突块，已按现有内容结束")
            closeBlock()
        }
        flushText()
        enrichContexts(&doc)
        return doc
    }

    private static func trimmed(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces)
    }

    private static func label(after marker: String, in line: String, fallback: String) -> String {
        let s = trimmed(line)
        guard s.hasPrefix(marker) else { return fallback }
        let rest = s.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? fallback : String(rest)
    }

    /// 为每个冲突块补充前后各最多两行上下文，便于列表定位。
    private static func enrichContexts(_ doc: inout MCRParsedDocument) {
        let items = doc.segments
        for i in items.indices {
            guard case .conflict(var block) = items[i] else { continue }
            var before: [String] = []
            var j = i - 1
            scanBefore: while j >= 0 && before.count < 2 {
                switch items[j] {
                case .text(let t): before.insert(t, at: 0)
                case .conflict(_): break scanBefore
                }
                j -= 1
            }
            var after: [String] = []
            var k = i + 1
            scanAfter: while k < items.count && after.count < 2 {
                switch items[k] {
                case .text(let t): after.append(t)
                case .conflict(_): break scanAfter
                }
                k += 1
            }
            block.contextBefore = before
            block.contextAfter = after
            doc.segments[i] = .conflict(block)
        }
    }
}

// MARK: - 合并生成

enum MCRMerge {
    /// 按决策拼回完整文本；未解决的块保留冲突标记，便于预览定位。
    static func mergedText(document: MCRParsedDocument, decisions: [String: MCRDecision]) -> String {
        var out: [String] = []
        for segment in document.segments {
            switch segment {
            case .text(let line): out.append(line)
            case .conflict(let block):
                out.append(contentsOf: resolvedLines(for: block, decision: decisions[block.id] ?? .unresolved))
            }
        }
        return out.joined(separator: "\n")
    }

    /// 单个冲突块在给定决策下的结果行。
    static func resolvedLines(for block: MCRConflictBlock, decision: MCRDecision) -> [String] {
        switch decision {
        case .ours: return block.oursLines
        case .theirs: return block.theirsLines
        case .both: return block.oursLines + block.theirsLines
        case .manual(let text): return lines(of: text)
        case .unresolved:
            var out: [String] = ["<<<<<<< \(block.oursLabel)"]
            out.append(contentsOf: block.oursLines)
            out.append("=======")
            out.append(contentsOf: block.theirsLines)
            out.append(">>>>>>> \(block.theirsLabel)")
            return out
        }
    }

    static func previewLines(for block: MCRConflictBlock, decision: MCRDecision) -> [String] {
        resolvedLines(for: block, decision: decision)
    }
    static func lines(of text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }
}

// MARK: - 会话与示例

struct MCRSession: Codable {
    var inputText: String
    var decisions: [String: MCRDecision]
    var savedAt: Date
}

enum MCRDemo {
    static let text = """
    // NetworkClient.swift — 示例合并冲突
    import Foundation
    struct NetworkClient {
        let baseURL: String
    <<<<<<< HEAD
        let timeout: TimeInterval = 30
    =======
        let timeout: TimeInterval = 60
        let retry = 3
    >>>>>>> feature/new-api
        func fetch() async throws -> Data { return Data() }
    }
    let apiVersion = 1
    <<<<<<< HEAD
    let environment = "production"
    =======
    let environment = "staging"
    >>>>>>> release/test
    """
}

// MARK: - Store

@MainActor
final class MCRStore: ObservableObject {
    @Published var inputText: String = ""
    @Published var parsed: MCRParsedDocument = MCRParsedDocument()
    @Published var decisions: [String: MCRDecision] = [:]
    @Published var selectedID: String? = nil
    @Published var lastMessage: String = ""

    private let defaults = UserDefaults.standard
    private let sessionKey = "MergeConflictResolver.session.v1"

    var conflicts: [MCRConflictBlock] { parsed.conflicts }
    var totalCount: Int { conflicts.count }
    var resolvedCount: Int { conflicts.filter { decision(for: $0).isResolved }.count }
    var unresolvedCount: Int { totalCount - resolvedCount }
    var allResolved: Bool { totalCount > 0 && resolvedCount == totalCount }
    var progress: Double { totalCount > 0 ? Double(resolvedCount) / Double(totalCount) : 0 }
    var mergedText: String { MCRMerge.mergedText(document: parsed, decisions: decisions) }
    var mergedData: Data { Data(mergedText.utf8) }
    var selectedConflict: MCRConflictBlock? {
        guard let id = selectedID else { return nil }
        return conflicts.first { $0.id == id }
    }

    func decision(for block: MCRConflictBlock) -> MCRDecision { decision(forID: block.id) }
    func decision(forID id: String) -> MCRDecision { decisions[id] ?? .unresolved }

    /// 文本被编辑时重新解析并清空旧决策，避免决策错位。
    func setInputText(_ text: String) {
        guard text != inputText else { return }
        inputText = text
        parsed = MCRParser.parse(text)
        decisions.removeAll()
        selectedID = parsed.conflicts.first?.id
        lastMessage = ""
    }

    func setDecision(_ decision: MCRDecision, for id: String) {
        decisions[id] = decision
        lastMessage = ""
    }

    func loadDemo() {
        apply(text: MCRDemo.text, decisions: [:])
        lastMessage = "已载入示例文本"
    }

    func restoreOnLaunch() {
        if defaults.data(forKey: sessionKey) != nil {
            loadSession()
        } else if inputText.isEmpty {
            loadDemo()
        }
    }

    func saveSession() {
        let session = MCRSession(inputText: inputText, decisions: decisions, savedAt: Date())
        do {
            defaults.set(try JSONEncoder().encode(session), forKey: sessionKey)
            lastMessage = "会话已保存"
        } catch {
            lastMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    func loadSession() {
        guard let data = defaults.data(forKey: sessionKey) else {
            lastMessage = "没有已保存的会话"
            return
        }
        do {
            let session = try JSONDecoder().decode(MCRSession.self, from: data)
            apply(text: session.inputText, decisions: session.decisions)
            lastMessage = "已恢复上次会话"
        } catch {
            lastMessage = "恢复失败：\(error.localizedDescription)"
        }
    }

    /// 新建 / 清空：清除持久化并重置全部状态。
    func clearSession() {
        defaults.removeObject(forKey: sessionKey)
        inputText = ""
        parsed = MCRParsedDocument()
        decisions.removeAll()
        selectedID = nil
        lastMessage = "已新建空白会话"
    }

    private func apply(text: String, decisions newDecisions: [String: MCRDecision]) {
        inputText = text
        parsed = MCRParser.parse(text)
        decisions = newDecisions
        selectedID = parsed.conflicts.first?.id
    }
}
