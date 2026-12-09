import Foundation
import SwiftUI

// MARK: - 记录类型

/// 流水类型：支出 / 收入
enum ELRecordType: String, Codable, CaseIterable {
    case expense = "支出"
    case income = "收入"
}

// MARK: - 分类预设

/// 收支分类（预设），id 保持稳定以便持久化后仍能匹配图标
struct ELCategory: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var type: ELRecordType
    var iconName: String
}

// MARK: - 流水记录

/// 一笔收支流水
struct ELRecord: Identifiable, Codable, Hashable {
    var id: UUID
    var amount: Double
    var type: ELRecordType
    var categoryId: String
    var categoryName: String
    var note: String
    var date: Date

    // 带默认值的参数放在最后，调用时严格按声明顺序传参
    init(amount: Double,
         type: ELRecordType,
         categoryId: String,
         categoryName: String,
         note: String,
         id: UUID = UUID(),
         date: Date = Date()) {
        self.id = id
        self.amount = amount
        self.type = type
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.note = note
        self.date = date
    }
}

// MARK: - 统计模型

/// 月度汇总
struct ELSummary {
    var income: Double
    var expense: Double
    var balance: Double
    var recordCount: Int
}

/// 分类占比统计项
struct ELCategoryStat: Identifiable {
    var name: String
    var amount: Double
    var proportion: Double
    var colorIndex: Int

    var id: String {
        return name
    }
}

/// 按日分组的流水
struct ELDayGroup: Identifiable {
    var dateKey: String
    var date: Date
    var records: [ELRecord]
    var dayIncome: Double
    var dayExpense: Double

    var id: String {
        return dateKey
    }
}

// MARK: - 持久化载体

/// 写入 Documents 目录 JSON 的完整数据
struct ELPersistedData: Codable {
    var records: [ELRecord] = []
    var monthlyBudget: Double = 0
    var version: Int = 1
}

// MARK: - Core（ObservableObject）

/// 个人记账簿核心：数据模型 + 业务逻辑 + 状态管理 + 本地持久化
class ExpenseLedgerCore: ObservableObject {
    @Published var records: [ELRecord] = []
    @Published var monthlyBudget: Double = 0
    /// 当前查看的月份（用于切换月份浏览）
    @Published var displayMonth: Date = Date()

    private let fileName = "expense_ledger_data.json"

