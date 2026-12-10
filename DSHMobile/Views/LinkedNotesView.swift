import SwiftUI

private enum LinkedNotesSheet: Identifiable {
    case editor(LinkedNote), stats, export(String)
    var id: String {
        switch self {
        case .editor(let note): return "e-" + note.id.uuidString
        case .stats: return "s"
        case .export: return "x"
        }
    }
}
private enum MBlock { case line(String), code(String) }

// MARK: - 主视图

struct LinkedNotesView: View {
    @StateObject private var store = LinkedNotesCore()
    @State private var searchText = ""
    @State private var selectedTag: String? = nil
    @State private var sheet: LinkedNotesSheet? = nil
    init() {}
    private var shown: [LinkedNote] { store.search(query: searchText, tag: selectedTag) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField("搜索标题、正文或标签", text: $searchText).textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }
                    }
                }.padding(10).background(Color(.secondarySystemBackground)).cornerRadius(12).padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("全部", selectedTag == nil) { selectedTag = nil }
                        ForEach(store.allTags, id: \.self) { tag in
                            chip("#" + tag, selectedTag == tag) { selectedTag = selectedTag == tag ? nil : tag }
                        }
                    }.padding(.horizontal).padding(.vertical, 2)
                }
                List {
                    if shown.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "note.text").font(.system(size: 40)).foregroundColor(.secondary)
                            Text(store.notes.isEmpty ? "还没有笔记，点右上角新建一篇吧" : "没有匹配的笔记").font(.subheadline).foregroundColor(.secondary)
                        }.frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else {
                        Section {
                            ForEach(shown) { note in
                                LinkedNotesRow(note: note, store: store).contentShape(Rectangle()).onTapGesture { sheet = .editor(note) }
                            }.onDelete { offsets in
                                let targets = offsets.compactMap { i -> LinkedNote? in shown.indices.contains(i) ? shown[i] : nil }
                                for note in targets { store.delete(id: note.id) }
                            }
                        } header: { Text("笔记 · \(shown.count) 篇（按最近编辑排序）") }
                    }
                }.listStyle(.insetGrouped)
            }.navigationTitle("双链笔记")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button(action: { sheet = .editor(LinkedNote()) }) { Label("新建笔记", systemImage: "plus") }
                        Button(action: { sheet = .stats }) { Label("笔记统计", systemImage: "chart.bar") }
                        Button(action: { sheet = .export(store.exportMarkdown()) }) { Label("导出全部 Markdown", systemImage: "square.and.arrow.up") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(item: $sheet) { dest in
                switch dest {
                case .editor(let note): LinkedNoteEditorView(note: note, store: store) { saved in store.upsert(saved); sheet = nil }
                case .stats, .export: LinkedNotesInfoView(store: store, sheet: dest)
                }
            }
        }
    }

    private func chip(_ title: String, _ selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caption).fontWeight(selected ? .semibold : .regular).padding(.horizontal, 12).padding(.vertical, 6)
                .background(selected ? Color.accentColor : Color(.tertiarySystemFill)).foregroundColor(selected ? .white : .primary).cornerRadius(14)
        }.buttonStyle(.plain)
    }
}

// MARK: - 列表行

private struct LinkedNotesRow: View {
    let note: LinkedNote
    let store: LinkedNotesCore
    init(note: LinkedNote, store: LinkedNotesCore) { self.note = note; self.store = store }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(note.title.isEmpty ? "未命名笔记" : note.title).font(.headline).lineLimit(1)
                Spacer()
                Text(note.updatedAt, style: .relative).font(.caption2).foregroundColor(.secondary)
            }
            let flat = note.body.replacingOccurrences(of: "\n", with: " ")
            Text(flat.isEmpty ? "（空白笔记）" : String(flat.prefix(100))).font(.subheadline).foregroundColor(.secondary).lineLimit(2)
            HStack(spacing: 8) {
                ForEach(Array(note.tags.prefix(3)), id: \.self) { tag in
                    Text("#" + tag).font(.caption2).padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12)).foregroundColor(.accentColor).cornerRadius(7)
                }
                let inCount = store.backlinks(for: note).count
                let outCount = LinkedNotesCore.extractLinks(from: note.body).count
                if inCount > 0 { Label("\(inCount)", systemImage: "arrow.turn.left.up").font(.caption2).foregroundColor(.secondary) }
                if outCount > 0 { Label("\(outCount)", systemImage: "arrow.turn.right.up").font(.caption2).foregroundColor(.secondary) }
            }
        }.padding(.vertical, 3)
    }
}

