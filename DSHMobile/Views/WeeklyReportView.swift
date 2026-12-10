import SwiftUI
import UIKit

private enum WeeklySheet: Identifiable {
    case entry(WorkEntry?), preview(String), archive
    var id: String {
        switch self {
        case .entry(let e): return "entry-" + (e?.id.uuidString ?? "new")
        case .preview: return "preview"
        case .archive: return "archive"
        }
    }
}

// MARK: - 主视图

struct WeeklyReportView: View {
    @StateObject private var core = WeeklyReportCore()
    @State private var weekOffset = 0
    @State private var filter: WorkCategory? = nil
    @State private var sheet: WeeklySheet? = nil

    private var weekStart: Date {
        let base = Calendar.current.date(byAdding: .weekOfYear, value: weekOffset, to: Date()) ?? Date()
        return WeeklyReportCore.startOfWeek(base)
    }
    private var filteredEntries: [WorkEntry] {
        let all = core.entries(inWeekOf: weekStart)
        guard let selected = filter else { return all }
        return all.filter { $0.category == selected }
    }

    var body: some View {
        NavigationStack {
            List {
                Section { weekSwitcher }
                Section("本周统计") { statsRow }
                Section("分类筛选") { filterChips }
                Section {
                    if filteredEntries.isEmpty { emptyState } else {
                        ForEach(filteredEntries) { entry in
                            entryRow(entry).contentShape(Rectangle()).onTapGesture { sheet = .entry(entry) }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) { core.deleteEntry(id: entry.id) } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                        }
                    }
                } header: { Text("工作条目 · \(filteredEntries.count) 条") }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("AI 周报工作台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: { sheet = .archive }) { Label("存档", systemImage: "archivebox") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        Button(action: { sheet = .preview(core.generateMarkdown(forWeekOf: weekStart)) }) {
                            Label("生成周报", systemImage: "doc.text")
                        }
                        Button(action: { sheet = .entry(nil) }) { Label("记录", systemImage: "plus") }
                    }
                }
            }
            .sheet(item: $sheet) { destination in
                switch destination {
                case .entry(let entry):
                    EntryEditorView(entry: entry, core: core) { saved in
                        core.updateEntry(saved); sheet = nil
                    } onDelete: { id in
                        core.deleteEntry(id: id); sheet = nil
                    }
                case .preview(let markdown):
                    ReportPreviewView(initialText: markdown, core: core, weekStart: weekStart)
                case .archive:
                    ArchiveView(core: core)
                }
            }
        }
    }

    // MARK: 周切换 / 统计 / 筛选

    private var weekSwitcher: some View {
        let start = weekStart
        let end = WeeklyReportCore.date(byAddingDays: 6, to: start)
        return HStack(spacing: 10) {
            Button(action: { withAnimation(.spring) { weekOffset -= 1 } }) {
                Image(systemName: "chevron.left").font(.headline)
            }.frame(width: 34, height: 34).background(Color(.tertiarySystemFill)).cornerRadius(10)
            VStack(spacing: 2) {
                Text("\(WeeklyReportCore.shortDate(start)) - \(WeeklyReportCore.shortDate(end))").font(.headline)
                Text(tipText).font(.caption2).foregroundColor(.secondary)
            }.frame(maxWidth: .infinity)
            if weekOffset != 0 {
                Button(action: { withAnimation(.spring) { weekOffset = 0 } }) {
                    Text("本周").font(.caption).padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.12)).foregroundColor(.accentColor).cornerRadius(10)
                }
            }
            Button(action: { withAnimation(.spring) { weekOffset += 1 } }) {
                Image(systemName: "chevron.right").font(.headline)
            }.frame(width: 34, height: 34).background(Color(.tertiarySystemFill)).cornerRadius(10)
        }.padding(.vertical, 4)
    }

    private var tipText: String {
        weekOffset == 0 ? "本周" : (weekOffset < 0 ? "\(abs(weekOffset)) 周前" : "\(weekOffset) 周后")
    }

    private var statsRow: some View {
        let stats = core.stats(forWeekOf: weekStart)
        return HStack(spacing: 10) {
            statCard("本周条目", "\(stats.total)", "doc.badge.plus", [.blue.opacity(0.85), .blue])
            statCard("完成率", "\(Int(stats.completionRate))%", "checkmark.seal.fill", [.green.opacity(0.85), .green])
            statCard("连续记录", "\(core.streakDays())天", "flame.fill", [.orange.opacity(0.85), .orange])
        }
    }

    private func statCard(_ title: String, _ value: String, _ icon: String, _ colors: [Color]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.caption).opacity(0.9)
            Spacer(minLength: 2)
            Text(value).font(.system(size: 19, weight: .bold, design: .rounded))
            Text(title).font(.caption2).opacity(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .padding(10).foregroundColor(.white)
        .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        .cornerRadius(14)
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("全部", filter == nil) { filter = nil }
                ForEach(WorkCategory.allCases) { category in
                    chip(category.rawValue, filter == category) {
                        filter = (filter == category) ? nil : category
                    }
                }
            }.padding(.vertical, 2)
        }
    }

    private func chip(_ title: String, _ selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caption).fontWeight(selected ? .semibold : .regular)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(selected ? Color.accentColor : Color(.tertiarySystemFill))
                .foregroundColor(selected ? .white : .primary).cornerRadius(14)
        }.buttonStyle(.plain)
    }

    // MARK: 条目行 / 空状态

    private func entryRow(_ entry: WorkEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: entry.category.icon).foregroundColor(categoryColor(entry.category))
                .font(.system(size: 18))
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.content).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text(entry.category.rawValue).font(.caption2).padding(.horizontal, 7).padding(.vertical, 3)
                        .background(categoryColor(entry.category).opacity(0.12))
                        .foregroundColor(categoryColor(entry.category)).cornerRadius(7)
                    Text("\(WeeklyReportCore.weekday(entry.date)) \(WeeklyReportCore.shortDate(entry.date))")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 0)
        }.padding(.vertical, 4)
    }

    private func categoryColor(_ category: WorkCategory) -> Color {
        switch category {
        case .completed: return .green
        case .inProgress: return .blue
        case .issue: return .red
        case .plan: return .purple
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar.badge.plus").font(.system(size: 38)).foregroundColor(.secondary)
            Text("本周还没有记录，点右上角「记录」添加一条吧")
                .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 36)
    }
}

