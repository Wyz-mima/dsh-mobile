import SwiftUI
import Foundation

// MARK: - 视图模式

enum MarkdownStudioEditorMode: String, CaseIterable, Identifiable, Hashable {
    case edit
    case split
    case preview

    var id: String { return rawValue }

    /// 中文展示名。
    var label: String {
        switch self {
        case .edit: return "编辑"
        case .split: return "分屏"
        case .preview: return "预览"
        }
    }

    /// 系统图标名。
    var symbol: String {
        switch self {
        case .edit: return "pencil"
        case .split: return "rectangle.split.2columns"
        case .preview: return "eye"
        }
    }
}

// MARK: - Markdown 写作台界面

/// 本地 Markdown 编辑器：左侧编辑、右侧实时预览、大纲跳转、自动保存、多文档与导出。
/// 无参构造即可使用：MarkdownStudioView()。
struct MarkdownStudioView: View {

    @StateObject private var core = MarkdownStudioCore.shared

    /// TextEditor 的本地缓冲，避免每次按键重建绑定源导致光标跳动。
    @State private var editorBuffer: String = ""

    @State private var editorMode: MarkdownStudioEditorMode = .split
    @State private var showNewDocSheet: Bool = false
    @State private var showDocListSheet: Bool = false
    @State private var showRenameAlert: Bool = false
    @State private var showDeleteAlert: Bool = false
    @State private var newDocTitle: String = ""
    @State private var newDocTemplate: MarkdownStudioTemplate = .blank
    @State private var renameText: String = ""

