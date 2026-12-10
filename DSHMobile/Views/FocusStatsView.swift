import SwiftUI
import Foundation

// MARK: - 专注统计看板 FocusStatsView
//
// 无参构造：FocusStatsView()，内部 @StateObject private var core = FocusStatsCore.shared。
// 纯 SwiftUI + Foundation，无第三方库、无预览宏、无新系统裸 API、无 Canvas 绘字。
// Canvas 仅绘制路径 / 形状，with: 使用 .color(...)；文字一律以 Text 叠加。

struct FocusStatsView: View {
    @StateObject private var core = FocusStatsCore.shared

    @State private var period: FocusStatsPeriod = .week
    @State private var searchText = ""
    @State private var categoryFilter = "all"
    @State private var showingAdd = false
    @State private var editingSession: FocusStatsSession? = nil
    @State private var showingGoal = false
    @State private var showingClearConfirm = false

    private var periodSessions: [FocusStatsSession] {
        core.sessions(for: period)
    }

    private var visibleSessions: [FocusStatsSession] {
        core.search(searchText, categoryRaw: categoryFilter, in: period)
    }

    private var filterOptions: [(key: String, label: String)] {
        var options: [(key: String, label: String)] = [(key: "all", label: "全部")]
        for cat in FocusStatsCategory.allCases {
            options.append((key: cat.rawValue, label: cat.label))
        }
        return options
    }

