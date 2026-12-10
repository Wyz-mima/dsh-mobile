import Foundation
import SwiftUI

// MARK: - 数据模型（全部带 HabitPact 前缀，避免全局命名空间冲突）

/// 习惯分类
struct HabitPactCategory: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var symbol: String
    var colorHex: String

    init(name: String, symbol: String, colorHex: String, id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
    }
}

/// 积分流水类型
enum HabitPactLedgerKind: String, Codable {
    case checkin
    case penalty
    case bonus
}

/// 积分流水条目
struct HabitPactLedgerEntry: Codable, Identifiable, Hashable {
    let id: UUID
    let contractId: UUID
    let contractTitle: String
    let dateKey: String
    let points: Int
    let kind: HabitPactLedgerKind
    let reason: String
    let createdAt: Date

    init(
        contractId: UUID,
        contractTitle: String,
        dateKey: String,
        points: Int,
        kind: HabitPactLedgerKind,
        reason: String,
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) {
        self.id = id
        self.contractId = contractId
        self.contractTitle = contractTitle
        self.dateKey = dateKey
        self.points = points
        self.kind = kind
        self.reason = reason
        self.createdAt = createdAt
    }
}

/// 习惯契约：核心是「奖惩机制 + 到期结算」
struct HabitPactContract: Codable, Identifiable, Hashable {
    let id: UUID
    var title: String
    var note: String
    var categoryId: UUID
    var rewardPerCheckIn: Int
    var penaltyPerMiss: Int
    var durationDays: Int
    var startDate: Date
    var createdAt: Date
    var isArchived: Bool
    var isSettled: Bool
    var checkInKeys: [String]

    init(
        title: String,
        categoryId: UUID,
        note: String = "",
        rewardPerCheckIn: Int = 10,
        penaltyPerMiss: Int = 5,
        durationDays: Int = 21,
        startDate: Date = Date(),
        id: UUID = UUID(),
        createdAt: Date = Date(),
        isArchived: Bool = false,
        isSettled: Bool = false,
        checkInKeys: [String] = []
    ) {
        // 注意：带默认值的参数均置于无默认值参数之后，调用时用标签按声明顺序传参。

        self.id = id
        self.title = title
        self.note = note
        self.categoryId = categoryId
        self.rewardPerCheckIn = rewardPerCheckIn
        self.penaltyPerMiss = penaltyPerMiss
        self.durationDays = durationDays
        self.startDate = startDate
        self.createdAt = createdAt
        self.isArchived = isArchived
        self.isSettled = isSettled
        self.checkInKeys = checkInKeys
    }
}

extension HabitPactContract {
    /// 契约结束日期（含开始日，共 durationDays 天）
    var habitPactEndDate: Date {
        let cal = Calendar.current
        let start = cal.startOfDay(for: startDate)
        return cal.date(byAdding: .day, value: max(0, durationDays - 1), to: start) ?? start
    }
}

/// 热力回顾中的单日
struct HabitPactHeatDay: Identifiable, Hashable {
    let id: String
    let date: Date
    let key: String
    var isCheckedIn: Bool
    var isWithinContract: Bool
}

/// 契约状态
enum HabitPactStatus: String {
    case upcoming
    case active
    case expired
    case settled
    case archived
}

/// 结算预览数据
struct HabitPactSettlement {
    var completed: Int
    var missed: Int
    var reward: Int
    var penalty: Int
    var bonus: Int
    var net: Int
}

// MARK: - 核心逻辑层

final class HabitPactCore: ObservableObject {
    static let shared = HabitPactCore()

    @Published var contracts: [HabitPactContract] = [] {
        didSet { persist() }
    }
    @Published var categories: [HabitPactCategory] = [] {
        didSet { persist() }
    }
    @Published var ledgerEntries: [HabitPactLedgerEntry] = [] {
        didSet { persist() }
    }

    private var isLoading = false

    private enum Keys {
        static let contracts = "HabitPact.contracts.v1"
        static let categories = "HabitPact.categories.v1"
        static let ledger = "HabitPact.ledger.v1"
        static let seeded = "HabitPact.seeded.v1"
    }

    private init() {
        isLoading = true
        load()
        isLoading = false
        if !UserDefaults.standard.bool(forKey: Keys.seeded) {
            seedCategories()
            UserDefaults.standard.set(true, forKey: Keys.seeded)
        }
    }

    // MARK: 持久化

    private func persist() {
        guard !isLoading else { return }
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(contracts) {
            defaults.set(data, forKey: Keys.contracts)
        }
        if let data = try? JSONEncoder().encode(categories) {
            defaults.set(data, forKey: Keys.categories)
        }
        if let data = try? JSONEncoder().encode(ledgerEntries) {
            defaults.set(data, forKey: Keys.ledger)
        }
    }