    private var exportText: String {
        return core.exportMarkdownText()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                documentStrip
                modeSwitcher
                Divider()
                workspace
                Divider()
                statsBar
            }
            .navigationTitle(core.activeTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showDocListSheet = true
                    } label: {
                        Label("文档", systemImage: "doc.on.doc")
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        Button {
                            core.saveNow()
                        } label: {
                            Image(systemName: core.isDirty ? "circle.dashed" : "checkmark.circle")
                                .foregroundColor(core.isDirty ? .orange : .green)
                        }

                        Button {
                            core.showOutline.toggle()
                        } label: {
                            Image(systemName: core.showOutline ? "list.bullet.indent" : "list.bullet")
                        }

                        Menu {
                            Button {
                                renameText = core.activeTitle
                                showRenameAlert = true
                            } label: {
                                Label("重命名", systemImage: "pencil")
                            }

                            Button {
                                core.duplicateActiveDocument()
                            } label: {
                                Label("复制文档", systemImage: "doc.on.doc")
                            }

                            Button {
                                if let id = core.activeDocumentID {
                                    core.toggleFavorite(id: id)
                                }
                            } label: {
                                Label(core.activeDocument?.isFavorite == true ? "取消收藏" : "收藏",
                                      systemImage: core.activeDocument?.isFavorite == true ? "star.slash" : "star")
                            }

                            Divider()

                            Button(role: .destructive) {
                                showDeleteAlert = true
                            } label: {
                                Label("删除文档", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }

                        Button {
                            showNewDocSheet = true
                        } label: {
                            Image(systemName: "plus.circle")
                        }

                        ShareLink(item: exportText) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
            .sheet(isPresented: $showNewDocSheet) {
                newDocumentSheet
            }
            .sheet(isPresented: $showDocListSheet) {
                documentListSheet
            }
            .alert("重命名文档", isPresented: $showRenameAlert) {
                TextField("新标题", text: $renameText)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    core.renameActiveDocument(to: renameText)
                }
            } message: {
                Text("给当前文档起一个更容易找到的名字。")
            }
            .alert("删除文档", isPresented: $showDeleteAlert) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    core.deleteActiveDocument()
                }
            } message: {
                Text("将删除「\(core.activeTitle)」，此操作不可撤销。")
            }
            .onAppear {
                editorBuffer = core.activeDocument?.content ?? ""
            }
            .onChange(of: core.activeDocumentID) { _ in
                editorBuffer = core.activeDocument?.content ?? ""
            }
        }
    }

    // MARK: - 顶部文档条

    private var documentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(core.sortedDocuments) { doc in
                    Button {
                        core.setActive(id: doc.id)
                    } label: {
                        HStack(spacing: 6) {
                            if doc.isFavorite {
                                Image(systemName: "star.fill")
                                    .font(.caption2)
                                    .foregroundColor(.yellow)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(doc.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text("\(MarkdownStudioCore.countWords(doc.content)) 字")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            doc.id == core.activeDocumentID
                                ? Color.accentColor.opacity(0.16)
                                : Color.gray.opacity(0.08)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showNewDocSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.accentColor)
                        .frame(width: 36, height: 36)
                        .background(Color.gray.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(height: 62)
    }

    // MARK: - 模式切换

    private var modeSwitcher: some View {
        Picker("视图模式", selection: $editorMode) {
            ForEach(MarkdownStudioEditorMode.allCases) { mode in
                Text(mode.label).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: - 工作区

    @ViewBuilder
    private var workspace: some View {
        switch editorMode {
        case .edit:
            editorPane
        case .preview:
            previewPane
        case .split:
            HStack(spacing: 0) {
                editorPane
                    .frame(maxWidth: .infinity)
                Divider()
                previewPane
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 编辑面板

    private var editorPane: some View {
        VStack(spacing: 0) {
            HStack {
                Label("编辑", systemImage: MarkdownStudioEditorMode.edit.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Button {
                    insertSnippet("# 新章节\n\n")
                } label: {
                    Label("插入标题", systemImage: "number")
                        .font(.caption)
                }
                Button {
                    insertSnippet("```\n\n```\n")
                } label: {
                    Label("代码块", systemImage: "chevron.left.forwardslash.chevron.right")
                        .font(.caption)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $editorBuffer)
                    .font(.system(size: 15, design: .monospaced))
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .onChange(of: editorBuffer) { newValue in
                        if core.activeDocument?.content != newValue {
                            core.updateContent(newValue)
                        }
                    }

                if editorBuffer.isEmpty {
                    Text("在这里输入 Markdown…\n\n支持标题、粗体、斜体、引用、列表、链接、表格与代码块。")
                        .font(.system(size: 14, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            }
            .background(Color.gray.opacity(0.06))
        }
    }

    /// 在光标缓冲末尾插入一段模板文字。
    private func insertSnippet(_ snippet: String) {
        editorBuffer = editorBuffer + snippet
        core.updateContent(editorBuffer)
    }

    // MARK: - 预览面板

    private var previewPane: some View {
        VStack(spacing: 0) {
            HStack {
                Label("预览", systemImage: MarkdownStudioEditorMode.preview.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Button {
                    core.showOutline.toggle()
                } label: {
                    Label(core.outline.isEmpty ? "无大纲" : "\(core.outline.count) 个标题",
                          systemImage: core.showOutline ? "list.bullet.indent" : "list.bullet")
                        .font(.caption)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            if core.showOutline {
                outlineStrip
            }

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if core.previewBlocks.isEmpty {
                            Text("开始输入 Markdown，这里会实时显示预览。")
                                .font(.body)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 20)
                        } else {
                            ForEach(core.previewBlocks) { block in
                                blockView(block)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: core.jumpRequest) { request in
                    guard let request else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(request.anchor, anchor: .top)
                    }
                    core.clearJumpRequest()
                }
            }
        }
    }

    // MARK: - 大纲条

    private var outlineStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(core.outline) { item in
                    Button {
                        core.jump(to: item)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "number")
                                .font(.caption2)
                            Text("H\(item.level) \(item.title)")
                                .font(.caption)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.bordered)
                    .padding(.leading, CGFloat(min(max(item.level - 1, 0), 4) * 8))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .frame(height: 46)
        .background(Color.gray.opacity(0.05))
    }

    // MARK: - 块渲染

    @ViewBuilder
    private func blockView(_ block: MarkdownStudioBlock) -> some View {
        switch block.kind {
        case .heading(let level, let tokens):
            inlineText(tokens)
                .font(headingFont(level))
                .fontWeight(.bold)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, level <= 1 ? 10 : 4)
                .id(block.anchor ?? "mdstudio-block-\(block.id)")

        case .paragraph(let tokens):
            inlineText(tokens)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .quote(let tokens):
            HStack(alignment: .top, spacing: 10) {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.7))
                    .frame(width: 3)
                inlineText(tokens)
                    .font(.body)
                    .italic()
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .list(let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(marker(for: item))
                            .foregroundColor(.secondary)
                        inlineText(item.tokens)
                    }
                    .padding(.leading, CGFloat(min(max(item.depth, 0), 4) * 16))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .code(let language, let code):
            VStack(alignment: .leading, spacing: 4) {
                if !language.isEmpty {
                    Text(language)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Text(code.isEmpty ? "（空代码块）" : code)
                    .font(.system(size: 13, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Color.gray.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 10))

        case .table(let headers, let rows):
            tableView(headers: headers, rows: rows)

        case .divider:
            Divider()
                .padding(.vertical, 4)
        }
    }

    /// 行内片段拼成 Text（直接返回 Text，外面不再包一层 Text）。
    private func inlineText(_ tokens: [MarkdownStudioInlineToken]) -> Text {
        var result = Text("")

        for token in tokens {
            switch token.type {
            case .plain(let value):
                result = result + Text(value)
            case .bold(let value):
                result = result + Text(value).fontWeight(.bold)
            case .italic(let value):
                result = result + Text(value).italic()
            case .inlineCode(let value):
                result = result + Text(value)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(.pink)
            case .link(let title, let url):
                result = result + Text(title.isEmpty ? url : title)
                    .foregroundColor(.blue)
                    .underline()
            case .image(let alt, let url):
                let label = alt.isEmpty ? url : alt
                result = result + Text("[图片: \(label)]")
                    .foregroundColor(.teal)
            }
        }
        return result
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title
        case 2: return .title2
        case 3: return .title3
        case 4: return .headline
        case 5: return .subheadline
        default: return .footnote
        }
    }

    private func marker(for item: MarkdownStudioListItem) -> String {
        return item.ordered ? "\(item.number)." : "•"
    }

    // MARK: - 表格渲染

    @ViewBuilder
    private func tableView(headers: [String], rows: [[String]]) -> some View {
        VStack(spacing: 0) {
            tableRow(headers, header: true)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Divider()
                tableRow(row, header: false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.gray.opacity(0.3), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func tableRow(_ cells: [String], header: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                Text(cell.isEmpty ? " " : cell)
                    .font(header ? .system(size: 13, weight: .semibold) : .system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(header ? Color.accentColor.opacity(0.10) : Color.clear)
                if index < cells.count - 1 {
                    Divider()
                        .frame(width: 1)
                }
            }
        }
    }

    // MARK: - 底部统计

    private var statsBar: some View {
        HStack(spacing: 12) {
            Label("\(core.wordCount) 字", systemImage: "textformat.size")
            Label("\(core.characterCount) 字符", systemImage: "number")
            Label("\(core.lineCount) 行", systemImage: "text.alignleft")
            Spacer()
            Label("约 \(core.readingMinutes) 分钟", systemImage: "clock")
            if core.isDirty {
                Label("未保存", systemImage: "circle.dashed")
                    .foregroundColor(.orange)
            } else {
                Label("已保存", systemImage: "checkmark.circle")
                    .foregroundColor(.green)
            }
        }
        .font(.caption)
        .foregroundColor(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    // MARK: - 新建文档弹层

    private var newDocumentSheet: some View {
        NavigationStack {
            Form {
                Section("文档信息") {
                    TextField("标题", text: $newDocTitle)
                    Picker("模板", selection: $newDocTemplate) {
                        ForEach(MarkdownStudioTemplate.allCases) { template in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(template.label)
                                Text(template.detail)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .tag(template)
                        }
                    }
                }

                Section("模板预览") {
                    Text(newDocTemplate.sampleContent.isEmpty
                            ? "空白文档，没有任何预设内容。"
                            : newDocTemplate.sampleContent)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(8)
                }
            }
            .navigationTitle("新建文档")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        showNewDocSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        core.createDocument(title: newDocTitle,
                                            content: newDocTemplate.sampleContent)
                        editorBuffer = core.activeDocument?.content ?? ""
                        newDocTitle = ""
                        newDocTemplate = .blank
                        showNewDocSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 文档管理弹层

    private var documentListSheet: some View {
        NavigationStack {
            List {
                Section {
                    TextField("搜索标题或正文", text: $core.searchText)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Toggle("仅看收藏", isOn: $core.favoritesOnly)
                        Menu {
                            ForEach(MarkdownStudioSortMode.allCases) { mode in
                                Button {
                                    core.sortMode = mode
                                } label: {
                                    Label(mode.label, systemImage: mode.symbol)
                                }
                            }
                        } label: {
                            Label(core.sortMode.label, systemImage: "arrow.up.arrow.down")
                                .font(.caption)
                        }
                    }
                }

                Section("文档 \(core.sortedDocuments.count) 篇") {
                    ForEach(core.sortedDocuments) { doc in
                        documentRow(doc)
                    }
                }
            }
            .navigationTitle("文档管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showDocListSheet = false
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func documentRow(_ doc: MarkdownStudioDocument) -> some View {
        HStack(spacing: 10) {
            Button {
                core.setActive(id: doc.id)
                showDocListSheet = false
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(doc.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(MarkdownStudioCore.countWords(doc.content)) 字 · \(doc.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                core.toggleFavorite(id: doc.id)
            } label: {
                Image(systemName: doc.isFavorite ? "star.fill" : "star")
                    .foregroundColor(doc.isFavorite ? .yellow : .secondary)
            }
            .buttonStyle(.plain)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                core.deleteDocument(id: doc.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}