    /// Documents 目录，找不到时退回临时目录，避免强制解包
    private var documentsURL: URL {
        if let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            return url
        }
        return FileManager.default.temporaryDirectory
    }

    private var fileURL: URL {
        return documentsURL.appendingPathComponent(fileName)
    }

    init() {
        loadData()
    }

    // MARK: 持久化

    func loadData() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        guard let decoded = try? JSONDecoder().decode(ELPersistedData.self, from: data) else { return }
        records = decoded.records
        monthlyBudget = decoded.monthlyBudget
    }

    func saveData() {
        let payload = ELPersistedData(records: records, monthlyBudget: monthlyBudget, version: 1)
        guard let encoded = try? JSONEncoder().encode(payload) else { return }
        try? encoded.write(to: fileURL, options: [.atomic])
    }

    // MARK: 分类预设

    static let expenseCategories: [ELCategory] = [
        ELCategory(id: "food", name: "餐饮", type: .expense, iconName: "fork.knife"),
        ELCategory(id: "transport", name: "交通", type: .expense, iconName: "bus"),
        ELCategory(id: "shopping", name: "购物", type: .expense, iconName: "bag"),
        ELCategory(id: "housing", name: "居住", type: .expense, iconName: "house"),
        ELCategory(id: "entertainment", name: "娱乐", type: .expense, iconName: "gamecontroller"),
        ELCategory(id: "medical", name: "医疗", type: .expense, iconName: "cross.case"),
        ELCategory(id: "education", name: "教育", type: .expense, iconName: "book"),
        ELCategory(id: "other_expense", name: "其他支出", type: .expense, iconName: "ellipsis.circle")
    ]

    static let incomeCategories: [ELCategory] = [
        ELCategory(id: "salary", name: "工资", type: .income, iconName: "banknote"),
        ELCategory(id: "bonus", name: "奖金", type: .income, iconName: "gift"),
        ELCategory(id: "parttime", name: "兼职", type: .income, iconName: "briefcase"),
        ELCategory(id: "investment", name: "理财", type: .income, iconName: "arrow.up.right"),
        ELCategory(id: "other_income", name: "其他收入", type: .income, iconName: "ellipsis.circle")
    ]

    /// 按类型返回可选分类
    func categories(for type: ELRecordType) -> [ELCategory] {
        if type == .income {
            return ExpenseLedgerCore.incomeCategories
        }
        return ExpenseLedgerCore.expenseCategories
    }

    // MARK: 增删改

    /// 新增一笔流水
    func addRecord(amount: Double,
                   type: ELRecordType,
                   categoryId: String,
                   categoryName: String,
                   note: String,
                   date: Date) {
        let record = ELRecord(amount: amount,
                              type: type,
                              categoryId: categoryId,
                              categoryName: categoryName,
                              note: note,
                              date: date)
        records.append(record)
        saveData()
    }

    /// 修改一笔流水（按 id 定位）
    func updateRecord(_ record: ELRecord,
                      amount: Double,
                      type: ELRecordType,
                      categoryId: String,
                      categoryName: String,
                      note: String,
                      date: Date) {
        guard let index = records.firstIndex(where: { $0.id == record.id }) else { return }
        var updated = record
        updated.amount = amount
        updated.type = type
        updated.categoryId = categoryId
        updated.categoryName = categoryName
        updated.note = note
        updated.date = date
        records[index] = updated
        saveData()
    }

    /// 删除一笔流水
    func deleteRecord(_ record: ELRecord) {
        records.removeAll { $0.id == record.id }
        saveData()
    }

    /// 设置月度预算（简单阈值）
    func setMonthlyBudget(_ value: Double) {
        monthlyBudget = max(0, value)
        saveData()
    }

    // MARK: 月份导航

    func moveMonth(by delta: Int) {
        if let next = Calendar.current.date(byAdding: .month, value: delta, to: displayMonth) {
            displayMonth = next
        }
    }

    // MARK: 查询与统计

    /// 取某个月的流水
    private func monthRecords(for date: Date) -> [ELRecord] {
        let calendar = Calendar.current
        let target = calendar.dateComponents([.year, .month], from: date)
        var result: [ELRecord] = []
        for record in records {
            let component = calendar.dateComponents([.year, .month], from: record.date)
            if component.year == target.year && component.month == target.month {
                result.append(record)
            }
        }
        return result
    }

    /// 指定月份的收支汇总
    func monthlySummary(for date: Date) -> ELSummary {
        let items = monthRecords(for: date)
        var income = 0.0
        var expense = 0.0
        for item in items {
            if item.type == .income {
                income += item.amount
            } else {
                expense += item.amount
            }
        }
        return ELSummary(income: income,
                         expense: expense,
                         balance: income - expense,
                         recordCount: items.count)
    }

    /// 当前查看月份的汇总
    func currentSummary() -> ELSummary {
        return monthlySummary(for: displayMonth)
    }

    /// 指定月份的分类占比（按金额降序）
    func categoryBreakdown(for date: Date, type: ELRecordType) -> [ELCategoryStat] {
        let items = monthRecords(for: date).filter { $0.type == type }
        var total = 0.0
        for item in items {
            total += item.amount
        }
        guard total > 0 else { return [] }

        var grouped: [String: Double] = [:]
        for item in items {
            grouped[item.categoryName, default: 0] += item.amount
        }
        let sorted = grouped.map { (name: $0.key, amount: $0.value) }.sorted { $0.amount > $1.amount }

        var result: [ELCategoryStat] = []
        for (index, entry) in sorted.enumerated() {
            let stat = ELCategoryStat(name: entry.name,
                                      amount: entry.amount,
                                      proportion: entry.amount / total,
                                      colorIndex: index)
            result.append(stat)
        }
        return result
    }

    /// 指定月份按日分组的流水（新日期在前）
    func dailyGroups(for date: Date) -> [ELDayGroup] {
        let items = monthRecords(for: date).sorted { $0.date > $1.date }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"

        var buckets: [String: [ELRecord]] = [:]
        for item in items {
            let key = formatter.string(from: item.date)
            if buckets[key] == nil {
                buckets[key] = []
            }
            buckets[key]?.append(item)
        }

        let keys = buckets.keys.sorted(by: >)
        var result: [ELDayGroup] = []
        for key in keys {
            let dayRecords = buckets[key] ?? []
            var income = 0.0
            var expense = 0.0
            for item in dayRecords {
                if item.type == .income {
                    income += item.amount
                } else {
                    expense += item.amount
                }
            }
            let headerDate = dayRecords.first?.date ?? date
            let group = ELDayGroup(dateKey: key,
                                   date: headerDate,
                                   records: dayRecords,
                                   dayIncome: income,
                                   dayExpense: expense)
            result.append(group)
        }
        return result
    }

    // MARK: 预算提醒（简单阈值）

    /// 预算使用率，限制在 0...1
    func budgetUsage(for date: Date) -> Double {
        guard monthlyBudget > 0 else { return 0 }
        let expense = monthlySummary(for: date).expense
        return min(max(expense / monthlyBudget, 0), 1)
    }

    /// 是否超支
    func isBudgetExceeded(for date: Date) -> Bool {
        guard monthlyBudget > 0 else { return false }
        return monthlySummary(for: date).expense > monthlyBudget
    }

    /// 剩余预算（可能为负，代表超支金额）
    func remainingBudget(for date: Date) -> Double {
        return monthlyBudget - monthlySummary(for: date).expense
    }
}
