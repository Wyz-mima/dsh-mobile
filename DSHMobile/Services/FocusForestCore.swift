import Foundation
import SwiftUI

// MARK: - 树种定义

/// 可种植的树种。以整数原始值存储，避免让 Color / Emoji 参与编解码。
enum FocusForestSpecies: Int, Codable, CaseIterable, Identifiable, Hashable {
    case pine = 0
    case broadleaf = 1
    case palm = 2
    case cactus = 3

    var id: Int { return rawValue }

    /// 树种对应的 emoji。
    var emoji: String {
        switch self {
        case .pine: return "🌲"
        case .broadleaf: return "🌳"
        case .palm: return "🌴"
        case .cactus: return "🌵"
        }
    }

    /// 树种中文名。
    var displayName: String {
        switch self {
        case .pine: return "雪松"
        case .broadleaf: return "阔叶树"
        case .palm: return "棕榈"
        case .cactus: return "仙人掌"
        }
    }

    /// 用于图鉴与统计的十六进制颜色。
    var colorHex: String {
        switch self {
        case .pine: return "#2E8B57"
        case .broadleaf: return "#3CB371"
        case .palm: return "#20B2AA"
        case .cactus: return "#6B8E23"
        }
    }

    /// 随机取出一个树种。
    static func random() -> FocusForestSpecies {
        return FocusForestSpecies.allCases.randomElement() ?? .pine
    }
}

// MARK: - 树木模型

/// 森林中的一棵树。完成专注种下活树，放弃专注留下一截枯木 🪵。
struct FocusForestTree: Identifiable, Codable, Equatable {
    var id: UUID
    /// 树种原始值；枯木为 -1。
    var speciesRaw: Int
    /// true 表示完整完成的一轮专注，false 表示被放弃的轮次。
    var isCompleted: Bool
    /// 本轮实际计入的专注分钟数（枯木通常为已流逝的不足一轮的时间）。
    var focusMinutes: Int
    /// 种下时刻。
    var timestamp: Date
    /// 所属日期键，格式 "yyyy-MM-dd"，用于按天分组。
    var dateKey: String

    init(id: UUID = UUID(),
         speciesRaw: Int,
         isCompleted: Bool,
         focusMinutes: Int,
         timestamp: Date = Date(),
         dateKey: String) {
        self.id = id
        self.speciesRaw = speciesRaw
        self.isCompleted = isCompleted
        self.focusMinutes = max(0, focusMinutes)
        self.timestamp = timestamp
        self.dateKey = dateKey
    }

    /// 对应的树种；枯木返回 nil。
    var species: FocusForestSpecies? {
        guard isCompleted else { return nil }
        return FocusForestSpecies(rawValue: speciesRaw)
    }

    /// 展示用的 emoji。
    var emoji: String {
        guard isCompleted, let species = species else { return "🪵" }
        return species.emoji
    }

    /// 展示用的名称。
    var displayName: String {
        guard isCompleted, let species = species else { return "枯木" }
        return species.displayName
    }

    /// 卡片副标题。
    var subtitle: String {
        return isCompleted ? "\(focusMinutes) 分钟" : "已放弃"
    }
}

// MARK: - 统计与分组

/// 森林整体统计。
struct FocusForestStats {
    /// 累计有效专注分钟数（不含枯木）。
    var totalFocusMinutes: Int
    /// 树木总数（含枯木）。
    var treeCount: Int
    /// 活树数量。
    var healthyCount: Int
    /// 枯木数量。
    var deadCount: Int
    /// 当前连续专注天数。
    var streakDays: Int
    /// 已收集到的树种数量（0...4）。
    var speciesFoundCount: Int
}

/// 按日期分组后的森林切片。
struct FocusForestDayGroup: Identifiable {
    /// 与 dateKey 相同，作为 Identifiable 的 id。
    var id: String { return dateKey }
    var dateKey: String
    /// 中文日期标题，如 "12月9日"。
    var title: String
    var trees: [FocusForestTree]
    /// 当天有效专注分钟数。
    var totalMinutes: Int
}

