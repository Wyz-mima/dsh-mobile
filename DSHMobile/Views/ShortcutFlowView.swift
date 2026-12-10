import SwiftUI
import Foundation
import UIKit

// MARK: - 颜色工具（唯一前缀，避免与基线模块 Color 扩展冲突）

private extension Color {
    init(shortcutFlowHex hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - 视图内部枚举（全部带 ShortcutFlow 前缀）

/// 日志筛选
enum ShortcutFlowLogFilter: String, CaseIterable, Identifiable {
    case all
    case running
    case success
    case failure
    case skipped

    var id: String { rawValue }

    var shortcutFlowTitle: String {
        switch self {
        case .all:     return "全部"
        case .running: return "执行中"
        case .success: return "成功"
        case .failure: return "失败"
        case .skipped: return "跳过"
        }
    }

    var shortcutFlowStatus: ShortcutFlowLogStatus? {
        switch self {
        case .all:     return nil
        case .running: return .running
        case .success: return .success
        case .failure: return .failure
        case .skipped: return .skipped
        }
    }
}

// MARK: - 主视图

/// ShortcutFlowView：节点式流程编排 + 触发器 + 试运行日志
struct ShortcutFlowView: View {
    @StateObject private var core = ShortcutFlowCore.shared

    @State private var showAddTemplate = false
    @State private var newTemplateName = ""
    @State private var showLogFilter = false

    var body: some View {
        TabView {
            flowsTab
                .tabItem {
                    Label("流程", systemImage: "workflow")
                }

            logsTab
                .tabItem {
                    Label("日志", systemImage: "list.bullet.rectangle")
                }
                .badge(core.isRunning ? 1 : 0)
        }
        .tint(.purple)
    }

    // MARK: - 流程列表页

    private var flowsTab: some View {
        NavigationStack {
            List {
                statsSection
                notificationSection
                templatesSection
            }
            .navigationTitle("快捷指令编排")
            .searchable(text: $core.searchText, prompt: "搜索流程名称或动作")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        newTemplateName = ""
                        showAddTemplate = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .accessibilityLabel("新建流程")
                }
            }
            .alert("新建流程模板", isPresented: $showAddTemplate) {
                TextField("例如：睡前放松流", text: $newTemplateName)
                Button("取消", role: .cancel) { }
                Button("创建") {
                    core.shortcutFlowAddTemplate(name: newTemplateName)
                    newTemplateName = ""
                }
            } message: {
                Text("创建后可进入节点编辑器编排动作链与触发器")
            }
        }
    }

    /// 统计概览
    private var statsSection: some View {
        Section {
            HStack(spacing: 12) {
                ShortcutFlowStatCard(
                    title: "流程数",
                    value: "\(core.templates.count)",
                    symbol: "square.stack.3d.up",
                    color: Color(shortcutFlowHex: "5E5CE6")
                )
                ShortcutFlowStatCard(
                    title: "动作节点",
                    value: "\(core.shortcutFlowTotalActions)",
                    symbol: "circle.grid.2x2",
                    color: Color(shortcutFlowHex: "007AFF")
                )
                ShortcutFlowStatCard(
                    title: "试运行",
                    value: "\(core.shortcutFlowTotalRuns)",
                    symbol: "play.circle",
                    color: Color(shortcutFlowHex: "34C759")
                )
            }
            .padding(.vertical, 4)

            HStack {
                Text("成功率")
                Spacer()
                Text(String(format: "%.0f%%", core.shortcutFlowSuccessRate * 100))
                    .foregroundStyle(.secondary)
                ProgressView(value: core.shortcutFlowSuccessRate)
                    .frame(width: 90)
                    .tint(.purple)
            }
            .font(.subheadline)
        } header: {
            Text("概览")
        }
    }

