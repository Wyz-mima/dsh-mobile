import SwiftUI
import Foundation
import EventKit

// MARK: - 数据模型

/// 日程事件（自包含，避免与工程内已有类型重名）
struct CalAgendaEvent: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let calendarTitle: String
    let location: String?
    let notes: String?
    let isAllDay: Bool
}

/// 按日分组后的日程组
struct CalAgendaDayGroup: Identifiable {
    let date: Date
    let events: [CalAgendaEvent]
    var id: Date { date }
}

/// 一处时间冲突（两个重叠的事件）
struct CalAgendaConflict: Identifiable {
    let id: String
    let summary: String
    let eventA: CalAgendaEvent
    let eventB: CalAgendaEvent
}

/// 日历授权状态（用于界面文案）
enum CalAgendaAuthState: String, Equatable {
    case notDetermined
    case authorized
    case denied
    case restricted
    case demo

    var label: String {
        switch self {
        case .notDetermined: return "未决定"
        case .authorized: return "已授权"
        case .denied: return "已拒绝"
        case .restricted: return "受限制"
        case .demo: return "演示"
        }
    }
}

// MARK: - 状态管理

/// 日历日程中心核心类：封装 EventKit、本地缓存、演示数据与冲突检测
final class CalendarAgendaCore: ObservableObject {

    // MARK: 发布状态
    @Published var events: [CalAgendaEvent] = []
    @Published var authState: CalAgendaAuthState = .notDetermined
    @Published var isDemoMode: Bool = false
    @Published var isLoading: Bool = false
    @Published var searchText: String = ""
    @Published var selectedDate: Date = Date()
    @Published var lastErrorMessage: String?
    /// 进入演示模式的原因（例如缺少权限），用于界面引导
    @Published var demoReason: String?

    // MARK: 持久化
    private let defaults = UserDefaults.standard
    private let eventsKey = "CalAgenda.events.v1"
    private let demoKey = "CalAgenda.demoMode.v1"

    // MARK: 初始化
    init() {
        loadCache()
        let status = EKEventStore.authorizationStatus(for: .event)
        authState = CalendarAgendaCore.map(status)
        if isDemoMode && events.isEmpty {
            loadDemoData()
        }
    }

    // MARK: 生命周期

    /// 页面出现时调用：按当前模式准备数据。读不到权限时自动进入演示模式。
    func prepare() async {
        if isDemoMode {
            loadDemoData()
            return
        }
        switch authState {
        case .authorized:
            await fetchFromStore()
        case .notDetermined:
            let granted = await requestAccess()
            if granted {
                authState = .authorized
                await fetchFromStore()
            } else {
                authState = .denied
                enableDemo()
            }
        case .denied, .restricted, .demo:
            enableDemo()
        }
    }

    /// 切换到演示数据
    func useDemoMode() {
        isDemoMode = true
        authState = .demo
        demoReason = nil
        loadDemoData()
        saveCache()
    }

    /// 切换到系统真实日历；若仍无权限会回落到演示模式
    func useRealData() async {
        isDemoMode = false
        events = []
        lastErrorMessage = nil
        demoReason = nil
        saveCache()
        await prepare()
    }

    /// 日期切换
    func moveDay(_ delta: Int) {
        guard let date = Calendar.current.date(byAdding: .day, value: delta, to: selectedDate) else { return }
        selectedDate = date
    }

    // MARK: 计算属性

