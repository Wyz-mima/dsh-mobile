import Foundation
import SwiftUI
import UIKit

// 轻量原生代码高亮：NSMutableAttributedString + 正则，不依赖第三方库
// 用 NSRange 天然匹配 UTF-16 位置，避开 AttributedString 下标的类型坑
enum SyntaxHighlighter {
    struct Theme {
        var keyword: UIColor = .systemPurple
        var string: UIColor = .systemOrange
        var comment: UIColor = .systemGreen
        var number: UIColor = .systemCyan
        var type: UIColor = .systemBlue
        var base: UIColor = .label
    }

    static let keywords: Set<String> = [
        "func","let","var","if","else","for","in","while","return","class","struct","enum",
        "import","switch","case","default","break","continue","guard","do","try","catch","throw",
        "public","private","internal","static","override","init","deinit","self","nil","true","false",
        "def","from","as","pass","lambda","None","True","False","async","await","new",
        "const","function","interface","export","void","this","super","extends","yield",
        "SELECT","FROM","WHERE","INSERT","UPDATE","DELETE","CREATE","TABLE","NULL"
    ]

    // 把一段代码文本转成带颜色的 AttributedString
    static func highlight(_ code: String, language: String = "", theme: Theme = Theme()) -> AttributedString {
        let mas = NSMutableAttributedString(string: code)
        let full = NSRange(location: 0, length: (code as NSString).length)
        mas.addAttribute(.foregroundColor, value: theme.base, range: full)

        let ns = code as NSString

        // 先标记注释和字符串（优先级高，避免内部关键字被染色）
        var protected: [NSRange] = []
        let patterns: [(String, UIColor)] = [
            ("//[^\\n]*|#[^\\n]*|--[^\\n]*|/\\*[\\s\\S]*?\\*/", theme.comment),
            ("\"([^\"\\\\]|\\\\.)*\"|'([^'\\\\]|\\\\.)*'|`[^`]*`", theme.string)
        ]
        for (pat, color) in patterns {
            guard let re = try? NSRegularExpression(pattern: pat, options: []) else { continue }
            for match in re.matches(in: code, range: full) {
                if match.range.length > 0 {
                    mas.addAttribute(.foregroundColor, value: color, range: match.range)
                    protected.append(match.range)
                }
            }
        }

        func isProtected(_ r: NSRange) -> Bool {
            protected.contains { NSIntersectionRange($0, r).length > 0 }
        }

        // 关键字 & 数字 & 类型
        if let wordRe = try? NSRegularExpression(pattern: "\\b[A-Za-z_][A-Za-z0-9_]*\\b", options: []) {
            for match in wordRe.matches(in: code, range: full) {
                let r = match.range
                guard !isProtected(r) else { continue }
                let w = ns.substring(with: r)
                var color: UIColor? = nil
                if keywords.contains(w) { color = theme.keyword }
                else if matchesNumber(w) { color = theme.number }
                else if w.first?.isUppercase == true { color = theme.type }
                if let c = color { mas.addAttribute(.foregroundColor, value: c, range: r) }
            }
        }
        return AttributedString(mas)
    }

    private static func matchesNumber(_ s: String) -> Bool {
        if s.isEmpty { return false }
        if s.hasPrefix("0x") {
            let hex = Set("0123456789abcdefABCDEF_")
            let tail = String(s.dropFirst(2))
            return !tail.isEmpty && tail.allSatisfy { hex.contains($0) }
        }
        var hasDigit = false
        for ch in s {
            if ch.isNumber { hasDigit = true }
            else if ch != "." && ch != "_" { return false }
        }
        return hasDigit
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
