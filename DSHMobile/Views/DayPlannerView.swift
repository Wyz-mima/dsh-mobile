import Foundation
import SwiftUI

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型。
extension Color {
    init(dp_hex: String) {
        let cleaned = dp_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 编辑目标

/// 时间块编辑表单的呈现目标；block 为 nil 表示新增。
struct DayPlannerEditorTarget: Identifiable {
    let id = UUID()
    let block: DayPlannerBlock?
}

// MARK: - 时间块卡片

/// 时间轴上的单个时间块卡片，支持拖动微调与点击编辑。
struct DayPlannerBlockCard: View {
    let block: DayPlannerBlock
    let width: CGFloat
    let xOffset: CGFloat
    let hourHeight: CGFloat
    let hasConflict: Bool
    let onTap: () -> Void
    let onToggle: () -> Void
    let onMove: (Int) -> Void

    @State private var dragOffset: CGFloat = 0

    /// 卡片高度按时长换算，并保证最小可点击区域。
    private var cardHeight: CGFloat {
        return max(CGFloat(block.durationMinutes) / 60.0 * hourHeight - 4, 26)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Button(action: {
                onToggle()
            }) {
                Image(systemName: block.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(block.isCompleted ? Color.green : Color.secondary)
                    .imageScale(.medium)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(block.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(block.timeRangeText)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if !block.note.isEmpty && cardHeight > 58 {
                    Text(block.note)
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(width: max(width - 6, 60), height: cardHeight, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(dp_hex: block.category.colorHex).opacity(block.isCompleted ? 0.30 : 0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(hasConflict ? Color.orange : Color.clear, lineWidth: hasConflict ? 2 : 0)
        )
        .opacity(block.isCompleted ? 0.78 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .contextMenu {
            Button("提前 15 分钟") {
                onMove(block.startMinutes - 15)
            }
            Button("延后 15 分钟") {
                onMove(block.startMinutes + 15)
            }
            Divider()
            Button("编辑时间块") {
                onTap()
            }
        }
        .offset(x: xOffset, y: dragOffset)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { (value: DragGesture.Value) in
                    dragOffset = value.translation.height
                }
                .onEnded { (value: DragGesture.Value) in
                    let step = 15.0
                    let deltaMinutes = value.translation.height / hourHeight * 60.0
                    let base = round(Double(block.startMinutes) / step) * step
                    let shift = round(deltaMinutes / step) * step
                    onMove(Int(base + shift))
                    dragOffset = 0
                }
        )
    }
}

// MARK: - 编辑表单

/// 新增 / 编辑时间块的表单，可无参外部初始化由调用方提供 target。
struct DayPlannerBlockEditorView: View {
    let target: DayPlannerEditorTarget
    let core: DayPlannerCore

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var startHour: Int
    @State private var startMinute: Int
    @State private var durationMinutes: Int
    @State private var category: DayPlannerCategory
    @State private var note: String

    private let hourOptions = Array(DayPlannerTime.startHour..<DayPlannerTime.endHour)
    private let minuteOptions = [0, 15, 30, 45]
    private let durationOptions = [15, 30, 45, 60, 90, 120, 150, 180, 240]

    init(target: DayPlannerEditorTarget, core: DayPlannerCore) {
        self.target = target
        self.core = core
        if let block = target.block {
            _title = State(initialValue: block.title)
            _startHour = State(initialValue: block.startMinutes / 60)
            _startMinute = State(initialValue: block.startMinutes % 60)
            _durationMinutes = State(initialValue: block.durationMinutes)
            _category = State(initialValue: block.category)
            _note = State(initialValue: block.note)
        } else {
            _title = State(initialValue: "")
            _startHour = State(initialValue: 9)
            _startMinute = State(initialValue: 0)
            _durationMinutes = State(initialValue: 60)
            _category = State(initialValue: .work)
            _note = State(initialValue: "")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("时间块标题", text: $title)
                    Picker("分类", selection: $category) {
                        ForEach(DayPlannerCategory.allCases) { item in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(dp_hex: item.colorHex))
                                    .frame(width: 10, height: 10)
                                Text(item.displayName)
                            }
                            .tag(item)
                        }
                    }
                }

                Section("时间安排") {
                    HStack(spacing: 12) {
                        Picker("开始小时", selection: $startHour) {
                            ForEach(hourOptions, id: \.self) { hour in
                                Text("\(hour) 时").tag(hour)
                            }
                        }
                        .pickerStyle(.menu)
                        Picker("开始分钟", selection: $startMinute) {
                            ForEach(minuteOptions, id: \.self) { minute in
                                Text(String(format: "%02d", minute)).tag(minute)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    Picker("持续时长", selection: $durationMinutes) {
                        ForEach(durationOptions, id: \.self) { minutes in
                            Text(minutes < 60 ? "\(minutes) 分钟" : "\(minutes / 60) 小时").tag(minutes)
                        }
                    }
                }

                Section("备注（可选）") {
                    TextField("补充说明", text: $note)
                }

                if let block = target.block {
                    Section {
                        Button(role: .destructive) {
                            core.deleteBlock(id: block.id)
                            dismiss()
                        } label: {
                            Label("删除此时间块", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.block == nil ? "添加时间块" : "编辑时间块")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                }
            }
        }
    }

    /// 保存编辑结果并关闭表单。
    private func save() {
        let start = startHour * 60 + startMinute
        if let block = target.block {
            core.updateBlock(id: block.id,
                             title: title,
                             startMinutes: start,
                             durationMinutes: durationMinutes,
                             category: category,
                             note: note)
        } else {
            core.addBlock(title: title,
                          startMinutes: start,
                          durationMinutes: durationMinutes,
                          category: category,
                          note: note)
        }
        dismiss()
    }
}

// MARK: - 主视图

/// 时间块规划器入口，可无参初始化：DayPlannerView()。
struct DayPlannerView: View {
    @StateObject private var core = DayPlannerCore()
    @State private var editorTarget: DayPlannerEditorTarget? = nil
    @State private var pendingTemplateID: String? = nil
    @State private var showingClearConfirm = false

    /// 每小时对应的点数；固定值保证纵向布局稳定。
    private let hourHeight: CGFloat = 56

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                dateHeader
                statsBar
                Divider()
                timeline
            }
            .navigationTitle("时间块规划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        ForEach(DayPlannerTemplate.presets) { template in
                            Button {
                                pendingTemplateID = template.id
                            } label: {
                                Label(template.name, systemImage: "square.stack.3d.up")
                            }
                        }
                        Divider()
                        Button(role: .destructive) {
                            showingClearConfirm = true
                        } label: {
                            Label("清空当天", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(item: $editorTarget) { target in
                DayPlannerBlockEditorView(target: target, core: core)
            }
            .alert("套用模板", isPresented: Binding(
                get: { return pendingTemplateID != nil },
                set: { if !$0 { pendingTemplateID = nil } }
            )) {
                Button("取消", role: .cancel) {
                    pendingTemplateID = nil
                }
                Button("套用") {
                    if let identifier = pendingTemplateID {
                        core.applyTemplate(id: identifier)
                    }
                    pendingTemplateID = nil
                }
            } message: {
                Text("套用后将替换当前日期的全部时间块，确定继续吗？")
            }
            .alert("清空当天", isPresented: $showingClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearCurrentDay()
                }
            } message: {
                Text("将删除当前日期的全部时间块，此操作不可撤销。")
            }
        }
    }

    // MARK: 日期切换

    private var dateHeader: some View {
        HStack(spacing: 10) {
            Button {
                core.moveDay(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.bordered)

            VStack(spacing: 2) {
                Text(core.selectedDateTitle())
                    .font(.headline)
                if core.isToday(core.selectedDate) {
                    Text("今天")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 130)

            Button {
                core.moveDay(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.bordered)

            Button("回到今天") {
                core.goToToday()
            }
            .font(.caption)
            .buttonStyle(.bordered)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    // MARK: 统计栏

    private var statsBar: some View {
        let stats = core.stats()
        let conflictCount = core.conflictingBlockIDs().count
        return VStack(spacing: 6) {
            HStack {
                Text("当日完成度")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(stats.completed) / \(stats.total) 项 · \(Int(stats.progress * 100))%")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: stats.progress)
                .tint(.green)
            HStack {
                Text("计划时长 \(stats.totalMinutes / 60) 小时 \(stats.totalMinutes % 60) 分")
                Spacer()
                if conflictCount > 0 {
                    Label("\(conflictCount) 个时间块冲突", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else {
                    Label("无时间冲突", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    // MARK: 时间轴

    private var timeline: some View {
        ZStack {
            ScrollView {
                GeometryReader { geo in
                    let gutter: CGFloat = 52
                    let totalHeight = hourHeight * CGFloat(DayPlannerTime.hoursCount)
                    let laneAreaWidth = max(geo.size.width - gutter - 16, 90)
                    let conflicts = core.conflictingBlockIDs()
                    let laneResult = assignLanes(core.currentBlocks)
                    let laneMap = laneResult.0
                    let laneCount = laneResult.1
                    let laneWidth = laneAreaWidth / CGFloat(laneCount)

                    // 外层显式限定高度，保证 GeometryReader 在 ScrollView 中不塌陷。
                    ZStack(alignment: .topLeading) {
                        // 小时网格线与标签
                        ForEach(DayPlannerTime.allHours, id: \.self) { hour in
                            HStack(spacing: 6) {
                                Text(String(format: "%02d:00", hour))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: gutter - 6, alignment: .trailing)
                                Rectangle()
                                    .fill(Color.gray.opacity(0.25))
                                    .frame(height: 1)
                                    .frame(maxWidth: .infinity)
                            }
                            .frame(width: geo.size.width)
                            .offset(y: CGFloat(hour - DayPlannerTime.startHour) * hourHeight)
                        }

                        // 时间块按开始时间计算 y 偏移，绝对定位在纵轴上
                        ForEach(core.currentBlocks) { block in
                            let lane = laneMap[block.id] ?? 0
                            DayPlannerBlockCard(
                                block: block,
                                width: laneWidth,
                                xOffset: gutter + laneWidth * CGFloat(lane),
                                hourHeight: hourHeight,
                                hasConflict: conflicts.contains(block.id),
                                onTap: {
                                    editorTarget = DayPlannerEditorTarget(block: block)
                                },
                                onToggle: {
                                    core.toggleCompletion(id: block.id)
                                },
                                onMove: { newStart in
                                    core.moveBlock(id: block.id, toStartMinutes: newStart)
                                }
                            )
                            .offset(y: CGFloat(block.startMinutes - DayPlannerTime.dayStartMinutes) / 60.0 * hourHeight)
                        }
                    }
                    .frame(width: geo.size.width, height: totalHeight)
                }
                .frame(height: hourHeight * CGFloat(DayPlannerTime.hoursCount))
            }

            if core.currentBlocks.isEmpty {
                emptyState
            }
        }
        .overlay(alignment: .bottom) {
            Button {
                editorTarget = DayPlannerEditorTarget(block: nil)
            } label: {
                Label("添加时间块", systemImage: "plus.circle.fill")
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .padding(.bottom, 12)
        }
    }

    /// 无计划时的占位视图。
    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("还没有安排时间块")
                .font(.headline)
            Text("点击下方按钮添加，或从右上角菜单套用模板")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    /// 为重叠的时间块分配展示列，避免完全遮挡。
    /// - Returns: 时间块标识到列号的映射，以及最大列数。
    private func assignLanes(_ blocks: [DayPlannerBlock]) -> ([UUID: Int], Int) {
        var result: [UUID: Int] = [:]
        var laneEnds: [Int] = []
        for block in blocks {
            var chosen: Int? = nil
            for index in laneEnds.indices {
                if laneEnds[index] <= block.startMinutes {
                    chosen = index
                    break
                }
            }
            if let index = chosen {
                laneEnds[index] = block.endMinutes
                result[block.id] = index
            } else {
                result[block.id] = laneEnds.count
                laneEnds.append(block.endMinutes)
            }
        }
        return (result, max(laneEnds.count, 1))
    }
}