/// 柱状图上的一天。
struct FocusForestDayPoint: Identifiable {
    var id: String { return dateKey }
    var dateKey: String
    /// 横轴标签，如 "今天"、"周一"。
    var label: String
    var minutes: Int
}

// MARK: - 成就徽章

/// 成就徽章定义。达标条件由统计数据实时推导，解锁时间单独持久化。
enum FocusForestBadge: String, CaseIterable, Identifiable {
    case firstFocus = "first_focus"
    case sevenDayStreak = "seven_day_streak"
    case tenHours = "ten_hours"
    case twentyTrees = "twenty_trees"
    case allSpecies = "all_species"

    var id: String { return rawValue }

    /// 徽章名称。
    var name: String {
        switch self {
        case .firstFocus: return "第一棵树"
        case .sevenDayStreak: return "七日不辍"
        case .tenHours: return "十小时专注"
        case .twentyTrees: return "小有森林"
        case .allSpecies: return "树种收藏家"
        }
    }

    /// 达成条件说明。
    var hint: String {
        switch self {
        case .firstFocus: return "完成第 1 次专注"
        case .sevenDayStreak: return "连续 7 天完成专注"
        case .tenHours: return "累计专注 10 小时"
        case .twentyTrees: return "种下 20 棵树"
        case .allSpecies: return "集齐 4 种树种"
        }
    }

    /// SF Symbol 图标名。
    var symbol: String {
        switch self {
        case .firstFocus: return "sprout"
        case .sevenDayStreak: return "flame"
        case .tenHours: return "clock.fill"
        case .twentyTrees: return "leaf.fill"
        case .allSpecies: return "square.grid.2x2.fill"
        }
    }

    /// 当前达成进度，取值 0...1。
    func progress(_ stats: FocusForestStats) -> Double {
        switch self {
        case .firstFocus:
            return min(1.0, Double(stats.healthyCount) / 1.0)
        case .sevenDayStreak:
            return min(1.0, Double(stats.streakDays) / 7.0)
        case .tenHours:
            return min(1.0, Double(stats.totalFocusMinutes) / 600.0)
        case .twentyTrees:
            return min(1.0, Double(stats.treeCount) / 20.0)
        case .allSpecies:
            return min(1.0, Double(stats.speciesFoundCount) / 4.0)
        }
    }

    /// 是否已达成。
    func isEarned(_ stats: FocusForestStats) -> Bool {
        return progress(stats) >= 1.0
    }
}

// MARK: - 持久化结构

/// 写入 UserDefaults 的完整数据。Date 为 Codable，可直接存解锁时间。
struct FocusForestStore: Codable {
    /// 所有树木，按种下时间先后顺序追加。
    var trees: [FocusForestTree] = []
    /// 单轮专注分钟数（默认 25 分钟）。
    var durationMinutes: Int = 25
    /// 徽章标识到解锁时间的映射。
    var unlockedBadges: [String: Date] = [:]
}

// MARK: - 状态管理

/// 番茄森林核心：专注计时、种树/枯木、统计分组、成就解锁与本地持久化。
///
/// 计时器使用 Timer 并显式加入 RunLoop.main，所有 @Published 状态变更均发生在主线程。
class FocusForestCore: ObservableObject {
    /// 剩余秒数。
    @Published var remainingSeconds: Int = 25 * 60
    /// 计时是否处于一轮进行中（含暂停）。
    @Published private(set) var isRunning: Bool = false
    /// 当前一轮是否暂停。
    @Published private(set) var isPaused: Bool = false
    /// 持久化数据（只读对外）。
    @Published private(set) var store: FocusForestStore = FocusForestStore()

