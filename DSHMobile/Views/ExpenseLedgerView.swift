import SwiftUI

// MARK: - 金额格式化

/// 本文件内通用的金额格式化（保留两位小数）
private func elFormatAmount(_ value: Double) -> String {
    return String(format: "%.2f", value)
}

// MARK: - 图表配色

/// 自绘图表配色表
private enum ELPalette {
    static let colors: [Color] = [
        Color.blue, Color.green, Color.orange, Color.purple, Color.pink,
        Color.teal, Color.indigo, Color.yellow, Color.red, Color.mint
    ]

    static func color(for index: Int) -> Color {
        return colors[index % colors.count]
    }
}

// MARK: - 主视图（无参初始化：ExpenseLedgerView()）

/// 个人记账簿：收支流水、月度汇总、分类统计、预算进度
struct ExpenseLedgerView: View {
    @StateObject private var core = ExpenseLedgerCore()

    // 记账表单状态
    @State private var amountText: String = ""
    @State private var recordType: ELRecordType = .expense
    @State private var selectedCategoryId: String = "food"
    @State private var noteText: String = ""
    @State private var recordDate: Date = Date()

    // 预算与统计状态
    @State private var budgetInput: String = "0"
    @State private var statType: ELRecordType = .expense

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    monthHeader
                    overviewCard
                    budgetSection
                    statsSection
                    addRecordSection
                    ledgerSection
                }
                .padding()
            }
            .navigationTitle("记账簿")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                budgetInput = String(format: "%.0f", core.monthlyBudget)
            }
        }
    }

    // MARK: 月份标题栏

    private var monthHeader: some View {
        HStack {
            Button(action: { core.moveMonth(by: -1) }) {
                Image(systemName: "chevron.left")
                    .font(.title3)
            }
            Spacer()
            VStack(spacing: 2) {
                Text(monthTitle)
                    .font(.headline)
                Text("收支流水")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(action: { core.moveMonth(by: 1) }) {
                Image(systemName: "chevron.right")
                    .font(.title3)
            }
        }
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy年M月"
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter.string(from: core.displayMonth)
    }

    // MARK: 本月概览卡

    private var overviewCard: some View {
        let summary = core.currentSummary()
        return VStack(spacing: 12) {
            HStack {
                overviewItem(title: "收入",
                             value: summary.income,
                             color: Color.green,
                             icon: "arrow.down.left")
                Divider()
                overviewItem(title: "支出",
                             value: summary.expense,
                             color: Color.red,
                             icon: "arrow.up.right")
                Divider()
                overviewItem(title: "结余",
                             value: summary.balance,
                             color: Color.blue,
                             icon: "equal")
            }
            Text("共 \(summary.recordCount) 笔记录")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.systemGray6)))
    }

    private func overviewItem(title: String, value: Double, color: Color, icon: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .foregroundColor(color)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text("¥\(elFormatAmount(value))")
                .font(.system(.subheadline, weight: .semibold))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 预算进度条

    private var budgetSection: some View {
        let usage = core.budgetUsage(for: core.displayMonth)
        let exceeded = core.isBudgetExceeded(for: core.displayMonth)
        let expense = core.currentSummary().expense
        let remain = core.remainingBudget(for: core.displayMonth)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("月度预算", systemImage: "target")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("¥\(elFormatAmount(expense)) / ¥\(elFormatAmount(core.monthlyBudget))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.systemGray5))
                    Capsule()
                        .fill(exceeded ? Color.red : Color.blue)
                        .frame(width: geo.size.width * CGFloat(usage))
                }
            }
            .frame(height: 12)

            if exceeded {
                Label("已超支 ¥\(elFormatAmount(-remain))，请留意支出",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(.red)
            } else if core.monthlyBudget > 0 {
                Text("剩余 ¥\(elFormatAmount(remain))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                TextField("设置月度预算", text: $budgetInput)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                Button("保存") {
                    let value = Double(budgetInput) ?? 0
                    core.setMonthlyBudget(value)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.systemGray6)))
    }

    // MARK: 分类占比统计（自绘环形 + 柱状）

    private var statsSection: some View {
        let stats = core.categoryBreakdown(for: core.displayMonth, type: statType)
        let emptyText = statType == .expense ? "本月暂无支出数据" : "本月暂无收入数据"

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("分类占比", systemImage: "chart.pie")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Picker("", selection: $statType) {
                    Text("支出").tag(ELRecordType.expense)
                    Text("收入").tag(ELRecordType.income)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
            }

            if stats.isEmpty {
                HStack {
                    Spacer()
                    Text(emptyText)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(minHeight: 140)
            } else {
                HStack(spacing: 16) {
                    ELDonutChart(stats: stats)
                        .frame(width: 140, height: 140)
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(stats) { stat in
                            ELStatRow(stat: stat)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.systemGray6)))
    }

    // MARK: 添加记录表单

    private var addRecordSection: some View {
        let categories = core.categories(for: recordType)

        return VStack(alignment: .leading, spacing: 10) {
            Label("记一笔", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.semibold))

            Picker("类型", selection: $recordType) {
                Text("支出").tag(ELRecordType.expense)
                Text("收入").tag(ELRecordType.income)
            }
            .pickerStyle(.segmented)
            .onChange(of: recordType) { newValue in
                let list = core.categories(for: newValue)
                selectedCategoryId = list.first?.id ?? ""
            }

            HStack {
                TextField("金额", text: $amountText)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                Picker("分类", selection: $selectedCategoryId) {
                    ForEach(categories) { category in
                        Text(category.name).tag(category.id)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 150)
            }

            TextField("备注（可选）", text: $noteText)
                .textFieldStyle(.roundedBorder)

            DatePicker("日期", selection: $recordDate, displayedComponents: [.date])
                .datePickerStyle(.compact)

            Button(action: addRecord) {
                HStack {
                    Spacer()
                    Text("添加记录")
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled((Double(amountText) ?? 0) <= 0)
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.systemGray6)))
    }

    private func addRecord() {
        guard let amount = Double(amountText), amount > 0 else { return }
        let categories = core.categories(for: recordType)
        let chosen = categories.first { $0.id == selectedCategoryId } ?? categories.first
        let categoryId = chosen?.id ?? ""
        let categoryName = chosen?.name ?? "其他"
        core.addRecord(amount: amount,
                       type: recordType,
                       categoryId: categoryId,
                       categoryName: categoryName,
                       note: noteText,
                       date: recordDate)
        amountText = ""
        noteText = ""
    }

    // MARK: 流水列表

    private var ledgerSection: some View {
        let groups = core.dailyGroups(for: core.displayMonth)

        return VStack(alignment: .leading, spacing: 12) {
            Label("流水明细", systemImage: "list.bullet")
                .font(.subheadline.weight(.semibold))

            if groups.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("本月还没有记录")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text("在上方添加一笔收支吧")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                ForEach(groups) { group in
                    ELDaySection(group: group) { (record: ELRecord) in
                        core.deleteRecord(record)
                    }
                }
            }
        }
    }
}

