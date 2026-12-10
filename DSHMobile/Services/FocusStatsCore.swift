import Foundation

// MARK: - 专注统计看板 FocusStatsCore
//
// 模块前缀统一为 FocusStats，避免与工程内已有的「用量图表 / 习惯学习 / 习惯打卡热力图 /
// 可定制仪表盘 / 专注番茄钟 / 健康数据洞察」重名。本模块定位是：
//   · 本地手动 / 半自动记录「专注会话」（App 名 / 类别 / 时长 / 时间段 / 备注）
//   · 每日 / 每周使用时长统计
//   · 分类占比环形图数据
//   · 时段热力分布（近 7 天 × 6 个时段）
//   · 每日 / 每周目标达成率
//   · 近 7 天与上一周趋势对比
//
// 核心区别于已有模块：本模块以「专注会话时长记录 + 分类占比 + 时段热力 + 目标达成」为核心，
// 而不是系统用量图表、习惯学习、打卡热力图或可定制仪表盘。
// 纯 Foundation，无网络、无第三方依赖，可完全离线工作。
// 类不标注 @MainActor，便于视图以 @StateObject ... = FocusStatsCore.shared 引用。

// MARK: - 专注类别

enum FocusStatsCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case coding
    case reading
    case study
    case design
    case writing
    case meeting
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .coding: return "编程"
        case .reading: return "阅读"
        case .study: return "学习"
        case .design: return "设计"
        case .writing: return "写作"
        case .meeting: return "会议"
        case .other: return "其他"
        }
    }

    var symbol: String {
        switch self {
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .reading: return "book"
        case .study: return "graduationcap"
        case .design: return "paintbrush"
        case .writing: return "pencil"
        case .meeting: return "person.2"
        case .other: return "ellipsis.circle"
        }
    }

    // 十六进制字符串放在数据层，视图层再用 Color(focusHex:) 转色，保持本文件纯 Foundation。
    var hex: String {
        switch self {
        case .coding: return "5E9CFF"
        case .reading: return "FF9F43"
        case .study: return "A29BFE"
        case .design: return "FF6B81"
        case .writing: return "00C9A7"
        case .meeting: return "F7B731"
        case .other: return "8395A7"
        }
    }
}

// MARK: - 统计周期

enum FocusStatsPeriod: String, CaseIterable, Identifiable, Hashable {
    case today
    case week
    case last7
    case month
    case all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return "今日"
        case .week: return "本周"
        case .last7: return "近7天"
        case .month: return "本月"
        case .all: return "全部"
        }
    }
}

// MARK: - 专注会话模型

struct FocusStatsSession: Codable, Identifiable, Hashable {
    // id 为 var，便于复制后赋新 id（SPEC 易错点）。
    var id: UUID
    var appName: String
    var categoryRaw: String
    var startAt: Date
    var durationMinutes: Int
    var note: String

    var category: FocusStatsCategory {
        FocusStatsCategory(rawValue: categoryRaw) ?? .other
    }

    var endAt: Date {
        startAt.addingTimeInterval(Double(durationMinutes) * 60.0)
    }

    var hours: Double { Double(durationMinutes) / 60.0 }

    init(
        id: UUID = UUID(),
        appName: String,
        category: FocusStatsCategory,
        startAt: Date,
        durationMinutes: Int,
        note: String = ""
    ) {
        self.id = id
        self.appName = appName
        self.categoryRaw = category.rawValue
        self.startAt = startAt
        self.durationMinutes = max(1, durationMinutes)
        self.note = note
    }
}

// MARK: - 目标设置

struct FocusStatsGoal: Codable {
    var dailyTargetMinutes: Int
    var weeklyTargetMinutes: Int

    static let defaultGoal = FocusStatsGoal(dailyTargetMinutes: 120, weeklyTargetMinutes: 720)
}

// MARK: - 分类占比切片

