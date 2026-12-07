import SwiftUI
import Foundation

// ============================================================================
// KnowledgeEnhancementView.swift
// 知识检索增强演示界面：模式开关、双路分数开关、混合检索结果、引用溯源、
// 纯文本导入（两种切块策略）与文档开关。
//
// 每个 Section 拆成独立小函数 / 小视图，避免 SwiftUI 类型检查超时。
// Swift 5.9 / iOS 17+，仅 SwiftUI + Foundation。
// ============================================================================

@MainActor
struct KnowledgeEnhancementView: View {
    @ObservedObject private var kb = HybridKnowledgeService.shared
    @ObservedObject private var metadata = KBMetadataStore.shared

    @State private var query: String = ""
    @State private var mode: KBRankMode = .hybrid
    @State private var showScores: Bool = true
    @State private var strategy: KBChunkStrategy = .paragraph(targetChars: 500)
    @State private var draftName: String = "纯文本"
    @State private var draft: String = ""

    var body: some View {
        NavigationStack {
            List {
                modeSection()
                searchSection()
                hitsSection()
                citationsSection()
                importSection()
                documentsSection()
            }
            .navigationTitle("知识检索增强")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 各个 Section（小函数，降低类型检查压力）

    private func modeSection() -> some View {
        Section("检索模式") {
            Picker("模式", selection: $mode) {
                ForEach(KBRankMode.allCases, id: \.id) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { _, newValue in
                kb.setMode(newValue)
            }
            Toggle("显示双路分数", isOn: $showScores)
            Button("重建索引") {
                kb.refresh()
            }
        }
    }

    private func searchSection() -> some View {
        Section("混合检索") {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("输入问题或关键词", text: $query)
                    .textFieldStyle(.plain)
                Button("检索") { runSearch() }
                    .buttonStyle(.borderedProminent)
            }
            Text("当前模式：\(mode.label) · BM25 字面分 + 哈希向量余弦分，经 RRF 融合")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func hitsSection() -> some View {
        Section("命中 \(kb.lastHits.count) 条") {
            if kb.lastHits.isEmpty {
                Text("点击「检索」后显示结果")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(kb.lastHits) { hit in
                    KBHitRow(hit: hit, showScores: showScores)
                }
            }
        }
    }

    private func citationsSection() -> some View {
        Section("引用溯源（\(kb.lastCitations.count)）") {
            if kb.lastCitations.isEmpty {
                Text("检索后可展开引用原文")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(kb.lastCitations) { citation in
                    NavigationLink {
                        KBCitationDetailView(citation: citation)
                    } label: {
                        KBCitationRow(citation: citation)
                    }
                }
            }
            Button("生成 Prompt 引用块") {
                _ = kb.citationBlock(hits: kb.lastHits)
            }
        }
    }

    private func importSection() -> some View {
        Section("纯文本导入") {
            TextField("文档名", text: $draftName)
            TextEditor(text: $draft)
                .frame(height: 100)
            Picker("切块策略", selection: $strategy) {
                Text(KBChunkStrategy.paragraph(targetChars: 500).label)
                    .tag(KBChunkStrategy.paragraph(targetChars: 500))
                Text(KBChunkStrategy.fixed(size: 500, overlap: 80).label)
                    .tag(KBChunkStrategy.fixed(size: 500, overlap: 80))
            }
            .pickerStyle(.segmented)
            Text(strategy.description)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Button("导入并重建索引") { importDraft() }
        }
    }

    private func documentsSection() -> some View {
        Section("文档 · \(kb.documents.count) 篇") {
            if kb.documents.isEmpty {
                Text("还没有文档，可在上方导入纯文本")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(kb.documents) { document in
                    KBDocumentRow(
                        document: document,
                        tags: metadata.record(for: document.id)?.tags ?? document.tags
                    ) { enabled in
                        kb.setEnabled(document.id, enabled)
                    }
                }
                .onDelete { offsets in
                    kb.delete(at: offsets)
                }
            }
        }
    }

    // MARK: - 动作

    private func runSearch() {
        let text: String = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        _ = kb.search(text, topK: 8)
    }

    private func importDraft() {
        guard let document: KBDocument = KBImportEnhancer.makeDocument(
            text: draft,
            name: draftName.isEmpty ? "纯文本" : draftName,
            source: "纯文本导入",
            tags: [],
            strategy: strategy
        ) else { return }
        kb.add(document)
        draft = ""
    }
}

// MARK: - 单条命中

struct KBHitRow: View {
    let hit: KBHit
    let showScores: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            headerRow()
            Text(hit.chunk.text)
                .font(.subheadline)
                .lineLimit(4)
            if showScores {
                scoreRow()
            }
        }
        .padding(.vertical, 2)
    }

    private func headerRow() -> some View {
        HStack {
            Text("\(hit.citationMark) \(hit.document.name)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Text(hit.location)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func scoreRow() -> some View {
        HStack(spacing: 10) {
            Text(String(format: "RRF %.4f", hit.fusedScore))
            Text(String(format: "BM25 %.2f", hit.bm25Score))
            Text(String(format: "余弦 %.3f", hit.vectorScore))
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.tertiary)
    }
}

// MARK: - 引用列表行

struct KBCitationRow: View {
    let citation: KBCitation

    var body: some View {
        HStack(spacing: 8) {
            Text(citation.mark)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(citation.documentName)
                    .font(.subheadline)
                    .lineLimit(1)
                Text("\(citation.source) · \(citation.location)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 引用原文详情

struct KBCitationDetailView: View {
    let citation: KBCitation
    @State private var expanded: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(citation.mark) \(citation.documentName)")
                    .font(.headline)
                Text("来源：\(citation.source) · \(citation.location)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(expanded ? citation.text : preview)
                    .font(.body)
                Button(expanded ? "收起原文" : "展开原文") {
                    expanded.toggle()
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("引用原文")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var preview: String {
        let limit: Int = 160
        guard citation.text.count > limit else { return citation.text }
        let head: String = String(citation.text.prefix(limit))
        return head + "…"
    }
}

// MARK: - 文档行

struct KBDocumentRow: View {
    let document: KBDocument
    let tags: [String]
    let onToggle: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(document.name, isOn: Binding(
                get: { document.isEnabled },
                set: { value in onToggle(value) }
            ))
            .font(.subheadline)
            Text("\(document.source) · \(document.chunks.count) 块 · \(tagText)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var tagText: String {
        if tags.isEmpty { return "无标签" }
        return tags.joined(separator: "、")
    }
}
