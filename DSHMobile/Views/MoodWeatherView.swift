import Foundation
import SwiftUI
import CoreGraphics

@MainActor
struct MoodWeatherView: View {
    @StateObject private var store = MoodWeatherStore()
    @State private var displayedMonth: Date = Date()
    @State private var selectedDateKey: String?
    @State private var showingEditor = false
    @State private var showingReport = false
    @State private var showingExport = false
    @State private var showingImport = false
    @State private var showingClearConfirm = false
    @State private var importText = ""
    @State private var alertMessage: String?
    private let weekdaySymbols = ["日", "一", "二", "三", "四", "五", "六"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    monthHeader
                    weekdayRow
                    calendarGrid
                    if store.records.isEmpty { emptyHint }
                    statisticsSection
                    trendSection
                    keywordSection
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .navigationTitle("心情气象日历").navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingEditor) { editorSheet }
            .sheet(isPresented: $showingReport) { reportSheet }
            .sheet(isPresented: $showingExport) { exportSheet }
            .sheet(isPresented: $showingImport) { importSheet }
            .alert("提示", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("好", role: .cancel) { }
            } message: { Text(alertMessage ?? "") }
            .alert("清空所有记录？", isPresented: $showingClearConfirm) {
                Button("取消", role: .cancel) { }
                Button("清空", role: .destructive) { store.clearAll() }
            } message: { Text("该操作不可恢复，建议先导出备份。") }
        }
    }

    // MARK: - 月份切换
    private var monthHeader: some View {
        HStack {
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            Text(monthTitle).font(.title3.weight(.semibold))
            Spacer()
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
        }
        .buttonStyle(.bordered)
    }
    private var monthTitle: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy'年' M'月'"
        f.locale = Locale(identifier: "zh_CN")
        return f.string(from: displayedMonth)
    }
    private func shiftMonth(_ delta: Int) {
        if let d = Calendar.current.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = d
        }
    }
    private var weekdayRow: some View {
        HStack(spacing: 6) {
            ForEach(weekdaySymbols, id: \.self) { symbol in
                Text(symbol).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 气象日历网格
    private var calendarGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            ForEach(MoodWeatherCalendar.grid(for: displayedMonth)) { cell in calendarCell(cell) }
        }
    }
    private func calendarCell(_ cell: MoodWeatherCalendar.Cell) -> some View {
        let level = cell.dateKey.flatMap { store.records[$0] }?.levelEnum
        return VStack(spacing: 3) {
            if let day = cell.day {
                Text("\(day)").font(.caption2)
                    .foregroundStyle(level == nil ? Color.primary : Color.white)
            }
            if let level = level {
                Image(systemName: level.symbol).font(.system(size: 18)).foregroundStyle(.white)
            } else if cell.day != nil {
                Image(systemName: "circle.dashed").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(cellBackground(level: level)).clipShape(RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .onTapGesture {
            if let key = cell.dateKey { selectedDateKey = key; showingEditor = true }
        }
    }
    private func cellBackground(level: MoodWeatherLevel?) -> Color {
        guard let level = level else { return Color(.systemGray5) }
        return level.color
    }
    private var emptyHint: some View {
        VStack(spacing: 6) {
            Image(systemName: "cloud.sun.fill").font(.largeTitle).foregroundStyle(.orange)
            Text("还没有心情记录").font(.headline)
            Text("点按日历中的任意日期，记下今天的心情吧。")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding().background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 统计面板
    private var statisticsSection: some View {
        let stats = MoodWeatherStatistics.calculate(records: Array(store.records.values), monthDate: displayedMonth)
        return VStack(alignment: .leading, spacing: 12) {
            Text("本月统计").font(.headline)
            HStack(spacing: 12) {
                statCard(title: "记录天数", value: "\(stats.recordCount)")
                statCard(title: "连续记录", value: "\(stats.streak) 天")
                statCard(title: "平均指数", value: String(format: "%.1f", stats.average))
            }
            distributionBars(stats: stats)
        }
    }
    private func statCard(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.semibold))
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10).background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    private func distributionBars(stats: MoodWeatherStatistics) -> some View {
        let maxCount = Swift.max(stats.distribution.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(MoodWeatherLevel.allCases) { level in
                VStack(spacing: 4) {
                    Text("\(stats.distribution[level.rawValue - 1])")
                        .font(.caption2).foregroundStyle(.secondary)
                    Rectangle().fill(level.color)
                        .frame(height: barHeight(count: stats.distribution[level.rawValue - 1], maxCount: maxCount))
                        .frame(maxWidth: .infinity)
                    Image(systemName: level.symbol).font(.caption)
                }
            }
        }
        .frame(height: 130)
    }
    private func barHeight(count: Int, maxCount: Int) -> CGFloat {
        guard maxCount > 0 else { return 2 }
        return Swift.max(2, CGFloat(count) / CGFloat(maxCount) * 90)
    }

    // MARK: - 近 30 天折线
    private var trendSection: some View {
        let stats = MoodWeatherStatistics.calculate(records: Array(store.records.values), monthDate: displayedMonth)
        return VStack(alignment: .leading, spacing: 12) {
            Text("近 30 天情绪波动").font(.headline)
            trendChart(points: stats.trend)
            HStack(spacing: 4) {
                Image(systemName: "info.circle").font(.caption)
                Text("纵轴为心情等级 1-5，空缺日期不计入折线。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private func trendChart(points: [MoodWeatherTrendPoint]) -> some View {
        GeometryReader { geo in
            ZStack {
                Path { path in
                    for guide in [1, 2, 3, 4, 5] {
                        let y = geo.size.height - CGFloat(guide) / 5.0 * geo.size.height
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                }
                .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
                Path { path in
                    guard points.count >= 2 else { return }
                    for (i, point) in points.enumerated() {
                        let x = geo.size.width * CGFloat(i) / CGFloat(points.count - 1)
                        let y = geo.size.height - CGFloat(point.value) / 5.0 * geo.size.height
                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .stroke(MoodWeatherLevel.clear.color, lineWidth: 2.5)
            }
        }
        .frame(height: 150).background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 关键词云
    private var keywordSection: some View {
        let words = MoodWeatherKeywordCloud.topWords(from: Array(store.records.values), limit: 12)
        return VStack(alignment: .leading, spacing: 12) {
            Text("心情关键词云").font(.headline)
            if words.isEmpty {
                Text("写下带关键词的备注后，这里会自动汇总。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                    ForEach(words) { item in
                        Text(item.word)
                            .font(.system(size: CGFloat(11 + Swift.min(item.count, 5) * 2)))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color.accentColor.opacity(0.12)).clipShape(Capsule())
                    }
                }
            }
        }
    }

    // MARK: - 工具栏与弹层
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { showingReport = true } label: { Label("周报", systemImage: "doc.text") }
                Button { showingExport = true } label: { Label("导出 JSON", systemImage: "square.and.arrow.up") }
                Button { showingImport = true } label: { Label("导入 JSON", systemImage: "square.and.arrow.down") }
                Divider()
                Button(role: .destructive) { showingClearConfirm = true } label: {
                    Label("清空数据", systemImage: "trash")
                }
            } label: { Image(systemName: "ellipsis.circle") }
        }
    }
    private var editorSheet: some View {
        let key = selectedDateKey ?? MoodWeatherDateHelper.key(for: Date())
        let existing = store.records[key] != nil
        let onDelete: (() -> Void)? = existing ? { self.deleteRecord(key: key) } : nil
        return MoodWeatherEditorView(dateKey: key, initial: store.records[key],
                                     onSave: { record in self.saveRecord(record) }, onDelete: onDelete)
    }
    private func saveRecord(_ record: MoodWeatherRecord) {
        store.upsert(record)
        showingEditor = false
    }
    private func deleteRecord(key: String) {
        store.delete(dateKey: key)
        showingEditor = false
    }
    private var reportSheet: some View {
        let text = MoodWeatherWeeklyReport.generate(records: Array(store.records.values), weekOf: Date())
        return NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(text).font(.body).textSelection(.enabled)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                ShareLink(item: text) { Label("分享 / 复制周报", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.borderedProminent)
            }
            .padding().navigationTitle("本周心情周报").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { showingReport = false } } }
        }
    }
    private var exportSheet: some View {
        let json = store.exportJSON()
        return NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("共 \(store.records.count) 条记录，可复制下方 JSON 备份。")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: .constant(json)).font(.system(size: 12, design: .monospaced))
                    .frame(minHeight: 260).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(.systemGray4)))
                ShareLink(item: json) { Label("分享 / 复制 JSON", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.borderedProminent)
            }
            .padding().navigationTitle("导出数据").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { showingExport = false } } }
        }
    }
    private var importSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("粘贴之前导出的 JSON，导入将覆盖当前所有记录。")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $importText).font(.system(size: 12, design: .monospaced))
                    .frame(minHeight: 260).overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(.systemGray4)))
                Button("导入并覆盖") {
                    if store.importJSON(importText) {
                        importText = ""
                        showingImport = false
                    } else {
                        alertMessage = "JSON 格式无法识别，请检查后重试。"
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding().navigationTitle("导入数据").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("取消") { showingImport = false } } }
        }
    }
}