    private func load() {
        let defaults = UserDefaults.standard
        let decoder = JSONDecoder()
        if let data = defaults.data(forKey: Keys.contracts),
           let decoded = try? decoder.decode([HabitPactContract].self, from: data) {
            contracts = decoded
        }
        if let data = defaults.data(forKey: Keys.categories),
           let decoded = try? decoder.decode([HabitPactCategory].self, from: data) {
            categories = decoded
        }
        if let data = defaults.data(forKey: Keys.ledger),
           let decoded = try? decoder.decode([HabitPactLedgerEntry].self, from: data) {
            ledgerEntries = decoded
        }
    }

    private func seedCategories() {
        categories = [
            HabitPactCategory(name: "健康", symbol: "heart.fill", colorHex: "#FF5A6E"),
            HabitPactCategory(name: "学习", symbol: "book.fill", colorHex: "#5B8DEF"),
            HabitPactCategory(name: "运动", symbol: "figure.walk", colorHex: "#39B57A"),
            HabitPactCategory(name: "生活", symbol: "house.fill", colorHex: "#F5A623"),
            HabitPactCategory(name: "其他", symbol: "star.fill", colorHex: "#9B7EDE")
        ]
    }

    // MARK: 日期工具

    func dateKey(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        return formatter.string(from: date)
    }

    private func dateFromKey(_ key: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        return formatter.date(from: key)
    }

    // MARK: 状态与统计

    func status(of contract: HabitPactContract) -> HabitPactStatus {
        if contract.isArchived { return .archived }
        if contract.isSettled { return .settled }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.startOfDay(for: contract.startDate)
        let end = contract.habitPactEndDate
        if today < start { return .upcoming }
        if today > end { return .expired }
        return .active
    }

    func completedCount(for contract: HabitPactContract) -> Int {
        let cal = Calendar.current
        let start = cal.startOfDay(for: contract.startDate)
        let end = contract.habitPactEndDate
        return contract.checkInKeys.filter { key in
            guard let date = dateFromKey(key) else { return false }
            return date >= start && date <= end
        }.count
    }

    func elapsedDays(for contract: HabitPactContract) -> Int {
        let cal = Calendar.current
        let start = cal.startOfDay(for: contract.startDate)
        let today = cal.startOfDay(for: Date())
        if today < start { return 0 }
        return (cal.dateComponents([.day], from: start, to: today).day ?? 0) + 1
    }

    func missedCount(for contract: HabitPactContract) -> Int {
        let expected = min(elapsedDays(for: contract), contract.durationDays)
        return max(0, expected - completedCount(for: contract))
    }

