import SwiftUI

// ============================================================================
// 快捷指令 / 自动化规则管理界面
// ----------------------------------------------------------------------------
// 依赖 AutomationRules.swift。不引用任何业务模型；宿主设置好 RuleEngine.handlers
// 后，本视图即可独立工作。视图刻意拆成小函数/小结构体，避免 SwiftUI 类型检查超时。
// ============================================================================

// MARK: - 规则列表（可从 FeaturesHubView 用 .sheet 弹出）

@MainActor
struct RulesView: View {
    @ObservedObject private var engine = RuleEngine.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AutomationRule?

    var body: some View {
        NavigationStack {
            List {
                masterSection
                rulesSection
                actionsSection
                if !engine.recentMatches.isEmpty { logSection }
            }
            .navigationTitle("快捷指令 / 自动化")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $draft) { rule in
                RuleEditorView(rule: rule) { saved in
                    engine.upsert(saved)
                }
            }
        }
    }

    // MARK: 总开关
    @ViewBuilder
    private var masterSection: some View {
        Section {
            Toggle("启用自动化规则", isOn: Binding(
                get: { engine.enabled },
                set: { engine.setEnabled($0) }))
            Text("规则按「触发器 → 动作」执行；动作具体做什么由宿主注入的闭包决定，这里只管理配置。")
                .font(.caption2).foregroundStyle(.secondary)
            if engine.activeCount > 0 {
                Text("当前有 \(engine.activeCount) 条规则处于开启状态")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: 规则列表
    @ViewBuilder
    private var rulesSection: some View {
        Section("规则（自上而下按优先级执行）") {
            if engine.orderedRules.isEmpty {
                Text("还没有规则，点下方「新建规则」开始。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(engine.orderedRules) { rule in
                ruleRow(rule)
            }
            .onDelete { offsets in
                let ordered = engine.orderedRules
                let ids = offsets.compactMap { ordered.indices.contains($0) ? ordered[$0].id : nil }
                engine.delete(ids: Set(ids))
            }
        }
    }

    @ViewBuilder
    private func ruleRow(_ rule: AutomationRule) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: rule.trigger.kind.icon)
                .foregroundStyle(rule.enabled ? Color.accentColor : Color.secondary)
                .frame(width: 24)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.name).font(.subheadline.weight(.semibold))
                    if !rule.enabled {
                        Text("已关闭").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("触发：\(rule.trigger.summary)")
                    .font(.caption2).foregroundStyle(.secondary)
                Text("动作：\(rule.actionsSummary)")
                    .font(.caption2).foregroundStyle(.tertiary)
                    .lineLimit(2)
            }

            Spacer(minLength: 4)

            VStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { rule.enabled },
                    set: { engine.setRule(rule.id, enabled: $0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                HStack(spacing: 10) {
                    Button { engine.move(rule.id, up: true) } label: {
                        Image(systemName: "chevron.up").font(.caption)
                    }
                    Button { engine.move(rule.id, up: false) } label: {
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    Button { draft = rule } label: {
                        Image(systemName: "pencil").font(.caption)
                    }
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 3)
    }

    // MARK: 底部操作
    @ViewBuilder
    private var actionsSection: some View {
        Section {
            Button { draft = AutomationRule() } label: {
                Label("新建规则", systemImage: "plus.circle")
            }
            Button { engine.loadSample() } label: {
                Label("载入示例规则（默认关闭）", systemImage: "sparkles")
            }
        }
    }

    @ViewBuilder
    private var logSection: some View {
        Section("最近触发（最多 12 条）") {
            ForEach(engine.recentMatches, id: \.self) { line in
                Text(line).font(.caption2).foregroundStyle(.secondary)
            }
            Button("清空日志") { engine.clearLog() }
        }
    }
}

// MARK: - 新建 / 编辑规则

@MainActor
struct RuleEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rule: AutomationRule
    let onSave: (AutomationRule) -> Void

    init(rule: AutomationRule, onSave: @escaping (AutomationRule) -> Void) {
        _rule = State(initialValue: rule)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("规则名称", text: $rule.name)
                    Toggle("启用此规则", isOn: $rule.enabled)
                }

                TriggerEditorSection(trigger: $rule.trigger)
                ActionEditorSection(actions: $rule.actions)

                Section {
                    Text("提示：注入前缀会在发送前拼到用户输入前方；清理类动作在回答完成后执行。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("编辑规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        onSave(rule)
                        dismiss()
                    }
                    .disabled(rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || rule.actions.isEmpty)
                }
            }
        }
    }
}

// MARK: - 触发器编辑

@MainActor
struct TriggerEditorSection: View {
    @Binding var trigger: RuleTrigger