// MARK: - 条目编辑

private struct EntryEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WorkEntry
    let core: WeeklyReportCore
    let onSave: (WorkEntry) -> Void
    let onDelete: (UUID) -> Void
    private let isNew: Bool

    init(entry: WorkEntry?, core: WeeklyReportCore,
         onSave: @escaping (WorkEntry) -> Void, onDelete: @escaping (UUID) -> Void) {
        self._draft = State(initialValue: entry ?? WorkEntry())
        self.core = core
        self.onSave = onSave
        self.onDelete = onDelete
        self.isNew = (entry == nil)
    }

    private var canSave: Bool {
        !draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("日期") {
                    DatePicker("记录日期", selection: $draft.date, displayedComponents: .date)
                }
                Section("分类") {
                    HStack(spacing: 8) {
                        ForEach(WorkCategory.allCases) { category in
                            Button(action: { draft.category = category }) {
                                Text(category.rawValue).font(.caption).padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(draft.category == category ? Color.accentColor : Color(.tertiarySystemFill))
                                    .foregroundColor(draft.category == category ? .white : .primary).cornerRadius(12)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Section("内容") {
                    TextEditor(text: $draft.content).frame(minHeight: 120)
                }
                if !isNew {
                    Section {
                        Button(role: .destructive) { onDelete(draft.id) } label: {
                            Label("删除这条记录", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "新增记录" : "编辑记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") { onSave(draft) }.disabled(!canSave)
                }
            }
        }
    }
}

// MARK: - 周报预览

private struct ReportPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    let initialText: String
    let core: WeeklyReportCore
    let weekStart: Date
    @State private var text: String
    @State private var isPolishing = false
    @State private var statusMessage = ""
    @State private var toastMessage = ""

    init(initialText: String, core: WeeklyReportCore, weekStart: Date) {
        self.initialText = initialText
        self.core = core
        self.weekStart = weekStart
        self._text = State(initialValue: initialText)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !statusMessage.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: isPolishing ? "ellipsis.circle" : "info.circle")
                        Text(statusMessage).font(.caption)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground))
                }
                ScrollView {
                    Text(text).font(.system(.footnote, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                Divider()
                actionBar
                    .overlay(alignment: .top) {
                        if !toastMessage.isEmpty {
                            Text(toastMessage).font(.caption).padding(.horizontal, 14).padding(.vertical, 8)
                                .background(.ultraThinMaterial).cornerRadius(14).transition(.opacity)
                        }
                    }
            }
            .navigationTitle("周报预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    ShareLink(item: text) { Label("分享", systemImage: "square.and.arrow.up") }
                }
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button(action: polish) {
                Label(isPolishing ? "润色中…" : "AI 润色", systemImage: "sparkles")
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Color.purple.opacity(0.12)).foregroundColor(.purple).cornerRadius(10)
            }.disabled(isPolishing)
            Button(action: copyText) {
                Label("复制", systemImage: "doc.on.doc")
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Color(.tertiarySystemFill)).foregroundColor(.primary).cornerRadius(10)
            }
            Button(action: archiveReport) {
                Label("存档", systemImage: "archivebox")
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.12)).foregroundColor(.accentColor).cornerRadius(10)
            }
        }.padding(12)
    }

    private func polish() {
        guard !isPolishing else { return }
        isPolishing = true
        statusMessage = "正在请求 AI 润色…"
        Task { @MainActor in
            let source = self.text
            let result = await core.polish(source)
            self.text = result.text
            self.statusMessage = result.usedAI ? "AI 润色完成" : "AI 失败，已用本地结果"
            self.isPolishing = false
        }
    }

    private func copyText() {
        UIPasteboard.general.string = text
        showToast("已复制到剪贴板")
    }

    private func archiveReport() {
        let stats = core.stats(forWeekOf: weekStart)
        let end = WeeklyReportCore.date(byAddingDays: 6, to: weekStart)
        let report = WeekReport(
            weekStart: weekStart,
            title: "工作周报（\(WeeklyReportCore.shortDate(weekStart)) - \(WeeklyReportCore.shortDate(end))）",
            markdown: text,
            entryCount: stats.total,
            usedAI: statusMessage == "AI 润色完成"
        )
        core.saveToArchive(report)
        showToast("已存入历史周报")
    }

    private func showToast(_ message: String) {
        withAnimation(.spring) { toastMessage = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation(.spring) { toastMessage = "" }
        }
    }
}

