import Foundation
import SwiftUI

// MARK: - 目标频率

/// 习惯的目标频率：rawValue 表示每周期望完成的天数，用于计算年度完成率。
enum HabitHeatmapFrequency: Int, Codable, CaseIterable, Identifiable {
    case daily = 7
    case fiveTimes = 5
    case threeTimes = 3
    case weekly = 1

    var id: Int { return rawValue }

    /// 中文展示名。
    var displayName: String {
        switch self {
        case .daily: return "每天"
        case .fiveTimes: return "每周 5 次"
        case .threeTimes: return "每周 3 次"
        case .weekly: return "每周 1 次"
        }
    }
}

// MARK: - 数据模型

/// 单个习惯项。
struct HabitHeatmapItem: Identifiable, Codable, Equatable {
    var id: UUID
    /// 习惯名称。
    var name: String
    /// 展示用 emoji。
    var emoji: String
    /// 习惯主题色，以十六进制字符串保存，避免 Color 参与编解码。
    var colorHex: String
    /// 目标频率。
    var frequency: HabitHeatmapFrequency
    /// 创建日期键（yyyy-MM-dd），用于计算完成率时的有效起点。
    var createdDate: String

    init(id: UUID = UUID(),
         name: String = "",
         emoji: String = "✨",
         colorHex: String = "#2ED47A",
         frequency: HabitHeatmapFrequency = .daily,
         createdDate: String = "") {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.colorHex = colorHex
        self.frequency = frequency
        self.createdDate = createdDate
    }
}

/// 热力图中的一天。
struct HabitHeatmapCell: Identifiable, Equatable {
    var id: String { return dateKey }
    /// 日期键 "yyyy-MM-dd"。
    let dateKey: String
    let date: Date
    /// 当年的第几天（从 1 开始）。
    let dayOfYear: Int
    /// 当天打卡的习惯数量。
    let count: Int
    /// 是否为未来日期（未来日期不显示色块交互）。
    let isFuture: Bool

    /// 色阶 0~4：0 表示无打卡，1~4 随打卡数递增。
    var level: Int {
        if count <= 0 { return 0 }
        if count == 1 { return 1 }
        if count == 2 { return 2 }
        if count == 3 { return 3 }
        return 4
    }
}

/// 热力图中的一列（一周）。
struct HabitHeatmapWeek: Identifiable, Equatable {
    let id: Int
    /// 7 个位置依次对应周日到周六；nil 表示不属于该年份的占位格。
    let cells: [HabitHeatmapCell?]
}

/// 统计摘要。
struct HabitHeatmapStats {
    var currentStreak: Int
    var longestStreak: Int
    var monthCount: Int
    var yearTotal: Int
    var completionRate: Double
    var habitCount: Int
    var activeDays: Int
}

/// 某一天详情弹窗的呈现目标。
struct HabitHeatmapDayDetail: Identifiable, Equatable {
    var id: String { return dateKey }
    let dateKey: String
}

/// 写入 UserDefaults 的完整数据。
struct HabitHeatmapStore: Codable {
    /// 全部习惯项。
    var habits: [HabitHeatmapItem] = []
    /// key 为 "yyyy-MM-dd"，value 为当天完成打卡的习惯 UUID 字符串数组。
    var checkins: [String: [String]] = [:]
}

// MARK: - 状态管理

/// 习惯打卡热力图核心：习惯管理、按日期打卡、年度方格数据、连续天数与完成率统计、本地持久化。
class HabitHeatmapCore: ObservableObject {
    /// 当前正在查看的年份。
    @Published var selectedYear: Int = HabitHeatmapCore.currentYear()
    /// 全部数据（只读对外，修改请走下方方法）。
    @Published private(set) var store: HabitHeatmapStore = HabitHeatmapStore()

    private let storageKey = "HabitHeatmap.Store.v1"
    private let calendar = Calendar.current

    /// 计算天数偏移时使用的固定基准日（2000-01-01），避免不同月份时区换算带来的误差。
    private static let dayReference: Date = {
        var components = DateComponents()
        components.year = 2000
        components.month = 1
        components.day = 1
        return Calendar.current.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }()