    var body: some View {
        Section("触发条件") {
            Picker("类型", selection: $trigger.kind) {
                ForEach(RuleTriggerKind.allCases) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            switch trigger.kind {
            case .keyword: keywordFields
            case .persona: personaFields
            case .timeWindow: timeFields
            case .firstOpenOfDay: firstOpenFields
            }
        }
    }

    @ViewBuilder
    private var keywordFields: some View {
        TextField("关键词，用逗号分隔，例：解释,总结,翻译", text: keywordsText)
            .autocapitalization(.none)
        Toggle("需包含全部关键词", isOn: $trigger.matchAll)
        Text("匹配用户输入，大小写不敏感；留空则永不触发。")
            .font(.caption2).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var personaFields: some View {
        TextField("角色名称（模糊匹配，可留空）", text: $trigger.personaName)
        TextField("角色 UUID（精确匹配，可留空）", text: $trigger.personaID)
            .autocapitalization(.none)
            .font(.caption)
        Text("名称与 UUID 任一命中即触发；都留空则永不触发。")
            .font(.caption2).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var timeFields: some View {
        DatePicker("开始", selection: startBinding, displayedComponents: .hourAndMinute)
        DatePicker("结束", selection: endBinding, displayedComponents: .hourAndMinute)
        Text("结束早于开始表示跨零点（如 22:00–06:00）；起止相同不会触发。")
            .font(.caption2).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var firstOpenFields: some View {
        Text("每天首次打开 App（或跨天重新进入前台）时触发一次，配合「切换角色 / 开启无痕 / 调整档位」使用。")
            .font(.caption2).foregroundStyle(.secondary)
    }

    // 逗号字符串 ↔ 关键词数组
    private var keywordsText: Binding<String> {
        Binding(
            get: { trigger.keywords.joined(separator: ",") },
            set: { value in
                trigger.keywords = value
                    .components(separatedBy: CharacterSet(charactersIn: ",，"))
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            }
        )
    }

    private var startBinding: Binding<Date> {
        Binding(
            get: { Self.date(from: trigger.startMinutes) },
            set: { trigger.startMinutes = Self.minutes(from: $0) }
        )
    }

    private var endBinding: Binding<Date> {
        Binding(
            get: { Self.date(from: trigger.endMinutes) },
            set: { trigger.endMinutes = Self.minutes(from: $0) }
        )
    }

    private static func minutes(from date: Date) -> Int {
        let cal = Calendar.current
        return cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
    }

    private static func date(from minutes: Int) -> Date {
        let m = max(0, min(1439, minutes))
        return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
    }
}

// MARK: - 动作列表编辑

@MainActor
struct ActionEditorSection: View {
    @Binding var actions: [RuleAction]

    var body: some View {
        Section("执行动作（按所列顺序）") {
            if actions.isEmpty {
                Text("尚未添加动作。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            ForEach(actions) { action in
                ActionEditRow(action: binding(for: action))
            }
            .onDelete { actions.remove(atOffsets: $0) }

            Menu {
                ForEach(RuleActionKind.allCases) { kind in
                    Button(kind.label) { actions.append(RuleAction(kind: kind)) }
                }
            } label: {
                Label("添加动作", systemImage: "plus.circle")
            }
        }
    }

    /// 由 id 找到 Binding，保证 ForEach 内修改能写回数组
    private func binding(for action: RuleAction) -> Binding<RuleAction> {
        Binding(
            get: { actions.first { $0.id == action.id } ?? action },
            set: { newValue in
                if let i = actions.firstIndex(where: { $0.id == newValue.id }) {
                    actions[i] = newValue
                }
            }
        )
    }
}

// MARK: - 单个动作编辑行

@MainActor
struct ActionEditRow: View {
    @Binding var action: RuleAction

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: action.kind.icon)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 22)
                Text(action.kind.label)
                    .font(.subheadline)
                Spacer()
                Text(action.kind.phase.label)
                    .font(.caption2).foregroundStyle(.secondary)
            }
            detailFields
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var detailFields: some View {
        switch action.kind {
        case .switchPersona:
            TextField("角色 UUID（留空 = 关闭角色）", text: $action.personaID)
                .autocapitalization(.none)
                .font(.caption)
                .textFieldStyle(.roundedBorder)
        case .injectPrefix:
            TextField("注入到消息前方的文本，例：请用中文回答：", text: $action.prefix)
                .font(.caption)
                .textFieldStyle(.roundedBorder)
        case .enableIncognito:
            Text("触发后进入无痕会话；具体行为由宿主实现。")
                .font(.caption2).foregroundStyle(.secondary)
        case .setEffort:
            Picker("思考档位", selection: $action.effort) {
                ForEach(["none", "low", "medium", "high"], id: \.self) { value in
                    Text(value).tag(value)
                }
            }
            .pickerStyle(.segmented)
        case .clearAfterSend:
            Picker("清理目标", selection: $action.clearTarget) {
                ForEach(ClearTarget.allCases) { target in
                    Text(target.label).tag(target)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}
