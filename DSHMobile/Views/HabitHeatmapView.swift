import Foundation
import SwiftUI

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型。
extension Color {
    init(hh_hex: String) {
        let cleaned = hh_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

/// 习惯编辑表单的呈现目标；habit 为 nil 表示新增。
struct HabitHeatmapEditTarget: Identifiable {
    let id = UUID()
    let habit: HabitHeatmapItem?
}

// MARK: - 主视图

/// 习惯打卡热力图入口，可无参初始化：HabitHeatmapView()。
struct HabitHeatmapView: View {
    @StateObject private var core = HabitHeatmapCore()
    @State private var editingTarget: HabitHeatmapEditTarget? = nil
    @State private var selectedDay: HabitHeatmapDayDetail? = nil

    /// 热力图方格尺寸与间距（自绘方块，不使用 Canvas 绘制文字）。
    private let cellSize: CGFloat = 13
    private let cellSpacing: CGFloat = 3

    /// 保证外部可无参构造。
    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    yearHeader
                    statsGrid
                    heatmapSection
                    habitsSection
                }
                .padding()
            }
            .navigationTitle("习惯打卡热力图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editingTarget = HabitHeatmapEditTarget(habit: nil)
                    } label: {
                        Image(systemName: "plus.circle")
                    }
                }
            }
            .sheet(item: $editingTarget) { target in
                HabitHeatmapEditorView(target: target, core: core)
            }
            .sheet(item: $selectedDay) { day in
                HabitHeatmapDayDetailView(day: day, core: core)
            }
        }
    }

    // MARK: 年份切换

    private var yearHeader: some View {
        HStack(spacing: 10) {
            Button {
                core.moveYear(by: -1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 28, height: 28)
            }
            .buttonStyle(.bordered)

            Spacer(minLength: 0)
            VStack(spacing: 2) {
                Text("\(core.selectedYear) 年")
                    .font(.title3.weight(.semibold))
                Text("年度打卡总览")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)

            Button {
                core.moveYear(by: 1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 28, height: 28)
            }
            .buttonStyle(.bordered)

            if core.selectedYear != HabitHeatmapCore.currentYear() {
                Button("今年") {
                    core.goToCurrentYear()
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: 统计区

    private var statsGrid: some View {
        let stats = core.stats(year: core.selectedYear)
        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
            spacing: 10
        ) {
            statCard(title: "当前连续",
                     value: "\(stats.currentStreak) 天",
                     systemImage: "flame.fill",
                     tint: Color(hh_hex: "#FF7A45"))
            statCard(title: "最长连续",
                     value: "\(stats.longestStreak) 天",
                     systemImage: "trophy.fill",
                     tint: Color(hh_hex: "#F2B705"))
            statCard(title: "本月打卡",
                     value: "\(stats.monthCount) 次",
                     systemImage: "calendar.badge.checkmark",
                     tint: Color(hh_hex: "#2ED47A"))
            statCard(title: "本年总计",
                     value: "\(stats.yearTotal) 次",
                     systemImage: "chart.bar.fill",
                     tint: Color(hh_hex: "#4F7CFF"))
            statCard(title: "完成率",
                     value: "\(Int(stats.completionRate * 100))%",
                     systemImage: "target",
                     tint: Color(hh_hex: "#9B59FF"))
            statCard(title: "活跃天数",
                     value: "\(stats.activeDays) 天 / \(stats.habitCount) 个习惯",
                     systemImage: "square.grid.3x3.fill",
                     tint: Color(hh_hex: "#00A6A6"))
        }
    }

    /// 单个统计卡片。
    private func statCard(title: String, value: String, systemImage: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(.caption)
            .foregroundStyle(tint)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.12)))
    }

    // MARK: 热力图

    private var heatmapSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("打卡热力图")
                    .font(.headline)
                Spacer(minLength: 8)
                legend
            }

            HStack(alignment: .top, spacing: 6) {
                weekdayLabels
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: cellSpacing) {
                        ForEach(core.weeks(in: core.selectedYear)) { week in
                            VStack(spacing: cellSpacing) {
                                ForEach(Array(week.cells.enumerated()), id: \.offset) { _, cell in
                                    if let cell = cell {
                                        cellButton(cell)
                                    } else {
                                        Color.clear.frame(width: cellSize, height: cellSize)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: 7 * cellSize + 6 * cellSpacing + 4)
            }

            Text("点击任意方格查看当日打卡详情")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    /// 左侧周几标签，与热力图 7 行对齐。
    private var weekdayLabels: some View {
        VStack(alignment: .trailing, spacing: cellSpacing) {
            ForEach(0..<7, id: \.self) { index in
                Text(HabitHeatmapCore.weekdaySymbols[index])
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: cellSize)
            }
        }
    }

    /// 色阶图例。
    private var legend: some View {
        HStack(spacing: 2) {
            Text("少")
                .font(.caption2)
                .foregroundStyle(.secondary)
            ForEach(0..<5, id: \.self) { level in
                RoundedRectangle(cornerRadius: 2)
                    .fill(levelColor(level, isFuture: false))
                    .frame(width: 10, height: 10)
            }
            Text("多")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    /// 自绘的单个日期方格。
    private func cellButton(_ cell: HabitHeatmapCell) -> some View {
        let selected = selectedDay?.dateKey == cell.dateKey
        return Button {
            if !cell.isFuture {
                selectedDay = HabitHeatmapDayDetail(dateKey: cell.dateKey)
            }
        } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(levelColor(cell.level, isFuture: cell.isFuture))
                .frame(width: cellSize, height: cellSize)
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(selected ? Color(hh_hex: "#4F7CFF") : Color.clear,
                                lineWidth: selected ? 2 : 0)
                )
        }
        .buttonStyle(.plain)
        .disabled(cell.isFuture)
        .accessibilityLabel("\(cell.dateKey)，打卡 \(cell.count) 次")
    }

    /// GitHub 风格多级色阶；未来日期使用极浅灰色。
    private func levelColor(_ level: Int, isFuture: Bool) -> Color {
        if isFuture { return Color.gray.opacity(0.06) }
        switch level {
        case 0: return Color(hh_hex: "#EBEDF0")
        case 1: return Color(hh_hex: "#9BE9A8")
        case 2: return Color(hh_hex: "#40C463")
        case 3: return Color(hh_hex: "#30A14E")
        default: return Color(hh_hex: "#216E39")
        }
    }

    // MARK: 习惯列表

    private var habitsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("我的习惯")
                    .font(.headline)
                Spacer(minLength: 8)
                Text("点按编辑 · 长按更多")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if core.habits.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("还没有习惯，点右上角 + 添加")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                ForEach(core.habits) { habit in
                    habitRow(habit)
                }
            }
        }
    }

    /// 单个习惯行：左侧为今日打卡开关，右侧点按编辑、长按删除。
    private func habitRow(_ habit: HabitHeatmapItem) -> some View {
        let checked = core.isChecked(habitID: habit.id, dateKey: core.todayKey)
        return HStack(spacing: 10) {
            Button {
                core.toggleCheckin(habitID: habit.id, dateKey: core.todayKey)
            } label: {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(checked ? Color(hh_hex: habit.colorHex) : Color.secondary)
            }
            .buttonStyle(.plain)

            Button {
                editingTarget = HabitHeatmapEditTarget(habit: habit)
            } label: {
                HStack(spacing: 9) {
                    Text(habit.emoji)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(habit.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("\(habit.frequency.displayName) · 连续 \(core.currentStreak(forHabitID: habit.id)) 天")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Circle()
                        .fill(Color(hh_hex: habit.colorHex))
                        .frame(width: 9, height: 9)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color.gray.opacity(0.10)))
        .contextMenu {
            Button {
                editingTarget = HabitHeatmapEditTarget(habit: habit)
            } label: {
                Label("编辑习惯", systemImage: "square.and.pencil")
            }
            Button(role: .destructive) {
                core.deleteHabit(id: habit.id)
            } label: {
                Label("删除习惯", systemImage: "trash")
            }
        }
    }
}

// MARK: - 习惯编辑表单

/// 新增 / 编辑习惯。
struct HabitHeatmapEditorView: View {
    let target: HabitHeatmapEditTarget
    let core: HabitHeatmapCore

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var emoji: String
    @State private var colorHex: String
    @State private var frequency: HabitHeatmapFrequency

    private let palette = ["#2ED47A", "#4F7CFF", "#9B59FF", "#FF9F43", "#FF5E7E", "#00A6A6"]

    /// 编辑已有颜色不在预设内时，把它放在首位避免 Picker 无选中项。
    private var colorOptions: [String] {
        if palette.contains(colorHex) { return palette }
        return [colorHex] + palette
    }

    init(target: HabitHeatmapEditTarget, core: HabitHeatmapCore) {
        self.target = target
        self.core = core
        if let habit = target.habit {
            _name = State(initialValue: habit.name)
            _emoji = State(initialValue: habit.emoji)
            _colorHex = State(initialValue: habit.colorHex)
            _frequency = State(initialValue: habit.frequency)
        } else {
            _name = State(initialValue: "")
            _emoji = State(initialValue: "✨")
            _colorHex = State(initialValue: "#2ED47A")
            _frequency = State(initialValue: .daily)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("习惯名称，如 晨跑", text: $name)
                    TextField("表情符号", text: $emoji)
                    Picker("颜色", selection: $colorHex) {
                        ForEach(colorOptions, id: \.self) { hex in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(hh_hex: hex))
                                    .frame(width: 12, height: 12)
                                Text(hex)
                            }
                            .tag(hex)
                        }
                    }
                }

                Section("目标频率") {
                    Picker("每周目标", selection: $frequency) {
                        ForEach(HabitHeatmapFrequency.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                }

                if let habit = target.habit {
                    Section {
                        Button(role: .destructive) {
                            core.deleteHabit(id: habit.id)
                            dismiss()
                        } label: {
                            Label("删除此习惯及全部打卡", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.habit == nil ? "添加习惯" : "编辑习惯")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
    }

    /// 保存编辑结果并关闭表单。
    private func save() {
        if let habit = target.habit {
            core.updateHabit(id: habit.id,
                             name: name,
                             emoji: emoji,
                             colorHex: colorHex,
                             frequency: frequency)
        } else {
            core.addHabit(name: name,
                          emoji: emoji,
                          colorHex: colorHex,
                          frequency: frequency)
        }
        dismiss()
    }
}

// MARK: - 当天详情

/// 点击热力图方格后展示的当天打卡详情，可直接勾选/取消勾选。
struct HabitHeatmapDayDetailView: View {
    let day: HabitHeatmapDayDetail
    let core: HabitHeatmapCore

    @Environment(\.dismiss) private var dismiss

    private var checkedHabits: [HabitHeatmapItem] {
        return core.checkedHabits(on: day.dateKey)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("当天打卡 \(core.count(on: day.dateKey)) 次") {
                    if checkedHabits.isEmpty {
                        Text("当天还没有打卡记录")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(checkedHabits) { habit in
                            HStack(spacing: 8) {
                                Text(habit.emoji)
                                Text(habit.name)
                                Spacer(minLength: 0)
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color(hh_hex: habit.colorHex))
                            }
                        }
                    }
                }

                Section("切换打卡状态") {
                    if core.habits.isEmpty {
                        Text("请先添加习惯")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(core.habits) { habit in
                            Button {
                                core.toggleCheckin(habitID: habit.id, dateKey: day.dateKey)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: core.isChecked(habitID: habit.id, dateKey: day.dateKey)
                                          ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(core.isChecked(habitID: habit.id, dateKey: day.dateKey)
                                                         ? Color(hh_hex: habit.colorHex) : Color.secondary)
                                    Text(habit.emoji)
                                    Text(habit.name)
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        core.clearDay(dateKey: day.dateKey)
                    } label: {
                        Label("清空当天全部打卡", systemImage: "trash")
                    }
                }
            }
            .navigationTitle(core.dateTitle(forKey: day.dateKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
