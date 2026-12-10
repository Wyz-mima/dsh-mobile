import SwiftUI
import Foundation
import UIKit

/// 加权决策矩阵界面：定义准则与权重 → 为各方案打分 → 查看加权排序 / 雷达对比 / 敏感性提示 → 保存历史。
/// 纯 SwiftUI + Foundation，无第三方依赖，无需构造参数。
struct DecisionMatrixView: View {
    @StateObject private var core = DecisionMatrixCore.shared

    @State private var tab = 0
    @State private var newCriterionName = ""
    @State private var newCriterionWeight: Double = 20
    @State private var newOptionName = ""
    @State private var editText = ""
    @State private var renameCriterionID: UUID?
    @State private var renameOptionID: UUID?
    @State private var showRenameCriterion = false
    @State private var showRenameOption = false
    @State private var showClearHistory = false
    @State private var showClearCurrent = false
    @State private var showSampleConfirm = false

    private let palette: [Color] = [.blue, .orange, .green, .purple, .pink, .teal]

    private static let dmDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                pickerBar

                Group {
                    if tab == 0 {
                        matrixScrollView
                    } else if tab == 1 {
                        analysisScrollView
                    } else {
                        historyScrollView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("加权决策矩阵")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSampleConfirm = true
                    } label: {
                        Image(systemName: "sparkles")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            showClearCurrent = true
                        } label: {
                            Image(systemName: "square.on.square")
                        }
                        Button {
                            core.saveDecision()
                        } label: {
                            Image(systemName: "square.and.arrow.down")
                        }
                        .disabled(!core.isDataReady)
                    }
                }
            }
            .alert("载入示例？", isPresented: $showSampleConfirm) {
                Button("取消", role: .cancel) {}
                Button("载入") { core.loadSample() }
            } message: {
                Text("将用「选购新手机」示例替换当前编辑区，已保存的历史不受影响。")
            }
            .alert("清空当前矩阵？", isPresented: $showClearCurrent) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { core.clearCurrent() }
            } message: {
                Text("将清空标题、准则、方案与得分，历史记录保留。")
            }
            .alert("清空全部历史？", isPresented: $showClearHistory) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { core.clearAllRecords() }
            } message: {
                Text("所有已保存的决策快照将被删除，且不可恢复。")
            }
            .alert("重命名准则", isPresented: $showRenameCriterion) {
                TextField("准则名称", text: $editText)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    if let id = renameCriterionID { core.renameCriterion(id: id, name: editText) }
                }
            }
            .alert("重命名方案", isPresented: $showRenameOption) {
                TextField("方案名称", text: $editText)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    if let id = renameOptionID { core.renameOption(id: id, name: editText) }
                }
            }
        }
    }

    // MARK: - 顶部切换

    private var pickerBar: some View {
        Picker("模块", selection: $tab) {
            Text("矩阵").tag(0)
            Text("分析").tag(1)
            Text("历史").tag(2)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    // MARK: - 矩阵页

    private var matrixScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                overviewCard
                criteriaSection
                optionsSection
                scoresSection
                statusLine
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("决策标题", text: Binding(
                get: { core.title },
                set: { core.setTitle($0) }
            ))
            .font(.title3.bold())
            .textFieldStyle(.roundedBorder)

            HStack(spacing: 12) {
                statChip(title: "准则", value: "\(core.criteria.count)", symbol: "scope")
                statChip(title: "方案", value: "\(core.options.count)", symbol: "square.stack.3d.up")
                statChip(title: "权重和", value: core.weightText, symbol: "percent")
            }

            if let winner = core.winner {
                HStack(spacing: 8) {
                    Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                    Text("当前领先：\(winner.optionName)")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(winner.scoreText) 分")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func statChip(title: String, value: String, symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private var criteriaSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("决策准则", symbol: "scope", count: core.criteria.count)

            if core.criteria.isEmpty {
                emptyHint("暂无准则，先在下方添加")
            } else {
                ForEach(core.criteria) { criterion in
                    criterionRow(criterion)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                TextField("新准则名称，如：价格", text: $newCriterionName)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Text("权重").font(.caption).foregroundStyle(.secondary)
                    Slider(value: $newCriterionWeight, in: 0...100, step: 1)
                    Text("\(Int(newCriterionWeight))")
                        .font(.caption.monospacedDigit())
                        .frame(width: 30, alignment: .trailing)
                }
                Button {
                    core.addCriterion(name: newCriterionName, weight: newCriterionWeight)
                    newCriterionName = ""
                } label: {
                    Label("添加准则", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(newCriterionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func criterionRow(_ criterion: DecisionMatrixCriterion) -> some View {
        let share = core.totalWeight > 0 ? criterion.weight / core.totalWeight : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(criterion.name).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Int((share * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button {
                    editText = criterion.name
                    renameCriterionID = criterion.id
                    showRenameCriterion = true
                } label: {
                    Image(systemName: "pencil").font(.caption)
                }
                .buttonStyle(.borderless)
                Button(role: .destructive) {
                    core.removeCriterion(id: criterion.id)
                } label: {
                    Image(systemName: "trash").font(.caption)
                }
                .buttonStyle(.borderless)
            }
            HStack {
                Slider(value: Binding(
                    get: { criterion.weight },
                    set: { core.setCriterionWeight(id: criterion.id, weight: $0) }
                ), in: 0...100, step: 1)
                Text(criterion.weightText)
                    .font(.caption.monospacedDigit())
                    .frame(width: 26, alignment: .trailing)
            }
            if !criterion.note.isEmpty {
                Text(criterion.note).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("候选方案", symbol: "square.stack.3d.up", count: core.options.count)

            if core.options.isEmpty {
                emptyHint("暂无方案，先在下方添加")
            } else {
                ForEach(core.options) { option in
                    optionRow(option)
                }
            }

            HStack(spacing: 8) {
                TextField("新方案名称，如：方案 A", text: $newOptionName)
                    .textFieldStyle(.roundedBorder)
                Button {
                    core.addOption(name: newOptionName)
                    newOptionName = ""
                } label: {
                    Image(systemName: "plus.circle.fill").font(.title3)
                }
                .buttonStyle(.borderless)
                .disabled(newOptionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func optionRow(_ option: DecisionMatrixOption) -> some View {
        let result = core.ranking.first { $0.id == option.id }
        return HStack(spacing: 10) {
            if let result = result, result.rank == 1 {
                Image(systemName: "crown.fill").foregroundStyle(.yellow)
            } else {
                Image(systemName: "circle").foregroundStyle(.tertiary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(option.name).font(.subheadline.weight(.semibold))
                if !option.note.isEmpty {
                    Text(option.note).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let result = result {
                Text("#\(result.rank)").font(.caption.bold()).foregroundStyle(.secondary)
                Text(result.scoreText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(color(for: core.ranking.firstIndex { $0.id == option.id } ?? 0))
            }
            Button {
                editText = option.name
                renameOptionID = option.id
                showRenameOption = true
            } label: {
                Image(systemName: "pencil").font(.caption)
            }
            .buttonStyle(.borderless)
            Button(role: .destructive) {
                core.removeOption(id: option.id)
            } label: {
                Image(systemName: "trash").font(.caption)
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var scoresSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("评分矩阵", symbol: "number", count: core.options.count * core.criteria.count)
            HStack {
                Text("每项 0–10 分，拖动滑块即时更新排序")
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button("重置为 5") { core.resetAllScores() }
                    .font(.caption)
                    .buttonStyle(.bordered)
            }

            if core.criteria.isEmpty || core.options.isEmpty {
                emptyHint("先添加准则与方案后即可打分")
            } else {
                ForEach(core.options) { option in
                    scoreCard(option)
                }
            }
        }
    }

    private func scoreCard(_ option: DecisionMatrixOption) -> some View {
        let optionIndex = core.ranking.firstIndex { $0.id == option.id } ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle().fill(color(for: optionIndex)).frame(width: 8, height: 8)
                Text(option.name).font(.subheadline.bold())
                Spacer()
                Text(core.ranking.first { $0.id == option.id }?.scoreText ?? "—")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            ForEach(core.criteria) { criterion in
                HStack(spacing: 8) {
                    Text(criterion.name)
                        .font(.caption)
                        .frame(width: 72, alignment: .leading)
                        .lineLimit(1)
                    Slider(value: Binding(
                        get: { core.score(optionID: option.id, criterionID: criterion.id) },
                        set: { core.setScore(optionID: option.id, criterionID: criterion.id, value: $0) }
                    ), in: 0...10, step: 0.5)
                    Text(String(format: "%.1f", core.score(optionID: option.id, criterionID: criterion.id)))
                        .font(.caption.monospacedDigit())
                        .frame(width: 30, alignment: .trailing)
                }
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 分析页

    private var analysisScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                rankingSection
                radarSection
                sensitivitySection
                conclusionSection
                statusLine
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    private var rankingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("加权排序", symbol: "chart.bar.fill", count: core.ranking.count)
            if core.ranking.isEmpty {
                emptyHint("设置权重并为方案打分后显示排序")
            } else {
                ForEach(core.ranking) { result in
                    rankingRow(result)
                }
            }
        }
    }

    private func rankingRow(_ result: DecisionMatrixResult) -> some View {
        let index = max(0, result.rank - 1)
        return HStack(spacing: 10) {
            Text("\(result.rank)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(result.rank == 1 ? .orange : .secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(result.optionName).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(result.scoreText) / 10")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.12))
                        Capsule()
                            .fill(color(for: index))
                            .frame(width: max(4, geo.size.width * CGFloat(result.normalizedScore)))
                    }
                }
                .frame(height: 10)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var radarSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("雷达对比图", symbol: "hexagon", count: core.options.count)
            if core.criteria.count < 3 {
                emptyHint("至少添加 3 个准则才能绘制雷达图")
            } else {
                DecisionMatrixRadarChart(
                    criteria: core.criteria,
                    options: core.options,
                    colors: palette
                )
                .frame(height: 280)

                HStack(spacing: 14) {
                    ForEach(Array(core.options.enumerated()), id: \.element.id) { index, option in
                        HStack(spacing: 5) {
                            Circle().fill(color(for: index)).frame(width: 8, height: 8)
                            Text(option.name).font(.caption2).lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var sensitivitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("敏感性提示", symbol: "waveform.path.ecg", count: core.sensitivity.count)

            if core.closeRace {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(String(format: "头名差距仅 %.2f 分，权重微调可能改变排序", core.topGap))
                        .font(.caption.weight(.semibold))
                }
                .padding(10)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }

            if core.sensitivity.isEmpty {
                emptyHint("暂无可分析的准则")
            } else {
                ForEach(core.sensitivity) { item in
                    sensitivityRow(item)
                }
            }
        }
    }

    private func sensitivityRow(_ item: DecisionMatrixSensitivity) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(item.criterionName).font(.subheadline.weight(.semibold))
                Spacer()
                Text("权重 \(item.weightPercent)%")
                    .font(.caption2).foregroundStyle(.secondary)
                Text(item.impactLabel)
                    .font(.caption2.bold())
                    .foregroundStyle(item.swing >= 0.25 ? .red : (item.swing >= 0.12 ? .orange : .secondary))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    Capsule()
                        .fill(item.swing >= 0.25 ? Color.red : Color.blue)
                        .frame(width: max(3, geo.size.width * CGFloat(min(1, Double(item.swingPercent) / 100))))
                }
            }
            .frame(height: 8)
            HStack {
                Text("得分跨度 \(item.rangeText)").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text("影响力 \(item.swingPercent)%").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var conclusionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("结论笔记", symbol: "note.text", count: nil)
            TextEditor(text: Binding(
                get: { core.conclusion },
                set: { core.setConclusion($0) }
            ))
            .frame(minHeight: 100)
            .padding(8)
            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))

            Button {
                core.saveDecision()
            } label: {
                Label("保存本次决策到历史", systemImage: "square.and.arrow.down.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!core.isDataReady)
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 历史页

    private var historyScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    sectionHeader("决策历史", symbol: "clock.arrow.circlepath", count: core.records.count)
                    Spacer()
                    Button(role: .destructive) {
                        showClearHistory = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .disabled(core.records.isEmpty)
                }

                if core.records.isEmpty {
                    emptyHint("还没有保存的决策，去「分析」页保存一次吧")
                } else {
                    ForEach(core.records) { record in
                        historyCard(record)
                    }
                }
                statusLine
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
    }

    private func historyCard(_ record: DecisionMatrixRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(record.title).font(.subheadline.bold()).lineLimit(1)
                Spacer()
                Button {
                    core.toggleFavorite(id: record.id)
                } label: {
                    Image(systemName: record.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(record.isFavorite ? .yellow : .secondary)
                }
                .buttonStyle(.borderless)
            }
            Text(Self.dmDateFormatter.string(from: record.date))
                .font(.caption2).foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Image(systemName: "trophy").foregroundStyle(.orange).font(.caption)
                Text("首选：\(record.winnerName)").font(.caption.weight(.semibold))
                Text("· \(record.results.count) 个方案")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            if !record.conclusion.isEmpty {
                Text(record.conclusion)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            HStack(spacing: 10) {
                Button {
                    core.loadRecord(record)
                    tab = 0
                } label: {
                    Label("载入继续编辑", systemImage: "arrow.counterclockwise")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    core.deleteRecord(id: record.id)
                } label: {
                    Label("删除", systemImage: "trash")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 通用组件

    private func sectionHeader(_ title: String, symbol: String, count: Int?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.blue)
            Text(title).font(.headline)
            if let count = count {
                Text("\(count)")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
            }
        }
    }

    private func emptyHint(_ text: String) -> some View {
        HStack {
            Spacer()
            Text(text).font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 16)
    }

    private var statusLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle").font(.caption)
            Text(core.statusMessage).font(.caption)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private func color(for index: Int) -> Color {
        palette[index % palette.count]
    }
}

// MARK: - 雷达对比图（纯 Shape/Path + 叠加 Text 标签，图中不绘制文字）

/// 多方案在多准则上的归一化得分（0...1）叠加对比。
struct DecisionMatrixRadarChart: View {
    let criteria: [DecisionMatrixCriterion]
    let options: [DecisionMatrixOption]
    let colors: [Color]

    private let side: CGFloat = 260
    private let center: CGFloat = 130
    private let radius: CGFloat = 96

    var body: some View {
        ZStack {
            gridRings
            axisLines
            optionPolygons
            axisLabels
        }
        .frame(width: side, height: side)
        .frame(maxWidth: .infinity)
    }

    private var count: Int { max(criteria.count, 1) }

    private func point(for index: Int, value: Double, r: CGFloat) -> CGPoint {
        let angle = -CGFloat.pi / 2 + CGFloat(index) * 2 * CGFloat.pi / CGFloat(count)
        let distance = r * CGFloat(min(1, max(0, value)))
        return CGPoint(x: center + cos(angle) * distance, y: center + sin(angle) * distance)
    }

    private func polygonPath(level: Double) -> Path {
        Path { path in
            for index in 0..<count {
                let p = point(for: index, value: level, r: radius)
                if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
    }

    private func optionPath(_ option: DecisionMatrixOption) -> Path {
        Path { path in
            for index in 0..<count {
                let criterion = criteria[index]
                let value = option.scoreValue(for: criterion.id) / 10
                let p = point(for: index, value: value, r: radius)
                if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
        }
    }

    private var gridRings: some View {
        ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { level in
            polygonPath(level: level)
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
        }
    }

    private var axisLines: some View {
        ForEach(0..<count, id: \.self) { index in
            Path { path in
                path.move(to: CGPoint(x: center, y: center))
                path.addLine(to: point(for: index, value: 1, r: radius))
            }
            .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        }
    }

    private var optionPolygons: some View {
        ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
            let color = colors[index % colors.count]
            optionPath(option)
                .fill(color.opacity(0.12))
            optionPath(option)
                .stroke(color, lineWidth: 2)
        }
    }

    private var axisLabels: some View {
        ForEach(0..<count, id: \.self) { index in
            let p = point(for: index, value: 1.2, r: radius)
            Text(criteria[index].name)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .position(x: p.x, y: p.y)
        }
    }
}
