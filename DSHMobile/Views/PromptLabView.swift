import Foundation
import SwiftUI
import UIKit  // UIPasteboard（系统框架，非第三方依赖）

// MARK: - Prompt 实验室主视图（可独立 .sheet 呈现）
@MainActor
struct PromptLabView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store = PromptLabStore.shared
    @State private var selectedID: UUID?
    @State private var values: [String: String] = [:]
    @State private var draft: PromptLabDraft?
    @State private var showHistory = false
    @State private var variantA = ""
    @State private var variantB = ""
    @State private var outputA = ""
    @State private var outputB = ""
    @State private var ratingA = 0
    @State private var ratingB = 0
    @State private var noteA = ""
    @State private var noteB = ""
    @State private var chosen = ""
    @State private var runningA = false
    @State private var runningB = false
    @State private var toast = ""

    private let handlerA: PromptLabAIHandler
    private let handlerB: PromptLabAIHandler
    private let onFinish: (() -> Void)?

    init(handlerA: PromptLabAIHandler? = nil, handlerB: PromptLabAIHandler? = nil, onFinish: (() -> Void)? = nil) {
        self.handlerA = handlerA ?? PromptLabLocalEngine.sample
        self.handlerB = handlerB ?? PromptLabLocalEngine.sample
        self.onFinish = onFinish
    }

    private var selected: PromptLabTemplate? { store.templates.first { $0.id == selectedID } ?? store.templates.first }
    private var placeholders: [String] { PromptLabText.placeholders(in: selected?.body ?? "") }
    private var basePrompt: String { PromptLabText.fill(selected?.body ?? "", values: values) }
    private var promptA: String { basePrompt + extra(variantA) }
    private var promptB: String { basePrompt + extra(variantB) }
    private var finalSide: String { chosen == "B" ? "B" : "A" }
    private func extra(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "" : "\n\n补充指令：\(t)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    library
                    if let t = selected { templateCard(t) }
                    variableForm
                    abSection
                    actionRow
                    if !toast.isEmpty { Text(toast).font(.caption).foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 16).padding(.bottom, 28)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Prompt 实验室").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { finish() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showHistory = true } label: { Image(systemName: "clock.arrow.circlepath") }
                }
            }
            .sheet(item: $draft) { item in
                PromptLabEditSheet(draft: item) { saved in
                    store.upsert(saved); selectedID = saved.id; resetComparison(); toast = "模板已保存"
                }
            }
            .sheet(isPresented: $showHistory) { PromptLabHistorySheet(store: store) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("提示词模板 · A/B 对比").font(.title3.bold())
            Text("选择模板、填充变量，分别运行 A / B 两个版本，留下评分与备注后保存历史。")
                .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
    }

    private func sectionTitle(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).font(.caption).foregroundStyle(.blue)
            Text(title).font(.headline)
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("模板库", systemImage: "square.stack.3d.up")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(store.templates) { t in
                        Button { select(t) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(t.category).font(.caption2).foregroundStyle(.blue)
                                Text(t.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("\(PromptLabText.placeholders(in: t.body).count) 个变量").font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(width: 150, alignment: .leading).padding(12)
                            .background(RoundedRectangle(cornerRadius: 14).fill(.ultraThinMaterial))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(t.id == selected?.id ? Color.blue : Color.clear, lineWidth: 2))
                        }.buttonStyle(.plain)
                    }
                    Button { draft = PromptLabDraft(nil) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus.circle").font(.title2)
                            Text("新建模板").font(.caption)
                        }.frame(width: 100, height: 84)
                        .background(RoundedRectangle(cornerRadius: 14).fill(.ultraThinMaterial))
                    }.buttonStyle(.plain).foregroundStyle(.blue)
                }.padding(.vertical, 2)
            }
        }
    }

    private func templateCard(_ t: PromptLabTemplate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(t.title).font(.headline); Spacer()
                Button { draft = PromptLabDraft(t) } label: { Image(systemName: "square.and.pencil") }
                Button(role: .destructive) { store.deleteTemplate(t.id); selectedID = nil; resetComparison() } label: { Image(systemName: "trash") }
            }
            Text(t.body).font(.caption).foregroundStyle(.secondary).lineLimit(4)
            Text("更新于 \(t.updatedAt.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(.tertiary)
        }.padding(14).background(RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial))
    }

    @ViewBuilder
    private var variableForm: some View {
        if !placeholders.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("变量填充（自动提取 {{占位符}}）", systemImage: "textformat.abc")
                ForEach(placeholders, id: \.self) { key in
                    HStack(spacing: 8) {
                        Text("{{\(key)}}").font(.caption.monospaced()).foregroundStyle(.blue)
                        Spacer()
                        TextField("输入 \(key)", text: Binding(get: { values[key] ?? "" }, set: { values[key] = $0 }))
                            .multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder).frame(maxWidth: 190)
                    }
                }
            }.padding(14).background(RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial))
        }
    }

    private var abSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("A / B 版本对比", systemImage: "square.split.2x1")
            HStack(alignment: .top, spacing: 10) {
                PromptLabABCard(side: "A", prompt: promptA, output: outputA, isRunning: runningA, chosen: chosen == "A",
                                rating: $ratingA, note: $noteA, variant: $variantA,
                                onRun: { Task { @MainActor in await run("A") } }, onChoose: { chosen = "A" })
                PromptLabABCard(side: "B", prompt: promptB, output: outputB, isRunning: runningB, chosen: chosen == "B",
                                rating: $ratingB, note: $noteB, variant: $variantB,
                                onRun: { Task { @MainActor in await run("B") } }, onChoose: { chosen = "B" })
            }
        }
    }

    private var actionRow: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { copyFinal() } label: { Label("复制最终 Prompt", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                Button { saveRecord() } label: { Label("保存对比记录", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
            }
            Text("最终采用版本：\(finalSide)（未选择时默认 A）").font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: - 行为
    private func run(_ side: String) async {
        let isA = side == "A"
        if isA { runningA = true } else { runningB = true }
        let prompt = isA ? promptA : promptB
        let handler: PromptLabAIHandler = isA ? handlerA : handlerB
        let result = await handler(prompt)
        if isA { outputA = result; runningA = false } else { outputB = result; runningB = false }
        toast = "版本 \(side) 运行完成"
    }

    private func copyFinal() {
        UIPasteboard.general.string = chosen == "B" ? promptB : promptA
        toast = "已复制版本 \(finalSide) 的最终 Prompt"
    }

    private func saveRecord() {
        guard let t = selected else { return }
        store.addRecord(PromptLabRecord(templateTitle: t.title, promptA: promptA, promptB: promptB,
                                        outputA: outputA, outputB: outputB, ratingA: ratingA, ratingB: ratingB,
                                        noteA: noteA, noteB: noteB, chosen: chosen))
        toast = "本次对比已保存到历史"
    }

    private func resetComparison() {
        outputA = ""; outputB = ""; ratingA = 0; ratingB = 0
        noteA = ""; noteB = ""; variantA = ""; variantB = ""; chosen = ""; toast = ""
    }

    private func select(_ t: PromptLabTemplate) {
        selectedID = t.id
        var map: [String: String] = [:]
        for key in PromptLabText.placeholders(in: t.body) { map[key] = "" }
        values = map
        resetComparison()
    }

    private func finish() { dismiss(); onFinish?() }
}

// MARK: - A/B 单侧卡片
@MainActor
struct PromptLabABCard: View {
    let side: String
    let prompt: String
    let output: String
    let isRunning: Bool
    let chosen: Bool
    @Binding var rating: Int
    @Binding var note: String
    @Binding var variant: String
    let onRun: () -> Void
    let onChoose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("版本 \(side)", systemImage: side == "A" ? "a.circle.fill" : "b.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(side == "A" ? Color.blue : Color.purple)
                Spacer()
                if chosen {
                    Text("已选").font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.green.opacity(0.18))).foregroundStyle(.green)
                }
            }
            Text(prompt.isEmpty ? "（请先选择模板）" : String(prompt.prefix(120)))
                .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button { onRun() } label: {
                HStack(spacing: 6) {
                    if isRunning { ProgressView().scaleEffect(0.7) }
                    Text(isRunning ? "运行中…" : "运行版本 \(side)")
                }.frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).tint(side == "A" ? Color.blue : Color.purple)
            .disabled(isRunning || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !output.isEmpty {
                Text(output).font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary))
            }
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { i in
                    Button { rating = (rating == i ? 0 : i) } label: {
                        Image(systemName: i <= rating ? "star.fill" : "star").font(.caption)
                            .foregroundStyle(i <= rating ? Color.yellow : Color.gray.opacity(0.5))
                    }.buttonStyle(.plain)
                }
                Spacer()
                Button { onChoose() } label: {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(chosen ? Color.green : Color.gray)
                }.buttonStyle(.plain)
            }
            TextField("版本 \(side) 补充指令（可选）", text: $variant).font(.caption).textFieldStyle(.roundedBorder)
            TextField("评分备注（可选）", text: $note).font(.caption).textFieldStyle(.roundedBorder)
        }.padding(12).background(RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(chosen ? Color.green.opacity(0.6) : Color.clear, lineWidth: 1.5))
    }
}

