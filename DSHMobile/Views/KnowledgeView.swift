import SwiftUI
import UniformTypeIdentifiers

/// 本地知识库管理界面。
/// 用 `NavigationStack { KnowledgeView() }` 或直接 `.sheet { KnowledgeView() }` 呈现。
/// 全局 RAG 总开关 `AppSettings.knowledgeEnabled` 放在「设置」页（见 INTEGRATION.md），
/// 这里的开关是「单篇文档是否参与检索」。
@MainActor
struct KnowledgeView: View {
    @StateObject private var kb = LocalKnowledgeService.shared
    @State private var showingImporter = false
    @State private var query = ""
    @State private var hits: [KnowledgeHit] = []
    @State private var isImporting = false
    @State private var errorMessage: String?

    private let contentTypes: [UTType] = [.pdf, .plainText, .markdown]

    var body: some View {
        NavigationStack {
            List {
                Section("检索测试") {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("输入关键词测试本地检索", text: $query)
                            .textFieldStyle(.plain)
                        if !query.isEmpty {
                            Button {
                                query = ""
                                hits = []
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .onChange(of: query) { _, newValue in
                        hits = kb.search(newValue, topK: 8)
                    }

                    if hits.isEmpty {
                        Text(query.isEmpty ? "输入关键词后显示 Top 8 命中" : "没有匹配的切分块")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(hits) { hit in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(hit.document.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(String(format: "%.2f", hit.score))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                }
                                Text(hit.chunk.text)
                                    .font(.subheadline)
                                    .lineLimit(4)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    if kb.list().isEmpty {
                        Text("还没有文档，点右上角 + 导入 PDF / TXT / MD")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(kb.list()) { doc in
                            VStack(alignment: .leading, spacing: 4) {
                                Toggle(doc.name, isOn: Binding(
                                    get: { doc.isEnabled },
                                    set: { kb.setEnabled(doc.id, $0) }
                                ))
                                .font(.subheadline)
                                Text("\(doc.kind.uppercased()) · \(doc.chunks.count) 块 · \(doc.addedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { kb.delete(at: $0) }
                    }
                } header: {
                    HStack {
                        Text("文档 · \(kb.list().count) 篇 · \(kb.list().reduce(0) { $0 + $1.chunks.count }) 块")
                        Spacer()
                        if isImporting { ProgressView().scaleEffect(0.8) }
                    }
                }

                Section {
                    Button("清空知识库", role: .destructive) {
                        kb.clear()
                        hits = []
                    }
                }
            }
            .navigationTitle("本地知识库")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingImporter = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: contentTypes,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    isImporting = true
                    Task { @MainActor in
                        defer { isImporting = false }
                        for url in urls {
                            do {
                                try await kb.importFile(at: url)
                            } catch {
                                errorMessage = "\(url.lastPathComponent)：\(error.localizedDescription)"
                            }
                        }
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .alert("知识库", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("好", role: .cancel) { }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
}
