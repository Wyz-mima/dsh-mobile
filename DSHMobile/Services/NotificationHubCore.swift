import Foundation
import SwiftUI
import UserNotifications

// MARK: - 提醒分类

/// 提醒分类：以整数原始值持久化，颜色以十六进制字符串保存，避免 Color 参与编解码。
enum NotificationHubCategory: Int, Codable, CaseIterable, Identifiable, Hashable {
    case work = 0
    case study = 1
    case life = 2
    case health = 3
    case rest = 4

    var id: Int { return rawValue }

    /// 中文分类名。
    var displayName: String {
        switch self {
        case .work: return "工作"
        case .study: return "学习"
        case .life: return "生活"
        case .health: return "健康"
        case .rest: return "休息"
        }
    }

    /// 分类对应的十六进制颜色。
    var colorHex: String {
        switch self {
        case .work: return "#4F7CFF"
        case .study: return "#9B59FF"
        case .life: return "#FF9F43"
        case .health: return "#2ED47A"
        case .rest: return "#8E9AAF"
        }
    }

    /// 分类图标（SF Symbols）。
    var iconName: String {
        switch self {
        case .work: return "briefcase.fill"
        case .study: return "book.fill"
        case .life: return "cup.and.saucer.fill"
        case .health: return "heart.fill"
        case .rest: return "moon.fill"
        }
    }
}

// MARK: - 重复规则

/// 重复规则类型。
enum NotificationHubRepeatKind: Int, Codable, CaseIterable, Identifiable, Hashable {
    case once = 0
    case daily = 1
    case weekly = 2

    var id: Int { return rawValue }

    /// 中文名称。
    var displayName: String {
        switch self {
        case .once: return "单次"
        case .daily: return "每天"
        case .weekly: return "每周"
        }
    }
}

/// 重复规则：weekdays 使用 Gregorian 的 weekday 取值（1=周日，2=周一 ... 7=周六）。
struct NotificationHubRepeatRule: Codable, Equatable, Hashable {
    var kind: NotificationHubRepeatKind
    var weekdays: [Int]

    init(kind: NotificationHubRepeatKind = .once, weekdays: [Int] = []) {
        self.kind = kind
        self.weekdays = weekdays.sorted()
    }

    /// 周几选项，供 Picker / 多选按钮使用。
    static let weekdayOptions: [(value: Int, label: String)] = [
        (value: 1, label: "周日"),
        (value: 2, label: "周一"),
        (value: 3, label: "周二"),
        (value: 4, label: "周三"),
        (value: 5, label: "周四"),
        (value: 6, label: "周五"),
        (value: 7, label: "周六")
    ]

    /// 单个周几的短名称。
    static func weekdayName(_ value: Int) -> String {
        switch value {
        case 1: return "日"
        case 2: return "一"
        case 3: return "二"
        case 4: return "三"
        case 5: return "四"
        case 6: return "五"
        case 7: return "六"
        default: return "?"
        }
    }

    /// 规则的中文摘要。
    var summaryText: String {
        switch kind {
        case .once:
            return "单次"
        case .daily:
            return "每天"
        case .weekly:
            if weekdays.isEmpty {
                return "每周（未选择星期）"
            }
            let names = weekdays.map { NotificationHubRepeatRule.weekdayName($0) }
            return "每周" + names.joined(separator: "、")
        }
    }
}

// MARK: - 数据模型

/// 单条定时提醒。
struct NotificationHubReminder: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var body: String
    /// 触发时间；重复规则只取其"时分秒"部分。
    var fireDate: Date
    var repeatRule: NotificationHubRepeatRule
    var category: NotificationHubCategory
    var isEnabled: Bool
    var createdAt: Date

    init(id: UUID = UUID(),
         title: String = "",
         body: String = "",
         fireDate: Date = Date(),
         repeatRule: NotificationHubRepeatRule = NotificationHubRepeatRule(),
         category: NotificationHubCategory = .life,
         isEnabled: Bool = true,
         createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.body = body
        self.fireDate = fireDate
        self.repeatRule = repeatRule
        self.category = category
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }
}

/// 写入 UserDefaults 的完整数据。
struct NotificationHubStore: Codable {
    var reminders: [NotificationHubReminder] = []
}

// MARK: - 错误类型

/// 本模块使用的本地错误；不使用 Result<String, String>（String 不符合 Error）。
enum NotificationHubError: Error, LocalizedError {
    case emptyTitle
    case invalidSchedule
    case notificationDenied