// MARK: - 记录编辑弹层
@MainActor
struct MoodWeatherEditorView: View {
    let dateKey: String
    let initial: MoodWeatherRecord?
    let onSave: (MoodWeatherRecord) -> Void
    let onDelete: (() -> Void)?
    @State private var level: Int
    @State private var tags: [String]
    @State private var note: String
    @Environment(\.dismiss) private var dismiss
    private let presetTags = ["工作", "人际", "健康", "学习", "生活", "其他"]

    init(dateKey: String, initial: MoodWeatherRecord?,
         onSave: @escaping (MoodWeatherRecord) -> Void, onDelete: (() -> Void)?) {
        self.dateKey = dateKey
        self.initial = initial
        self.onSave = onSave
        self.onDelete = onDelete
        _level = State(initialValue: initial?.level ?? 3)
        _tags = State(initialValue: initial?.tags ?? [])
        _note = State(initialValue: initial?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("日期") { Text(dateLabel).foregroundStyle(.secondary) }
                Section("今天的心情") {
                    Picker("心情等级", selection: $level) {
                        ForEach(MoodWeatherLevel.allCases) { item in
                            Label(item.title, systemImage: item.symbol).tag(item.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("标签（可多选）") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 8)], spacing: 8) {
                        ForEach(presetTags, id: \.self) { tag in
                            Button { toggle(tag) } label: {
                                Text(tag).font(.subheadline).padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(tags.contains(tag)
                                                ? Color.accentColor.opacity(0.2) : Color(.systemGray5))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("一句话备注") {
                    TextField("写下此刻的想法…", text: $note, axis: .vertical).lineLimit(3...6)
                }
                if onDelete != nil {
                    Section { Button("删除这天的记录", role: .destructive) { onDelete?() } }
                }
            }
            .navigationTitle(initial == nil ? "新增记录" : "编辑记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("保存") { commit() } }
            }
        }
    }
    private var dateLabel: String {
        guard let d = MoodWeatherDateHelper.date(fromKey: dateKey) else { return dateKey }
        let f = DateFormatter()
        f.dateFormat = "yyyy'年'M'月'd'日'"
        f.locale = Locale(identifier: "zh_CN")
        return f.string(from: d)
    }
    private func toggle(_ tag: String) {
        if let i = tags.firstIndex(of: tag) { tags.remove(at: i) }
        else { tags.append(tag) }
    }
    private func commit() {
        let record = MoodWeatherRecord(dateKey: dateKey, level: level, tags: tags, note: note)
        onSave(record)
    }
}
