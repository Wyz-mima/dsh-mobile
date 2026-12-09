//
//  MilestoneCountdownCore.swift
//  DSHMobile · 纪念日与倒计时模块
//
//  自包含模块：数据模型 + 业务逻辑 + 状态管理 + 本地 JSON 持久化。
//  不依赖工程内任何自定义类型，不使用 SwiftData / Core Data。
//  日期计算统一使用 Calendar.current（含设备时区），避免 UTC 偏移导致天数错误。
//

import Foundation
import Combine

// MARK: - 里程碑分类

/// 里程碑事件分类，rawValue 为中文展示名，便于直接显示与本地化存储。
enum MilestoneCategory: String, CaseIterable, Codable, Identifiable, Hashable {
    case birthday = "生日"
    case anniversary = "纪念日"
    case festival = "节日"
    case work = "工作"
    case other = "其他"

    var id: String { rawValue }

    var displayName: String { rawValue }

    /// 默认系统图标名（SF Symbols，iOS 17 均可用）。
    var iconName: String {
        switch self {
        case .birthday: return "gift.fill"
        case .anniversary: return "heart.fill"
        case .festival: return "sparkles"
        case .work: return "briefcase.fill"
        case .other: return "star.fill"
        }
    }
}

// MARK: - 里程碑事件

/// 单条里程碑事件。所有字段都有默认值，便于表单新建时直接 MilestoneEvent() 构造。
struct MilestoneEvent: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var date: Date
    var category: MilestoneCategory
    var iconName: String
    var note: String
    var isPinned: Bool
    var isAnnualRepeat: Bool

    init(
        id: UUID = UUID(),
        title: String = "",
        date: Date = Date(),
        category: MilestoneCategory = .other,
        iconName: String = "star.fill",
        note: String = "",
        isPinned: Bool = false,
        isAnnualRepeat: Bool = false
    ) {
        self.id = id
        self.title = title
        self.date = date
        self.category = category
        self.iconName = iconName
        self.note = note
        self.isPinned = isPinned
        self.isAnnualRepeat = isAnnualRepeat
    }
}

// MARK: - 天数信息

/// 由事件计算出的展示信息：正数日（已过）与倒数日（剩余）自动判断。
struct MilestoneDayInfo {
    /// 天数的绝对值，用于卡片大号数字展示。
    let days: Int
    /// true = 倒数日（未来），false = 正数日（已过）。
    let isCountdown: Bool
    /// 本次计算实际对应的日期（周年重复时为本年度或下一年度的发生日）。
    let targetDate: Date
    /// 中文完整描述，如“还有 30 天”“已过 45 天”“就是今天”。
    let displayText: String

    /// 卡片数字下方的单位文案。
    var unitText: String {
        if isCountdown && days == 0 { return "今天" }
        return isCountdown ? "天后" : "天前"
    }
}

// MARK: - 状态管理与业务逻辑

final class MilestoneCountdownCore: ObservableObject {

    /// 全部里程碑事件（只读对外，修改统一走方法，保证持久化）。
    @Published private(set) var events: [MilestoneEvent] = []

    private let fileURL: URL
    private let calendar: Calendar
    private let initializedKey = "milestone_countdown_did_initialize_v1"

    init() {
        let paths = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        let fileName = "milestone_countdown_events.json"
        self.fileURL = paths.first?.appendingPathComponent(fileName)
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(fileName)
        self.calendar = Calendar.current

        let initialized = UserDefaults.standard.bool(forKey: initializedKey)
        if initialized {
            self.events = loadEventsFromDisk()
        } else {
            // 首次启动写入示例数据，之后即使删空也不会重新生成。
            self.events = Self.sampleEvents(calendar: self.calendar)
            UserDefaults.standard.set(true, forKey: initializedKey)
            saveEventsToDisk()
        }
    }

    // MARK: 增改删

    func addEvent(_ event: MilestoneEvent) {
        events.append(event)
        saveEventsToDisk()
    }

    func updateEvent(_ event: MilestoneEvent) {
        guard let index = events.firstIndex(where: { (item: MilestoneEvent) in item.id == event.id }) else { return }
        events[index] = event
        saveEventsToDisk()
    }

    func deleteEvent(id: UUID) {
        events.removeAll { (item: MilestoneEvent) in item.id == id }
        saveEventsToDisk()
    }

    /// 置顶开关。
    func togglePin(id: UUID) {
        guard let index = events.firstIndex(where: { (item: MilestoneEvent) in item.id == id }) else { return }
        events[index].isPinned.toggle()
        saveEventsToDisk()
    }

    // MARK: 查询与排序