    var errorDescription: String? {
        switch self {
        case .emptyTitle:
            return "提醒标题不能为空。"
        case .invalidSchedule:
            return "触发时间或重复规则无效。"
        case .notificationDenied:
            return "系统通知权限未授予，提醒已保存在本地但未注册到系统通知中心。"
        }
    }
}

// MARK: - 下次触发时间计算

/// 根据重复规则推算"下一次触发时间"。
struct NotificationHubSchedule {
    /// 计算指定提醒在 from 之后的下一次触发时间；单次提醒若已过期则返回 nil。
    static func nextFireDate(for reminder: NotificationHubReminder,
                             from now: Date = Date(),
                             calendar: Calendar = Calendar.current) -> Date? {
        let rule = reminder.repeatRule
        let time = calendar.dateComponents([.hour, .minute, .second], from: reminder.fireDate)

        switch rule.kind {
        case .once:
            return reminder.fireDate > now ? reminder.fireDate : nil

        case .daily:
            guard let today = date(on: now, with: time, calendar: calendar) else { return nil }
            if today > now {
                return today
            }
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return nil }
            return date(on: tomorrow, with: time, calendar: calendar)

        case .weekly:
            let selected = Set(rule.weekdays)
            if selected.isEmpty { return nil }
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                let weekday = calendar.component(.weekday, from: day)
                if !selected.contains(weekday) { continue }
                guard let candidate = date(on: day, with: time, calendar: calendar) else { continue }
                if candidate > now {
                    return candidate
                }
            }
            return nil
        }
    }

    /// 把某一天的年月日与指定时分秒拼成一个日期。
    private static func date(on day: Date, with time: DateComponents, calendar: Calendar) -> Date? {
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = time.hour ?? 0
        parts.minute = time.minute ?? 0
        parts.second = time.second ?? 0
        return calendar.date(from: parts)
    }
}

// MARK: - 状态管理

/// 通知中心智能提醒台核心：提醒的增删改、重复规则推算、系统通知注册与本地持久化。
class NotificationHubCore: ObservableObject {
    /// 全部提醒数据（只读对外）。
    @Published private(set) var store: NotificationHubStore = NotificationHubStore()
    /// 当前系统通知授权状态。
    @Published var authorizationStatus: UNAuthorizationStatus = .notDetermined
    /// 权限相关提示文案。
    @Published private(set) var permissionMessage: String = ""
    /// 最近一次操作的结果提示。
    @Published private(set) var lastOperationMessage: String = ""

