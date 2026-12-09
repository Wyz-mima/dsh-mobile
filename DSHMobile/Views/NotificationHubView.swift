import Foundation
import SwiftUI

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型，也不与其他模块的同名初始化冲突。
extension Color {
    init(nh_hex: String) {
        let cleaned = nh_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 编辑目标

/// 编辑表单的呈现目标；reminder 为 nil 表示新增。
struct NotificationHubEditorTarget: Identifiable {
    let id = UUID()
    let reminder: NotificationHubReminder?
}

// MARK: - 锁屏通知卡片（样式模拟）

/// 模拟锁屏通知卡片：仅用于样式预览，不调用系统通知 API。
struct NotificationHubLockScreenCard: View {
    let reminder: NotificationHubReminder
    let timeText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                Text(timeText)
                    .font(.system(size: 34, weight: .thin))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Spacer()
            }

            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(nh_hex: reminder.category.colorHex))
                    Image(systemName: reminder.category.iconName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("DSHMobile")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.65))
                        Text("现在")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.65))
                        Spacer(minLength: 0)
                    }
                    Text(reminder.title.isEmpty ? "提醒标题" : reminder.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(reminder.body.isEmpty ? "提醒正文会显示在这里。" : reminder.body)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(2)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(LinearGradient(
                    colors: [Color.black.opacity(0.92), Color(white: 0.16)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
    }
}

// MARK: - 提醒列表行

/// 列表中的单条提醒：分类图标、下次触发时间、重复规则与启用开关。
struct NotificationHubReminderRow: View {
    let reminder: NotificationHubReminder
    let core: NotificationHubCore
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(nh_hex: reminder.category.colorHex).opacity(0.9))
                Image(systemName: reminder.category.iconName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text(reminder.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(core.nextFireText(for: reminder))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(reminder.repeatRule.summaryText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if !reminder.body.isEmpty {
                    Text(reminder.body)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            Toggle("", isOn: Binding(
                get: { return reminder.isEnabled },
                set: { _ in core.toggleReminder(id: reminder.id) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onEdit()
        }
    }
}

// MARK: - 编辑表单

/// 新增 / 编辑提醒的表单，由调用方提供 target 与 core。
struct NotificationHubEditorView: View {
    let target: NotificationHubEditorTarget
    let core: NotificationHubCore

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var bodyText: String
    @State private var fireDate: Date
    @State private var repeatKind: NotificationHubRepeatKind
    @State private var selectedWeekdays: [Int]
    @State private var category: NotificationHubCategory

    init(target: NotificationHubEditorTarget, core: NotificationHubCore) {
        self.target = target
        self.core = core
        if let reminder = target.reminder {
            _title = State(initialValue: reminder.title)
            _bodyText = State(initialValue: reminder.body)
            _fireDate = State(initialValue: reminder.fireDate)
            _repeatKind = State(initialValue: reminder.repeatRule.kind)
            _selectedWeekdays = State(initialValue: reminder.repeatRule.weekdays)
            _category = State(initialValue: reminder.category)
        } else {
            _title = State(initialValue: "")
            _bodyText = State(initialValue: "")
            _fireDate = State(initialValue: Date().addingTimeInterval(3600))
            _repeatKind = State(initialValue: .once)
            _selectedWeekdays = State(initialValue: [2, 3, 4, 5, 6])
            _category = State(initialValue: .life)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("提醒标题", text: $title)
                    TextField("提醒正文（可选）", text: $bodyText)
                }

                Section("触发时间") {
                    DatePicker("触发时间", selection: $fireDate,
                               displayedComponents: [.date, .hourAndMinute])
                }

                Section("重复规则") {
                    Picker("重复", selection: $repeatKind) {
                        ForEach(NotificationHubRepeatKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    if repeatKind == .weekly {
                        weekdayPicker
                    }
                    Text("当前规则：\(currentRule.summaryText)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Section("分类") {
                    Picker("分类", selection: $category) {
                        ForEach(NotificationHubCategory.allCases) { item in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(nh_hex: item.colorHex))
                                    .frame(width: 10, height: 10)
                                Text(item.displayName)
                            }
                            .tag(item)
                        }
                    }
                }

                if let reminder = target.reminder {
                    Section {
                        Button(role: .destructive) {
                            core.deleteReminder(id: reminder.id)
                            dismiss()
                        } label: {
                            Label("删除此提醒", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.reminder == nil ? "新建提醒" : "编辑提醒")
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

    /// 依据当前表单构造重复规则。
    private var currentRule: NotificationHubRepeatRule {
        let days = repeatKind == .weekly ? selectedWeekdays : []
        return NotificationHubRepeatRule(kind: repeatKind, weekdays: days)
    }

    /// 星期多选按钮；weekday 取值 1=周日 ... 7=周六。
    private var weekdayPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择星期（可多选）")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(Array(1...7), id: \.self) { value in
                    let label = "周" + NotificationHubRepeatRule.weekdayName(value)
                    let isSelected = selectedWeekdays.contains(value)
                    Button {
                        if isSelected {
                            selectedWeekdays.removeAll { $0 == value }
                        } else {
                            selectedWeekdays.append(value)
                            selectedWeekdays.sort()
                        }
                    } label: {
                        Text(label)
                            .font(.caption2)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(isSelected
                                          ? Color(nh_hex: "#4F7CFF").opacity(0.85)
                                          : Color.gray.opacity(0.14))
                            )
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// 保存并关闭表单。
    private func save() {
        let rule = currentRule
        if let reminder = target.reminder {
            core.updateReminder(id: reminder.id,
                                title: title,
                                body: bodyText,
                                fireDate: fireDate,
                                repeatRule: rule,
                                category: category)
        } else {
            core.addReminder(title: title,
                             body: bodyText,
                             fireDate: fireDate,
                             repeatRule: rule,
                             category: category)
        }
        dismiss()
    }
}

// MARK: - 主视图

/// 通知中心智能提醒台入口，可无参初始化：NotificationHubView()。
struct NotificationHubView: View {
    @StateObject private var core = NotificationHubCore()
    @State private var editorTarget: NotificationHubEditorTarget? = nil
    @State private var showingPermissionInfo = false
    @State private var previewCategory: NotificationHubCategory = .work

    var body: some View {
        NavigationStack {
            List {
                permissionSection
                reminderSection
                previewSection
            }
            .navigationTitle("智能提醒台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showingPermissionInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        editorTarget = NotificationHubEditorTarget(reminder: nil)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                }
            }
            .sheet(item: $editorTarget) { target in
                NotificationHubEditorView(target: target, core: core)
            }
            .task {
                await core.prepareNotifications()
            }
            .alert("权限说明", isPresented: $showingPermissionInfo) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text("提醒记录始终保存在本机；只有获得通知权限后，才会注册到系统通知中心并在锁屏显示。")
            }
        }
    }

    // MARK: 权限区

    private var permissionSection: some View {
        Section("通知权限") {
            HStack(spacing: 10) {
                Image(systemName: core.canRegisterNotifications() ? "bell.badge.fill" : "bell.slash.fill")
                    .foregroundStyle(core.canRegisterNotifications() ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("状态：\(core.authorizationText())")
                        .font(.subheadline.weight(.medium))
                    Text(core.permissionMessage.isEmpty ? "正在读取系统通知设置…" : core.permissionMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !core.canRegisterNotifications() {
                Button("申请通知权限") {
                    Task {
                        await core.requestPermission()
                    }
                }
            }
            if !core.lastOperationMessage.isEmpty {
                Text(core.lastOperationMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 提醒列表区

    private var reminderSection: some View {
        let counts = core.counts()
        let sorted = core.sortedReminders
        return Section {
            if sorted.isEmpty {
                emptyState
            } else {
                ForEach(sorted) { reminder in
                    NotificationHubReminderRow(reminder: reminder, core: core) {
                        editorTarget = NotificationHubEditorTarget(reminder: reminder)
                    }
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        core.deleteReminder(id: sorted[index].id)
                    }
                }
            }
        } header: {
            HStack {
                Text("提醒列表")
                Spacer()
                Text("\(counts.enabled)/\(counts.total) 已启用")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 无提醒时的占位视图。
    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "bell.badge.plus")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text("还没有提醒")
                .font(.headline)
            Text("点击右上角 + 创建，支持单次、每天与每周重复。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 12)
    }

    // MARK: 样式预览区

    private var previewSection: some View {
        let sample = NotificationHubReminder(
            title: "晨间复盘提醒",
            body: "花 10 分钟梳理今天最重要的三件事。",
            fireDate: Date(),
            repeatRule: NotificationHubRepeatRule(kind: .daily),
            category: previewCategory
        )
        return Section("样式预览") {
            Picker("预览分类", selection: $previewCategory) {
                ForEach(NotificationHubCategory.allCases) { item in
                    Text(item.displayName).tag(item)
                }
            }
            .pickerStyle(.menu)
            NotificationHubLockScreenCard(reminder: sample, timeText: "9:41")
            Text("仅为锁屏卡片样式模拟，不会真正推送通知。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
