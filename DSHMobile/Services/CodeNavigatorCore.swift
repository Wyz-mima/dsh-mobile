import Foundation

// MARK: - 符号类型（统一 CodeNav 前缀，避免与工程内既有类型重名）

enum CodeNavSymbolKind: String, CaseIterable, Identifiable, Hashable {
    case classDecl = "class"
    case structDecl = "struct"
    case enumDecl = "enum"
    case protocolDecl = "protocol"
    case extensionDecl = "extension"
    case funcDecl = "func"
    case varDecl = "var"
    case letDecl = "let"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classDecl: return "类"
        case .structDecl: return "结构体"
        case .enumDecl: return "枚举"
        case .protocolDecl: return "协议"
        case .extensionDecl: return "扩展"
        case .funcDecl: return "函数"
        case .varDecl: return "变量"
        case .letDecl: return "常量"
        }
    }
}

// MARK: - 符号节点

struct CodeNavSymbol: Identifiable, Hashable {
    let id: UUID
    let name: String
    let kind: CodeNavSymbolKind
    let line: Int          // 1 起算
    let indent: Int        // 前导空白数，tab 计 1
    let children: [CodeNavSymbol]

    init(name: String, kind: CodeNavSymbolKind, line: Int, indent: Int, children: [CodeNavSymbol] = []) {
        self.id = UUID()
        self.name = name
        self.kind = kind
        self.line = line
        self.indent = indent
        self.children = children
    }

    /// 按名称或类型过滤；子节点命中时保留祖先节点，树结构不丢失。
    func filtered(by query: String) -> CodeNavSymbol? {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return self }
        let keptChildren = children.compactMap { $0.filtered(by: key) }
        let hit = name.localizedCaseInsensitiveContains(key)
            || kind.rawValue.localizedCaseInsensitiveContains(key)
            || kind.displayName.contains(key)
        guard hit || !keptChildren.isEmpty else { return nil }
        return CodeNavSymbol(name: name, kind: kind, line: line, indent: indent, children: keptChildren)
    }
}

// MARK: - 分析结果

struct CodeNavAnalysis {
    let symbols: [CodeNavSymbol]
    let totalLines: Int
    let codeLines: Int
    let commentLines: Int
    let blankLines: Int
    let complexity: Int
    let references: [String: Int]   // 标识符出现次数（简单文本匹配）

    static let empty = CodeNavAnalysis(
        symbols: [], totalLines: 0, codeLines: 0, commentLines: 0,
        blankLines: 0, complexity: 1, references: [:])
}

// MARK: - 可变构建节点（仅解析阶段使用，对外输出值类型）

private final class CodeNavBuilderNode {
    let name: String
    let kind: CodeNavSymbolKind
    let line: Int
    let indent: Int
    var children: [CodeNavBuilderNode] = []

    init(name: String, kind: CodeNavSymbolKind, line: Int, indent: Int) {
        self.name = name
        self.kind = kind
        self.line = line
        self.indent = indent
    }

    func freeze() -> CodeNavSymbol {
        CodeNavSymbol(name: name, kind: kind, line: line, indent: indent,
                      children: children.map { $0.freeze() })
    }
}

// MARK: - 正则启发式分析器

enum CodeNavAnalyzer {

    // 组 1 = 关键字，组 2 = 名称；修饰符部分全部为 non-capturing，编号稳定。
    private static let declarationRegex: NSRegularExpression? = {
        let pattern = "^(?:(?:public|private|internal|fileprivate|open|final|static|class|mutating|nonisolated|override|required|convenience|lazy|weak|indirect|async|inout|let|var|@[A-Za-z_][A-Za-z0-9_]*)(?:\\([^)]*\\))?\\s+)*(class|struct|enum|protocol|extension|func|var|let)\\s+([A-Za-z_][A-Za-z0-9_]*)"
        return try? NSRegularExpression(pattern: pattern, options: [])
    }()

    private static let branchRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "\\b(if|guard|switch|for|while|repeat|catch)\\b|&&|\\|\\|", options: [])

    private static let identifierRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[A-Za-z_][A-Za-z0-9_]*", options: [])

    static func analyze(_ source: String) -> CodeNavAnalysis {
        let lines = source.components(separatedBy: "\n").map {
            $0.replacingOccurrences(of: "\r", with: "")
        }
        var roots: [CodeNavBuilderNode] = []
        var stack: [CodeNavBuilderNode] = []
        var blank = 0
        var comment = 0
        var branches = 0

        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { blank += 1; continue }
            // 启发式：跳过行注释与块注释的常见行形态。
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("/*")
                || trimmed.hasPrefix("*") || trimmed.hasPrefix("*/") {
                comment += 1
                continue
            }
            if let branchRegex {
                branches += matchCount(of: branchRegex, in: line)
            }
            guard let regex = declarationRegex,
                  let match = regex.firstMatch(in: trimmed, range: nsRange(of: trimmed)),
                  match.numberOfRanges >= 3,
                  let keywordRange = Range(match.range(at: 1), in: trimmed),
                  let nameRange = Range(match.range(at: 2), in: trimmed),
                  let kind = CodeNavSymbolKind(rawValue: String(trimmed[keywordRange])) else { continue }

            let name = String(trimmed[nameRange])
            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count

            // 缩进回退：高于或等于当前缩进的层级出栈，据此生成父子关系。
            while let last = stack.last, last.indent >= indent { stack.removeLast() }
            let node = CodeNavBuilderNode(name: name, kind: kind, line: index + 1, indent: indent)
            if let parent = stack.last {
                parent.children.append(node)
            } else {
                roots.append(node)
            }
            stack.append(node)
        }

        var references: [String: Int] = [:]
        if let identifierRegex {
            identifierRegex.enumerateMatches(in: source, range: nsRange(of: source)) { match, _, _ in
                guard let match, let range = Range(match.range(at: 0), in: source) else { return }
                references[String(source[range]), default: 0] += 1
            }
        }

        return CodeNavAnalysis(
            symbols: roots.map { $0.freeze() },
            totalLines: lines.count,
            codeLines: max(0, lines.count - blank - comment),
            commentLines: comment,
            blankLines: blank,
            complexity: 1 + branches,
            references: references)
    }

    private static func nsRange(of text: String) -> NSRange {
        NSRange(location: 0, length: (text as NSString).length)
    }

    private static func matchCount(of regex: NSRegularExpression, in text: String) -> Int {
        regex.numberOfMatches(in: text, range: nsRange(of: text))
    }
}

// MARK: - 内置示例（纯字符串字面量，不使用原始字符串，避免分隔符不平衡）

enum CodeNavSample {
    static let text = """
    import SwiftUI

    /// 用户资料模型
    struct Profile {
        let id: Int
        var nickname: String

        func summary() -> String {
            if nickname.isEmpty {
                return "未命名"
            }
            return nickname
        }
    }

    protocol Displayable {
        var title: String { get }
    }

    extension Profile: Displayable {
        var title: String { return nickname }
    }

    final class ProfileStore {
        private var items: [Profile] = []

        func add(_ item: Profile) {
            items.append(item)
        }

        func count() -> Int {
            return items.count
        }
    }

    enum LoadState {
        case idle, loading, ready, failed
    }

    func makeDemoProfile() -> Profile {
        let profile = Profile(id: 1, nickname: "示例")
        return profile
    }
    """
}
