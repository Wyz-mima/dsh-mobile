//
//  TranslationWorkbenchView.swift
//  DSHMobile · AI 翻译工作台（界面层）。入口可独立 .sheet 呈现。
//  Swift 5.9 / iOS 17+，不使用任何 iOS 26 API。
//

import SwiftUI

// MARK: - 入口

@MainActor
struct TranslationWorkbenchView: View {
    @StateObject private var store: TransWorkStore
    @Environment(\.dismiss) private var dismiss
    @State private var showTerms = false
    @State private var showMemory = false
    @State private var exportDocument = TransWorkExportDocument(text: "")
    @State private var showExport = false

    /// 注入 AI 翻译闭包；默认使用内置本地示例译文，保证自包含。
    init(translator: @escaping @Sendable (String, String) async -> String = { source, target in
        TransWorkEngine.demo(source, target)
    }) {
        _store = StateObject(wrappedValue: TransWorkStore(translate: translator))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    languageBar
                    sourceCard
                    actionRow
                    resultSection
                    auxiliaryRow
                }
                .padding(16)
            }
            .navigationTitle("AI 翻译工作台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showTerms) { TransWorkTermsView(store: store) }
            .sheet(isPresented: $showMemory) { TransWorkMemoryView(store: store) }
            .fileExporter(isPresented: $showExport,
                          document: exportDocument,
                          contentType: .plainText,
                          defaultFilename: "译文.txt") { _ in }
        }
    }

    private var languageBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe")
                .font(.title3)
                .foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text("语言自动检测").font(.caption).foregroundStyle(.secondary)
                Text(detectionText).font(.subheadline.weight(.semibold))
            }
            Spacer()
            TransWorkLanguageMenu(selection: $store.targetID)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.06)))
    }

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("源文本", systemImage: "pencil")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(store.sourceText.count) 字")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ZStack(alignment: .topLeading) {
                TextEditor(text: $store.sourceText)
                    .frame(minHeight: 120)
                    .font(.body)
                    .onChange(of: store.sourceText) { _ in store.updateDetection() }
                if store.sourceText.isEmpty {
                    Text("在此输入要翻译的源文本…")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                        .padding(.leading, 4)
                        .allowsHitTesting(false)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.06)))
    }

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button { store.updateDetection() } label: {
                Label("重新检测", systemImage: "waveform.path")
            }
            .buttonStyle(.bordered)

            Button {
                Task { await store.translateNow() }
            } label: {
                HStack(spacing: 6) {
                    if store.isTranslating { ProgressView().controlSize(.small) }
                    Label(store.isTranslating ? "翻译中…" : "开始翻译", systemImage: "sparkles")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || store.isTranslating)
        }
    }

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("双语对照", systemImage: "book.closed")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !store.outputText.isEmpty {
                    Button {
                        exportDocument = TransWorkExportDocument(text: exportPayload)
                        showExport = true
                    } label: {
                        Label("导出", systemImage: "square.and.arrow.up").font(.caption)
                    }
                }
            }
            TransWorkBilingualCard(
                source: store.sourceText,
                translation: store.outputText,
                sourceLang: detectionText,
                targetLang: TransWorkLanguage.displayName(for: store.targetID)
            )
        }
    }

    private var auxiliaryRow: some View {
        HStack(spacing: 10) {
            Button { showTerms = true } label: {
                Label("术语表 \(store.terms.count)", systemImage: "bookmark")
            }
            .buttonStyle(.bordered)
            Button { showMemory = true } label: {
                Label("记忆库 \(store.memoryItems.count)", systemImage: "tray.full")
            }
            .buttonStyle(.bordered)
        }
    }

    private var detectionText: String {
        guard let id = store.detectedID else { return "等待输入" }
        return TransWorkLanguage.displayName(for: id)
    }

    private var exportPayload: String {
        let lines = [
            "AI 翻译工作台 · 译文",
            "源语言：\(detectionText)",
            "目标语言：\(TransWorkLanguage.displayName(for: store.targetID))",
            "",
            "【原文】",
            store.sourceText,
            "",
            "【译文】",
            store.outputText
        ]
        return lines.joined(separator: "\n")
    }
}

@MainActor
struct TransWorkLanguageMenu: View {
    @Binding var selection: String

    var body: some View {
        Menu {
            ForEach(TransWorkLanguage.all) { language in
                Button {
                    selection = language.id
                } label: {
                    if selection == language.id {
                        Label(language.name, systemImage: "checkmark")
                    } else {
                        Text(language.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(TransWorkLanguage.displayName(for: selection))
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color.accentColor.opacity(0.12)))
        }
    }
}

@MainActor
struct TransWorkBilingualCard: View {
    let source: String
    let translation: String
    let sourceLang: String
    let targetLang: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TransWorkBilingualPane(title: "原文 · \(sourceLang)", text: source, tint: .blue)
            TransWorkBilingualPane(title: "译文 · \(targetLang)", text: translation, tint: .green)
        }
    }
}

@MainActor
struct TransWorkBilingualPane: View {
    let title: String
    let text: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 6, height: 6)
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(tint)
            }
            Text(text.isEmpty ? "—" : text)
                .font(.body)
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(tint.opacity(0.07)))
    }
}

@MainActor
struct TransWorkTermsView: View {
    @ObservedObject var store: TransWorkStore
    @Environment(\.dismiss) private var dismiss
    @State private var source = ""
    @State private var target = ""

    var body: some View {
        NavigationStack {
            List {
                Section("新增术语") {
                    TextField("原文术语", text: $source)
                    TextField("强制译为", text: $target)
                    Button {
                        store.addTerm(source: source, target: target)
                        source = ""
                        target = ""
                    } label: {
                        Label("添加术语", systemImage: "plus.circle.fill")
                    }
                    .disabled(source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section("术语表（\(store.terms.count)）") {
                    if store.terms.isEmpty {
                        Text("暂无术语。添加后，译文里匹配的词会被强制替换。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(store.terms) { term in
                        HStack(spacing: 8) {
                            Text(term.source).font(.body)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Text(term.target).font(.body).foregroundStyle(.blue)
                        }
                    }
                    .onDelete { store.deleteTerms(at: $0) }
                }
            }
            .navigationTitle("术语表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

@MainActor
struct TransWorkMemoryView: View {
    @ObservedObject var store: TransWorkStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("记忆库存于本机 UserDefaults；相同原文与目标语言会直接复用译文。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("翻译记录（\(store.memoryItems.count)）") {
                    if store.memoryItems.isEmpty {
                        Text("暂无记录，完成一次翻译后会自动保存。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(store.memoryItems) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(TransWorkLanguage.displayName(for: item.targetID))
                                    .font(.caption.weight(.semibold)).foregroundStyle(.blue)
                                Spacer()
                                Button("复用") {
                                    store.reuse(item)
                                    dismiss()
                                }
                                .font(.caption)
                            }
                            Text(item.source).font(.subheadline)
                            Text(item.translation).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        let keys = store.memoryItems.map { $0.id }
                        for index in offsets where index < keys.count {
                            store.removeMemory(key: keys[index])
                        }
                    }
                }
            }
            .navigationTitle("翻译记忆库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清空") { store.clearMemory() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