// MARK: - 历史存档

private struct ArchiveView: View {
    @Environment(\.dismiss) private var dismiss
    let core: WeeklyReportCore
    @State private var selected: WeekReport? = nil

    private var sortedReports: [WeekReport] {
        core.archive.sorted { $0.weekStart > $1.weekStart }
    }

    var body: some View {
        NavigationStack {
            List {
                if sortedReports.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "archivebox").font(.system(size: 38)).foregroundColor(.secondary)
                        Text("暂无历史周报，在预览页点「存档」即可保存")
                            .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    ForEach(sortedReports) { report in
                        HStack(spacing: 10) {
                            Image(systemName: report.usedAI ? "sparkles" : "doc.text")
                                .foregroundColor(report.usedAI ? .purple : .accentColor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(report.title.isEmpty ? "周报" : report.title).font(.subheadline)
                                Text("\(report.entryCount) 条记录 · \(WeeklyReportCore.shortDate(report.generatedAt)) 生成")
                                    .font(.caption2).foregroundColor(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                        }
                        .contentShape(Rectangle()).onTapGesture { selected = report }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) { core.deleteArchive(id: report.id) } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("历史周报")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() } }
            }
            .sheet(item: $selected) { report in ReportReadView(report: report) }
        }
    }
}

private struct ReportReadView: View {
    @Environment(\.dismiss) private var dismiss
    let report: WeekReport

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(report.markdown).font(.system(.footnote, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle(report.title.isEmpty ? "周报详情" : report.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    ShareLink(item: report.markdown) { Label("分享", systemImage: "square.and.arrow.up") }
                }
            }
        }
    }
}