// MARK: - 编辑器

private struct LinkedNoteEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var note: LinkedNote
    let store: LinkedNotesCore
    let onSave: (LinkedNote) -> Void
    @State private var isPreview = false
    @State private var newTag = ""

    init(note: LinkedNote, store: LinkedNotesCore, onSave: @escaping (LinkedNote) -> Void) {
        self._note = State(initialValue: note)
        self.store = store
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !isPreview {
                    TextField("笔记标题", text: $note.title).font(.title2.weight(.bold)).padding(.horizontal).padding(.top, 10)
                    Divider()
                    TextEditor(text: $note.body).font(.body).padding(.horizontal, 6)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(note.title.isEmpty ? "未命名笔记" : note.title).font(.largeTitle.weight(.bold))
                            tagsPreview
                            Divider()
                            renderedBody(note.body)
                            Divider()
                            backlinksSection
                        }.frame(maxWidth: .infinity, alignment: .leading).padding()
                    }.onOpenURL { url in handleOpenURL(url) }
                }
                Divider()
                tagEditor
            }.navigationTitle(isPreview ? "预览" : "编辑笔记").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Button(action: { isPreview.toggle() }) {
                            Label(isPreview ? "编辑" : "预览", systemImage: isPreview ? "pencil" : "eye")
                        }
                        Button("保存", action: save)
                    }
                }
            }
        }
    }

    private var tagsPreview: some View {
        HStack(spacing: 6) {
            ForEach(note.tags, id: \.self) { tag in
                Text("#" + tag).font(.caption).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.12)).foregroundColor(.accentColor).cornerRadius(8)
            }
        }
    }

    private var tagEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(note.tags.indices, id: \.self) { index in
                    HStack(spacing: 3) {
                        Text("#" + note.tags[index]).font(.caption)
                        Button(action: { note.tags.remove(at: index) }) {
                            Image(systemName: "xmark.circle.fill").font(.caption)
                        }
                    }.padding(.horizontal, 8).padding(.vertical, 4).background(Color(.tertiarySystemFill)).cornerRadius(10)
                }
                HStack {
                    TextField("添加标签", text: $newTag).font(.caption).textFieldStyle(.roundedBorder)
                    Button("添加", action: addTag).disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }.padding().background(Color(.systemBackground))
    }

    private var backlinksSection: some View {
        let links = store.backlinks(for: note)
        return VStack(alignment: .leading, spacing: 8) {
            Text("反向链接（\(links.count)）").font(.headline)
            if links.isEmpty {
                Text("暂无其他笔记引用本篇").font(.caption).foregroundColor(.secondary)
            } else {
                ForEach(links) { item in
                    Button(action: { jump(to: item) }) {
                        HStack {
                            Image(systemName: "link")
                            Text(item.title.isEmpty ? "未命名笔记" : item.title)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.font(.subheadline).padding(10).background(Color(.secondarySystemBackground)).cornerRadius(8)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func addTag() {
        let clean = newTag.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty && !note.tags.contains(clean) { note.tags.append(clean) }
        newTag = ""
    }

    private func save() {
        var copy = note
        copy.updatedAt = Date()
        onSave(copy)
    }

    private func jump(to target: LinkedNote) {
        store.upsert(note)
        note = target
        isPreview = true
    }

    private func handleOpenURL(_ url: URL) {
        guard url.scheme == "linkednotes",
              let title = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "title" })?.value,
              let target = store.note(titled: title) else { return }
        jump(to: target)
    }

    // 轻量 Markdown：标题 / 加粗 / 列表 / 代码块 / 可点击双链
    // 全程分段重建 AttributedString，规避 SDK 中 range 签名差异
    private func parseBlocks(_ text: String) -> [MBlock] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [MBlock] = []
        var codeLines: [String] = []
        var inCode = false
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if inCode { blocks.append(.code(codeLines.joined(separator: "\n"))); codeLines.removeAll() }
                inCode.toggle()
                continue
            }
            if inCode { codeLines.append(line) } else { blocks.append(.line(line)) }
        }
        if inCode { blocks.append(.code(codeLines.joined(separator: "\n"))) }
        return blocks
    }

    @ViewBuilder
    private func renderedBody(_ text: String) -> some View {
        let blocks = parseBlocks(text)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks.indices, id: \.self) { index in
                switch blocks[index] {
                case .code(let code):
                    Text(code.isEmpty ? "（空代码块）" : code).font(.system(.footnote, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        .background(Color(.secondarySystemBackground)).cornerRadius(10)
                case .line(let line): renderLine(line)
                }
            }
        }
    }

    @ViewBuilder
    private func renderLine(_ line: String) -> some View {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { Spacer().frame(height: 4) }
        else if trimmed.hasPrefix("### ") { Text(inlineAttributed(String(trimmed.dropFirst(4)))).font(.headline) }
        else if trimmed.hasPrefix("## ") { Text(inlineAttributed(String(trimmed.dropFirst(3)))).font(.title3.weight(.bold)) }
        else if trimmed.hasPrefix("# ") { Text(inlineAttributed(String(trimmed.dropFirst(2)))).font(.title2.weight(.bold)) }
        else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").foregroundColor(.accentColor)
                Text(inlineAttributed(String(trimmed.dropFirst(2))))
            }
        } else { Text(inlineAttributed(line)) }
    }

    private func inlineAttributed(_ raw: String) -> AttributedString {
        var result = AttributedString()
        var plain = ""
        var bold = false
        func flushPlain() {
            guard !plain.isEmpty else { return }
            var piece = AttributedString(plain)
            if bold { piece.inlinePresentationIntent = InlinePresentationIntent.strong }
            result += piece
            plain = ""
        }
        let chars = Array(raw)
        var i = 0
        while i < chars.count {
            if i + 1 < chars.count && chars[i] == "[" && chars[i + 1] == "[" {
                var j = i + 2
                var matched = false
                while j + 1 < chars.count {
                    if chars[j] == "]" && chars[j + 1] == "]" {
                        let title = String(chars[i + 2 ..< j]).trimmingCharacters(in: .whitespacesAndNewlines)
                        flushPlain()
                        if !title.isEmpty {
                            var link = AttributedString(title)
                            let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                            link.link = URL(string: "linkednotes://open?title=" + encoded)
                            link.foregroundColor = .blue
                            if bold { link.inlinePresentationIntent = InlinePresentationIntent.strong }
                            result += link
                        }
                        i = j + 2
                        matched = true
                        break
                    }
                    j += 1
                }
                if matched { continue }
            }
            if i + 1 < chars.count && chars[i] == "*" && chars[i + 1] == "*" { flushPlain(); bold.toggle(); i += 2; continue }
            plain.append(chars[i])
            i += 1
        }
        flushPlain()
        return result
    }
}