// MARK: - 新建 / 编辑模板（sheet(item:) 要求 Identifiable）
struct PromptLabDraft: Identifiable {
    let id: UUID
    var title: String
    var body: String
    var category: String

    init(_ template: PromptLabTemplate?) {
        id = template?.id ?? UUID()
        title = template?.title ?? "新模板"
        body = template?.body ?? "请输入 Prompt，用 {{变量名}} 表示可填充变量。"
        category = template?.category ?? "通用"
    }

    var asTemplate: PromptLabTemplate { PromptLabTemplate(id: id, title: title, body: body, category: category) }
}

@MainActor
struct PromptLabEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PromptLabDraft
    let onSave: (PromptLabTemplate) -> Void

    init(draft: PromptLabDraft, onSave: @escaping (PromptLabTemplate) -> Void) {
        _draft = State(initialValue: draft)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("模板名称", text: $draft.title)
                    TextField("分类", text: $draft.category)
                }
                Section("Prompt 正文（用 {{变量名}} 作为占位符）") {
                    TextEditor(text: $draft.body).frame(minHeight: 160)
                }
                Section {
                    Text("已识别变量：\(PromptLabText.placeholders(in: draft.body).joined(separator: "、"))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Button("保存") { onSave(draft.asTemplate); dismiss() }
                        .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("编辑模板").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } } }
        }
    }
}
