import Foundation
import SwiftUI

// MARK: - 代码片段库：UserDefaults 持久化 + 搜索 + 一键插入输入框
// 建议放置：DSHMobile/Services/CodeSnippetLibrary.swift

struct CodeSnippet: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var code: String
    var language: String
    var tags: [String]
    var createdAt: Date

    init(id: UUID = UUID(),
         title: String,
         code: String,
         language: String = "",
         tags: [String] = [],
         createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.code = code
        self.language = language
        self.tags = tags
        self.createdAt = createdAt
    }
}

@MainActor
final class CodeSnippetStore: ObservableObject {
    static let shared = CodeSnippetStore()

    @Published private(set) var snippets: [CodeSnippet] = []

    private let storageKey = "dshmobile.code.snippets.v1"

    init() {
        load()
    }

    func add(title: String? = nil, code: String, language: String = "", tags: [String] = []) {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let requested = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let firstLine = clean.split(separator: "\n").first.map { String($0.prefix(40)) } ?? "代码片段"
        let item = CodeSnippet(title: requested.isEmpty ? firstLine : requested,
                               code: clean,
                               language: language,
                               tags: tags)
        snippets.insert(item, at: 0)
        persist()
    }

    func update(_ snippet: CodeSnippet) {
        guard let idx = snippets.firstIndex(where: { $0.id == snippet.id }) else { return }
        snippets[idx] = snippet
        persist()
    }

    func delete(_ snippet: CodeSnippet) {
        snippets.removeAll { $0.id == snippet.id }
        persist()
    }

    func delete(at offsets: IndexSet) {
        snippets.remove(atOffsets: offsets)
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let list = try? JSONDecoder().decode([CodeSnippet].self, from: data) else { return }
        snippets = list
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(snippets) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

@MainActor
struct CodeSnippetLibraryView: View {
    @ObservedObject private var store = CodeSnippetStore.shared
    @Environment(\.dismiss) private var dismiss

    /// 点击片段后的回调：由接入方把 code 追加到输入框
    let onPick: (CodeSnippet) -> Void

    @State private var query = ""
    @State private var showEditor = false
    @State private var draftTitle = ""
    @State private var draftCode = ""
    @State private var draftLang = "swift"

    private var filtered: [CodeSnippet] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.snippets }
        return store.snippets.filter { s in
            s.title.localizedCaseInsensitiveContains(q)
                || s.code.localizedCaseInsensitiveContains(q)
                || s.tags.contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if filtered.isEmpty {
                    ContentUnavailableView("暂无代码片段",
                                           systemImage: "bookmark.slash",
                                           description: Text("点右上角 + 收藏常用代码，或在代码块菜单里收藏。"))
                }
                ForEach(filtered) { snippet in
                    Button {
                        onPick(snippet)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(snippet.title).font(.headline)
                                Spacer()
                                Text(snippet.language.isEmpty ? "text" : snippet.language)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(snippet.code)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                        .padding(.vertical, 2)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.delete(snippet)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索片段名 / 代码 / 标签")
            .navigationTitle("代码片段库")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showEditor = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showEditor) { editorSheet }
        }
    }

    @ViewBuilder
    private var editorSheet: some View {
        NavigationStack {
            Form {
                Section("名称") {
                    TextField("例如：Swift 数组去重", text: $draftTitle)
                }
                Section("语言标识") {
                    TextField("swift / python / js", text: $draftLang)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .font(.system(.caption, design: .monospaced))
                }
                Section("代码") {
                    TextEditor(text: $draftCode)
                        .frame(minHeight: 160)
                        .font(.system(.caption, design: .monospaced))
                }
            }
            .navigationTitle("新建片段")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { showEditor = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.add(title: draftTitle.isEmpty ? nil : draftTitle,
                                  code: draftCode,
                                  language: draftLang)
                        draftTitle = ""
                        draftCode = ""
                        showEditor = false
                    } label: {
                        Text("保存")
                    }
                    .disabled(draftCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
