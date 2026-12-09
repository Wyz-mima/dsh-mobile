import Foundation
import SwiftUI
import UIKit

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型。
extension Color {
    init(okr_hex: String) {
        let cleaned = okr_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 编辑目标

/// 目标编辑呈现目标；objective 为 nil 表示新增。
struct OKRTrackerObjectiveEditorTarget: Identifiable {
    let id = UUID()
    let objective: OKRTrackerObjective?
}

/// 关键结果编辑呈现目标；kr 为 nil 表示新增。
struct OKRTrackerKREditorTarget: Identifiable {
    let id = UUID()
    let objectiveID: UUID
    let kr: OKRTrackerKR?
}

// MARK: - 关键结果卡片

/// 单条关键结果：显示进度、快速增减、直接输入入口与更新历史时间线。
struct OKRTrackerKRCard: View {
    let objectiveID: UUID
    let kr: OKRTrackerKR
    let core: OKRTrackerCore
    let onEdit: () -> Void

    @State private var showingHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(kr.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(OKRTrackerCore.formatNumber(kr.currentValue)) \(kr.unit)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(kr.isAchieved ? Color.green : Color.primary)
            }

            HStack(spacing: 8) {
                ProgressView(value: kr.progress)
                    .tint(kr.isAchieved ? Color.green : Color.accentColor)
                Text("\(Int(kr.progress * 100))%")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }

            HStack(spacing: 8) {
                Button {
                    core.adjustKRValue(objectiveID: objectiveID, krID: kr.id, delta: -kr.quickStep)
                } label: {
                    Image(systemName: "minus")
                }
                Button {
                    core.adjustKRValue(objectiveID: objectiveID, krID: kr.id, delta: kr.quickStep)
                } label: {
                    Image(systemName: "plus")
                }
                Button("输入数值") {
                    onEdit()
                }
                Spacer(minLength: 0)
                Button {
                    showingHistory.toggle()
                } label: {
                    Label("历史 \(kr.history.count)", systemImage: "clock.arrow.circlepath")
                }
            }
            .font(.caption2)
            .buttonStyle(.bordered)

            if showingHistory {
                historyTimeline
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 2)
    }

    /// 数值更新历史时间线。
    private var historyTimeline: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(kr.history.reversed())) { entry in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(OKRTrackerCore.formatNumber(entry.fromValue)) → "
                            + "\(OKRTrackerCore.formatNumber(entry.toValue)) \(kr.unit)")
                            .font(.caption2)
                        Text(OKRTrackerCore.formatDateTime(entry.date))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if !entry.note.isEmpty {
                            Text(entry.note)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if kr.history.isEmpty {
                Text("暂无更新记录")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(UIColor.tertiarySystemBackground)))
    }
}

// MARK: - 目标卡片

/// 单个目标卡片：整体进度条、状态标签、关键结果列表与操作入口。
struct OKRTrackerObjectiveCard: View {
    let objective: OKRTrackerObjective
    let status: OKRTrackerStatus
    let core: OKRTrackerCore
    let onEdit: () -> Void
    let onAddKR: () -> Void
    let onEditKR: (OKRTrackerKR) -> Void

    @State private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(objective.title)
                        .font(.headline)
                    if !objective.detail.isEmpty {
                        Text(objective.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Text(status.displayName)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .foregroundStyle(Color(okr_hex: status.colorHex))
                    .background(Color(okr_hex: status.colorHex).opacity(0.16))
                    .clipShape(Capsule())
            }

            HStack(spacing: 8) {
                ProgressView(value: objective.progress)
                    .tint(Color(okr_hex: status.colorHex))
                Text("\(Int(objective.progress * 100))%")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }

            Divider()

            DisclosureGroup(isExpanded: $expanded) {
                ForEach(objective.keyResults) { kr in
                    OKRTrackerKRCard(objectiveID: objective.id,
                                     kr: kr,
                                     core: core,
                                     onEdit: { onEditKR(kr) })
                }
                Button {
                    onAddKR()
                } label: {
                    Label("添加关键结果", systemImage: "plus.circle")
                }
                .font(.caption)
                .buttonStyle(.bordered)
            } label: {
                Text("关键结果 · \(objective.keyResults.count) 项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    onEdit()
                } label: {
                    Label("编辑目标", systemImage: "pencil")
                }
                Spacer(minLength: 0)
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(UIColor.secondarySystemBackground)))
    }
}