struct FocusStatsCategorySlice: Identifiable, Hashable {
    let category: FocusStatsCategory
    let minutes: Int
    let ratio: Double

    var id: String { category.rawValue }
}

// MARK: - 时段热力单元

struct FocusStatsHeatCell: Identifiable, Hashable {
    let dayOffset: Int   // 0 = 今天，6 = 6 天前
    let slot: Int        // 0..5，每格 4 小时
    let minutes: Int
    let level: Int       // 0..4

    var id: String { "\(dayOffset)-\(slot)" }
}

// MARK: - 趋势数据点

struct FocusStatsDayPoint: Identifiable, Hashable {
    let date: Date
    let label: String
    let minutes: Int
    let id: String
}

// MARK: - 核心逻辑

final class FocusStatsCore: ObservableObject {
    static let shared = FocusStatsCore()

    @Published private(set) var sessions: [FocusStatsSession] = []
    @Published var goal: FocusStatsGoal = .defaultGoal

    private let defaults = UserDefaults.standard
    private let sessionsKey = "FocusStats.sessions.v1"
    private let goalKey = "FocusStats.goal.v1"
    private let seededKey = "FocusStats.seeded.v1"

    private init() {
        loadSessions()
        loadGoal()
        if !defaults.bool(forKey: seededKey) {
            seedDemoData()
            defaults.set(true, forKey: seededKey)
        }
    }

    // MARK: 持久化

    private func loadSessions() {
        guard let data = defaults.data(forKey: sessionsKey),
              let decoded = try? JSONDecoder().decode([FocusStatsSession].self, from: data) else {
            sessions = []
            return
        }
        sessions = decoded.sorted { $0.startAt > $1.startAt }
    }

    private func saveSessions() {
        if let data = try? JSONEncoder().encode(sessions) {
            defaults.set(data, forKey: sessionsKey)
        }
    }

    private func loadGoal() {
        guard let data = defaults.data(forKey: goalKey),
              let decoded = try? JSONDecoder().decode(FocusStatsGoal.self, from: data) else {
            goal = .defaultGoal
            return
        }
        goal = decoded
    }

    private func saveGoal() {
        if let data = try? JSONEncoder().encode(goal) {
            defaults.set(data, forKey: goalKey)
        }
    }

    // MARK: 增删改

    func addSession(_ session: FocusStatsSession) {
        var next = sessions
        next.append(session)
        sessions = next.sorted { $0.startAt > $1.startAt }
        saveSessions()
    }

    func updateSession(_ session: FocusStatsSession) {
        var next = sessions
        if let idx = next.firstIndex(where: { $0.id == session.id }) {
            next[idx] = session
        }
        sessions = next.sorted { $0.startAt > $1.startAt }
        saveSessions()
    }

    func deleteSession(id: UUID) {
        sessions = sessions.filter { $0.id != id }
        saveSessions()
    }

    func deleteSessions(ids: Set<UUID>) {
        sessions = sessions.filter { !ids.contains($0.id) }
        saveSessions()
    }

    func clearAll() {
        sessions = []
        saveSessions()
    }

    func setDailyTarget(_ minutes: Int) {
        goal.dailyTargetMinutes = max(10, min(1440, minutes))
        saveGoal()
    }

    func setWeeklyTarget(_ minutes: Int) {
        goal.weeklyTargetMinutes = max(10, min(10080, minutes))
        saveGoal()
    }

    // MARK: 日期工具