    /// 按分类筛选并按临近程度排序：置顶优先，其次按目标日期距离今天的绝对天数升序。
    func visibleEvents(filter category: MilestoneCategory?) -> [MilestoneEvent] {
        let filtered: [MilestoneEvent]
        if let category = category {
            filtered = events.filter { (event: MilestoneEvent) in event.category == category }
        } else {
            filtered = events
        }

        return filtered.sorted { (lhs: MilestoneEvent, rhs: MilestoneEvent) in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return abs(dayInfo(for: lhs).days) < abs(dayInfo(for: rhs).days)
        }
    }

    /// 临近事件提醒：限定天数内的倒数日事件，按剩余天数升序，最多 limit 条。
    func upcomingEvents(withinDays: Int = 7, limit: Int = 3) -> [MilestoneEvent] {
        let upcoming = events.filter { (event: MilestoneEvent) in
            let info = dayInfo(for: event)
            return info.isCountdown && info.days <= withinDays
        }
        let sorted = upcoming.sorted { (lhs: MilestoneEvent, rhs: MilestoneEvent) in
            dayInfo(for: lhs).days < dayInfo(for: rhs).days
        }
        return Array(sorted.prefix(max(0, limit)))
    }

    // MARK: 日期计算

    /// 正数日 / 倒数日判断与天数计算。
    /// 全部基于 Calendar.current 的 startOfDay 与 dateComponents([.day]) ，自动适配时区与夏令时。
    func dayInfo(for event: MilestoneEvent, reference: Date = Date()) -> MilestoneDayInfo {
        let today = calendar.startOfDay(for: reference)

        if event.isAnnualRepeat {
            let occurrence = nextOccurrence(of: event.date, relativeTo: today)
            let diff = days(from: today, to: occurrence)
            return MilestoneDayInfo(
                days: diff,
                isCountdown: true,
                targetDate: occurrence,
                displayText: displayText(days: diff, isCountdown: true)
            )
        }

        let target = calendar.startOfDay(for: event.date)
        if target >= today {
            let diff = days(from: today, to: target)
            return MilestoneDayInfo(
                days: diff,
                isCountdown: true,
                targetDate: target,
                displayText: displayText(days: diff, isCountdown: true)
            )
        } else {
            let diff = days(from: target, to: today)
            return MilestoneDayInfo(
                days: diff,
                isCountdown: false,
                targetDate: target,
                displayText: displayText(days: diff, isCountdown: false)
            )
        }
    }

    /// 周年重复：取原始日期的月日，落在今年；若今年已过则顺延到明年。
    /// 使用 12:00 构造日期，规避夏令时切换时的零点边界问题。
    private func nextOccurrence(of date: Date, relativeTo reference: Date) -> Date {
        let components = calendar.dateComponents([.month, .day], from: date)
        guard let month = components.month, let day = components.day else { return date }

        var year = calendar.component(.year, from: reference)
        var candidate = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12, minute: 0, second: 0)) ?? date
        if candidate < reference {
            year += 1
            candidate = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12, minute: 0, second: 0)) ?? date
        }
        return candidate
    }

    /// 用 Calendar.dateComponents 计算两个日期之间相隔的自然日数。
    private func days(from start: Date, to end: Date) -> Int {
        let from = calendar.startOfDay(for: start)
        let to = calendar.startOfDay(for: end)
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    private func displayText(days: Int, isCountdown: Bool) -> String {
        if isCountdown && days == 0 { return "就是今天" }
        return isCountdown ? "还有 \(days) 天" : "已过 \(days) 天"
    }

    // MARK: 本地持久化（Documents 目录 JSON）

    private func loadEventsFromDisk() -> [MilestoneEvent] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([MilestoneEvent].self, from: data)) ?? []
    }

    private func saveEventsToDisk() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(events) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: 首次启动示例数据（相对今天生成，便于直观看到倒数与正数效果）

    private static func sampleEvents(calendar: Calendar) -> [MilestoneEvent] {
        let today = calendar.startOfDay(for: Date())
        func dayOffset(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: today) ?? today
        }

        return [
            MilestoneEvent(
                title: "结婚纪念日",
                date: dayOffset(88),
                category: .anniversary,
                iconName: "heart.fill",
                note: "每年都要好好庆祝",
                isPinned: true,
                isAnnualRepeat: true
            ),
            MilestoneEvent(
                title: "生日",
                date: dayOffset(12),
                category: .birthday,
                iconName: "gift.fill",
                note: "准备一份小惊喜",
                isPinned: false,
                isAnnualRepeat: true
            ),
            MilestoneEvent(
                title: "项目上线",
                date: dayOffset(30),
                category: .work,
                iconName: "briefcase.fill",
                note: "上线前完成回归测试"
            ),
            MilestoneEvent(
                title: "第一次旅行",
                date: dayOffset(-120),
                category: .other,
                iconName: "star.fill",
                note: "值得记住的美好回忆"
            )
        ]
    }
}
