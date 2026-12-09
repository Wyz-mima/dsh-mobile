import Foundation
import SwiftUI

// MARK: - 自定义单位管理面板

/// 自定义线性单位对的管理与即时换算面板。
struct UnitConverterProCustomView: View {
    @ObservedObject var core: UnitConverterProCore
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var fromName: String = ""
    @State private var toName: String = ""
    @State private var factorText: String = "1"
    @State private var message: String = ""
    @State private var selectedRuleID: UUID?
    @State private var customInput: String = "1"
    @State private var forward: Bool = true

    /// 当前选中的自定义规则。
    private var selectedRule: UnitConverterProCustomRule? {
        return core.store.customRules.first { $0.id == selectedRuleID }
    }

    var body: some View {
        NavigationStack {
            Form {
                instantSection
                addRuleSection
                rulesSection
            }
            .navigationTitle("自定义单位")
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

    // MARK: 即时换算

    private var instantSection: some View {
        Section("即时换算") {
            if let rule = selectedRule {
                HStack(spacing: 10) {
                    TextField("数值", text: $customInput)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        forward.toggle()
                    } label: {
                        Image(systemName: "arrow.left.and.right")
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 6) {
                    Text(forward ? rule.fromName : rule.toName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 6)
                    Text(UnitConverterProCore.format(
                        core.convertCustom(Double(customInput.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0,
                                           rule: rule,
                                           forward: forward)
                    ))
                    .font(.headline.monospacedDigit())
                    Text(forward ? rule.toName : rule.fromName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Text(rule.expression)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("从下方选择一条自定义规则即可换算")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 新增规则

    private var addRuleSection: some View {
        Section("新增规则（1 A = x B）") {
            TextField("规则名称，例如：英尺-米", text: $name)
            HStack(spacing: 8) {
                TextField("A 单位", text: $fromName)
                    .textFieldStyle(.roundedBorder)
                Text("=")
                    .foregroundStyle(.secondary)
                TextField("B 单位", text: $toName)
                    .textFieldStyle(.roundedBorder)
            }
            HStack(spacing: 8) {
                Text("1")
                    .foregroundStyle(.secondary)
                TextField("x（换算系数）", text: $factorText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
            }
            if !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Button("添加规则") {
                addRule()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: 已有规则

    private var rulesSection: some View {
        Section("已有规则") {
            if core.store.customRules.isEmpty {
                Text("暂无自定义单位对")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.store.customRules) { rule in
                    HStack(spacing: 8) {
                        Button {
                            selectedRuleID = rule.id
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.name)
                                    .font(.subheadline)
                                Text(rule.expression)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 4)
                        if selectedRuleID == rule.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                        Button {
                            core.deleteCustomRule(id: rule.id)
                            if selectedRuleID == rule.id {
                                selectedRuleID = nil
                            }
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// 提交新增规则。
    private func addRule() {
        let factor = Double(factorText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        if let error = core.addCustomRule(name: name,
                                          fromName: fromName,
                                          toName: toName,
                                          factor: factor) {
            message = error
            return
        }
        name = ""
        fromName = ""
        toName = ""
        factorText = "1"
        message = "规则已添加，可在上方即时换算"
    }
}

// MARK: - 主视图

/// 全能单位换算入口，可无参初始化：UnitConverterProView()。
struct UnitConverterProView: View {
    @StateObject private var core = UnitConverterProCore()
    @State private var showingCustom: Bool = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                categoryBar
                inputCard
                List {
                    resultsSection
                    quickPairsSection
                    customSection
                    historySection
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("全能单位换算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingCustom = true
                    } label: {
                        Image(systemName: "function")
                    }
                }
            }
            .sheet(isPresented: $showingCustom) {
                UnitConverterProCustomView(core: core)
            }
        }
    }

    // MARK: 类别横滑选择

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(UnitConverterProCategory.allCases) { category in
                    Button {
                        core.selectCategory(category)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: category.icon)
                                .font(.system(size: 16))
                            Text(category.displayName)
                                .font(.caption2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(category == core.selectedCategory
                                    ? Color.accentColor.opacity(0.16)
                                    : Color.gray.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(category == core.selectedCategory
                                        ? Color.accentColor
                                        : Color.clear,
                                        lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
        .frame(height: 74)
        .padding(.vertical, 6)
    }

    // MARK: 输入卡片

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("输入数值")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                Text(core.selectedCategory.summary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack(spacing: 10) {
                TextField("0", text: $core.inputText)
                    .keyboardType(.decimalPad)
                    .font(.title2.monospacedDigit())
                    .textFieldStyle(.roundedBorder)

                Menu {
                    ForEach(core.currentUnits) { unit in
                        Button {
                            core.selectFromUnit(id: unit.id)
                        } label: {
                            Text("\(unit.name) · \(unit.symbol)")
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(core.fromUnit.symbol)
                            .font(.headline)
                        Image(systemName: "chevron.down")
                            .font(.caption)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    // MARK: 实时结果

    private var resultsSection: some View {
        Section {
            ForEach(core.results()) { result in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.unit.name)
                            .font(.subheadline)
                        Text(result.unit.symbol)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    Text(result.displayText)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(result.unit.id == core.fromUnit.id
                                         ? Color.secondary
                                         : Color.primary)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    core.recordHistory(toUnitID: result.unit.id)
                }
            }
        } header: {
            Text("换算结果（点击可记录）")
        }
    }

    // MARK: 快捷对

    private var quickPairsSection: some View {
        Section {
            ForEach(UnitConverterProCore.presetQuickPairs) { pair in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pair.title)
                            .font(.subheadline)
                        Text(pair.category.displayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 6)
                    if let value = core.convert(core.inputValue,
                                                category: pair.category,
                                                fromID: pair.fromID,
                                                toID: pair.toID) {
                        Text(UnitConverterProCore.format(value))
                            .font(.subheadline.monospacedDigit())
                    }
                    Button {
                        core.toggleFavorite(pair.id)
                    } label: {
                        Image(systemName: core.isFavorite(pair.id) ? "star.fill" : "star")
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    core.recordQuickPair(pair)
                }
            }
        } header: {
            Text("常用换算快捷对")
        }
    }

    // MARK: 自定义单位

    private var customSection: some View {
        Section {
            if core.store.customRules.isEmpty {
                Text("暂无自定义单位对")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.store.customRules) { rule in
                    HStack {
                        Text(rule.name)
                            .font(.subheadline)
                        Spacer(minLength: 6)
                        Text(rule.expression)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Button {
                showingCustom = true
            } label: {
                Label("管理自定义单位", systemImage: "function")
            }
        } header: {
            Text("自定义单位（线性）")
        }
    }

    // MARK: 历史记录

    private var historySection: some View {
        Section {
            if core.store.history.isEmpty {
                Text("暂无换算记录")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.store.history) { item in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.expression)
                                .font(.subheadline)
                                .lineLimit(1)
                            Text(item.timeText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 6)
                        Button {
                            core.deleteHistory(id: item.id)
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        } header: {
            HStack {
                Text("历史记录")
                Spacer(minLength: 6)
                Button("清空") {
                    core.clearHistory()
                }
                .font(.caption)
            }
        }
    }
}