// MARK: - 目标编辑表单

/// 新增 / 编辑目标的表单。
struct OKRTrackerObjectiveEditorView: View {
    let target: OKRTrackerObjectiveEditorTarget
    let core: OKRTrackerCore

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var detail: String

    init(target: OKRTrackerObjectiveEditorTarget, core: OKRTrackerCore) {
        self.target = target
        self.core = core
        if let objective = target.objective {
            _title = State(initialValue: objective.title)
            _detail = State(initialValue: objective.detail)
        } else {
            _title = State(initialValue: "")
            _detail = State(initialValue: "")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("目标") {
                    TextField("目标标题", text: $title)
                    TextField("说明（可选）", text: $detail)
                }

                if let objective = target.objective {
                    Section {
                        Button(role: .destructive) {
                            core.deleteObjective(id: objective.id)
                            dismiss()
                        } label: {
                            Label("删除此目标", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.objective == nil ? "添加目标" : "编辑目标")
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

    /// 保存目标并关闭表单。
    private func save() {
        if let objective = target.objective {
            core.updateObjective(id: objective.id, title: title, detail: detail)
        } else {
            core.addObjective(title: title, detail: detail)
        }
        dismiss()
    }
}

// MARK: - 关键结果编辑表单

/// 新增 / 编辑关键结果的表单，可直接输入当前值并附更新备注。
struct OKRTrackerKREditorView: View {
    let target: OKRTrackerKREditorTarget
    let core: OKRTrackerCore

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var startText: String
    @State private var currentText: String
    @State private var targetText: String
    @State private var unit: String
    @State private var note: String

    init(target: OKRTrackerKREditorTarget, core: OKRTrackerCore) {
        self.target = target
        self.core = core
        if let kr = target.kr {
            _title = State(initialValue: kr.title)
            _startText = State(initialValue: OKRTrackerCore.formatNumber(kr.startValue))
            _currentText = State(initialValue: OKRTrackerCore.formatNumber(kr.currentValue))
            _targetText = State(initialValue: OKRTrackerCore.formatNumber(kr.targetValue))
            _unit = State(initialValue: kr.unit)
        } else {
            _title = State(initialValue: "")
            _startText = State(initialValue: "0")
            _currentText = State(initialValue: "0")
            _targetText = State(initialValue: "100")
            _unit = State(initialValue: "")
        }
        _note = State(initialValue: "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("关键结果") {
                    TextField("关键结果标题", text: $title)
                    TextField("单位（如：个、%、万元）", text: $unit)
                }

                Section("数值") {
                    HStack {
                        Text("起始值")
                        TextField("0", text: $startText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("当前值")
                        TextField("0", text: $currentText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("目标值")
                        TextField("100", text: $targetText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    TextField("本次更新备注（可选）", text: $note)
                }

                if let kr = target.kr {
                    Section("当前进度") {
                        HStack {
                            Text("自动计算")
                            Spacer(minLength: 0)
                            Text("\(Int(kr.progress * 100))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("更新次数")
                            Spacer(minLength: 0)
                            Text("\(kr.history.count)")
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section {
                        Button(role: .destructive) {
                            core.deleteKeyResult(objectiveID: target.objectiveID, krID: kr.id)
                            dismiss()
                        } label: {
                            Label("删除此关键结果", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.kr == nil ? "添加关键结果" : "编辑关键结果")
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

    /// 把文本安全地转换为有限数值。
    private func number(from text: String, fallback: Double) -> Double {
        guard let value = Double(text), value.isFinite else { return fallback }
        return value
    }

    /// 保存关键结果并关闭表单。
    private func save() {
        let start = number(from: startText, fallback: 0)
        let current = number(from: currentText, fallback: start)
        let targetValue = number(from: targetText, fallback: start)
        if let kr = target.kr {
            core.updateKeyResult(objectiveID: target.objectiveID,
                                 krID: kr.id,
                                 title: title,
                                 startValue: start,
                                 currentValue: current,
                                 targetValue: targetValue,
                                 unit: unit,
                                 note: note)
        } else {
            core.addKeyResult(objectiveID: target.objectiveID,
                              title: title,
                              startValue: start,
                              currentValue: current,
                              targetValue: targetValue,
                              unit: unit,
                              note: note)
        }
        dismiss()
    }
}

// MARK: - 季度选择

/// 季度选择面板：年份 + 四个季度，并显示各季度目标数量。
struct OKRTrackerQuarterPickerView: View {
    let core: OKRTrackerCore

    @Environment(\.dismiss) private var dismiss
    @State private var year: Int

    init(core: OKRTrackerCore) {
        self.core = core
        let parsed = OKRTrackerQuarter.parse(core.selectedQuarterKey)
        _year = State(initialValue: parsed?.0 ?? OKRTrackerQuarter.currentYear())
    }

    private var years: [Int] {
        let current = OKRTrackerQuarter.currentYear()
        return Array((current - 3)...(current + 2))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("年份") {
                    Picker("选择年份", selection: $year) {
                        ForEach(years, id: \.self) { value in
                            Text("\(value) 年").tag(value)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section("季度") {
                    ForEach(OKRTrackerQuarter.allQuarters, id: \.self) { quarter in
                        quarterRow(year: year, quarter: quarter)
                    }
                }

                Section {
                    Text("每个季度独立保存目标；可通过主界面的菜单复制上季度目标。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("切换季度")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }

    /// 单个季度行。
    @ViewBuilder
    private func quarterRow(year: Int, quarter: Int) -> some View {
        let key = OKRTrackerQuarter.key(year: year, quarter: quarter)
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(OKRTrackerQuarter.displayName(for: key))
                    .font(.subheadline.weight(.medium))
                Text("\(core.objectives(for: key).count) 个目标")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if key == core.selectedQuarterKey {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            core.selectQuarter(key: key)
            dismiss()
        }
    }
}

// MARK: - 报告预览

/// Markdown 报告预览：支持复制文本与写入本地 Documents 目录。
struct OKRTrackerReportView: View {
    let core: OKRTrackerCore
    let key: String
    let text: String

    @Environment(\.dismiss) private var dismiss
    @State private var message = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    Text(text)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                Divider()
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Button("复制 Markdown") {
                            UIPasteboard.general.string = text
                            message = "已复制到剪贴板"
                        }
                        Button("保存到文件") {
                            if let path = core.saveMarkdownToDocuments(key: key) {
                                message = "已保存：\(path)"
                            } else {
                                message = "保存失败，请重试"
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    if !message.isEmpty {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding()
            }
            .navigationTitle("季度报告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 主视图

/// OKR 目标追踪器入口，可无参初始化：OKRTrackerView()。
struct OKRTrackerView: View {
    @StateObject private var core = OKRTrackerCore()
    @State private var objectiveEditorTarget: OKRTrackerObjectiveEditorTarget? = nil
    @State private var krEditorTarget: OKRTrackerKREditorTarget? = nil
    @State private var showingQuarterPicker = false
    @State private var showingReport = false
    @State private var reportText = ""
    @State private var sortByProgress = false
    @State private var pendingCopySource: String? = nil
    @State private var alertText: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                quarterHeader
                summaryBar
                Divider()
                objectiveList
            }
            .navigationTitle("OKR 目标追踪")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            sortByProgress.toggle()
                        } label: {
                            Label(sortByProgress ? "取消按进度排序" : "按进度排序",
                                  systemImage: "arrow.down.circle")
                        }
                        Button {
                            pendingCopySource = core.previousQuarterKey()
                        } label: {
                            Label("复制上季度目标", systemImage: "doc.on.doc")
                        }
                        Button {
                            reportText = core.exportMarkdown(for: core.selectedQuarterKey)
                            showingReport = true
                        } label: {
                            Label("导出季度报告", systemImage: "square.and.arrow.up")
                        }
                        Divider()
                        Button {
                            showingQuarterPicker = true
                        } label: {
                            Label("切换季度", systemImage: "calendar")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showingQuarterPicker) {
                OKRTrackerQuarterPickerView(core: core)
            }
            .sheet(item: $objectiveEditorTarget) { target in
                OKRTrackerObjectiveEditorView(target: target, core: core)
            }
            .sheet(item: $krEditorTarget) { target in
                OKRTrackerKREditorView(target: target, core: core)
            }
            .sheet(isPresented: $showingReport) {
                OKRTrackerReportView(core: core, key: core.selectedQuarterKey, text: reportText)
            }
            .alert("提示", isPresented: Binding(
                get: { return alertText != nil },
                set: { if !$0 { alertText = nil } }
            )) {
                Button("好的", role: .cancel) {
                    alertText = nil
                }
            } message: {
                Text(alertText ?? "")
            }
            .alert("复制上季度目标", isPresented: Binding(
                get: { return pendingCopySource != nil },
                set: { if !$0 { pendingCopySource = nil } }
            )) {
                Button("取消", role: .cancel) {
                    pendingCopySource = nil
                }
                Button("复制") {
                    if let source = pendingCopySource {
                        let ok = core.copyQuarter(from: source, to: core.selectedQuarterKey)
                        alertText = ok ? "已复制目标并重置数值与历史。" : "上季度没有可复制的目标。"
                    }
                    pendingCopySource = nil
                }
            } message: {
                Text(copyConfirmMessage())
            }
        }
    }

    // MARK: 季度切换

    private var quarterHeader: some View {
        HStack(spacing: 10) {
            Button {
                core.moveQuarter(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.bordered)

            Button {
                showingQuarterPicker = true
            } label: {
                VStack(spacing: 2) {
                    Text(OKRTrackerQuarter.displayName(for: core.selectedQuarterKey))
                        .font(.headline)
                    Text("点击切换季度")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(minWidth: 150)
            }
            .buttonStyle(.borderless)

            Button {
                core.moveQuarter(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.bordered)

            Button("本季") {
                core.selectQuarter(key: OKRTrackerQuarter.currentKey())
            }
            .font(.caption)
            .buttonStyle(.bordered)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    // MARK: 统计栏

    private var summaryBar: some View {
        let objectives = core.currentObjectives
        let allKR = objectives.flatMap { $0.keyResults }
        let achieved = allKR.filter { $0.isAchieved }.count
        let overall = objectives.isEmpty
            ? 0
            : objectives.reduce(0.0) { $0 + $1.progress } / Double(objectives.count)

        return VStack(spacing: 6) {
            HStack {
                Text("季度整体进度")
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
                Text("\(Int(overall * 100))%")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: overall)
                .tint(Color.accentColor)
            HStack {
                Text("\(objectives.count) 个目标 · \(allKR.count) 个关键结果")
                Spacer(minLength: 0)
                Text("已达成 \(achieved)")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    // MARK: 目标列表

    private var objectiveList: some View {
        let objectives = sortedObjectives()
        return ZStack {
            List {
                ForEach(objectives) { objective in
                    OKRTrackerObjectiveCard(
                        objective: objective,
                        status: core.status(for: objective),
                        core: core,
                        onEdit: {
                            objectiveEditorTarget = OKRTrackerObjectiveEditorTarget(objective: objective)
                        },
                        onAddKR: {
                            krEditorTarget = OKRTrackerKREditorTarget(objectiveID: objective.id, kr: nil)
                        },
                        onEditKR: { kr in
                            krEditorTarget = OKRTrackerKREditorTarget(objectiveID: objective.id, kr: kr)
                        }
                    )
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        core.deleteObjective(id: objectives[index].id)
                    }
                }
            }
            .listStyle(.insetGrouped)

            if objectives.isEmpty {
                emptyState
            }
        }
        .overlay(alignment: .bottom) {
            Button {
                objectiveEditorTarget = OKRTrackerObjectiveEditorTarget(objective: nil)
            } label: {
                Label("添加目标", systemImage: "plus.circle.fill")
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .padding(.bottom, 12)
        }
    }

    /// 无目标时的占位视图。
    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "target")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("本季度还没有目标")
                .font(.headline)
            Text("点击下方按钮添加，或从菜单复制上季度目标")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    /// 按进度排序（降序），未开启时保持原始顺序。
    private func sortedObjectives() -> [OKRTrackerObjective] {
        let list = core.currentObjectives
        if sortByProgress {
            return list.sorted { $0.progress > $1.progress }
        }
        return list
    }

    /// 复制确认弹窗的说明文案。
    private func copyConfirmMessage() -> String {
        guard let source = pendingCopySource else {
            return "将把上季度的目标复制到当前季度，并重置为起始值。"
        }
        let name = OKRTrackerQuarter.displayName(for: source)
        return "将把 \(name) 的目标复制到当前季度，并重置为起始值。"
    }
}