    private let storageKey = "FocusForest.Store.v1"
    private let calendar = Calendar.current
    /// 强引用计时器，切换状态时先 invalidate 再置空，避免重复触发与循环引用。
    private var timer: Timer?

    /// 可选时长档位。
    let durationOptions: [Int] = [15, 25, 45, 60]

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(FocusForestStore.self, from: data) {
            self.store = decoded
        }
        self.remainingSeconds = store.durationMinutes * 60
        refreshBadges()
    }

    deinit {
        timer?.invalidate()
        timer = nil
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 日期工具

    /// 生成某一天的日期键。
    private func dateKey(for date: Date) -> String {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// 把日期键转换为中文短标题。
    private func displayTitle(forKey key: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: key) else { return key }
        let short = DateFormatter()
        short.locale = Locale(identifier: "zh_CN")
        short.dateFormat = "M月d日"
        var title = short.string(from: date)
        if calendar.isDateInToday(date) {
            title += " · 今天"
        } else if calendar.isDateInYesterday(date) {
            title += " · 昨天"
        }
        return title
    }

    // MARK: 计时状态机

    /// 剩余时间文案，如 "25:00"。
    var timeText: String {
        let total = max(0, remainingSeconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// 本轮已完成的比例，0...1。
    var progressFraction: Double {
        let total = max(1, store.durationMinutes * 60)
        return min(1.0, max(0.0, 1.0 - Double(remainingSeconds) / Double(total)))
    }

    /// 调整单轮时长（1...180 分钟），仅允许在非计时状态下修改。
    func setDurationMinutes(_ minutes: Int) {
        guard !isRunning else { return }
        store.durationMinutes = min(180, max(1, minutes))
        remainingSeconds = store.durationMinutes * 60
        save()
    }

    /// 开始一轮专注：重置剩余时间并在主线程启动计时器。
    func start() {
        guard !isRunning else { return }
        remainingSeconds = store.durationMinutes * 60
        isRunning = true
        isPaused = false
        scheduleTimer()
    }

    /// 暂停当前一轮。
    func pause() {
        guard isRunning, !isPaused else { return }
        isPaused = true
        stopTimer()
    }

    /// 从暂停恢复。
    func resume() {
        guard isRunning, isPaused else { return }
        isPaused = false
        scheduleTimer()
    }

    /// 放弃当前一轮，留下一截枯木，并按已流逝时间记录（不计入有效专注）。
    func abandon() {
        guard isRunning else { return }
        let elapsedSeconds = max(0, store.durationMinutes * 60 - remainingSeconds)
        let elapsedMinutes = elapsedSeconds / 60
        plantTree(species: nil, minutes: elapsedMinutes)
        resetTimerState()
    }

    /// 在主线程上调度每秒触发的计时器。弱引用 self 防止循环引用。
    private func scheduleTimer() {
        stopTimer()
        let newTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    /// 停止并释放计时器。
    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    /// 每秒递减一次，归零时完成专注并种树。
    private func tick() {
        guard isRunning, !isPaused else { return }
        if remainingSeconds > 0 {
            remainingSeconds -= 1
            if remainingSeconds == 0 {
                completeFocus()
            }
        }
    }

    /// 完整完成一轮：种下一棵随机树种。
    private func completeFocus() {
        plantTree(species: FocusForestSpecies.random(), minutes: store.durationMinutes)
        resetTimerState()
    }

    /// 清理计时状态，恢复到待开始。
    private func resetTimerState() {
        stopTimer()
        isRunning = false
        isPaused = false
        remainingSeconds = store.durationMinutes * 60
    }

    /// 种下一棵树（species 为 nil 时种枯木），随后刷新成就并持久化。
    private func plantTree(species: FocusForestSpecies?, minutes: Int) {
        let now = Date()
        let tree = FocusForestTree(speciesRaw: species?.rawValue ?? -1,
                                   isCompleted: species != nil,
                                   focusMinutes: minutes,
                                   timestamp: now,
                                   dateKey: dateKey(for: now))
        store.trees.append(tree)
        refreshBadges()
        save()
    }

    /// 清空森林与成就（保留当前时长设置），用于界面上的重置入口。
    func resetAll() {
        resetTimerState()
        store.trees.removeAll()
        store.unlockedBadges.removeAll()
        save()
    }

    // MARK: 统计查询

    /// 汇总森林统计。
    func stats() -> FocusForestStats {
        let completed = store.trees.filter { $0.isCompleted }
        let totalMinutes = completed.reduce(0) { $0 + $1.focusMinutes }
        let foundSpecies = Set(completed.compactMap { $0.species })
        return FocusForestStats(totalFocusMinutes: totalMinutes,
                                treeCount: store.trees.count,
                                healthyCount: completed.count,
                                deadCount: store.trees.count - completed.count,
                                streakDays: streakDays(),
                                speciesFoundCount: foundSpecies.count)
    }

    /// 连续专注天数：若今天尚未专注，则从昨天往前计算。
    func streakDays() -> Int {
        let activeKeys = Set(store.trees.filter { $0.isCompleted }.map { $0.dateKey })
        guard !activeKeys.isEmpty else { return 0 }
        var cursor = calendar.startOfDay(for: Date())
        if !activeKeys.contains(dateKey(for: cursor)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }
        var streak = 0
        while activeKeys.contains(dateKey(for: cursor)) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    /// 按日期倒序分组的森林数据。
    func forestGroups() -> [FocusForestDayGroup] {
        let grouped = Dictionary(grouping: store.trees) { $0.dateKey }
        return grouped.keys.sorted(by: >).map { key in
            let trees = (grouped[key] ?? []).sorted { $0.timestamp > $1.timestamp }
            let minutes = trees.filter { $0.isCompleted }.reduce(0) { $0 + $1.focusMinutes }
            return FocusForestDayGroup(dateKey: key,
                                       title: displayTitle(forKey: key),
                                       trees: trees,
                                       totalMinutes: minutes)
        }
    }

    /// 各树种的已种植数量，键为树种原始值。
    func speciesCounts() -> [Int: Int] {
        var result: [Int: Int] = [:]
        for tree in store.trees where tree.isCompleted {
            result[tree.speciesRaw, default: 0] += 1
        }
        return result
    }

    /// 近 7 天（含今天）的有效专注分钟数，按时间正序。
    func weeklyPoints() -> [FocusForestDayPoint] {
        let weekSymbols = ["日", "一", "二", "三", "四", "五", "六"]
        var result: [FocusForestDayPoint] = []
        let today = Date()
        for offset in (0..<7).reversed() {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let key = dateKey(for: date)
            let minutes = store.trees.filter { $0.dateKey == key && $0.isCompleted }
                .reduce(0) { $0 + $1.focusMinutes }
            let weekday = calendar.component(.weekday, from: date) - 1
            let symbol = weekSymbols.indices.contains(weekday) ? weekSymbols[weekday] : ""
            result.append(FocusForestDayPoint(dateKey: key,
                                              label: offset == 0 ? "今天" : "周\(symbol)",
                                              minutes: minutes))
        }
        return result
    }

    // MARK: 成就

    /// 对已达成的徽章记录解锁时间（已解锁的不覆盖）。
    private func refreshBadges() {
        let current = stats()
        for badge in FocusForestBadge.allCases where badge.isEarned(current) {
            if store.unlockedBadges[badge.rawValue] == nil {
                store.unlockedBadges[badge.rawValue] = Date()
            }
        }
    }

    /// 已解锁徽章标识集合。
    func unlockedBadgeSet() -> Set<String> {
        return Set(store.unlockedBadges.keys)
    }

    /// 指定徽章的解锁时间。
    func unlockDate(for badge: FocusForestBadge) -> Date? {
        return store.unlockedBadges[badge.rawValue]
    }
}