// MARK: - 自绘环形图

/// 用 Path 绘制的分类占比环形图（非 Swift Charts）
private struct ELDonutChart: View {
    var stats: [ELCategoryStat]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<stats.count, id: \.self) { index in
                    arcPath(index: index, size: geo.size)
                        .stroke(ELPalette.color(for: stats[index].colorIndex), lineWidth: 18)
                }
            }
        }
    }

    /// 第 index 段圆弧：起点为前序占比之和，从正上方开始
    private func arcPath(index: Int, size: CGSize) -> Path {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) / 2 - 14
        var startDegrees = -90.0
        for i in 0..<index {
            startDegrees += stats[i].proportion * 360.0
        }
        let sweep = stats[index].proportion * 360.0
        let start = startDegrees + 0.8
        let end = startDegrees + sweep - 0.8
        var path = Path()
        if end > start {
            path.addArc(center: center,
                        radius: radius,
                        startAngle: .degrees(start),
                        endAngle: .degrees(end),
                        clockwise: false)
        }
        return path
    }
}

// MARK: - 分类统计行（含自绘迷你柱状）

private struct ELStatRow: View {
    var stat: ELCategoryStat

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle()
                    .fill(ELPalette.color(for: stat.colorIndex))
                    .frame(width: 8, height: 8)
                Text(stat.name)
                    .font(.caption)
                Spacer()
                Text("¥\(elFormatAmount(stat.amount))")
                    .font(.caption)
                Text("\(Int(stat.proportion * 100))%")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.systemGray5))
                    Capsule()
                        .fill(ELPalette.color(for: stat.colorIndex))
                        .frame(width: geo.size.width * CGFloat(min(max(stat.proportion, 0), 1)))
                }
            }
            .frame(height: 5)
        }
    }
}

// MARK: - 按日分组

private struct ELDaySection: View {
    var group: ELDayGroup
    var onDelete: (ELRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(group.dateKey)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Text("收 ¥\(elFormatAmount(group.dayIncome))")
                    .font(.caption2)
                    .foregroundColor(.green)
                Text("支 ¥\(elFormatAmount(group.dayExpense))")
                    .font(.caption2)
                    .foregroundColor(.red)
            }

            ForEach(group.records) { record in
                ELRecordRow(record: record)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            onDelete(record)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
            }
        }
    }
}

// MARK: - 单条流水

private struct ELRecordRow: View {
    var record: ELRecord

    var body: some View {
        HStack {
            Image(systemName: iconName)
                .foregroundColor(record.type == .income ? Color.green : Color.blue)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.categoryName)
                    .font(.subheadline)
                if !record.note.isEmpty {
                    Text(record.note)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Text("\(record.type == .income ? "+" : "-")\(elFormatAmount(record.amount))")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(record.type == .income ? Color.green : Color.primary)
        }
        .padding(.vertical, 4)
    }

    private var iconName: String {
        let all = ExpenseLedgerCore.expenseCategories + ExpenseLedgerCore.incomeCategories
        return all.first { $0.id == record.categoryId }?.iconName ?? "circle"
    }
}