    private var heatLookup: [String: Int] {
        var map: [String: Int] = [:]
        for cell in core.heatmapCells() {
            map[cell.id] = cell.minutes
        }
        return map
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    periodSection
                    summarySection
                    goalSection
                    categorySection
                    heatmapSection
                    trendSection
                    sessionsSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("专注统计")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            showingGoal = true
                        } label: {
                            Image(systemName: "target")
                        }
                        Button {
                            showingAdd = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                        }
                    }
                }
            }
            .sheet(isPresented: $showingAdd) {
                FocusStatsSessionEditor(core: core, session: nil)
            }
            .sheet(item: $editingSession) { session in
                FocusStatsSessionEditor(core: core, session: session)
            }
            .sheet(isPresented: $showingGoal) {
                FocusStatsGoalEditor(core: core)
            }
            .alert("清空所有专注会话？", isPresented: $showingClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearAll()
                }
            } message: {
                Text("此操作不可撤销，本地记录的会话将被全部移除。")
            }
        }
    }

    // MARK: 周期选择

    private var periodSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("统计周期").font(.caption).foregroundStyle(.secondary)
            Picker("周期", selection: $period) {
                ForEach(FocusStatsPeriod.allCases, id: \.self) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(12)
        .background(cardBackground)
    }

    // MARK: 概览卡片

    private var summarySection: some View {
        let total = core.totalMinutes(periodSessions)
        let count = periodSessions.count
        let avg = core.averageMinutes(periodSessions)
        let longest = core.longestSession(for: period)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("专注概览", systemImage: "chart.bar.xaxis")
                    .font(.headline)
                Spacer()
                Text(period.label).font(.caption).foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                statTile(title: "总时长", value: formatHours(total),
                         systemImage: "clock.fill", color: focusColor(.coding))
                statTile(title: "会话数", value: "\(count)",
                         systemImage: "number", color: focusColor(.study))
            }
            HStack(spacing: 12) {
                statTile(title: "平均时长", value: "\(Int(avg)) 分",
                         systemImage: "chart.bar.fill", color: focusColor(.reading))
                statTile(title: "最长会话", value: longest.map { "\($0.durationMinutes) 分" } ?? "—",
                         systemImage: "flame.fill", color: focusColor(.design))
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private func statTile(title: String, value: String, systemImage: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: systemImage).font(.caption)
                Text(title).font(.caption)
            }
            .foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 目标达成

    private var goalSection: some View {
        let dailyRatio = min(1, max(0, core.dailyAchievement()))
        let weeklyRatio = min(1, max(0, core.weeklyAchievement()))
        let todayMinutes = core.totalMinutes(core.sessions(for: .today))
        let weekMinutes = core.totalMinutes(core.sessions(for: .week))

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("目标达成", systemImage: "target")
                    .font(.headline)
                Spacer()
                Button("编辑目标") { showingGoal = true }
                    .font(.caption)
            }

            goalRow(title: "每日目标",
                    ratio: dailyRatio,
                    detail: "\(todayMinutes) / \(core.goal.dailyTargetMinutes) 分钟",
                    color: focusColor(.coding))
            goalRow(title: "每周目标",
                    ratio: weeklyRatio,
                    detail: "\(weekMinutes) / \(core.goal.weeklyTargetMinutes) 分钟",
                    color: focusColor(.study))
        }
        .padding(14)
        .background(cardBackground)
    }

    private func goalRow(title: String, ratio: Double, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text("\(Int(ratio * 100))%").font(.caption.weight(.semibold)).foregroundStyle(color)
            }
            ProgressView(value: ratio)
                .tint(color)
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
    }

    // MARK: 分类占比环形图

    private var categorySection: some View {
        let slices = core.categorySlices(for: period)
        let total = slices.reduce(0) { $0 + $1.minutes }

        return VStack(alignment: .leading, spacing: 12) {
            Label("分类占比", systemImage: "chart.pie.fill")
                .font(.headline)

            if slices.isEmpty {
                emptyHint("当前周期还没有专注记录")
            } else {
                HStack(spacing: 16) {
                    ZStack {
                        donutCanvas(slices: slices)
                            .frame(width: 150, height: 150)
                        VStack(spacing: 2) {
                            Text(formatHours(total)).font(.title3.weight(.bold))
                            Text("累计").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 150, height: 150)

                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(slices) { slice in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(focusColor(slice.category))
                                    .frame(width: 9, height: 9)
                                Text(slice.category.label)
                                    .font(.caption)
                                Spacer()
                                Text("\(Int(slice.ratio * 100))%")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private func donutCanvas(slices: [FocusStatsCategorySlice]) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 10
            let thickness = radius * 0.42
            var startDegrees = -90.0
            for slice in slices {
                let sweep = slice.ratio * 360.0
                let endDegrees = startDegrees + sweep
                var path = Path()
                path.addArc(center: center,
                            radius: radius,
                            startAngle: .degrees(startDegrees),
                            endAngle: .degrees(endDegrees),
                            clockwise: false)
                context.stroke(path,
                               with: .color(self.focusColor(slice.category)),
                               lineWidth: thickness)
                startDegrees = endDegrees
            }
        }
    }

    // MARK: 时段热力分布

    private var heatmapSection: some View {
        let cells = core.heatmapCells()
        let lookup = heatLookup
        let slotLabels = ["0-4", "4-8", "8-12", "12-16", "16-20", "20-24"]

        return VStack(alignment: .leading, spacing: 10) {
            Label("时段热力（近 7 天）", systemImage: "grid")
                .font(.headline)

            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .trailing, spacing: 6) {
                    ForEach(slotLabels, id: \.self) { label in
                        Text(label)
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                            .frame(height: 22)
                    }
                }
                ForEach(0..<7, id: \.self) { dayOffset in
                    VStack(spacing: 6) {
                        ForEach(0..<6, id: \.self) { slot in
                            let minutes = lookup["\(dayOffset)-\(slot)"] ?? 0
                            let cell = cells.first { $0.dayOffset == dayOffset && $0.slot == slot }
                            RoundedRectangle(cornerRadius: 4)
                                .fill(heatColor(level: cell?.level ?? 0))
                                .frame(height: 22)
                                .overlay(
                                    Text(minutes > 0 ? "\(minutes)" : "")
                                        .font(.system(size: 8, weight: .medium))
                                        .foregroundStyle((cell?.level ?? 0) >= 3 ? Color.white : Color.primary)
                                )
                        }
                        Text(dayOffset == 0 ? "今" : "\(dayOffset)前")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(spacing: 4) {
                Text("少").font(.caption2).foregroundStyle(.secondary)
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(heatColor(level: level))
                        .frame(width: 16, height: 10)
                }
                Text("多").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private func heatColor(level: Int) -> Color {
        switch level {
        case 0: return Color(focusHex: "E9EDF2")
        case 1: return Color(focusHex: "CFE3FF")
        case 2: return Color(focusHex: "8DBBFF")
        case 3: return Color(focusHex: "4E90F5")
        default: return Color(focusHex: "1E5FD0")
        }
    }

    // MARK: 趋势对比

    private var trendSection: some View {
        let points = core.trendPoints(days: 7)
        let comparison = core.trendComparison()
        let maxMinutes = max(1, points.map { $0.minutes }.max() ?? 1)
        let deltaText = String(format: "%+.0f%%", comparison.delta * 100)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("近 7 天趋势", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.headline)
                Spacer()
                Text(deltaText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(comparison.delta >= 0 ? Color(focusHex: "00A878") : .red)
            }

            trendCanvas(points: points, maxMinutes: maxMinutes)
                .frame(height: 110)

            HStack(spacing: 0) {
                ForEach(points) { point in
                    Text(point.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            HStack {
                Text("本周 \(comparison.current) 分")
                    .font(.caption)
                Text("上周 \(comparison.previous) 分")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private func trendCanvas(points: [FocusStatsDayPoint], maxMinutes: Int) -> some View {
        Canvas { context, size in
            let count = max(1, points.count)
            let slotWidth = size.width / CGFloat(count)
            for (index, point) in points.enumerated() {
                let ratio = CGFloat(point.minutes) / CGFloat(maxMinutes)
                let barHeight = max(point.minutes > 0 ? 4 : 0, size.height * ratio)
                let rect = CGRect(x: CGFloat(index) * slotWidth + 3,
                                  y: size.height - barHeight,
                                  width: max(2, slotWidth - 6),
                                  height: barHeight)
                let path = Path(roundedRect: rect, cornerRadius: 3)
                let color: Color = point.label == "今"
                    ? self.focusColor(.coding)
                    : self.focusColor(.study)
                context.fill(path, with: .color(color))
            }
        }
    }

    // MARK: 会话记录列表

    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("专注会话", systemImage: "list.bullet")
                    .font(.headline)
                Spacer()
                Button {
                    showingClearConfirm = true
                } label: {
                    Text("清空").font(.caption).foregroundStyle(.red)
                }
                .disabled(periodSessions.isEmpty)
            }

            TextField("搜索 App 名或备注", text: $searchText)
                .textFieldStyle(.roundedBorder)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(filterOptions, id: \.key) { option in
                        Button {
                            categoryFilter = option.key
                        } label: {
                            Text(option.label)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(categoryFilter == option.key
                                            ? Color.accentColor
                                            : Color(uiColor: .secondarySystemGroupedBackground))
                                .foregroundStyle(categoryFilter == option.key ? Color.white : Color.primary)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if visibleSessions.isEmpty {
                emptyHint("没有符合条件的会话，点击右上角 + 添加")
            } else {
                ForEach(visibleSessions) { session in
                    sessionRow(session)
                }
            }
        }
        .padding(14)
        .background(cardBackground)
    }

    private func sessionRow(_ session: FocusStatsSession) -> some View {
        HStack(spacing: 10) {
            Image(systemName: session.category.symbol)
                .foregroundStyle(focusColor(session.category))
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(session.appName).font(.subheadline.weight(.medium))
                Text("\(session.category.label) · \(formatTime(session.startAt))\(session.note.isEmpty ? "" : " · \(session.note)")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text("\(session.durationMinutes) 分")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Button {
                editingSession = session
            } label: {
                Image(systemName: "pencil").font(.caption)
            }
            .buttonStyle(.borderless)

            Button {
                core.deleteSession(id: session.id)
            } label: {
                Image(systemName: "trash").font(.caption).foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            editingSession = session
        }
    }

    // MARK: 工具

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 60)
    }

    private func focusColor(_ category: FocusStatsCategory) -> Color {
        Color(focusHex: category.hex)
    }

    private func formatHours(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) 分" }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h) 小时" : "\(h)小时\(m)分"
    }

    private func formatTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MM/dd HH:mm"
        return fmt.string(from: date)
    }
}

// MARK: - 会话编辑 Sheet

struct FocusStatsSessionEditor: View {
    @ObservedObject var core: FocusStatsCore
    @Environment(\.dismiss) private var dismiss

    let session: FocusStatsSession?

    @State private var appName: String
    @State private var category: FocusStatsCategory
    @State private var startAt: Date
    @State private var durationMinutes: Int
    @State private var note: String

    init(core: FocusStatsCore, session: FocusStatsSession?) {
        self.core = core
        self.session = session
        _appName = State(initialValue: session?.appName ?? "")
        _category = State(initialValue: session?.category ?? .coding)
        _startAt = State(initialValue: session?.startAt ?? Date())
        _durationMinutes = State(initialValue: session?.durationMinutes ?? 30)
        _note = State(initialValue: session?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("会话信息") {
                    TextField("App 名称", text: $appName)
                    Picker("类别", selection: $category) {
                        ForEach(FocusStatsCategory.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    DatePicker("开始时间", selection: $startAt, displayedComponents: [.date, .hourAndMinute])
                    Stepper(value: $durationMinutes, in: 1...480, step: 5) {
                        HStack {
                            Text("专注时长")
                            Spacer()
                            Text("\(durationMinutes) 分钟").foregroundStyle(.secondary)
                        }
                    }
                }

                Section("备注") {
                    TextField("本次专注做了什么（可选）", text: $note)
                }

                Section {
                    Button {
                        save()
                    } label: {
                        Text(session == nil ? "添加会话" : "保存修改")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(appName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if session != nil {
                        Button(role: .destructive) {
                            if let existing = session {
                                core.deleteSession(id: existing.id)
                            }
                            dismiss()
                        } label: {
                            Text("删除该会话").frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle(session == nil ? "新增专注" : "编辑专注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .disabled(appName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        let trimmed = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let updated = FocusStatsSession(
            id: session?.id ?? UUID(),
            appName: trimmed,
            category: category,
            startAt: startAt,
            durationMinutes: durationMinutes,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        if session == nil {
            core.addSession(updated)
        } else {
            core.updateSession(updated)
        }
        dismiss()
    }
}

// MARK: - 目标编辑 Sheet

struct FocusStatsGoalEditor: View {
    @ObservedObject var core: FocusStatsCore
    @Environment(\.dismiss) private var dismiss

    @State private var daily: Int
    @State private var weekly: Int

    init(core: FocusStatsCore) {
        self.core = core
        _daily = State(initialValue: core.goal.dailyTargetMinutes)
        _weekly = State(initialValue: core.goal.weeklyTargetMinutes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("每日目标") {
                    Stepper(value: $daily, in: 10...720, step: 10) {
                        HStack {
                            Text("每天专注")
                            Spacer()
                            Text("\(daily) 分钟").foregroundStyle(.secondary)
                        }
                    }
                }
                Section("每周目标") {
                    Stepper(value: $weekly, in: 10...5040, step: 30) {
                        HStack {
                            Text("每周专注")
                            Spacer()
                            Text("\(weekly) 分钟").foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button("保存目标") {
                        core.setDailyTarget(daily)
                        core.setWeeklyTarget(weekly)
                        dismiss()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("目标设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 十六进制颜色（唯一初始化名，避免与其他文件冲突）

private extension Color {
    init(focusHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}
