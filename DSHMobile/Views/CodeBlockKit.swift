import Foundation
import SwiftUI

// MARK: - 代码块增强（行号 / 复制 / 折叠 / 语言切换 / 下载 / 动作菜单）
// 直接复用现有 SyntaxHighlighter.highlight(_:language:) 与 CodeActionMenu。
// 建议放置：DSHMobile/Views/CodeBlockKit.swift

@MainActor
struct EnhancedCodeBlock: View {
    let code: String
    var language: String = ""
    var fontSize: Double = 13
    var maxCollapsedLines: Int = 12
    var onFavorite: ((String, String) -> Void)? = nil
    var onRun: ((String, String) -> Void)? = nil

    @State private var expanded = false
    @State private var currentLang: String = ""
    @State private var copied = false

    private let languages = [
        "swift", "python", "javascript", "typescript", "json", "html", "css",
        "sql", "bash", "c", "cpp", "java", "kotlin", "go", "rust", "markdown", "text"
    ]

    init(code: String,
         language: String = "",
         fontSize: Double = 13,
         maxCollapsedLines: Int = 12,
         onFavorite: ((String, String) -> Void)? = nil,
         onRun: ((String, String) -> Void)? = nil) {
        self.code = code
        self.language = language
        self.fontSize = fontSize
        self.maxCollapsedLines = maxCollapsedLines
        self.onFavorite = onFavorite
        self.onRun = onRun
        _currentLang = State(initialValue: language)
    }

    private var lines: [String] {
        code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    private var shownLines: [String] {
        (!expanded && lines.count > maxCollapsedLines) ? Array(lines.prefix(maxCollapsedLines)) : lines
    }

    private var gutterWidth: CGFloat {
        CGFloat(String(lines.count).count + 1) * CGFloat(fontSize) * 0.62
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            codeArea
            if lines.count > maxCollapsedLines {
                Button {
                    withAnimation { expanded.toggle() }
                } label: {
                    Text(expanded ? "收起代码" : "展开全部 \(lines.count) 行")
                        .font(.caption2)
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(languages, id: \.self) { lang in
                    if currentLang == lang {
                        Label(lang, systemImage: "checkmark")
                    } else {
                        Text(lang)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.down")
                    Text(currentLang.isEmpty ? "代码" : currentLang)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Text("\(lines.count) 行")
                .font(.caption2)
                .foregroundStyle(.tertiary)

            Spacer()

            Button {
                CodeFileAction.copyToPasteboard(code)
                copied = true
                Task {
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    copied = false
                }
            } label: {
                Label(copied ? "已复制" : "复制",
                      systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.caption2)
            }
            .buttonStyle(.plain)

            CodeActionMenu(code: code,
                           language: currentLang.isEmpty ? language : currentLang,
                           onFavorite: onFavorite,
                           onRun: onRun)
        }
    }

    private var codeArea: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(Array(shownLines.indices), id: \.self) { i in
                        Text("\(i + 1)")
                            .font(.system(size: CGFloat(fontSize), design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .frame(width: gutterWidth, alignment: .trailing)

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shownLines.indices), id: \.self) { i in
                        Text(SyntaxHighlighter.highlight(shownLines[i], language: currentLang))
                            .font(.system(size: CGFloat(fontSize), design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .padding(8)
        }
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }
}
