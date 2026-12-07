import Foundation
import SwiftUI
import UIKit

// MARK: - 轻量 Markdown 富文本：标题 / 列表 / 引用 / 分割线 / 表格 / 代码块 / 行内样式
// 自研解析器，仅用 Foundation + SwiftUI + UIKit，不引入任何第三方 SPM。
// 建议放置：DSHMobile/Services/MarkdownRichText.swift

enum MarkdownBlock {
    case heading(level: Int, text: String)
    case paragraph(String)
    case bullet(text: String, depth: Int)
    case numbered(text: String, number: Int, depth: Int)
    case quote(String)
    case divider
    case code(lang: String, code: String)
    case table(headers: [String], rows: [[String]])
}

enum MarkdownParser {

    static func parse(_ markdown: String) -> [MarkdownBlock] {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty { i += 1; continue }

            // 代码块
            if trimmed.hasPrefix("```") {
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 }   // 吃掉收尾围栏
                blocks.append(.code(lang: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            if trimmed == "---" || trimmed == "***" {
                blocks.append(.divider)
                i += 1
                continue
            }

            if let h = headingLevel(trimmed) {
                blocks.append(.heading(level: h.level, text: h.text))
                i += 1
                continue
            }

            if trimmed.hasPrefix("> ") {
                blocks.append(.quote(String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            // 表格分隔行 |---|:---:| —— 修正上一个 table 块
            if isTableSeparator(trimmed),
               let last = blocks.last,
               case .table(let headers, _) = last {
                var rows: [[String]] = []
                i += 1
                while i < lines.count,
                      lines[i].contains("|"),
                      !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(splitRow(lines[i]))
                    i += 1
                }
                blocks[blocks.count - 1] = .table(headers: headers, rows: rows)
                continue
            }

            if trimmed.hasPrefix("|") && trimmed.hasSuffix("|") {
                blocks.append(.table(headers: splitRow(trimmed), rows: []))
                i += 1
                continue
            }

            if let (text, depth) = bullet(trimmed) {
                blocks.append(.bullet(text: text, depth: depth))
                i += 1
                continue
            }

            if let (text, number, depth) = numbered(trimmed) {
                blocks.append(.numbered(text: text, number: number, depth: depth))
                i += 1
                continue
            }

            blocks.append(.paragraph(trimmed))
            i += 1
        }
        return blocks
    }

    /// 行内 **粗体** / *斜体* / `代码`，标记符号以透明色隐藏
    static func inlineAttributed(_ text: String) -> AttributedString {
        let mas = NSMutableAttributedString(string: text)
        let full = NSRange(location: 0, length: (text as NSString).length)
        mas.addAttribute(.font, value: UIFont.systemFont(ofSize: 15), range: full)
        mas.addAttribute(.foregroundColor, value: UIColor.label, range: full)

        guard let re = try? NSRegularExpression(
            pattern: "\\*\\*([^*]+)\\*\\*|`([^`]+)`|\\*([^*]+)\\*", options: []
        ) else { return AttributedString(mas) }

        for m in re.matches(in: text, range: full) {
            let bold = m.range(at: 1)
            let code = m.range(at: 2)
            let italic = m.range(at: 3)
            if bold.length > 0 {
                mas.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 15), range: bold)
                paintClear(NSRange(location: m.range.location, length: 2), in: mas)
                paintClear(NSRange(location: NSMaxRange(bold), length: 2), in: mas)
            } else if code.length > 0 {
                let mono = UIFont(name: "Menlo", size: 14)
                    ?? UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
                mas.addAttribute(.font, value: mono, range: code)
                mas.addAttribute(.foregroundColor, value: UIColor.systemOrange, range: code)
                paintClear(NSRange(location: m.range.location, length: 1), in: mas)
                paintClear(NSRange(location: NSMaxRange(code), length: 1), in: mas)
            } else if italic.length > 0 {
                mas.addAttribute(.font, value: UIFont.italicSystemFont(ofSize: 15), range: italic)
                paintClear(NSRange(location: m.range.location, length: 1), in: mas)
                paintClear(NSRange(location: NSMaxRange(italic), length: 1), in: mas)
            }
        }
        return AttributedString(mas)
    }

    // MARK: - 私有辅助

    private static func paintClear(_ r: NSRange, in mas: NSMutableAttributedString) {
        guard r.location != NSNotFound, r.length > 0,
              NSMaxRange(r) <= (mas.string as NSString).length else { return }
        mas.addAttribute(.foregroundColor, value: UIColor.clear, range: r)
    }

    private static func headingLevel(_ s: String) -> (level: Int, text: String)? {
        let hashes = s.prefix(while: { $0 == "#" }).count
        guard hashes > 0, hashes <= 6, s.count > hashes,
              s[s.index(s.startIndex, offsetBy: hashes)] == " " else { return nil }
        let text = String(s.dropFirst(hashes)).trimmingCharacters(in: .whitespaces)
        return (hashes, text)
    }

    private static func bullet(_ s: String) -> (String, Int)? {
        var idx = s.startIndex
        var spaces = 0
        while idx < s.endIndex, s[idx] == " " {
            spaces += 1
            idx = s.index(after: idx)
        }
        guard idx < s.endIndex else { return nil }
        let rest = s[idx...]
        guard rest.hasPrefix("- ") || rest.hasPrefix("* ") || rest.hasPrefix("+ ") else { return nil }
        return (String(rest.dropFirst(2)), spaces / 2)
    }

    private static func numbered(_ s: String) -> (String, Int, Int)? {
        var idx = s.startIndex
        var spaces = 0
        while idx < s.endIndex, s[idx] == " " {
            spaces += 1
            idx = s.index(after: idx)
        }
        var digits = ""
        var j = idx
        while j < s.endIndex, s[j].isNumber {
            digits.append(s[j])
            j = s.index(after: j)
        }
        guard !digits.isEmpty, j < s.endIndex else { return nil }
        guard s[j] == "." || s[j] == ")" else { return nil }
        let afterMark = s.index(after: j)
        guard afterMark < s.endIndex, s[afterMark] == " " else { return nil }
        let contentStart = s.index(after: afterMark)
        return (String(s[contentStart...]), Int(digits) ?? 1, spaces / 2)
    }

    private static func isTableSeparator(_ s: String) -> Bool {
        let compact = s.filter { $0 != " " && $0 != "|" && $0 != ":" }
        return !compact.isEmpty && compact.allSatisfy { $0 == "-" }
    }

    private static func splitRow(_ s: String) -> [String] {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

@MainActor
struct MarkdownRichView: View {
    let markdown: String
    var fontSize: Double = 15
    @State private var showRaw = false

    private var blocks: [MarkdownBlock] { MarkdownParser.parse(markdown) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showRaw {
                Text(markdown)
                    .font(.system(size: CGFloat(fontSize)))
                    .textSelection(.enabled)
            } else {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    blockView(block)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                showRaw.toggle()
            } label: {
                Image(systemName: showRaw ? "doc.plaintext" : "eye")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(4)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(MarkdownParser.inlineAttributed(text))
                .font(.system(size: CGFloat(fontSize * (level == 1 ? 1.5 : level == 2 ? 1.3 : 1.15)),
                              weight: .bold))
                .textSelection(.enabled)

        case .paragraph(let text):
            Text(MarkdownParser.inlineAttributed(text))
                .font(.system(size: CGFloat(fontSize)))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

        case .bullet(let text, let depth):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "circle.fill").font(.system(size: 5))
                Text(MarkdownParser.inlineAttributed(text))
                    .font(.system(size: CGFloat(fontSize)))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .numbered(let text, let number, let depth):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(number).").font(.system(size: CGFloat(fontSize), weight: .semibold))
                Text(MarkdownParser.inlineAttributed(text))
                    .font(.system(size: CGFloat(fontSize)))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 14)

        case .quote(let text):
            HStack(spacing: 8) {
                Rectangle().fill(.blue).frame(width: 3)
                Text(MarkdownParser.inlineAttributed(text))
                    .font(.system(size: CGFloat(fontSize)))
                    .foregroundStyle(.secondary)
            }

        case .divider:
            Divider()

        case .code(let lang, let code):
            VStack(alignment: .leading, spacing: 4) {
                Text(lang.isEmpty ? "代码" : lang)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    Text(SyntaxHighlighter.highlight(code, language: lang))
                        .font(.system(size: CGFloat(fontSize * 0.85), design: .monospaced))
                        .textSelection(.enabled)
                }
                .padding(8)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
            }

        case .table(let headers, let rows):
            tableView(headers: headers, rows: rows)
        }
    }

    @ViewBuilder
    private func tableView(headers: [String], rows: [[String]]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(headers.enumerated()), id: \.offset) { _, h in
                    Text(MarkdownParser.inlineAttributed(h))
                        .font(.system(size: CGFloat(fontSize * 0.9), weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
            }
            .background(.ultraThinMaterial)

            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Divider()
                HStack(spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        Text(MarkdownParser.inlineAttributed(cell))
                            .font(.system(size: CGFloat(fontSize * 0.9)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                    }
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.2)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