    /// 通知权限入口
    private var notificationSection: some View {
        Section {
            HStack {
                Image(systemName: core.notificationAuthorized ? "bell.badge.fill" : "bell.slash")
                    .foregroundStyle(core.notificationAuthorized ? .green : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("本地通知权限")
                    Text(core.notificationAuthorized ? "已授权，通知动作可用" : "未授权，通知动作将优雅降级")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !core.notificationAuthorized {
                    Button("开启") {
                        Task {
                            _ = await core.shortcutFlowRequestNotificationPermission()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        } header: {
            Text("权限")
        }
    }

    /// 流程模板列表
    private var templatesSection: some View {
        Section {
            if core.shortcutFlowFilteredTemplates().isEmpty {
                Text(core.searchText.isEmpty ? "还没有流程，点击右上角 + 创建" : "没有匹配的流程")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                ForEach(core.shortcutFlowFilteredTemplates()) { template in
                    NavigationLink {
                        ShortcutFlowEditorPane(templateId: template.id)
                            .environmentObject(core)
                    } label: {
                        ShortcutFlowTemplateRow(template: template)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            core.shortcutFlowDeleteTemplate(id: template.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        Button {
                            core.shortcutFlowDuplicateTemplate(id: template.id)
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                        }
                        .tint(.blue)
                    }
                }
                .onMove { offsets, offset in
                    // 模板顺序持久化：通过逐条更新 updatedAt 间接触发存储
                    var reordered = core.templates
                    reordered.move(fromOffsets: offsets, toOffset: offset)
                    for t in reordered { core.shortcutFlowUpdateTemplate(t) }
                }
            }
        } header: {
            HStack {
                Text("流程模板")
                Spacer()
                Text("\(core.shortcutFlowFilteredTemplates().count) 个")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 日志页

    private var logsTab: some View {
        NavigationStack {
            List {
                if core.logs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text("暂无执行日志")
                            .foregroundStyle(.secondary)
                        Text("进入某个流程点击「试运行」，动作会按顺序记录在这里")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else {
                    ForEach(filteredLogs()) { entry in
                        ShortcutFlowLogRow(entry: entry)
                    }
                }
            }
            .navigationTitle("执行日志")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        ForEach(ShortcutFlowLogFilter.allCases) { filter in
                            Button {
                                activeLogFilter = filter
                            } label: {
                                Label(filter.shortcutFlowTitle,
                                      systemImage: activeLogFilter == filter ? "checkmark" : "")
                            }
                        }
                    } label: {
                        Label(activeLogFilter.shortcutFlowTitle, systemImage: "line.3.horizontal.decrease.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .destructive) {
                        core.shortcutFlowClearLogs()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(core.logs.isEmpty)
                }
            }
        }
    }

    @State private var activeLogFilter: ShortcutFlowLogFilter = .all

    private func filteredLogs() -> [ShortcutFlowLogEntry] {
        guard let status = activeLogFilter.shortcutFlowStatus else { return core.logs }
        return core.logs.filter { $0.status == status }
    }
}

// MARK: - 统计卡片

private struct ShortcutFlowStatCard: View {
    let title: String
    let value: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(color)
            Text(value)
                .font(.headline)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - 模板行

private struct ShortcutFlowTemplateRow: View {
    let template: ShortcutFlowTemplate

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(shortcutFlowHex: template.colorHex).opacity(0.18))
                    .frame(width: 42, height: 42)
                Image(systemName: template.symbol)
                    .foregroundStyle(Color(shortcutFlowHex: template.colorHex))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(template.name)
                    .font(.headline)
                HStack(spacing: 8) {
                    Label(template.trigger.kind.shortcutFlowTitle,
                          systemImage: template.trigger.kind.shortcutFlowSymbol)
                    Label("\(template.shortcutFlowEnabledCount) 动作", systemImage: "number")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !template.note.isEmpty {
                    Text(template.note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(alignment: .trailing) {
                Text("\(template.runCount)")
                    .font(.title3)
                    .bold()
                Text("次")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 节点编辑器

/// 节点式流程编辑器：动作链 + 触发器 + 试运行
private struct ShortcutFlowEditorPane: View {
    @EnvironmentObject private var core: ShortcutFlowCore
    let templateId: UUID

    @State private var showAddAction = false
    @State private var showRunConfirm = false

    private var template: ShortcutFlowTemplate? {
        core.templates.first { $0.id == templateId }
    }

    var body: some View {
        Group {
            if let template = template {
                editorContent(template: template)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "questionmark.folder")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("流程不存在或已删除")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("编辑流程")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                EditButton()
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        core.shortcutFlowDuplicateTemplate(id: templateId)
                    } label: {
                        Label("复制流程", systemImage: "doc.on.doc")
                    }
                    Button(role: .destructive) {
                        core.shortcutFlowDeleteTemplate(id: templateId)
                    } label: {
                        Label("删除流程", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
    }

    @ViewBuilder
    private func editorContent(template: ShortcutFlowTemplate) -> some View {
        Form {
            basicInfoSection(template: template)
            triggerSection(template: template)
            actionsSection(template: template)
            runSection(template: template)
        }
        .sheet(isPresented: $showAddAction) {
            ShortcutFlowActionPicker { kind in
                core.shortcutFlowAddAction(to: templateId, kind: kind)
            }
            .presentationDetents([.medium, .large])
        }
        .alert("试运行流程", isPresented: $showRunConfirm) {
            Button("取消", role: .cancel) { }
            Button("开始") {
                Task { await core.shortcutFlowRunTemplate(id: templateId) }
            }
        } message: {
            Text("将按顺序执行 \(template.shortcutFlowEnabledCount) 个启用动作，并在日志页记录每一步")
        }
    }

    // 基本信息
    private func basicInfoSection(template: ShortcutFlowTemplate) -> some View {
        Section("基本信息") {
            TextField("流程名称", text: Binding(
                get: { template.name },
                set: { value in mutate { $0.name = value } }
            ))
            TextField("备注", text: Binding(
                get: { template.note },
                set: { value in mutate { $0.note = value } }
            ))
            HStack {
                Text("图标")
                Spacer()
                Picker("", selection: Binding(
                    get: { template.symbol },
                    set: { value in mutate { $0.symbol = value } }
                )) {
                    ForEach(["workflow", "sunrise", "target", "link", "bolt", "star"], id: \.self) { symbol in
                        Image(systemName: symbol).tag(symbol)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(width: 120)
            }
            ColorPicker("主题色", selection: Binding(
                get: { Color(shortcutFlowHex: template.colorHex) },
                set: { color in mutate { $0.colorHex = color.shortcutFlowHexString } }
            ))
        }
    }

    // 触发器配置
    private func triggerSection(template: ShortcutFlowTemplate) -> some View {
        Section("触发器") {
            Picker("触发方式", selection: Binding(
                get: { template.trigger.kind },
                set: { value in mutate { $0.trigger.kind = value; $0.trigger.id = UUID() } }
            )) {
                ForEach(ShortcutFlowTriggerKind.allCases) { kind in
                    Label(kind.shortcutFlowTitle, systemImage: kind.shortcutFlowSymbol)
                        .tag(kind)
                }
            }

            if template.trigger.kind == .daily {
                HStack {
                    DatePicker("执行时间", selection: Binding(
                        get: { triggerDate(from: template) },
                        set: { date in
                            let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
                            mutate {
                                $0.trigger.hour = comps.hour ?? 9
                                $0.trigger.minute = comps.minute ?? 0
                            }
                        }
                    ), displayedComponents: .hourAndMinute)
                }
            }

            if template.trigger.kind == .interval {
                Stepper(value: Binding(
                    get: { template.trigger.intervalMinutes },
                    set: { value in mutate { $0.trigger.intervalMinutes = value } }
                ), in: 1...1440) {
                    Text("每 \(template.trigger.intervalMinutes) 分钟")
                }
            }

            HStack {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                Text(template.trigger.shortcutFlowDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // 动作链
    private func actionsSection(template: ShortcutFlowTemplate) -> some View {
        Section {
            if template.actions.isEmpty {
                Text("还没有动作节点，点击下方按钮添加")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else {
                ForEach(template.actions.indices, id: \.self) { index in
                    ShortcutFlowActionRow(
                        action: template.actions[index],
                        index: index,
                        total: template.actions.count,
                        onToggle: { value in
                            mutate { $0.actions[index].isEnabled = value }
                        },
                        onTextChange: { text in
                            mutate { $0.actions[index].text = text }
                        },
                        onSecondsChange: { seconds in
                            mutate { $0.actions[index].seconds = seconds }
                        },
                        onUp: { core.shortcutFlowMoveActionUp(templateId: templateId, actionId: template.actions[index].id) },
                        onDown: { core.shortcutFlowMoveActionDown(templateId: templateId, actionId: template.actions[index].id) },
                        onDelete: { core.shortcutFlowDeleteAction(templateId: templateId, actionId: template.actions[index].id) }
                    )
                }
                .onMove { offsets, offset in
                    core.shortcutFlowMoveAction(templateId: templateId, fromOffsets: offsets, to: offset)
                }
            }

            Button {
                showAddAction = true
            } label: {
                Label("添加动作节点", systemImage: "plus.circle")
            }
        } header: {
            HStack {
                Text("动作链（\(template.actions.count)）")
                Spacer()
                Text("长按拖动排序")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // 试运行
    private func runSection(template: ShortcutFlowTemplate) -> some View {
        Section {
            HStack {
                Button {
                    showRunConfirm = true
                } label: {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("试运行")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(shortcutFlowHex: template.colorHex))
                .disabled(core.isRunning || template.shortcutFlowEnabledCount == 0)
            }

            if core.isRunning {
                HStack {
                    ProgressView()
                    Text("正在执行动作链…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("执行日志会实时写入「日志」标签页，通知权限未授予时该动作自动降级跳过")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } header: {
            Text("运行")
        }
    }

    // 统一更新模板
    private func mutate(_ change: (inout ShortcutFlowTemplate) -> Void) {
        guard var current = core.templates.first(where: { $0.id == templateId }) else { return }
        change(&current)
        core.shortcutFlowUpdateTemplate(current)
    }

    // 由时分构造一个占位日期供 DatePicker 使用
    private func triggerDate(from template: ShortcutFlowTemplate) -> Date {
        var comps = DateComponents()
        comps.hour = template.trigger.hour
        comps.minute = template.trigger.minute
        return Calendar.current.date(from: comps) ?? Date()
    }
}

// MARK: - 颜色转十六进制字符串

private extension Color {
    var shortcutFlowHexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X",
                      Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

// MARK: - 动作节点行（可展开编辑）

private struct ShortcutFlowActionRow: View {
    let action: ShortcutFlowAction
    let index: Int
    let total: Int
    let onToggle: (Bool) -> Void
    let onTextChange: (String) -> Void
    let onSecondsChange: (Double) -> Void
    let onUp: () -> Void
    let onDown: () -> Void
    let onDelete: () -> Void

    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            detailEditor
        } label: {
            header
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(shortcutFlowHex: action.kind.shortcutFlowColorHex).opacity(0.18))
                    .frame(width: 30, height: 30)
                Text("\(index + 1)")
                    .font(.caption)
                    .bold()
                    .foregroundStyle(Color(shortcutFlowHex: action.kind.shortcutFlowColorHex))
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: action.kind.shortcutFlowSymbol)
                        .foregroundStyle(Color(shortcutFlowHex: action.kind.shortcutFlowColorHex))
                    Text(action.title)
                        .font(.subheadline)
                        .bold(action.isEnabled)
                }
                Text(previewText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { action.isEnabled },
                set: { onToggle($0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .opacity(action.isEnabled ? 1 : 0.5)
    }

    @ViewBuilder
    private var detailEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            if action.kind.shortcutFlowNeedsText {
                TextField("内容", text: Binding(
                    get: { action.text },
                    set: { onTextChange($0) }
                ))
                .textFieldStyle(.roundedBorder)
            }

            if action.kind.shortcutFlowNeedsSeconds {
                VStack(alignment: .leading) {
                    Text("秒数：\(Int(action.seconds)) 秒")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { action.seconds },
                        set: { onSecondsChange($0) }
                    ), in: 0...60, step: 1)
                }
            }

            HStack(spacing: 8) {
                Button {
                    onUp()
                } label: {
                    Label("上移", systemImage: "arrow.up")
                }
                .disabled(index == 0)
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    onDown()
                } label: {
                    Label("下移", systemImage: "arrow.down")
                }
                .disabled(index == total - 1)
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("删除", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 6)
    }

    private var previewText: String {
        if action.kind.shortcutFlowNeedsSeconds {
            return "\(Int(action.seconds)) 秒"
        }
        return action.text
    }
}

// MARK: - 动作类型选择器

private struct ShortcutFlowActionPicker: View {
    let onPick: (ShortcutFlowActionKind) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("选择要添加的动作") {
                    ForEach(ShortcutFlowActionKind.allCases) { kind in
                        Button {
                            onPick(kind)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 9)
                                        .fill(Color(shortcutFlowHex: kind.shortcutFlowColorHex).opacity(0.18))
                                        .frame(width: 38, height: 38)
                                    Image(systemName: kind.shortcutFlowSymbol)
                                        .foregroundStyle(Color(shortcutFlowHex: kind.shortcutFlowColorHex))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kind.shortcutFlowTitle)
                                        .foregroundStyle(.primary)
                                    Text(kind.shortcutFlowDefaultText.isEmpty
                                         ? "等待指定秒数"
                                         : kind.shortcutFlowDefaultText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "plus")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("添加动作")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 日志行

private struct ShortcutFlowLogRow: View {
    let entry: ShortcutFlowLogEntry

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: entry.status.shortcutFlowSymbol)
                .foregroundStyle(statusColor)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(entry.actionTitle)
                        .font(.subheadline)
                        .bold()
                    Spacer()
                    Text(Self.timeFormatter.string(from: entry.timestamp))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(entry.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Label(entry.templateName, systemImage: "workflow")
                    if entry.duration > 0 {
                        Label(String(format: "%.1f 秒", entry.duration), systemImage: "clock")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }

    private var statusColor: Color {
        switch entry.status {
        case .running: return .blue
        case .success: return .green
        case .failure: return .red
        case .skipped: return .orange
        }
    }
}