    /// 搜索过滤后的事件
    var filteredEvents: [CalAgendaEvent] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyword.isEmpty { return events }
        return events.filter { event in
            event.title.localizedCaseInsensitiveContains(keyword)
                || event.calendarTitle.localizedCaseInsensitiveContains(keyword)
                || (event.location?.localizedCaseInsensitiveContains(keyword) ?? false)
                || (event.notes?.localizedCaseInsensitiveContains(keyword) ?? false)
        }
    }

    /// 今日事件
    var todayEvents: [CalAgendaEvent] {
        events.filter { Calendar.current.isDateInToday($0.startDate) }
            .sorted { $0.startDate < $1.startDate }
    }

    /// 明日事件
    var tomorrowEvents: [CalAgendaEvent] {
        events.filter { Calendar.current.isDateInTomorrow($0.startDate) }
            .sorted { $0.startDate < $1.startDate }
    }

    /// 时间线：从所选日期开始的未来 7 天，按日分组
    var timelineGroups: [CalAgendaDayGroup] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: selectedDate)
        guard let end = calendar.date(byAdding: .day, value: 7, to: start) else { return [] }
        var result: [CalAgendaDayGroup] = []
        var day = start
        while day < end {
            let dayEvents = filteredEvents
                .filter { calendar.isDate($0.startDate, inSameDayAs: day) }
                .sorted { a, b in
                    if a.isAllDay != b.isAllDay { return a.isAllDay }
                    return a.startDate < b.startDate
                }
            if !dayEvents.isEmpty {
                result.append(CalAgendaDayGroup(date: day, events: dayEvents))
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    /// 检测到的所有时间冲突
    var conflicts: [CalAgendaConflict] {
        let calendar = Calendar.current
        let candidates = filteredEvents.filter { !$0.isAllDay }
        let grouped = Dictionary(grouping: candidates) { calendar.startOfDay(for: $0.startDate) }
        var result: [CalAgendaConflict] = []
        for (_, dayEvents) in grouped {
            let sorted = dayEvents.sorted { $0.startDate < $1.startDate }
            for i in 0..<sorted.count {
                for j in (i + 1)..<sorted.count {
                    let a = sorted[i]
                    let b = sorted[j]
                    if a.startDate < b.endDate && b.startDate < a.endDate {
                        let overlapStart = max(a.startDate, b.startDate)
                        let overlapEnd = min(a.endDate, b.endDate)
                        let minutes = Int(overlapEnd.timeIntervalSince(overlapStart) / 60)
                        let summary = "\(a.title) 与 \(b.title) 重叠 \(minutes) 分钟"
                        result.append(CalAgendaConflict(
                            id: "\(a.id)-\(b.id)",
                            summary: summary,
                            eventA: a,
                            eventB: b
                        ))
                    }
                    if b.startDate >= a.endDate { break }
                }
            }
        }
        return result.sorted { $0.eventA.startDate < $1.eventA.startDate }
    }

    /// 存在冲突的事件 ID 集合，便于界面高亮
    var conflictingEventIDs: Set<String> {
        var ids = Set<String>()
        for conflict in conflicts {
            ids.insert(conflict.eventA.id)
            ids.insert(conflict.eventB.id)
        }
        return ids
    }

    // MARK: 格式化工具

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static func timeText(_ date: Date) -> String {
        return timeFormatter.string(from: date)
    }

    static func dayTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE"
        return formatter.string(from: date)
    }

    static func relativeLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "今天" }
        if calendar.isDateInTomorrow(date) { return "明天" }
        if calendar.isDateInYesterday(date) { return "昨天" }
        return dayTitle(date)
    }

    // MARK: - 私有逻辑

    /// 请求日历读取权限
    private func requestAccess() async -> Bool {
        let store = EKEventStore()
        if #available(iOS 17.0, *) {
            do {
                return try await store.requestFullAccessToEvents()
            } catch {
                return false
            }
        } else {
            return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                store.requestAccess(to: .event) { granted, _ in
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    /// 从系统日历读取事件
    private func fetchFromStore() async {
        isLoading = true
        defer { isLoading = false }

        let store = EKEventStore()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let start = calendar.date(byAdding: .month, value: -1, to: today),
              let end = calendar.date(byAdding: .month, value: 3, to: today) else {
            lastErrorMessage = "日期范围计算失败，已切换到演示数据"
            enableDemo()
            return
        }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let ekEvents = store.events(matching: predicate)
        let converted = ekEvents.map { convert($0) }.sorted { $0.startDate < $1.startDate }
        events = converted
        lastErrorMessage = nil
        demoReason = nil
        saveCache()
    }

    /// EKEvent 转成本地模型
    private func convert(_ event: EKEvent) -> CalAgendaEvent {
        return CalAgendaEvent(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title ?? "（无标题）",
            startDate: event.startDate,
            endDate: event.endDate,
            calendarTitle: event.calendar?.title ?? "系统日历",
            location: event.location,
            notes: event.notes,
            isAllDay: event.isAllDay
        )
    }

    /// 进入演示模式
    private func enableDemo() {
        isDemoMode = true
        authState = .demo
        demoReason = "当前未获得日历访问权限，已自动切换到演示数据。可在系统设置中开启权限后重新授权。"
        loadDemoData()
        saveCache()
    }

    /// 生成演示数据（含一处刻意制造的冲突，便于演示冲突检测）
    private func loadDemoData() {
        let calendar = Calendar.current
        let demo = CalendarAgendaCore.demoDate
        events = [
            CalAgendaEvent(id: "demo-1", title: "晨会", startDate: demo(-1, 9, 30, calendar),
                           endDate: demo(-1, 10, 0, calendar), calendarTitle: "工作",
                           location: "线上会议", notes: nil, isAllDay: false),
            CalAgendaEvent(id: "demo-2", title: "月度总结", startDate: demo(-1, 17, 0, calendar),
                           endDate: demo(-1, 18, 0, calendar), calendarTitle: "工作",
                           location: "会议室 A", notes: nil, isAllDay: false),
            CalAgendaEvent(id: "demo-3", title: "产品评审", startDate: demo(0, 10, 0, calendar),
                           endDate: demo(0, 11, 30, calendar), calendarTitle: "工作",
                           location: "会议室 B", notes: "确认下阶段范围", isAllDay: false),
            CalAgendaEvent(id: "demo-4", title: "设计同步", startDate: demo(0, 11, 0, calendar),
                           endDate: demo(0, 12, 0, calendar), calendarTitle: "工作",
                           location: "线上会议", notes: nil, isAllDay: false),
            CalAgendaEvent(id: "demo-5", title: "一对一沟通", startDate: demo(0, 14, 0, calendar),
                           endDate: demo(0, 14, 30, calendar), calendarTitle: "个人",
                           location: nil, notes: nil, isAllDay: false),
            CalAgendaEvent(id: "demo-6", title: "整理周报", startDate: demo(0, 16, 0, calendar),
                           endDate: demo(0, 17, 0, calendar), calendarTitle: "个人",
                           location: nil, notes: nil, isAllDay: false),
            CalAgendaEvent(id: "demo-7", title: "客户演示", startDate: demo(1, 10, 0, calendar),
                           endDate: demo(1, 11, 0, calendar), calendarTitle: "工作",
                           location: "客户现场", notes: "准备演示环境", isAllDay: false),
            CalAgendaEvent(id: "demo-8", title: "技术方案讨论", startDate: demo(1, 13, 30, calendar),
                           endDate: demo(1, 15, 0, calendar), calendarTitle: "工作",
                           location: "会议室 C", notes: nil, isAllDay: false),
            CalAgendaEvent(id: "demo-9", title: "项目复盘", startDate: demo(1, 15, 30, calendar),
                           endDate: demo(1, 16, 30, calendar), calendarTitle: "工作",
                           location: nil, notes: nil, isAllDay: false),
            CalAgendaEvent(id: "demo-10", title: "团队日", startDate: demo(3, 0, 0, calendar),
                           endDate: demo(3, 23, 59, calendar), calendarTitle: "团队",
                           location: nil, notes: "全天活动", isAllDay: true),
            CalAgendaEvent(id: "demo-11", title: "迭代规划", startDate: demo(5, 9, 0, calendar),
                           endDate: demo(5, 10, 30, calendar), calendarTitle: "工作",
                           location: "会议室 A", notes: nil, isAllDay: false)
        ]
    }

    /// 基于今天生成指定偏移日期与时刻，避免使用强制解包
    private static func demoDate(_ dayOffset: Int, _ hour: Int, _ minute: Int, _ calendar: Calendar) -> Date {
        let base = calendar.startOfDay(for: Date())
        let day = calendar.date(byAdding: .day, value: dayOffset, to: base) ?? base
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    /// 授权状态映射
    private static func map(_ status: EKAuthorizationStatus) -> CalAgendaAuthState {
        switch status {
        case .fullAccess:
            return .authorized
        case .writeOnly:
            return .denied
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .notDetermined
        }
    }

    // MARK: 缓存
    private func saveCache() {
        do {
            let data = try JSONEncoder().encode(events)
            defaults.set(data, forKey: eventsKey)
        } catch {
            // 缓存失败不影响主流程
        }
        defaults.set(isDemoMode, forKey: demoKey)
    }

    private func loadCache() {
        if let data = defaults.data(forKey: eventsKey),
           let decoded = try? JSONDecoder().decode([CalAgendaEvent].self, from: data) {
            events = decoded
        }
        isDemoMode = defaults.bool(forKey: demoKey)
    }
}
