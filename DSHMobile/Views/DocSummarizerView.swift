import SwiftUI
import UIKit

struct DocSummarizerView: View {
    @State private var inputText = ""
    @State private var result: DocSummaryResult?
    @State private var length: DocSummaryLength = .medium
    @State private var useAI = false
    @State private var isProcessing = false
    @State private var history: [DocSummaryRecord] = []
    @State private var showHistory = false
    @State private var toastMessage = ""
    @State private var showToast = false

    private let core = DocSummarizerCore.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    inputCard
                    controlCard
                    generateButton
                    if let result { resultCard(result) } else { emptyCard }
                }
                .padding(16)
            }
            .background(backgroundGradient.ignoresSafeArea())
            .navigationTitle("文档摘要工作台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        history = core.loadHistory()
                        showHistory = true
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                }
            }
            .sheet(isPresented: $showHistory) { historySheet }
            .onAppear { history = core.loadHistory() }
            .overlay { toastOverlay }
        }
    }

    // MARK: 顶部 / 输入 / 设置

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "doc.text.magnifyingglass").font(.title2)
                Text("文档摘要工作台").font(.title3.bold())
            }.foregroundStyle(.white)
            Text("粘贴长文本，本地抽取要点，可选 AI 增强")
                .font(.subheadline).foregroundStyle(.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(LinearGradient(colors: [.blue, .purple],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("原文输入", systemImage: "square.and.pencil").font(.headline)
                Spacer()
                Button { pasteFromClipboard() } label: {
                    Label("粘贴", systemImage: "doc.on.clipboard").font(.caption)
                }
                .buttonStyle(.bordered).controlSize(.small)
            }
            TextEditor(text: $inputText)
                .frame(minHeight: 150)
                .padding(8)
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.gray.opacity(0.25), lineWidth: 1))
            HStack {
                Text("字数：\(inputCharCount)")
                Spacer()
                Text("约 \(estimatedSentences) 句")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(cardBackground)
    }

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("摘要设置", systemImage: "slider.horizontal.3").font(.headline)
            Picker("摘要长度", selection: $length) {
                ForEach(DocSummaryLength.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            Toggle(isOn: $useAI) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 增强（可选）")
                    Text("联网生成摘要，失败自动降级本地")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private var generateButton: some View {
        Button { Task { await generate() } } label: {
            HStack(spacing: 8) {
                if isProcessing { ProgressView().tint(.white) }
                Image(systemName: "wand.and.stars")
                Text(isProcessing ? "正在生成..." : "生成摘要").fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(LinearGradient(colors: [.blue, .indigo],
                                       startPoint: .leading, endPoint: .trailing))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isProcessing)
        .animation(.spring(response: 0.3), value: isProcessing)
    }

    // MARK: 结果区

    private func resultCard(_ r: DocSummaryResult) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("摘要结果", systemImage: "doc.text").font(.headline)
                Spacer()
                if r.usedAI {
                    Label("AI 增强", systemImage: "sparkles")
                        .font(.caption).foregroundStyle(.purple)
                } else {
                    Label("本地抽取", systemImage: "cpu")
                        .font(.caption).foregroundStyle(.blue)
                }
            }
            if let notice = r.notice {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(notice)
                }
                .font(.caption).foregroundStyle(.orange)
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            HStack(spacing: 12) {
                statView("字数", "\(r.wordCount)")
                statView("句数", "\(r.sentenceCount)")
                statView("关键词", "\(r.keywords.count)")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("摘要正文").font(.subheadline.bold())
                Text(r.summary).font(.body).fixedSize(horizontal: false, vertical: true)
            }
            if !r.bullets.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("要点列表").font(.subheadline.bold())
                    ForEach(Array(r.bullets.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•").foregroundStyle(.blue)
                            Text(item).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if !r.keywords.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("关键词").font(.subheadline.bold())
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(r.keywords, id: \.self) { keyword in
                                Text(keyword).font(.caption)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Color.blue.opacity(0.12))
                                    .foregroundStyle(.blue)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
            Button { copyResult() } label: {
                Label("一键复制摘要", systemImage: "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(14)
        .background(cardBackground)
        .animation(.spring(response: 0.3), value: r.summary)
    }

    private func statView(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 36)).foregroundStyle(.blue.opacity(0.6))
            Text("粘贴一段长文本，点击「生成摘要」")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 30)
        .background(cardBackground)
    }

    // MARK: 历史记录

    private var historySheet: some View {
        NavigationStack {
            List {
                if history.isEmpty {
                    Text("暂无历史记录").foregroundStyle(.secondary)
                } else {
                    ForEach(history) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(record.title).font(.headline)
                                Spacer()
                                if record.usedAI {
                                    Image(systemName: "sparkles")
                                        .font(.caption).foregroundStyle(.purple)
                                }
                            }
                            Text(formatDate(record.createdAt))
                                .font(.caption).foregroundStyle(.secondary)
                            Text(record.summary).font(.caption).lineLimit(2)
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { restore(record); showHistory = false }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { deleteRecord(record) } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("历史记录")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { core.clearHistory(); history = [] }
                }
            }
        }
    }

    // MARK: 样式与工具

    private var inputCharCount: Int {
        inputText.filter { $0.isLetter || $0.isNumber }.count
    }

    private var estimatedSentences: Int {
        let t = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return 0 }
        return t.filter { "。！？；!?;\n".contains($0) }.count + 1
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground))
    }

    private var backgroundGradient: some View {
        LinearGradient(colors: [Color(.systemGroupedBackground), Color.blue.opacity(0.08)],
                       startPoint: .top, endPoint: .bottom)
    }

    private var toastOverlay: some View {
        VStack {
            Spacer()
            if showToast {
                Text(toastMessage).font(.subheadline)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color.black.opacity(0.78))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .padding(.bottom, 30)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3), value: showToast)
        .allowsHitTesting(false)
    }

    private func pasteFromClipboard() {
        if let text = UIPasteboard.general.string {
            inputText = text
            triggerToast("已从剪贴板粘贴")
        } else {
            triggerToast("剪贴板中没有文本")
        }
    }

    private func generate() async {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isProcessing = true
        defer { isProcessing = false }
        let generated = await core.summarize(text: text, length: length, useAI: useAI)
        result = generated
        let record = DocSummaryRecord(
            title: String(text.prefix(20)),
            createdAt: Date(),
            fullText: text,
            summary: generated.summary,
            bullets: generated.bullets,
            keywords: generated.keywords,
            wordCount: generated.wordCount,
            sentenceCount: generated.sentenceCount,
            level: length.rawValue,
            usedAI: generated.usedAI
        )
        core.saveRecord(record)
        history = core.loadHistory()
        triggerToast(generated.usedAI ? "AI 摘要已生成" : "本地摘要已生成")
    }

    private func copyResult() {
        guard let r = result else { return }
        var lines: [String] = ["摘要：" + r.summary]
        if !r.bullets.isEmpty {
            lines.append("要点：")
            lines.append(contentsOf: r.bullets.map { "• " + $0 })
        }
        if !r.keywords.isEmpty {
            lines.append("关键词：" + r.keywords.joined(separator: "、"))
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        triggerToast("摘要已复制到剪贴板")
    }

    private func restore(_ record: DocSummaryRecord) {
        inputText = record.fullText
        result = DocSummaryResult(
            summary: record.summary,
            bullets: record.bullets,
            keywords: record.keywords,
            wordCount: record.wordCount,
            sentenceCount: record.sentenceCount,
            usedAI: record.usedAI,
            notice: nil
        )
    }

    private func deleteRecord(_ record: DocSummaryRecord) {
        core.deleteRecord(id: record.id)
        history = core.loadHistory()
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private func triggerToast(_ message: String) {
        toastMessage = message
        showToast = true
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            showToast = false
        }
    }
}