    private let storageKey = "NotificationHub.Store.v1"
    private let notificationPrefix = "NotificationHub."
    private let center = UNUserNotificationCenter.current()

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(NotificationHubStore.self, from: data) {
            self.store = decoded
        }
    }

    // MARK: 本地持久化

    /// 把当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// 全部提醒（按创建顺序）。
    var reminders: [NotificationHubReminder] {
        return store.reminders
    }

    /// 按"下次触发时间"升序排列的提醒；已过期或规则无效的排在末尾。
    var sortedReminders: [NotificationHubReminder] {
        return store.reminders.sorted { (a, b) -> Bool in
            let first = NotificationHubSchedule.nextFireDate(for: a)
            let second = NotificationHubSchedule.nextFireDate(for: b)
            if let first = first, let second = second {
                return first < second
            }
            return first != nil && second == nil
        }
    }

    /// 统计信息：(总数, 启用数, 有下次触发时间的启用数)。
    func counts() -> (total: Int, enabled: Int, scheduled: Int) {
        let total = store.reminders.count
        let enabled = store.reminders.filter { $0.isEnabled }.count
        let scheduled = store.reminders.filter {
            $0.isEnabled && NotificationHubSchedule.nextFireDate(for: $0) != nil
        }.count
        return (total: total, enabled: enabled, scheduled: scheduled)
    }

    // MARK: 权限

    /// 授权状态的中文描述。
    func authorizationText() -> String {
        switch authorizationStatus {
        case .authorized: return "已授权"
        case .provisional: return "临时授权"
        case .ephemeral: return "临时授权"
        case .denied: return "已拒绝"
        case .notDetermined: return "尚未请求"
        @unknown default: return "未知状态"
        }
    }

    /// 当前是否已获得可注册通知的授权。
    func canRegisterNotifications() -> Bool {
        return authorizationStatus == .authorized
            || authorizationStatus == .provisional
            || authorizationStatus == .ephemeral
    }

    /// 用 withCheckedContinuation 包装回调式 getNotificationSettings（兼容 Xcode 16.4 SDK）。
    private func fetchSettings() async -> UNNotificationSettings {
        return await withCheckedContinuation { continuation in
            center.getNotificationSettings { settings in
                continuation.resume(returning: settings)
            }
        }
    }

    /// 用 withCheckedContinuation 包装回调式 requestAuthorization。
    private func requestAuth() async -> Bool {
        return await withCheckedContinuation { continuation in
            center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    func refreshAuthorizationStatus() async {
        let settings = await fetchSettings()
        authorizationStatus = settings.authorizationStatus
        if canRegisterNotifications() {
            permissionMessage = "系统通知已开启，提醒会按时推送。"
        } else if authorizationStatus == .notDetermined {
            permissionMessage = "尚未申请通知权限，可点击右上角按钮开启。"
        } else {
            permissionMessage = "通知权限未开启；提醒仍会保存在本地，但不会推送到锁屏。"
        }
    }

    /// 申请通知权限；即使失败也保留本地提醒记录。
    func requestPermission() async {
        let granted = await requestAuth()
        let settings = await fetchSettings()
        authorizationStatus = settings.authorizationStatus
        permissionMessage = granted
            ? "系统通知已开启，提醒会按时推送。"
            : "未获得通知权限；提醒仍会保存在本地，可在系统设置中手动开启。"
        await rebuildScheduledNotifications()
    }

    /// 进入页面时调用：刷新权限，未决定时主动申请，并同步已注册的通知。
    func prepareNotifications() async {
        await refreshAuthorizationStatus()
        if authorizationStatus == .notDetermined {
            await requestPermission()
        } else {
            await rebuildScheduledNotifications()
        }
    }

    // MARK: 系统通知注册

    /// 为单条提醒生成请求标识；每周提醒按星期拆成多条请求。
    private func requestIdentifiers(for reminder: NotificationHubReminder) -> [String] {
        let base = notificationPrefix + reminder.id.uuidString
        if reminder.repeatRule.kind == .weekly {
            return reminder.repeatRule.weekdays.map { base + ".w\($0)" }
        }
        return [base]
    }

    /// 重建本模块的全部待触发通知：先移除旧请求，再按当前启用状态重新添加。
    func rebuildScheduledNotifications() async {
        let pending = await center.pendingNotificationRequests()
        let owned = pending.map { $0.identifier }.filter { $0.hasPrefix(notificationPrefix) }
        if !owned.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: owned)
        }

        guard canRegisterNotifications() else {
            if !store.reminders.isEmpty {
                permissionMessage = "通知权限未开启；提醒已保存在本地，但不会推送到锁屏。"
            }
            return
        }

        let calendar = Calendar.current
        for reminder in store.reminders where reminder.isEnabled {
            guard let next = NotificationHubSchedule.nextFireDate(for: reminder, calendar: calendar) else {
                continue
            }
            let time = calendar.dateComponents([.hour, .minute, .second], from: next)
            let base = notificationPrefix + reminder.id.uuidString

            if reminder.repeatRule.kind == .weekly {
                let days = reminder.repeatRule.weekdays.sorted()
                for day in days {
                    var parts = DateComponents()
                    parts.weekday = day
                    parts.hour = time.hour
                    parts.minute = time.minute
                    parts.second = time.second
                    let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: true)
                    let request = UNNotificationRequest(identifier: base + ".w\(day)",
                                                        content: makeContent(for: reminder),
                                                        trigger: trigger)
                    do {
                        try await center.add(request)
                    } catch {
                        lastOperationMessage = "注册提醒失败：\(error.localizedDescription)"
                    }
                }
            } else {
                let parts: DateComponents
                let repeats: Bool
                if reminder.repeatRule.kind == .daily {
                    var dailyParts = DateComponents()
                    dailyParts.hour = time.hour
                    dailyParts.minute = time.minute
                    dailyParts.second = time.second
                    parts = dailyParts
                    repeats = true
                } else {
                    parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: next)
                    repeats = false
                }
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: repeats)
                let request = UNNotificationRequest(identifier: base,
                                                    content: makeContent(for: reminder),
                                                    trigger: trigger)
                do {
                    try await center.add(request)
                } catch {
                    lastOperationMessage = "注册提醒失败：\(error.localizedDescription)"
                }
            }
        }
    }

    /// 构造通知内容（分类写入 categoryIdentifier 与 userInfo，便于后续扩展）。
    private func makeContent(for reminder: NotificationHubReminder) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.categoryIdentifier = notificationPrefix + String(reminder.category.rawValue)
        content.userInfo = ["NotificationHub.reminderID": reminder.id.uuidString]
        return content
    }

    /// 在后台安全地重建系统通知（弱引用 self，避免循环持有）。
    private func scheduleInBackground() {
        Task { [weak self] in
            guard let self = self else { return }
            await self.rebuildScheduledNotifications()
        }
    }

    // MARK: 增删改

    /// 新增提醒；返回错误（标题为空或规则无效）时为 nil 表示成功。
    @discardableResult
    func addReminder(title: String,
                     body: String,
                     fireDate: Date,
                     repeatRule: NotificationHubRepeatRule,
                     category: NotificationHubCategory) -> NotificationHubError? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty {
            lastOperationMessage = NotificationHubError.emptyTitle.localizedDescription
            return NotificationHubError.emptyTitle
        }
        if repeatRule.kind == .weekly && repeatRule.weekdays.isEmpty {
            lastOperationMessage = NotificationHubError.invalidSchedule.localizedDescription
            return NotificationHubError.invalidSchedule
        }

        let reminder = NotificationHubReminder(title: cleanTitle,
                                              body: body.trimmingCharacters(in: .whitespacesAndNewlines),
                                              fireDate: fireDate,
                                              repeatRule: repeatRule,
                                              category: category,
                                              isEnabled: true,
                                              createdAt: Date())
        store.reminders.append(reminder)
        save()
        lastOperationMessage = "提醒「\(cleanTitle)」已创建。"
        scheduleInBackground()
        return nil
    }

    /// 编辑已有提醒。
    @discardableResult
    func updateReminder(id: UUID,
                        title: String,
                        body: String,
                        fireDate: Date,
                        repeatRule: NotificationHubRepeatRule,
                        category: NotificationHubCategory) -> NotificationHubError? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanTitle.isEmpty {
            lastOperationMessage = NotificationHubError.emptyTitle.localizedDescription
            return NotificationHubError.emptyTitle
        }
        if repeatRule.kind == .weekly && repeatRule.weekdays.isEmpty {
            lastOperationMessage = NotificationHubError.invalidSchedule.localizedDescription
            return NotificationHubError.invalidSchedule
        }
        guard let index = store.reminders.firstIndex(where: { $0.id == id }) else {
            lastOperationMessage = "未找到要编辑的提醒。"
            return NotificationHubError.invalidSchedule
        }

        store.reminders[index].title = cleanTitle
        store.reminders[index].body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        store.reminders[index].fireDate = fireDate
        store.reminders[index].repeatRule = repeatRule
        store.reminders[index].category = category
        save()
        lastOperationMessage = "提醒「\(cleanTitle)」已更新。"
        scheduleInBackground()
        return nil
    }

    /// 删除提醒，并同步移除系统中属于它的待触发请求。
    func deleteReminder(id: UUID) {
        guard let reminder = store.reminders.first(where: { $0.id == id }) else { return }
        store.reminders.removeAll { $0.id == id }
        save()
        let identifiers = requestIdentifiers(for: reminder)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        lastOperationMessage = "提醒「\(reminder.title)」已删除。"
    }

    /// 启用 / 停用提醒。
    func toggleReminder(id: UUID) {
        guard let index = store.reminders.firstIndex(where: { $0.id == id }) else { return }
        store.reminders[index].isEnabled.toggle()
        save()
        lastOperationMessage = store.reminders[index].isEnabled ? "提醒已启用。" : "提醒已停用。"
        scheduleInBackground()
    }

    // MARK: 格式化

    /// 计算某条提醒的下次触发时间。
    func nextFireDate(for reminder: NotificationHubReminder) -> Date? {
        return NotificationHubSchedule.nextFireDate(for: reminder)
    }

    /// 下次触发时间的中文文案（zh_CN）。
    func formattedFireDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }

    /// 列表行显示的时间文案；无下次触发时给出说明。
    func nextFireText(for reminder: NotificationHubReminder) -> String {
        if !reminder.isEnabled {
            return "已停用"
        }
        guard let date = NotificationHubSchedule.nextFireDate(for: reminder) else {
            return "已过期或规则未设置"
        }
        return formattedFireDate(date)
    }
}