    private func focusCalendar() -> Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2  // 周一为一周起点
        return cal
    }

    func startOfToday() -> Date {
        Calendar.current.startOfDay(for: Date())
    }

    func startOfWeek(_ date: Date = Date()) -> Date {
        let cal = focusCalendar()
        return cal.dateInterval(of: .weekOfYear, for: date)?.start
            ?? Calendar.current.startOfDay(for: date)
    }

    func dayKey(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    private func weekdayShort(_ date: Date) -> String {
        let cal = focusCalendar()
        let wd = cal.component(.weekday, from: date)  // 1 = 周日
        let chars = ["日", "一", "二", "三", "四", "五", "六"]
        let idx = max(0, min(6, wd - 1))
        return "周\(chars[idx])"
    }

    // MARK: 周期筛选

    func sessions(for period: FocusStatsPeriod) -> [FocusStatsSession] {
        let now = Date()
        switch period {
        case .all:
            return sessions
        case .today:
            let key = dayKey(now)
            return sessions.filter { dayKey($0.startAt) == key }
        case .week:
            let start = startOfWeek(now)
            return sessions.filter { $0.startAt >= start && $0.startAt <= now }
        case .last7:
            let cal = Calendar.current
            let start = cal.date(byAdding: .day, value: -6, to: startOfToday()) ?? startOfToday()
            return sessions.filter { $0.startAt >= start && $0.startAt <= now }
        case .month:
            let cal = focusCalendar()
            let start = cal.dateInterval(of: .month, for: now)?.start ?? startOfToday()
            return sessions.filter { $0.startAt >= start && $0.startAt <= now }
        }
    }

    func search(_ text: String, categoryRaw: String, in period: FocusStatsPeriod) -> [FocusStatsSession] {
        let base = sessions(for: period)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return base.filter { session in
            let matchCategory = categoryRaw == "all" || session.categoryRaw == categoryRaw
            let matchText = trimmed.isEmpty
                || session.appName.localizedCaseInsensitiveContains(trimmed)
                || session.note.localizedCaseInsensitiveContains(trimmed)
            return matchCategory && matchText
        }
    }

    // MARK: 统计聚合

    func totalMinutes(_ list: [FocusStatsSession]) -> Int {
        list.reduce(0) { $0 + $1.durationMinutes }
    }

    func averageMinutes(_ list: [FocusStatsSession]) -> Double {
        guard !list.isEmpty else { return 0 }
        return Double(totalMinutes(list)) / Double(list.count)
    }

    func categorySlices(for period: FocusStatsPeriod) -> [FocusStatsCategorySlice] {
        let list = sessions(for: period)
        let total = totalMinutes(list)
        guard total > 0 else { return [] }
        var buckets: [String: Int] = [:]
        for session in list {
            buckets[session.categoryRaw, default: 0] += session.durationMinutes
        }
        return buckets.compactMap { key, minutes in
            guard let cat = FocusStatsCategory(rawValue: key), minutes > 0 else { return nil }
            return FocusStatsCategorySlice(
                category: cat,
                minutes: minutes,
                ratio: Double(minutes) / Double(total)
            )
        }
        .sorted { $0.minutes > $1.minutes }
    }

    func minutes(for category: FocusStatsCategory, period: FocusStatsPeriod) -> Int {
        totalMinutes(sessions(for: period).filter { $0.category == category })
    }

    func heatmapCells() -> [FocusStatsHeatCell] {
        let cal = Calendar.current
        let todayStart = startOfToday()
        var buckets: [String: Int] = [:]
        for session in sessions {
            let day = cal.startOfDay(for: session.startAt)
            let diff = cal.dateComponents([.day], from: day, to: todayStart).day ?? 0
            if diff < 0 || diff > 6 { continue }
            let hour = cal.component(.hour, from: session.startAt)
            let slot = max(0, min(5, hour / 4))
            buckets["\(diff)-\(slot)", default: 0] += session.durationMinutes
        }
        let maxValue = buckets.values.max() ?? 0
        var cells: [FocusStatsHeatCell] = []
        for diff in 0...6 {
            for slot in 0...5 {
                let value = buckets["\(diff)-\(slot)"] ?? 0
                let level: Int
                if value == 0 || maxValue == 0 {
                    level = 0
                } else {
                    let scaled = Int(ceil(Double(value) / Double(maxValue) * 4.0))
                    level = max(1, min(4, scaled))
                }
                cells.append(FocusStatsHeatCell(dayOffset: diff, slot: slot, minutes: value, level: level))
            }
        }
        return cells
    }

    func trendPoints(days: Int = 7) -> [FocusStatsDayPoint] {
        let cal = Calendar.current
        let todayStart = startOfToday()
        var result: [FocusStatsDayPoint] = []
        for offset in stride(from: days - 1, through: 0, by: -1) {
            let day = cal.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
            let key = dayKey(day)
            let minutes = sessions.filter { dayKey($0.startAt) == key }
                .reduce(0) { $0 + $1.durationMinutes }
            let label = offset == 0 ? "今" : weekdayShort(day)
            result.append(FocusStatsDayPoint(date: day, label: label, minutes: minutes, id: key))
        }
        return result
    }

    func trendComparison() -> (current: Int, previous: Int, delta: Double) {
        let cal = Calendar.current
        let todayStart = startOfToday()
        func sum(days range: Range<Int>) -> Int {
            var total = 0
            for offset in range {
                let day = cal.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart
                let key = dayKey(day)
                total += sessions.filter { dayKey($0.startAt) == key }
                    .reduce(0) { $0 + $1.durationMinutes }
            }
            return total
        }
        let current = sum(days: 0..<7)
        let previous = sum(days: 7..<14)
        let delta: Double
        if previous == 0 {
            delta = current == 0 ? 0 : 1
        } else {
            delta = Double(current - previous) / Double(previous)
        }
        return (current, previous, delta)
    }

    func dailyAchievement() -> Double {
        let todayMinutes = totalMinutes(sessions(for: .today))
        return Double(todayMinutes) / Double(max(1, goal.dailyTargetMinutes))
    }

    func weeklyAchievement() -> Double {
        let weekMinutes = totalMinutes(sessions(for: .week))
        return Double(weekMinutes) / Double(max(1, goal.weeklyTargetMinutes))
    }

    func longestSession(for period: FocusStatsPeriod) -> FocusStatsSession? {
        sessions(for: period).max { $0.durationMinutes < $1.durationMinutes }
    }

    // MARK: 示例数据（仅首次启动写入一次）

    private func seedDemoData() {
        let cal = Calendar.current
        let today = startOfToday()
        func make(_ off: Int, _ hour: Int, _ app: String, _ cat: FocusStatsCategory,
                  _ duration: Int, _ note: String) -> FocusStatsSession {
            let day = cal.date(byAdding: .day, value: -off, to: today) ?? today
            let start = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
            return FocusStatsSession(
                appName: app,
                category: cat,
                startAt: start,
                durationMinutes: duration,
                note: note
            )
        }
        sessions = [
            make(0, 9, "Xcode", .coding, 95, "重构统计模块"),
            make(0, 14, "Safari", .reading, 35, "技术文章"),
            make(0, 20, "PDF阅读器", .study, 50, "论文精读"),
            make(1, 8, "Xcode", .coding, 120, "功能开发"),
            make(1, 15, "Figma", .design, 65, "看板设计"),
            make(1, 21, "备忘录", .writing, 30, "周记"),
            make(2, 10, "Xcode", .coding, 80, "单元测试"),
            make(2, 16, "腾讯会议", .meeting, 45, "需求评审"),
            make(2, 20, "Safari", .reading, 40, "设计灵感"),
            make(3, 9, "Xcode", .coding, 110, "性能优化"),
            make(3, 19, "PDF阅读器", .study, 55, "算法书"),
            make(4, 13, "Figma", .design, 70, "图标绘制"),
            make(4, 20, "备忘录", .writing, 25, "复盘"),
            make(5, 10, "Xcode", .coding, 90, "代码审查"),
            make(5, 16, "腾讯会议", .meeting, 60, "技术分享"),
            make(6, 21, "Safari", .reading, 30, "睡前阅读")
        ].sorted { $0.startAt > $1.startAt }
        saveSessions()
    }
}