// MARK: - 统计 / 导出

private struct LinkedNotesInfoView: View {
    @Environment(\.dismiss) private var dismiss
    let store: LinkedNotesCore
    let sheet: LinkedNotesSheet
    init(store: LinkedNotesCore, sheet: LinkedNotesSheet) { self.store = store; self.sheet = sheet }
    private var titleText: String {
        switch sheet { case .export: return "导出 Markdown"; default: return "笔记统计" }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                switch sheet {
                case .export(let text):
                    Text(text).font(.system(.caption, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding()
                default: statsContent
                }
            }.navigationTitle(titleText)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if case .export(let text) = sheet {
                        ShareLink(item: text) { Label("分享", systemImage: "square.and.arrow.up") }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
    private var statsContent: some View {
        let isolated = store.isolatedNotes()
        return VStack(spacing: 14) {
            HStack(spacing: 12) {
                card("笔记总数", "\(store.notes.count)", .blue)
                card("双链总数", "\(store.totalLinkCount)", .purple)
            }
            HStack(spacing: 12) {
                card("标签数量", "\(store.allTags.count)", .orange)
                card("孤立笔记", "\(isolated.count)", .red)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("孤立笔记").font(.headline)
                if isolated.isEmpty {
                    Label("很好，所有笔记都建立了连接", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundColor(.green)
                } else {
                    ForEach(isolated) { note in
                        HStack {
                            Image(systemName: "circle.dashed").foregroundColor(.orange)
                            Text(note.title.isEmpty ? "未命名笔记" : note.title)
                            Spacer()
                            Text("无入链 / 无出链").font(.caption2).foregroundColor(.secondary)
                        }.font(.subheadline)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding().background(Color(.secondarySystemBackground)).cornerRadius(14)
        }.padding()
    }
    private func card(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 28, weight: .bold, design: .rounded)).foregroundColor(color)
            Text(title).font(.caption).foregroundColor(.secondary)
        }.frame(maxWidth: .infinity).padding().background(Color(.secondarySystemBackground)).cornerRadius(14)
    }
}
