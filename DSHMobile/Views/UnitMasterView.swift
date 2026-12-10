import SwiftUI
import Foundation

// MARK: - 科学单位换算大师界面 UnitMasterView
//
// 四个分页：换算 / 批量表 / 自定义公式 / 历史。
// 纯 SwiftUI + Foundation，无第三方依赖，无预览宏，无需传参即可构造 UnitMasterView()。

enum UnitMasterTab: String, CaseIterable, Identifiable, Hashable {
    case convert
    case batch
    case formulas
    case history

    var id: String { rawValue }

    var label: String {
        switch self {
        case .convert: return "换算"
        case .batch: return "批量表"
        case .formulas: return "公式"
        case .history: return "历史"
        }
    }

    var icon: String {
        switch self {
        case .convert: return "arrow.left.arrow.right"
        case .batch: return "tablecells"
        case .formulas: return "function"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

struct UnitMasterView: View {
    @StateObject private var core = UnitMasterCore.shared

    @State private var tab: UnitMasterTab = .convert
    @State private var historySearch: String = ""
    @State private var historyFilter: UnitMasterCategory? = nil
    @State private var favoritesOnly: Bool = false
    @State private var showClearConfirm: Bool = false

    @State private var formulaName: String = ""
    @State private var formulaExpression: String = ""
    @State private var formulaNote: String = ""
    @State private var formulaTestX: String = "1"
    @State private var formulaXReference: String = "1"
    @State private var editingFormulaID: String? = nil

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) {
                    headerView
                        .padding(.horizontal)
                        .padding(.top, 8)
                    tabPicker
                        .padding(.horizontal)
                        .padding(.top, 8)
                    contentView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                toastOverlay
            }
            .navigationTitle("科学单位换算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .alert("确认清空历史", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { core.clearHistory() }
            } message: {
                Text("将删除全部 \(core.history.count) 条换算历史，且不可恢复。")
            }
            .onChange(of: core.toastMessage) { newValue in
                guard !newValue.isEmpty else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                    if core.toastMessage == newValue { core.clearToast() }
                }
            }
            .onAppear { core.clearToast() }
        }
    }

    // MARK: - 顶部统计

    private var headerView: some View {
        HStack(spacing: 10) {
            statCard(title: "累计换算", value: "\(core.totalConversions)", icon: "arrow.left.arrow.right", color: .blue)
            statCard(title: "历史记录", value: "\(core.history.count)", icon: "clock", color: .orange)
            statCard(title: "收藏公式", value: "\(core.formulas.filter { $0.isFavorite }.count)", icon: "star.fill", color: .yellow)
            statCard(title: "单位数量", value: "\(core.currentUnits.count)", icon: "square.grid.2x2", color: .green)
        }
    }

    private func statCard(title: String, value: String, icon: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(color)
            Text(value)
                .font(.system(.headline, design: .rounded))
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 分页

    private var tabPicker: some View {
        Picker("功能分页", selection: $tab) {
            ForEach(UnitMasterTab.allCases) { item in
                Text(item.label).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var contentView: some View {
        switch tab {
        case .convert: convertView
        case .batch: batchView
        case .formulas: formulasView
        case .history: historyView
        }
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button { core.loadPresetFormulas() } label: {
                    Label("载入内置公式", systemImage: "plus.rectangle.on.rectangle")
                }
                Button { tab = .formulas } label: {
                    Label("自定义公式", systemImage: "function")
                }
                Button { tab = .history } label: {
                    Label("换算历史", systemImage: "clock.arrow.circlepath")
                }
                Divider()
                Button(role: .destructive) { showClearConfirm = true } label: {
                    Label("清空历史", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    // MARK: - 换算页

    private var convertView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                categoryChips
                conversionCard
                unitSelectionRow
                quickRow
                allUnitsPreview
            }
            .padding()
        }
    }

    private var categoryChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("换算类别").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(UnitMasterCategory.allCases) { category in
                        Button { core.setCategory(category) } label: {
                            VStack(spacing: 4) {
                                Image(systemName: category.icon)
                                Text(category.label).font(.caption)
                            }
                            .frame(width: 64, height: 58)
                            .background(
                                core.selectedCategory == category
                                    ? Color(umHex: category.hex)
                                    : Color.secondary.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                            .foregroundStyle(core.selectedCategory == category ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
            Text(core.selectedCategory.hint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var conversionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("输入数值").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { core.swapUnits() } label: {
                    Label("交换单位", systemImage: "arrow.left.arrow.right")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }

            HStack {
                TextField("数值，如 1/2 或 1e3", text: Binding(
                    get: { core.inputText },
                    set: { core.inputText = $0; core.persistInput() }
                ))
                .keyboardType(.numbersAndPunctuation)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .textFieldStyle(.plain)
                Text(core.fromUnit.symbol)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("换算结果").font(.caption).foregroundStyle(.secondary)
                    Text(resultText)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(umHex: core.selectedCategory.hex))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Spacer(minLength: 8)
                Text(core.toUnit.symbol)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)
            }

            HStack(spacing: 10) {
                Button { core.commitHistory() } label: {
                    Label("保存记录", systemImage: "bookmark")
                }
                .buttonStyle(.borderedProminent)

                Button { core.persistInput(); core.showToast("输入已保留") } label: {
                    Label("保留输入", systemImage: "checkmark.circle")
                }
                .buttonStyle(.bordered)

                Spacer()
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var resultText: String {
        guard let value = core.convertedValue else { return "—" }
        return UnitMasterCore.formatValue(value)
    }

    private var unitSelectionRow: some View {
        HStack(alignment: .top, spacing: 10) {
            unitMenu(title: "从", current: core.fromUnit) { id in core.setFromUnit(id) }
            Button { core.swapUnits() } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.title3)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, 20)
            unitMenu(title: "到", current: core.toUnit) { id in core.setToUnit(id) }
        }
    }

    private func unitMenu(title: String, current: UnitMasterUnit, onSelect: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Menu {
                ForEach(core.currentUnits) { unit in
                    Button { onSelect(unit.id) } label: {
                        HStack {
                            Text(unit.name)
                            Spacer()
                            Text(unit.symbol).foregroundStyle(.secondary)
                        }
                    }
                }
            } label: {
                HStack {
                    Text(current.name)
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(current.symbol)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var quickRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("常用快捷入口").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(UnitMasterCatalog.quickEntries) { quick in
                        Button { core.applyQuick(quick) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(quick.title)
                                    .font(.subheadline.weight(.semibold))
                                Text("示例 \(UnitMasterCore.formatValue(quick.sample))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                Color(umHex: quick.category.hex).opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var allUnitsPreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("当前类别全部单位").font(.headline)
                Spacer()
                Text("共 \(core.currentUnits.count) 个")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(core.currentUnits.prefix(8)) { unit in
                HStack(spacing: 8) {
                    Image(systemName: unit.id == core.fromUnitID ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(unit.id == core.fromUnitID ? Color(umHex: core.selectedCategory.hex) : Color.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(unit.name)
                        Text(unit.symbol)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(UnitMasterCore.formatValue(previewValue(for: unit)))
                        .font(.system(.subheadline, design: .monospaced))
                    Text(unit.symbol)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                }
                .font(.subheadline)
                .padding(.vertical, 3)
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func previewValue(for unit: UnitMasterUnit) -> Double {
        let input = UnitMasterCore.parseNumber(core.inputText) ?? 0
        return core.convert(input, from: core.fromUnit, to: unit)
    }

    // MARK: - 批量换算表页

    private var batchView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("批量模式", selection: Binding(
                    get: { core.batchMode },
                    set: { core.batchMode = $0; core.persistBatchMode() }
                )) {
                    ForEach(UnitMasterBatchMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 8) {
                    Text("批量数值（逗号 / 换行 / 分号分隔）")
                        .font(.headline)
                    TextEditor(text: Binding(
                        get: { core.batchText },
                        set: { core.batchText = $0; core.persistBatchText() }
                    ))
                    .frame(height: 100)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                    )
                    HStack {
                        Button("载入示例") { core.loadBatchSample() }
                            .buttonStyle(.bordered)
                        Button("清空数值") {
                            core.batchText = ""
                            core.persistBatchText()
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        Text("\(core.parseBatchValues().count) 个有效值")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .top, spacing: 10) {
                    unitMenu(title: "源单位", current: batchSourceUnit) { id in core.setBatchSource(id) }
                    if core.batchMode == .singleTarget {
                        unitMenu(title: "目标单位", current: batchTargetUnit) { id in core.setBatchTarget(id) }
                    }
                }

                if core.batchMode == .allUnits {
                    batchMatrix
                } else {
                    batchSingleTarget
                }
            }
            .padding()
        }
    }

    private var batchSourceUnit: UnitMasterUnit {
        core.unit(withID: core.batchSourceID) ?? core.currentUnits[0]
    }

    private var batchTargetUnit: UnitMasterUnit {
        core.unit(withID: core.batchTargetID) ?? core.currentUnits[0]
    }

    private var batchMatrix: some View {
        let values = core.parseBatchValues()
        let units = core.currentUnits
        let source = batchSourceUnit
        return Group {
            if values.isEmpty {
                emptyHint("输入数值后显示批量换算表")
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 0) {
                            Text("数值")
                                .frame(width: 92, alignment: .leading)
                                .font(.caption.bold())
                            ForEach(units) { unit in
                                Text(unit.symbol)
                                    .frame(width: 78)
                                    .font(.caption.bold())
                            }
                        }
                        .padding(.vertical, 8)
                        Divider()
                        ForEach(values.indices, id: \.self) { index in
                            HStack(spacing: 0) {
                                Text(UnitMasterCore.formatValue(values[index]))
                                    .frame(width: 92, alignment: .leading)
                                    .font(.caption.monospaced())
                                ForEach(units) { unit in
                                    Text(UnitMasterCore.formatValue(core.convert(values[index], from: source, to: unit)))
                                        .frame(width: 78)
                                        .font(.caption2.monospaced())
                                }
                            }
                            .padding(.vertical, 6)
                            Divider()
                        }
                    }
                }
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                Text("横向滚动查看全部 \(units.count) 个单位")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var batchSingleTarget: some View {
        let values = core.parseBatchValues()
        let source = batchSourceUnit
        let target = batchTargetUnit
        return Group {
            if values.isEmpty {
                emptyHint("输入数值后显示逐条换算结果")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(values.indices, id: \.self) { index in
                        HStack {
                            Text("\(UnitMasterCore.formatValue(values[index])) \(source.symbol)")
                                .font(.system(.subheadline, design: .monospaced))
                            Spacer()
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(UnitMasterCore.formatValue(core.convert(values[index], from: source, to: target))) \(target.symbol)")
                                .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                                .foregroundStyle(Color(umHex: core.selectedCategory.hex))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }
                    Button { core.commitBatchValues(values) } label: {
                        Label("保存全部 \(values.count) 条到历史", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    // MARK: - 自定义公式页

    private var formulasView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("公式参考值 x").font(.headline)
                    TextField("输入 x 查看所有公式结果", text: $formulaXReference)
                        .keyboardType(.numbersAndPunctuation)
                        .textFieldStyle(.roundedBorder)
                }

                HStack {
                    Toggle("仅看收藏", isOn: $favoritesOnly)
                    Spacer()
                    Button("载入内置公式") { core.loadPresetFormulas() }
                        .buttonStyle(.bordered)
                }

                formulaEditorCard

                Text("我的公式（\(visibleFormulas.count)）")
                    .font(.headline)
                ForEach(visibleFormulas) { formula in
                    formulaRow(formula)
                }
                if visibleFormulas.isEmpty {
                    emptyHint("还没有符合条件的公式，添加一个吧")
                }
            }
            .padding()
        }
    }

    private var visibleFormulas: [UnitMasterFormula] {
        core.formulas.filter { !favoritesOnly || $0.isFavorite }
    }

    private var formulaEditorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(editingFormulaID == nil ? "新增自定义公式" : "编辑公式")
                    .font(.headline)
                Spacer()
                if editingFormulaID != nil {
                    Button("取消编辑") { cancelEditing() }
                        .font(.caption)
                }
            }
            TextField("公式名称，如 英里→公里", text: $formulaName)
                .textFieldStyle(.roundedBorder)
            TextField("表达式，用 x 表示输入，如 x * 1.609344", text: $formulaExpression)
                .textFieldStyle(.roundedBorder)
            TextField("备注（可选）", text: $formulaNote)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 8) {
                Text("测试 x =").font(.caption)
                TextField("1", text: $formulaTestX)
                    .keyboardType(.numbersAndPunctuation)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                Spacer()
                if let result = draftResult {
                    Text("= \(UnitMasterCore.formatValue(result))")
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(.green)
                } else {
                    Text("表达式无效")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Button {
                saveFormula()
            } label: {
                Label(editingFormulaID == nil ? "收藏公式" : "保存修改", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .disabled(draftResult == nil || formulaName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var draftResult: Double? {
        let x = UnitMasterCore.parseNumber(formulaTestX) ?? 1
        return core.evaluateExpression(formulaExpression, x: x)
    }

    private func saveFormula() {
        let x = UnitMasterCore.parseNumber(formulaTestX) ?? 1
        if let id = editingFormulaID, var found = core.formulas.first(where: { $0.id == id }) {
            found.name = formulaName
            found.expression = formulaExpression
            found.note = formulaNote
            found.sampleX = x
            core.updateFormula(found)
        } else {
            core.addFormula(name: formulaName, expression: formulaExpression, note: formulaNote, sampleX: x)
        }
        cancelEditing()
    }

    private func startEditing(_ formula: UnitMasterFormula) {
        formulaName = formula.name
        formulaExpression = formula.expression
        formulaNote = formula.note
        formulaTestX = UnitMasterCore.formatValue(formula.sampleX)
        editingFormulaID = formula.id
    }

    private func cancelEditing() {
        editingFormulaID = nil
        formulaName = ""
        formulaExpression = ""
        formulaNote = ""
        formulaTestX = "1"
    }

    private func formulaRow(_ formula: UnitMasterFormula) -> some View {
        let x = UnitMasterCore.parseNumber(formulaXReference) ?? formula.sampleX
        let result = core.evaluateFormula(formula, x: x)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: formula.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(.orange)
                Text(formula.name)
                    .font(.headline)
                Spacer()
                Button { core.toggleFormulaFavorite(id: formula.id) } label: {
                    Image(systemName: formula.isFavorite ? "star.slash" : "star")
                }
                .buttonStyle(.borderless)
                Button { startEditing(formula) } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                Button { core.deleteFormula(id: formula.id) } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
            }
            Text(formula.expression)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
            if !formula.note.isEmpty {
                Text(formula.note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("x = \(UnitMasterCore.formatValue(x)) → ")
                    + Text(result.map { UnitMasterCore.formatValue($0) } ?? "无效")
                    .fontWeight(.semibold)
                Spacer()
                if result != nil {
                    Button("作为换算输入") {
                        if let value = result {
                            core.inputText = UnitMasterCore.formatValue(value)
                            core.persistInput()
                            tab = .convert
                            core.showToast("已将公式结果填入换算")
                        }
                    }
                    .font(.caption)
                }
            }
            .font(.subheadline)
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 历史页

    private var historyView: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                TextField("搜索单位符号 / 来源 / 类别", text: $historySearch)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Menu {
                        Button { historyFilter = nil } label: { Text("全部类别") }
                        ForEach(UnitMasterCategory.allCases) { category in
                            Button { historyFilter = category } label: {
                                Label(category.label, systemImage: category.icon)
                            }
                        }
                    } label: {
                        HStack {
                            Text(historyFilter?.label ?? "全部类别")
                            Image(systemName: "chevron.down")
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.secondary.opacity(0.10), in: Capsule())
                    }
                    Spacer()
                    Text("\(visibleHistory.count) 条")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()

            List {
                ForEach(visibleHistory) { entry in
                    historyRow(entry)
                }
            }
            .listStyle(.plain)

            HStack {
                Button("清空历史", role: .destructive) { showClearConfirm = true }
                Spacer()
                Text("累计换算 \(core.totalConversions) 次")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    private var visibleHistory: [UnitMasterHistoryEntry] {
        let query = historySearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return core.history.filter { entry in
            let categoryOK = historyFilter == nil || entry.category == historyFilter
            let textOK = query.isEmpty
                || entry.fromSymbol.lowercased().contains(query)
                || entry.toSymbol.lowercased().contains(query)
                || entry.source.lowercased().contains(query)
                || entry.category.label.lowercased().contains(query)
            return categoryOK && textOK
        }
    }

    private func historyRow(_ entry: UnitMasterHistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: entry.category.icon)
                    .foregroundStyle(Color(umHex: entry.category.hex))
                Text(entry.category.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(entry.source)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
            }
            HStack(spacing: 6) {
                Text("\(UnitMasterCore.formatValue(entry.input)) \(entry.fromSymbol)")
                    .font(.system(.subheadline, design: .monospaced))
                Image(systemName: "arrow.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(UnitMasterCore.formatValue(entry.output)) \(entry.toSymbol)")
                    .font(.system(.subheadline, design: .monospaced, weight: .semibold))
            }
            HStack {
                Text(formatDate(entry.date))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("再次使用") { core.applyHistory(entry) }
                    .font(.caption)
                Button { core.deleteHistory(id: entry.id) } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                core.deleteHistory(id: entry.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    // MARK: - 公共小组件

    private func emptyHint(_ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    private var toastOverlay: some View {
        Group {
            if !core.toastMessage.isEmpty {
                VStack {
                    Spacer()
                    Text(core.toastMessage)
                        .font(.subheadline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .animation(.easeOut(duration: 0.2), value: core.toastMessage)
            }
        }
    }
}

// MARK: - 颜色工具（唯一前缀，避免与工程其它扩展冲突）

private extension Color {
    init(umHex: String) {
        let cleaned = umHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var rgbValue: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgbValue)
        let red = Double((rgbValue >> 16) & 0xFF) / 255.0
        let green = Double((rgbValue >> 8) & 0xFF) / 255.0
        let blue = Double(rgbValue & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }
}