    /// 周几的中文短标签，数组下标 0 表示周日。
    static let weekdaySymbols = ["日", "一", "二", "三", "四", "五", "六"]

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(HabitHeatmapStore.self, from: data) {
            self.store = decoded
        }
    }

    /// 当前系统年份。
    static func currentYear() -> Int {
        return Calendar.current.component(.year, from: Date())
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 日期工具

    /// 外部只读的习惯列表。
    var habits: [HabitHeatmapItem] {
        return store.habits
    }

    /// 今天的日期键。
    var todayKey: String {
        return dateKey(for: Date())
    }

    /// 生成某一天的日期键 "yyyy-MM-dd"。
    private func dateKey(for date: Date) -> String {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// 解析日期键；格式不合法时返回 nil。
    private func dateFromKey(_ key: String) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(String(parts[0])),
              let month = Int(String(parts[1])),
              let day = Int(String(parts[2])) else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 0
        components.minute = 0
        components.second = 0
        return calendar.date(from: components)
    }

    /// 某日期距基准日的天数（按本地日历日计算）。
    private func dayOffset(for date: Date) -> Int {
        return calendar.dateComponents([.day],
                                       from: HabitHeatmapCore.dayReference,
                                       to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// 判断给定日期是否为今天。
    func isToday(_ date: Date) -> Bool {
        return calendar.isDateInToday(date)
    }

    /// 日期键对应的中文标题。
    func dateTitle(forKey key: String) -> String {
        guard let date = dateFromKey(key) else { return key }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        return formatter.string(from: date)
    }

    /// 切换查看年份，限制在合理范围。
    func moveYear(by delta: Int) {
        selectedYear = max(1900, min(2200, selectedYear + delta))
    }

    /// 回到当前年份。
    func goToCurrentYear() {
        selectedYear = HabitHeatmapCore.currentYear()
    }

    /// 某年是否为闰年对应的天数。
    private func daysInYear(_ year: Int) -> Int {
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        return leap ? 366 : 365
    }

    // MARK: 习惯增删改

    /// 新增习惯；名称去除首尾空白，为空时不写入。
    func addHabit(name: String,
                  emoji: String,
                  colorHex: String,
                  frequency: HabitHeatmapFrequency) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let cleanEmoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = HabitHeatmapItem(name: cleanName,
                                    emoji: cleanEmoji.isEmpty ? "✨" : cleanEmoji,
                                    colorHex: colorHex,
                                    frequency: frequency,
                                    createdDate: dateKey(for: Date()))
        store.habits.append(item)
        save()
    }

    /// 编辑习惯的基本信息与目标频率。
    func updateHabit(id: UUID,
                     name: String,
                     emoji: String,
                     colorHex: String,
                     frequency: HabitHeatmapFrequency) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        if let index = store.habits.firstIndex(where: { $0.id == id }) {
            store.habits[index].name = cleanName
            let cleanEmoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
            store.habits[index].emoji = cleanEmoji.isEmpty ? "✨" : cleanEmoji
            store.habits[index].colorHex = colorHex
            store.habits[index].frequency = frequency
            save()
        }
    }

    /// 删除习惯，并清理所有日期中对该习惯的打卡记录。
    func deleteHabit(id: UUID) {
        let identifier = id.uuidString
        store.habits.removeAll { $0.id == id }
        // 先快照 key 集合，避免遍历字典的同时修改字典。
        let keys = Array(store.checkins.keys)
        for key in keys {
            let filtered = (store.checkins[key] ?? []).filter { $0 != identifier }
            if filtered.isEmpty {
                store.checkins.removeValue(forKey: key)
            } else {
                store.checkins[key] = filtered
            }
        }
        save()
    }

    // MARK: 打卡

    /// 判断某个习惯在某天是否已打卡。
    func isChecked(habitID: UUID, dateKey key: String) -> Bool {
        return (store.checkins[key] ?? []).contains(habitID.uuidString)
    }

    /// 某天的打卡总数。
    func count(on key: String) -> Int {
        return store.checkins[key]?.count ?? 0
    }

    /// 某天已打卡的习惯（按习惯列表顺序）。
    func checkedHabits(on key: String) -> [HabitHeatmapItem] {
        let identifiers = Set(store.checkins[key] ?? [])
        return store.habits.filter { identifiers.contains($0.id.uuidString) }
    }

    /// 切换某个习惯在某天的打卡状态；日期键非法时不写入。
    func toggleCheckin(habitID: UUID, dateKey key: String) {
        guard dateFromKey(key) != nil else { return }
        var identifiers = store.checkins[key] ?? []
        let identifier = habitID.uuidString
        if let index = identifiers.firstIndex(of: identifier) {
            identifiers.remove(at: index)
        } else {
            identifiers.append(identifier)
        }
        if identifiers.isEmpty {
            store.checkins.removeValue(forKey: key)
        } else {
            store.checkins[key] = identifiers
        }
        save()
    }

    /// 清空某天的全部打卡。
    func clearDay(dateKey key: String) {
        store.checkins.removeValue(forKey: key)
        save()
    }

    // MARK: 连续天数

    /// 收集有打卡的日期偏移集合；传入 nil 表示统计全部习惯。
    private func checkedOffsets(forHabitID targetID: String?) -> Set<Int> {
        var result = Set<Int>()
        for (key, identifiers) in store.checkins where !identifiers.isEmpty {
            if let targetID = targetID {
                guard identifiers.contains(targetID) else { continue }
            }
            guard let date = dateFromKey(key) else { continue }
            result.insert(dayOffset(for: date))
        }
        return result
    }

    /// 当前连续打卡天数。今天未打卡时从昨天起算，避免白天误清零。
    /// - Parameter id: 指定习惯；传 nil 时统计"当天至少有一个习惯打卡"。
    func currentStreak(forHabitID id: UUID? = nil) -> Int {
        let offsets = checkedOffsets(forHabitID: id?.uuidString)
        if offsets.isEmpty { return 0 }
        let today = dayOffset(for: Date())
        var cursor = offsets.contains(today) ? today : today - 1
        var count = 0
        while offsets.contains(cursor) {
            count += 1
            cursor -= 1
        }
        return count
    }

    /// 历史最长连续打卡天数。
    /// - Parameter id: 指定习惯；传 nil 时统计"当天至少有一个习惯打卡"。
    func longestStreak(forHabitID id: UUID? = nil) -> Int {
        let offsets = checkedOffsets(forHabitID: id?.uuidString).sorted()
        var best = 0
        var current = 0
        var previous: Int? = nil
        for offset in offsets {
            if let prev = previous, offset == prev + 1 {
                current += 1
            } else {
                current = 1
            }
            best = max(best, current)
            previous = offset
        }
        return best
    }

    // MARK: 年度热力图数据

    /// 生成某一年的热力图列数据：每列一周、每行一个周几，周日位于第一行。
    func weeks(in year: Int) -> [HabitHeatmapWeek] {
        guard let firstDay = dateFromKey(String(format: "%04d-01-01", year)) else { return [] }
        let weekday = calendar.component(.weekday, from: firstDay) // 1 表示周日
        let leading = weekday - 1
        let total = leading + daysInYear(year)
        let columns = (total + 6) / 7
        let today = calendar.startOfDay(for: Date())

        var result: [HabitHeatmapWeek] = []
        result.reserveCapacity(columns)
        for column in 0..<columns {
            var cells: [HabitHeatmapCell?] = Array(repeating: nil, count: 7)
            for row in 0..<7 {
                let index = column * 7 + row
                guard index >= leading, index < total else { continue }
                let offset = index - leading
                guard let date = calendar.date(byAdding: .day, value: offset, to: firstDay) else { continue }
                let key = dateKey(for: date)
                cells[row] = HabitHeatmapCell(dateKey: key,
                                              date: date,
                                              dayOfYear: offset + 1,
                                              count: count(on: key),
                                              isFuture: date > today)
            }
            result.append(HabitHeatmapWeek(id: column, cells: cells))
        }
        return result
    }

    // MARK: 统计

    /// 本年打卡总次数。
    func yearTotal(_ year: Int) -> Int {
        let prefix = String(format: "%04d-", year)
        return store.checkins.reduce(0) { total, entry in
            return total + (entry.key.hasPrefix(prefix) ? entry.value.count : 0)
        }
    }

    /// 当前自然月的打卡总次数。
    func monthCount() -> Int {
        let prefix = String(dateKey(for: Date()).prefix(7)) // "yyyy-MM"
        return store.checkins.reduce(0) { total, entry in
            return total + (entry.key.hasPrefix(prefix) ? entry.value.count : 0)
        }
    }

    /// 本年有打卡的天数。
    private func activeDays(_ year: Int) -> Int {
        let prefix = String(format: "%04d-", year)
        return store.checkins.reduce(0) { total, entry in
            return total + (entry.key.hasPrefix(prefix) && !entry.value.isEmpty ? 1 : 0)
        }
    }

    /// 某个习惯在某年参与完成率计算的有效天数：
    /// 从"年初与创建日中较晚者"到"年末（往年）或今天（今年）"。
    private func eligibleDays(for habit: HabitHeatmapItem, in year: Int) -> Int {
        let currentYear = calendar.component(.year, from: Date())
        guard year <= currentYear,
              let yearStart = dateFromKey(String(format: "%04d-01-01", year)) else { return 0 }
        let from = max(yearStart, dateFromKey(habit.createdDate) ?? yearStart)
        let to: Date
        if year < currentYear {
            to = calendar.date(byAdding: .day,
                               value: daysInYear(year) - 1,
                               to: yearStart) ?? yearStart
        } else {
            to = calendar.startOfDay(for: Date())
        }
        guard from <= to else { return 0 }
        return (calendar.dateComponents([.day], from: from, to: to).day ?? 0) + 1
    }

    /// 年度完成率：实际打卡数 / 按目标频率推算的期望打卡数，结果限制在 0~1。
    func completionRate(_ year: Int) -> Double {
        guard !store.habits.isEmpty else { return 0 }
        var expected = 0.0
        for habit in store.habits {
            let days = eligibleDays(for: habit, in: year)
            guard days > 0 else { continue }
            expected += Double(habit.frequency.rawValue) / 7.0 * Double(days)
        }
        guard expected > 0 else { return 0 }
        return min(1.0, max(0.0, Double(yearTotal(year)) / expected))
    }

    /// 汇总统计。
    func stats(year: Int) -> HabitHeatmapStats {
        return HabitHeatmapStats(currentStreak: currentStreak(),
                                 longestStreak: longestStreak(),
                                 monthCount: monthCount(),
                                 yearTotal: yearTotal(year),
                                 completionRate: completionRate(year),
                                 habitCount: store.habits.count,
                                 activeDays: activeDays(year))
    }
}