    func daysRemaining(for contract: HabitPactContract) -> Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let end = contract.habitPactEndDate
        if today > end { return 0 }
        return max(0, (cal.dateComponents([.day], from: today, to: end).day ?? 0))
    }

    func progress(for contract: HabitPactContract) -> Double {
        guard contract.durationDays > 0 else { return 0 }
        return Double(min(completedCount(for: contract), contract.durationDays)) / Double(contract.durationDays)
    }

    /// 连续天数：从今天（或昨天）向前累计打卡
    func streak(for contract: HabitPactContract) -> Int {
        let cal = Calendar.current
        var cursor = cal.startOfDay(for: Date())
        if !contract.checkInKeys.contains(dateKey(cursor)) {
            guard let previous = cal.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = previous
        }
        var count = 0
        while contract.checkInKeys.contains(dateKey(cursor)) {
            count += 1
            if count > 365 { break }
            guard let previous = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    var totalBalance: Int {
        ledgerEntries.reduce(0) { $0 + $1.points }
    }

    var todayCheckInCount: Int {
        let key = dateKey(Date())
        return contracts.filter { $0.checkInKeys.contains(key) && status(of: $0) == .active }.count
    }

    // MARK: 契约增删改

    @discardableResult
    func addContract(
        title: String,
        categoryId: UUID,
        note: String = "",
        rewardPerCheckIn: Int = 10,
        penaltyPerMiss: Int = 5,
        durationDays: Int = 21,
        startDate: Date = Date()
    ) -> HabitPactContract {
        let contract = HabitPactContract(
            title: title,
            categoryId: categoryId,
            note: note,
            rewardPerCheckIn: max(1, rewardPerCheckIn),
            penaltyPerMiss: max(0, penaltyPerMiss),
            durationDays: max(1, durationDays),
            startDate: startDate
        )
        contracts.insert(contract, at: 0)
        return contract
    }

    func updateContract(_ contract: HabitPactContract) {
        guard let index = contracts.firstIndex(where: { $0.id == contract.id }) else { return }
        contracts[index] = contract
    }

    func deleteContract(_ contract: HabitPactContract) {
        contracts.removeAll { $0.id == contract.id }
        ledgerEntries.removeAll { $0.contractId == contract.id }
    }

    func toggleArchive(_ contract: HabitPactContract) {
        guard let index = contracts.firstIndex(where: { $0.id == contract.id }) else { return }
        contracts[index].isArchived.toggle()
    }

    // MARK: 打卡

    func isCheckedIn(_ contract: HabitPactContract, on date: Date = Date()) -> Bool {
        contract.checkInKeys.contains(dateKey(date))
    }

    /// 切换某日打卡；打卡立即记入奖励流水，取消则移除对应流水
    @discardableResult
    func toggleCheckIn(for contract: HabitPactContract, on date: Date = Date()) -> Bool {
        guard let index = contracts.firstIndex(where: { $0.id == contract.id }) else { return false }
        let key = dateKey(date)
        let existed = contracts[index].checkInKeys.contains(key)
        if existed {
            contracts[index].checkInKeys.removeAll { $0 == key }
            ledgerEntries.removeAll {
                $0.contractId == contract.id && $0.dateKey == key && $0.kind == .checkin
            }
        } else {
            contracts[index].checkInKeys.append(key)
            let entry = HabitPactLedgerEntry(
                contractId: contract.id,
                contractTitle: contract.title,
                dateKey: key,
                points: contract.rewardPerCheckIn,
                kind: .checkin,
                reason: "每日打卡奖励 +\(contract.rewardPerCheckIn)"
            )
            ledgerEntries.append(entry)
        }
        return !existed
    }

    // MARK: 结算

    func settlementPreview(for contract: HabitPactContract) -> HabitPactSettlement {
        let completed = min(completedCount(for: contract), contract.durationDays)
        let missed = max(0, contract.durationDays - completed)
        let reward = completed * contract.rewardPerCheckIn
        let penalty = missed * contract.penaltyPerMiss
        let bonus = missed == 0 ? contract.durationDays : 0
        return HabitPactSettlement(
            completed: completed,
            missed: missed,
            reward: reward,
            penalty: penalty,
            bonus: bonus,
            net: reward - penalty + bonus
        )
    }

    /// 到期结算：扣违约金、发全勤奖，并标记已结算（打卡奖励已在打卡时入账）
    @discardableResult
    func settleContract(_ contract: HabitPactContract) -> HabitPactSettlement {
        let preview = settlementPreview(for: contract)
        guard let index = contracts.firstIndex(where: { $0.id == contract.id }),
              !contracts[index].isSettled else {
            return preview
        }
        if preview.penalty > 0 {
            ledgerEntries.append(HabitPactLedgerEntry(
                contractId: contract.id,
                contractTitle: contract.title,
                dateKey: dateKey(Date()),
                points: -preview.penalty,
                kind: .penalty,
                reason: "违约扣款 · 缺勤 \(preview.missed) 天"
            ))
        }
        if preview.bonus > 0 {
            ledgerEntries.append(HabitPactLedgerEntry(
                contractId: contract.id,
                contractTitle: contract.title,
                dateKey: dateKey(Date()),
                points: preview.bonus,
                kind: .bonus,
                reason: "全勤达成奖励"
            ))
        }
        contracts[index].isSettled = true
        return preview
    }

    // MARK: 筛选与分类

    func filteredContracts(categoryId: UUID?, searchText: String, includeArchived: Bool) -> [HabitPactContract] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return contracts.filter { contract in
            if !includeArchived && contract.isArchived { return false }
            if let categoryId = categoryId, contract.categoryId != categoryId { return false }
            if !query.isEmpty {
                let titleMatch = contract.title.lowercased().contains(query)
                let noteMatch = contract.note.lowercased().contains(query)
                if !titleMatch && !noteMatch { return false }
            }
            return true
        }
    }

    func category(for contract: HabitPactContract) -> HabitPactCategory? {
        categories.first { $0.id == contract.categoryId }
    }

    func addCategory(name: String, symbol: String, colorHex: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        categories.append(HabitPactCategory(name: trimmed, symbol: symbol, colorHex: colorHex))
    }

    func deleteCategory(_ category: HabitPactCategory) {
        guard categories.count > 1 else { return }
        categories.removeAll { $0.id == category.id }
        let fallbackId = categories[0].id
        for index in contracts.indices where contracts[index].categoryId == category.id {
            contracts[index].categoryId = fallbackId
        }
    }

    // MARK: 日历热力回顾

    func heatmapDays(for contract: HabitPactContract, count: Int = 35) -> [HabitPactHeatDay] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.startOfDay(for: contract.startDate)
        let end = contract.habitPactEndDate
        var result: [HabitPactHeatDay] = []
        guard let first = cal.date(byAdding: .day, value: -(count - 1), to: today) else { return result }
        var cursor = first
        while cursor <= today {
            let key = dateKey(cursor)
            result.append(HabitPactHeatDay(
                id: key,
                date: cursor,
                key: key,
                isCheckedIn: contract.checkInKeys.contains(key),
                isWithinContract: cursor >= start && cursor <= end
            ))
            guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }
}
