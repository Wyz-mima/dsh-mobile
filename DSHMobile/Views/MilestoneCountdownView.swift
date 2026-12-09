//
//  MilestoneCountdownView.swift
//  DSHMobile · 纪念日与倒计时模块
//
//  可直接无参初始化：MilestoneCountdownView()
//  仅依赖本模块的 MilestoneCountdownCore，不引入 ChatViewModel 等工程自定义类型。
//

import SwiftUI

struct MilestoneCountdownView: View {

    @StateObject private var core = MilestoneCountdownCore()

    @State private var filterCategory: MilestoneCategory? = nil
    @State private var showEditor = false

    // 添加 / 编辑表单状态
    @State private var editingEvent: MilestoneEvent? = nil
    @State private var titleText = ""
    @State private var selectedDate = Date()
    @State private var selectedCategory: MilestoneCategory = .other
    @State private var selectedIcon = "star.fill"
    @State private var noteText = ""
    @State private var isPinned = false
    @State private var isAnnualRepeat = false

    private let iconOptions = [
        "gift.fill", "heart.fill", "sparkles", "briefcase.fill",
        "star.fill", "cake.fill", "bell.fill", "sun.max.fill",
        "moon.stars.fill", "flag.fill", "calendar.badge.clock", "figure.wave"
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    reminderBanner
                    categoryFilter
                    eventGrid
                }
                .padding()
            }
            .navigationTitle("纪念日与倒计时")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        startEditing(nil)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("添加里程碑")
                }
            }
            .sheet(isPresented: $showEditor) {
                editorSheet
            }
        }
    }

    // MARK: - 临近事件提醒横幅

    @ViewBuilder
    private var reminderBanner: some View {
        if !core.upcomingEvents(withinDays: 7, limit: 2).isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "bell.badge.fill")
                    Text("临近提醒")
                    Spacer()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.orange)

                ForEach(core.upcomingEvents(withinDays: 7, limit: 2)) { (event: MilestoneEvent) in
                    HStack(spacing: 8) {
                        Image(systemName: event.iconName)
                        Text(event.title)
                        Spacer()
                        Text(core.dayInfo(for: event).displayText)
                            .fontWeight(.semibold)
                    }
                    .font(.caption)
                    .foregroundStyle(.primary)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.orange.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange.opacity(0.25), lineWidth: 1))
        }
    }

    // MARK: - 分类筛选

    private var categoryFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(
                    title: "全部",
                    icon: "square.grid.2x2.fill",
                    isSelected: filterCategory == nil,
                    tint: Color.gray,
                    action: { filterCategory = nil }
                )

                ForEach(MilestoneCategory.allCases) { (category: MilestoneCategory) in
                    filterChip(
                        title: category.displayName,
                        icon: category.iconName,
                        isSelected: filterCategory == category,
                        tint: tint(for: category),
                        action: { filterCategory = category }
                    )
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func filterChip(
        title: String,
        icon: String,
        isSelected: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(isSelected ? tint.opacity(0.22) : Color.gray.opacity(0.12)))
            .foregroundStyle(isSelected ? tint : Color.primary)
            .overlay(Capsule().stroke(isSelected ? tint.opacity(0.5) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 事件卡片网格

    @ViewBuilder
    private var eventGrid: some View {
        if core.visibleEvents(filter: filterCategory).isEmpty {
            emptyState
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], spacing: 12) {
                ForEach(core.visibleEvents(filter: filterCategory)) { (event: MilestoneEvent) in
                    eventCard(event)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("还没有里程碑事件")
                .font(.headline)
            Text("点击右上角 + 添加纪念日或倒计时")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func eventCard(_ event: MilestoneEvent) -> some View {
        let info = core.dayInfo(for: event)
        let color = tint(for: event.category)

        return Button {
            startEditing(event)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: event.iconName)
                        .font(.title3)
                        .foregroundStyle(color)
                    Spacer()
                    if event.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(Color.orange)
                    }
                }

                Text(event.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(info.days)")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundStyle(color)
                    Text(info.unitText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(info.displayText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Text(formatDate(info.targetDate))
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if event.isAnnualRepeat {
                    Text("每年重复")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.purple.opacity(0.15)))
                        .foregroundStyle(Color.purple)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.gray.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.gray.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(event.title)，\(info.displayText)")
    }

    // MARK: - 添加 / 编辑表单

    @ViewBuilder
    private var editorSheet: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("事件标题", text: $titleText)
                    DatePicker("日期", selection: $selectedDate, displayedComponents: [.date])
                    Picker("分类", selection: $selectedCategory) {
                        ForEach(MilestoneCategory.allCases) { (category: MilestoneCategory) in
                            Text(category.displayName).tag(category)
                        }
                    }
                    TextField("备注（可选）", text: $noteText)
                }

                Section("图标") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 10)], spacing: 10) {
                        ForEach(iconOptions, id: \.self) { (icon: String) in
                            Button {
                                selectedIcon = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.title3)
                                    .frame(width: 40, height: 40)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10).fill(
                                            selectedIcon == icon
                                                ? Color.accentColor.opacity(0.22)
                                                : Color.gray.opacity(0.10)
                                        )
                                    )
                                    .foregroundStyle(selectedIcon == icon ? Color.accentColor : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("图标 \(icon)")
                        }
                    }
                }

                Section("选项") {
                    Toggle("置顶重要事件", isOn: $isPinned)
                    Toggle("每年重复（周年纪念）", isOn: $isAnnualRepeat)
                }

                if editingEvent != nil {
                    Section {
                        Button(role: .destructive) {
                            deleteCurrentEvent()
                        } label: {
                            Text("删除事件")
                        }
                    }
                }
            }
            .navigationTitle(editingEvent == nil ? "添加里程碑" : "编辑里程碑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { showEditor = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { saveCurrentEvent() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
    }

    private func startEditing(_ event: MilestoneEvent?) {
        editingEvent = event
        titleText = event?.title ?? ""
        selectedDate = event?.date ?? Date()
        selectedCategory = event?.category ?? .other
        selectedIcon = event?.iconName ?? "star.fill"
        noteText = event?.note ?? ""
        isPinned = event?.isPinned ?? false
        isAnnualRepeat = event?.isAnnualRepeat ?? false
        showEditor = true
    }

    private func saveCurrentEvent() {
        let trimmedTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        var event = editingEvent ?? MilestoneEvent()
        event.title = trimmedTitle
        event.date = selectedDate
        event.category = selectedCategory
        event.iconName = selectedIcon
        event.note = noteText
        event.isPinned = isPinned
        event.isAnnualRepeat = isAnnualRepeat

        if editingEvent != nil {
            core.updateEvent(event)
        } else {
            core.addEvent(event)
        }
        showEditor = false
    }

    private func deleteCurrentEvent() {
        guard let event = editingEvent else { return }
        core.deleteEvent(id: event.id)
        showEditor = false
    }

    // MARK: - 工具方法

    private func tint(for category: MilestoneCategory) -> Color {
        switch category {
        case .birthday: return Color.pink
        case .anniversary: return Color.red
        case .festival: return Color.orange
        case .work: return Color.blue
        case .other: return Color.purple
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter.string(from: date)
    }
}
