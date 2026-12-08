import SwiftUI

// MARK: - 代码导航 / 大纲主视图
//
// 入口：CodeNavigatorView()
// 呈现：.sheet { CodeNavigatorView() } 或 NavigationStack { CodeNavigatorView() }
// 视图自身带 NavigationStack 与「完成」按钮，可独立弹出。
// 无第三方依赖，不使用 iOS 26 API；最低 iOS 17。

struct CodeNavigatorView: View {
    @State private var source = CodeNavSample.text
    @State private var analysis = CodeNavAnalyzer.analyze(CodeNavSample.text)
    @State private var query = ""
    @State private var mode = 0
    @State private var selectedLine: Int?
    @Environment(\.dismiss) private var dismiss

    private var codeLines: [String] {
        source.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "\r", with: "") }
    }

    private var visibleSymbols: [CodeNavSymbol] {
        analysis.symbols.compactMap { $0.filtered(by: query) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                statsRow
                Picker("面板", selection: $mode) {
                    Text("代码").tag(0)
                    Text("大纲").tag(1)
                }
                .pickerStyle(.segmented)
                if mode == 0 {
                    editorPanel
                } else {
                    outlinePanel
                }
            }
            .padding(16)
            .navigationTitle("代码导航")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var statsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                CodeNavStatCard(title: "总行数", value: "\(analysis.totalLines)", tint: .blue)
                CodeNavStatCard(title: "符号数", value: "\(analysis.symbols.count)", tint: .indigo)
                CodeNavStatCard(title: "有效代码", value: "\(analysis.codeLines)", tint: .green)
                CodeNavStatCard(title: "圈复杂度", value: "\(analysis.complexity)", tint: .orange)
                CodeNavStatCard(title: "注释行", value: "\(analysis.commentLines)", tint: .secondary)
            }
        }
    }

    private var editorPanel: some View {
        VStack(spacing: 10) {
            TextEditor(text: $source)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 240, maxHeight: .infinity)
                .padding(6)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(.separator), lineWidth: 0.5))

            HStack(spacing: 8) {
                Button { rebuild() } label: {
                    Label("解析代码", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                Button("载入示例") {
                    source = CodeNavSample.text
                    rebuild()
                }
                Button("清空") {
                    source = ""
                    rebuild()
                }
            }
            Text("粘贴 Swift 代码后点「解析代码」，再到「大纲」页点击符号即可跳转到对应行。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var outlinePanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索符号名称或类型…", text: $query)
                    .textFieldStyle(.roundedBorder)
                if !query.isEmpty {
                    Button("清除") { query = "" }.font(.caption)
                }
            }

            if visibleSymbols.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text(query.isEmpty ? "暂未解析到符号" : "没有匹配的符号")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 100)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(visibleSymbols) { symbol in
                            CodeNavOutlineNode(symbol: symbol,
                                               references: analysis.references,
                                               selectedLine: $selectedLine)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }

            codePreview
        }
    }

    private var codePreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("代码预览", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.caption.weight(.semibold))
                Spacer()
                if let line = selectedLine {
                    Text("第 \(line) 行").font(.caption2).foregroundStyle(Color.orange)
                }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(codeLines.enumerated()), id: \.offset) { index, text in
                            let lineNumber = index + 1
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(lineNumber)")
                                    .frame(width: 30, alignment: .trailing)
                                    .foregroundStyle(.secondary)
                                Text(text.isEmpty ? " " : text)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .font(.system(size: 10.5, design: .monospaced))
                            .padding(.vertical, 1)
                            .padding(.horizontal, 6)
                            .background(selectedLine == lineNumber
                                        ? Color.orange.opacity(0.16) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                            .id(lineNumber)
                        }
                    }
                }
                .onChange(of: selectedLine) { _, newLine in
                    guard let newLine else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(newLine, anchor: .center)
                    }
                }
            }
        }
        .padding(8)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    private func rebuild() {
        analysis = CodeNavAnalyzer.analyze(source)
        selectedLine = nil
    }
}

// MARK: - 统计卡片

private struct CodeNavStatCard: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - 递归大纲节点（避免依赖 OutlineGroup 的 children 可选数组重载）

private struct CodeNavOutlineNode: View {
    let symbol: CodeNavSymbol
    let references: [String: Int]
    @Binding var selectedLine: Int?
    @State private var expanded = true

    var body: some View {
        Group {
            if symbol.children.isEmpty {
                row
            } else {
                DisclosureGroup(isExpanded: $expanded) {
                    ForEach(symbol.children) { child in
                        CodeNavOutlineNode(symbol: child,
                                           references: references,
                                           selectedLine: $selectedLine)
                    }
                } label: {
                    row
                }
            }
        }
    }

    private var row: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol.kind.iconName)
                .font(.caption)
                .foregroundStyle(symbol.kind.tint)
                .frame(width: 16)
            Text(symbol.name)
                .font(.system(size: 12, design: .monospaced))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("×\(references[symbol.name] ?? 0)")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("L\(symbol.line)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(selectedLine == symbol.line ? Color.orange : Color.secondary)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture { selectedLine = symbol.line }
    }
}

// MARK: - 符号着色与图标（仅视图层映射，Core 保持 Foundation 依赖）

private extension CodeNavSymbolKind {
    var tint: Color {
        switch self {
        case .classDecl: return Color.indigo
        case .structDecl: return Color.blue
        case .enumDecl: return Color.teal
        case .protocolDecl: return Color.purple
        case .extensionDecl: return Color.gray
        case .funcDecl: return Color.orange
        case .varDecl: return Color.green
        case .letDecl: return Color.mint
        }
    }

    var iconName: String {
        switch self {
        case .classDecl: return "c.circle"
        case .structDecl: return "s.circle"
        case .enumDecl: return "e.circle"
        case .protocolDecl: return "p.circle"
        case .extensionDecl: return "plus.circle"
        case .funcDecl: return "function"
        case .varDecl: return "v.circle"
        case .letDecl: return "l.circle"
        }
    }
}
