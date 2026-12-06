import Foundation
import SwiftUI

// 轻量原生代码高亮：AttributedString + 正则，不依赖第三方库
// 支持常见语言关键字、字符串、注释、数字，流式输出时由调用方跳过
enum SyntaxHighlighter {
    struct Theme {
        var keyword: Color = .purple
        var string: Color = .orange
        var comment: Color = .green.opacity(0.8)
        var number: Color = .cyan
        var type: Color = .blue
    }

    static let keywords: Set<String> = [
        "func","let","var","if","else","for","in","while","return","class","struct","enum",
        "import","switch","case","default","break","continue","guard","do","try","catch","throw",
        "public","private","internal","static","override","init","deinit","self","nil","true","false",
        "def","from","import","as","pass","lambda","None","True","False","async","await","new",
        "const","function","=>","interface","type","export","void","this","super","extends","yield",
        "SELECT","FROM","WHERE","INSERT","UPDATE","DELETE","CREATE","TABLE","NULL"
    ]

    // 把一段代码文本转成带颜色的 AttributedString
    static func highlight(_ code: String, language: String = "", theme: Theme = Theme()) -> AttributedString {
        var result = AttributedString(code)
        result.foregroundColor = .primary

        let ns = code as NSString
        let ranges: [(NSRange, Color)] = []

        // 先标记注释和字符串（优先级高，避免内部关键字被染色）
        var protected = [NSRange]()
        let patterns: [(String, Color)] = [
            ("//[^\\n]*|#[^\\n]*|--[^\\n]*|/\\*[\\s\\S]*?\\*/", theme.comment),
            ("\"([^\"\\\\]|\\\\.)*\"|'([^'\\\\]|\\\\.)*'|`[^`]*`", theme.string)
        ]
        for (pat, color) in patterns {
            guard let re = try? NSRegularExpression(pattern: pat, options: []) else { continue }
            for match in re.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
                let r = match.range
                if r.length > 0 {
                    result[rangeIn(result, r)]?.foregroundColor = color
                    protected.append(r)
                }
            }
        }

        func isProtected(_ r: NSRange) -> Bool {
            protected.contains { p in
                NSIntersectionRange(p, r).length > 0
            }
        }

        // 关键字 & 数字 & 类型
        if let wordRe = try? NSRegularExpression(pattern: "\\b[A-Za-z_][A-Za-z0-9_]*\\b", options: []) {
            for match in wordRe.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
                let r = match.range
                guard !isProtected(r) else { continue }
                let w = ns.substring(with: r)
                if keywords.contains(w) {
                    result[rangeIn(result, r)]?.foregroundColor = theme.keyword
                } else if matchesNumber(w) {
                    result[rangeIn(result, r)]?.foregroundColor = theme.number
                } else if w.first?.isUppercase == true {
                    result[rangeIn(result, r)]?.foregroundColor = theme.type
                }
            }
        }
        return result
    }

    private static func matchesNumber(_ s: String) -> Bool {
        if s.isEmpty { return false }
        // 十六进制 / 普通数字
        if s.hasPrefix("0x") { return s.dropFirst(2).allSatisfy { $0.isHexDigit } }
        return s.allSatisfy { $0.isNumber || $0 == "." || $0 == "_" } && s.contains(where: { $0.isNumber })
    }

    // NSString NSRange -> AttributedString.Range<String>
    private static func rangeIn(_ attr: AttributedString, _ nsRange: NSRange) -> Range<AttributedString.Index>? {
        guard let start = attr.index(attr.startIndex, offsetBy: nsRange.location, limitedBy: attr.endIndex),
              let end = attr.index(start, offsetBy: nsRange.length, limitedBy: attr.endIndex) else { return nil }
        return start..<end
    }

    // 从一段 Markdown 文本里拆出代码块：返回 (语言, 代码) 列表
    static func codeBlocks(in markdown: String) -> [(lang: String, code: String)] {
        var out: [(String, String)] = []
        let ns = markdown as NSString
        guard let re = try? NSRegularExpression(pattern: "```([\\w+-]*)\\n([\\s\\S]*?)```", options: []) else { return out }
        for m in re.matches(in: markdown, range: NSRange(location: 0, length: ns.length)) {
            let lang = ns.substring(with: m.range(at: 1))
            let code = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !code.isEmpty { out.append((lang, code)) }
        }
        return out
    }
}
