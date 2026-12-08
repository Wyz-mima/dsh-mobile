//
//  NativeToolsService.swift
//  DSHMobile —— AI 可调用的原生工具集（服务层）
//
//  自包含：仅用 Foundation / UIKit / EventKit / Contacts /
//  UserNotifications / AVFoundation / Network，无第三方依赖。
//  目标环境：Swift 5.9 / iOS 17+（Xcode 16.4 + iPhoneOS18.5 SDK 可编译）。
//
//  设计：
//  1. NativeToolDescribing 规定「名称 + 参数 schema + 执行闭包」，NativeTool 为具体实现；
//     NativeToolCatalog 统一构造全部工具，服务按名字派发，模拟 function calling 本地执行层。
//  2. 服务整体 @MainActor，ChatViewModel（同 @MainActor）可直接 await 调用。
//  3. 所有系统权限回调只 resume continuation，回调内不直接写 UI 状态；
//     跨线程统一走 dshOnMain（DispatchQueue.main.async）。
//  4. 返回值是 [String: Any]，可直接 JSONSerialization 后塞进 role=tool 消息。
//

import Foundation
import UIKit
import EventKit
import Contacts
import UserNotifications
import AVFoundation
import Network

// MARK: - 跨线程回主线程（权限回调可能发生在任意线程）

private func dshOnMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread {
        work()
    } else {
        DispatchQueue.main.async(execute: work)
    }
}

// MARK: - 统一结果

struct NativeToolResult {
    let ok: Bool
    let value: Any?
    let error: String?
    let needsSettings: Bool

    static func success(_ value: Any, needsSettings: Bool = false) -> NativeToolResult {
        NativeToolResult(ok: true, value: value, error: nil, needsSettings: needsSettings)
    }

    static func failure(_ message: String, needsSettings: Bool = false) -> NativeToolResult {
        NativeToolResult(ok: false, value: nil, error: message, needsSettings: needsSettings)
    }

    /// 回传给大模型的 payload，结构与插件工具保持一致。
    var payload: [String: Any] {
        if ok {
            return ["ok": true, "result": value ?? NSNull()]
        }
        var dict: [String: Any] = ["ok": false, "error": error ?? "未知错误"]
        if needsSettings { dict["needSettings"] = true }
        return dict
    }

    var logMessage: String {
        ok ? "成功" : (error ?? "失败")
    }
}

// MARK: - 权限种类与状态

enum NativeToolPermission: String, CaseIterable {
    case none
    case calendar
    case reminders
    case notifications
    case contacts

    var displayName: String {
        switch self {
        case .none:          return "无需系统权限"
        case .calendar:      return "日历"
        case .reminders:     return "提醒事项"
        case .notifications: return "本地通知"
        case .contacts:      return "通讯录"
        }
    }
}

enum NativeToolPermissionState: String {
    case notNeeded
    case granted
    case limited       // 日历/提醒的「仅写入」权限
    case notDetermined
    case denied
    case restricted

    var label: String {
        switch self {
        case .notNeeded:     return "无需权限"
        case .granted:       return "已授权"
        case .limited:       return "仅写入"
        case .notDetermined: return "未决定"
        case .denied:        return "已拒绝"
        case .restricted:    return "受限制"
        }
    }

    var needsGuidance: Bool {
        switch self {
        case .granted, .notNeeded: return false
        default: return true
        }
    }

    /// 展示给用户看的引导文案；具体路径随 iOS 版本略有差异。
    var guidance: String {
        switch self {
        case .notNeeded:
            return "此工具不需要系统权限，可直接使用。"
        case .granted:
            return "权限正常，AI 调用时不会再次弹窗。"
        case .limited:
            return "当前只有「仅写入」权限。请到 设置 > 隐私与安全性 > 日历/提醒事项 中改为「完全访问」。"
        case .notDetermined:
            return "尚未请求权限，首次调用时系统会弹窗；也可点右侧按钮提前请求。"
        case .denied:
            return "权限被拒绝。请到 设置 > DSH Mobile 中打开对应开关后重试。"
        case .restricted:
            return "受设备管理策略限制，无法授权。"
        }
    }
}

// MARK: - 工具描述协议（名称 / 参数 schema / 执行闭包）

protocol NativeToolDescribing {
    var name: String { get }
    var summary: String { get }
    var permission: NativeToolPermission { get }
    var schema: [String: Any] { get }
    var requiredParameters: [String] { get }
    var invoke: ([String: Any]) async -> NativeToolResult { get }
}

struct NativeTool: NativeToolDescribing, Identifiable {
    let name: String
    let summary: String
    let permission: NativeToolPermission
    let schema: [String: Any]
    let requiredParameters: [String]
    let invoke: ([String: Any]) async -> NativeToolResult

    var id: String { name }
}

// MARK: - JSON Schema 小工具（拆小函数，避免复杂字面量拖慢类型检查）

private enum NativeSchema {
    static func string(_ desc: String, values: [String]? = nil) -> [String: Any] {
        var dict: [String: Any] = ["type": "string", "description": desc]
        if let values { dict["enum"] = values }
        return dict
    }

    static func integer(_ desc: String) -> [String: Any] {
        ["type": "integer", "description": desc]
    }

    static func number(_ desc: String) -> [String: Any] {
        ["type": "number", "description": desc]
    }

    static func boolean(_ desc: String) -> [String: Any] {
        ["type": "boolean", "description": desc]
    }

    static func object(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
        ["type": "object", "properties": properties, "required": required]
    }
}

// MARK: - 工具名常量

enum NativeToolName {
    static let calendar     = "native_calendar"
    static let reminder     = "native_reminder"
    static let clipboard    = "native_clipboard"
    static let notification = "native_notification"
    static let contacts     = "native_contacts"
    static let openLink     = "native_open"
    static let deviceInfo   = "native_device_info"
    static let speak        = "native_speak"

    static let all: Set<String> = [
        calendar, reminder, clipboard, notification,
        contacts, openLink, deviceInfo, speak
    ]
}

// MARK: - 调用记录

struct NativeToolCallRecord: Identifiable {
    let id = UUID()
    let name: String
    let ok: Bool
    let message: String
    let date = Date()
}

// MARK: - 工具目录
// 闭包在使用时才查找单例（不在 build 阶段求值），避免单例 init 期间重入。

private enum NativeToolCatalog {
    static func build() -> [NativeTool] {
        var list: [NativeTool] = []

        list.append(NativeTool(
            name: NativeToolName.calendar,
            summary: "操作 iOS 日历：create 创建日程（title/start/end 必填，ISO8601），query 查询日程（start/end 或 days）。需要日历权限。",
            permission: .calendar,
            schema: NativeSchema.object([
                "action": NativeSchema.string("create 或 query，默认 query", values: ["create", "query"]),
                "title": NativeSchema.string("事件标题，create 必填"),
                "start": NativeSchema.string("开始时间 ISO8601，如 2026-12-08T09:00:00+08:00"),
                "end": NativeSchema.string("结束时间 ISO8601，create 必填"),
                "days": NativeSchema.integer("query 时从现在起查询的天数，默认 7"),
                "location": NativeSchema.string("地点"),
                "notes": NativeSchema.string("备注"),
                "limit": NativeSchema.integer("query 返回上限，默认 20，最大 100")
            ]),
            requiredParameters: []
        ) { args in
            await NativeToolsService.shared.createCalendarEvent(args)
        })

        list.append(NativeTool(
            name: NativeToolName.reminder,
            summary: "添加提醒事项：title 必填，due 为 ISO8601 截止时间，notes / priority(1-9) 可选。需要提醒事项权限。",
            permission: .reminders,
            schema: NativeSchema.object([
                "title": NativeSchema.string("提醒内容，必填"),
                "due": NativeSchema.string("截止时间 ISO8601，可选"),
                "notes": NativeSchema.string("备注"),
                "priority": NativeSchema.integer("优先级 1-9，可选")
            ]),
            requiredParameters: ["title"]
        ) { args in
            await NativeToolsService.shared.addReminder(args)
        })

        list.append(NativeTool(
            name: NativeToolName.clipboard,
            summary: "读写系统剪贴板：action=read 读取文本，action=write 写入 text。跨 App 读取时由系统自行确认。",
            permission: .none,
            schema: NativeSchema.object([
                "action": NativeSchema.string("read 或 write，默认 read", values: ["read", "write"]),
                "text": NativeSchema.string("write 时写入的文本")
            ]),
            requiredParameters: []
        ) { args in
            await NativeToolsService.shared.clipboard(args)
        })

        list.append(NativeTool(
            name: NativeToolName.notification,
            summary: "调度本地通知：schedule 需要 body 与 delay(秒)/at(ISO8601)；cancel 需要 id。需要通知权限。",
            permission: .notifications,
            schema: NativeSchema.object([
                "action": NativeSchema.string("schedule 或 cancel，默认 schedule", values: ["schedule", "cancel"]),
                "title": NativeSchema.string("通知标题"),
                "body": NativeSchema.string("通知正文，schedule 必填"),
                "delay": NativeSchema.integer("多少秒后触发，默认 5"),
                "at": NativeSchema.string("ISO8601 绝对时间，优先于 delay"),
                "id": NativeSchema.string("通知标识符，取消时用")
            ]),
            requiredParameters: []
        ) { args in
            await NativeToolsService.shared.notification(args)
        })

        list.append(NativeTool(
            name: NativeToolName.contacts,
            summary: "按姓名查找通讯录联系人，返回姓名/电话/邮箱。query 为空时返回前若干条，limit 默认 10。需要通讯录权限。",
            permission: .contacts,
            schema: NativeSchema.object([
                "query": NativeSchema.string("姓名关键字，留空返回全部"),
                "limit": NativeSchema.integer("返回上限，默认 10，最大 50")
            ]),
            requiredParameters: []
        ) { args in
            await NativeToolsService.shared.contacts(args)
        })

        list.append(NativeTool(
            name: NativeToolName.openLink,
            summary: "打开 URL、拨打电话、写邮件或运行快捷指令：四选一传 url / phone / email / shortcut；邮件可带 subject / body。",
            permission: .none,
            schema: NativeSchema.object([
                "url": NativeSchema.string("完整 URL，如 https://example.com"),
                "phone": NativeSchema.string("电话号码，走 tel:"),
                "email": NativeSchema.string("收件邮箱，走 mailto:"),
                "subject": NativeSchema.string("邮件主题"),
                "body": NativeSchema.string("邮件正文"),
                "shortcut": NativeSchema.string("快捷指令名称")
            ]),
            requiredParameters: []
        ) { args in
            await NativeToolsService.shared.openLink(args)
        })

        list.append(NativeTool(
            name: NativeToolName.deviceInfo,
            summary: "读取设备与系统信息：机型、系统版本、设备名、电量、充电状态、网络类型、App 版本、语言与时区。无参数。",
            permission: .none,
            schema: NativeSchema.object([:]),
            requiredParameters: []
        ) { args in
            await NativeToolsService.shared.deviceInfo(args)
        })

        list.append(NativeTool(
            name: NativeToolName.speak,
            summary: "系统中文语音朗读。text 为朗读内容，rate 语速 0~1（默认 0.5），stop=true 停止当前朗读。",
            permission: .none,
            schema: NativeSchema.object([
                "text": NativeSchema.string("要朗读的文本"),
                "rate": NativeSchema.number("语速 0~1，默认 0.5"),
                "stop": NativeSchema.boolean("true 时停止朗读")
            ]),
            requiredParameters: []
        ) { args in
            await NativeToolsService.shared.speak(args)
        })

        return list
    }
}

// MARK: - 服务主体

@MainActor
final class NativeToolsService: ObservableObject {
    static let shared = NativeToolsService()

    /// 供 UI 枚举；不可变，避免反复重建。
    let tools: [NativeTool]

    @Published private(set) var permissionStates: [String: NativeToolPermissionState] = [:]
    @Published private(set) var enabledIDs: Set<String>
    @Published private(set) var recentCalls: [NativeToolCallRecord] = []

    private let enabledKey = "dsh.native_tools.enabled"
    private let synthesizer = AVSpeechSynthesizer()

    private init() {
        if let saved = UserDefaults.standard.array(forKey: "dsh.native_tools.enabled") as? [String] {
            enabledIDs = Set(saved)
        } else {
            enabledIDs = NativeToolName.all
        }
        tools = NativeToolCatalog.build()
    }

    // MARK: 给 ChatViewModel 的接口

    func isNativeTool(_ name: String) -> Bool {
        tools.contains { $0.name == name }
    }

    /// 生成与 PluginStore.toolDefinitions() 相同格式的 function calling 定义，
    /// 只暴露用户在工具箱里开启的工具。
    func toolDefinitions() -> [[String: Any]] {
        var result: [[String: Any]] = []
        for tool in tools where enabledIDs.contains(tool.name) {
            let function: [String: Any] = [
                "name": tool.name,
                "description": tool.summary,
                "parameters": NativeSchema.object(tool.schema, required: tool.requiredParameters)
            ]
            result.append(["type": "function", "function": function])
        }
        return result
    }

    func toolsJSON() -> String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: toolDefinitions(), options: [.prettyPrinted, .sortedKeys]
        ) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    /// 统一派发入口：命名、开关检查、日志记录都在这里。
    func execute(name: String, args: [String: Any]) async -> [String: Any] {
        let result: NativeToolResult
        if let tool = tools.first(where: { $0.name == name }) {
            if enabledIDs.contains(name) {
                result = await tool.invoke(args)
            } else {
                result = .failure("工具「\(name)」已在原生工具箱中关闭，请先启用。")
            }
        } else {
            result = .failure("未知原生工具：\(name)")
        }

        let record = NativeToolCallRecord(name: name, ok: result.ok, message: result.logMessage)
        recentCalls.insert(record, at: 0)
        if recentCalls.count > 20 { recentCalls.removeLast() }
        return result.payload
    }

    // MARK: 开关与权限状态

    func isEnabled(_ name: String) -> Bool { enabledIDs.contains(name) }

    func setEnabled(_ enabled: Bool, for name: String) {
        if enabled {
            enabledIDs.insert(name)
        } else {
            enabledIDs.remove(name)
        }
        UserDefaults.standard.set(Array(enabledIDs), forKey: enabledKey)
    }

    func permissionState(for kind: NativeToolPermission) -> NativeToolPermissionState {
        if kind == .none { return .notNeeded }
        return permissionStates[kind.rawValue] ?? .notDetermined
    }

    func refreshPermissionStates() async {
        var states: [String: NativeToolPermissionState] = [:]
        for kind in NativeToolPermission.allCases where kind != .none {
            states[kind.rawValue] = await Self.checkState(kind)
        }
        // 本方法在 @MainActor 上，直接刷新 UI 绑定；权限回调的回主线程由 dshOnMain 负责。
        permissionStates = states
    }

    /// 主动请求权限（供设置页按钮使用）；工具首次调用时也会走同一路径。
    func requestPermission(_ kind: NativeToolPermission) async {
        switch kind {
        case .calendar:
            let store = EKEventStore()
            do { _ = try await store.requestFullAccessToEvents() } catch { /* 刷新状态即可 */ }
        case .reminders:
            let store = EKEventStore()
            do { _ = try await store.requestFullAccessToReminders() } catch { /* 刷新状态即可 */ }
        case .contacts:
            let store = CNContactStore()
            if CNContactStore.authorizationStatus(for: .contacts) == .notDetermined {
                _ = try? await withCheckedThrowingContinuation { (cont: CheckedContinuation<Bool, Error>) in
                    store.requestAccess(for: .contacts) { granted, error in
                        // 回调线程不固定：只在主线程 resume，UI 更新由 @MainActor 承接。
                        dshOnMain {
                            if let error {
                                cont.resume(throwing: error)
                            } else {
                                cont.resume(returning: granted)
                            }
                        }
                    }
                }
            }
        case .notifications:
            let center = UNUserNotificationCenter.current()
            let current = await Self.notificationAuthorization()
            if current == .notDetermined {
                _ = try? await withCheckedThrowingContinuation { (cont: CheckedContinuation<Bool, Error>) in
                    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
                        dshOnMain {
                            if let error {
                                cont.resume(throwing: error)
                            } else {
                                cont.resume(returning: granted)
                            }
                        }
                    }
                }
            }
        case .none:
            break
        }
        await refreshPermissionStates()
    }

    /// 工具执行前的统一权限闸门：未授权时返回带 needSettings 的失败结果。
    private func require(_ kind: NativeToolPermission, feature: String) async -> NativeToolResult? {
        guard kind != .none else { return nil }
        let state = await Self.checkState(kind)
        switch state {
        case .granted, .notNeeded:
            return nil
        case .notDetermined:
            await requestPermission(kind)
            let after = await Self.checkState(kind)
            if after == .granted { return nil }
            return .failure("未获得\(feature)权限，请在 设置 > DSH Mobile 中开启后重试。", needsSettings: true)
        case .limited:
            return .failure("\(feature)当前为「仅写入」权限，请在系统设置中改为完全访问。", needsSettings: true)
        case .denied, .restricted:
            return .failure("\(feature)权限不可用（\(state.label)），请在系统设置中开启。", needsSettings: true)
        }
    }

    // MARK: - 权限状态读取

    private static func ekState(_ type: EKEntityType) -> NativeToolPermissionState {
        switch EKEventStore.authorizationStatus(for: type) {
        case .authorized:    return .granted
        case .writeOnly:     return .limited
        case .notDetermined: return .notDetermined
        case .denied:        return .denied
        case .restricted:    return .restricted
        @unknown default:    return .notDetermined
        }
    }

    private static func notificationAuthorization() async -> UNAuthorizationStatus {
        let center = UNUserNotificationCenter.current()
        return await withCheckedContinuation { (cont: CheckedContinuation<UNAuthorizationStatus, Never>) in
            center.getNotificationSettings { settings in
                dshOnMain {
                    cont.resume(returning: settings.authorizationStatus)
                }
            }
        }
    }

    private static func checkState(_ kind: NativeToolPermission) async -> NativeToolPermissionState {
        switch kind {
        case .none:
            return .notNeeded
        case .calendar:
            return ekState(.event)
        case .reminders:
            return ekState(.reminder)
        case .contacts:
            switch CNContactStore.authorizationStatus(for: .contacts) {
            case .authorized:    return .granted
            case .notDetermined: return .notDetermined
            case .denied:        return .denied
            case .restricted:    return .restricted
            @unknown default:    return .notDetermined
            }
        case .notifications:
            let status = await notificationAuthorization()
            switch status {
            case .authorized, .provisional, .ephemeral: return .granted
            case .notDetermined: return .notDetermined
            case .denied:        return .denied
            @unknown default:    return .notDetermined
            }
        }
    }

    // MARK: - 通用辅助

    private static func int(_ value: Any?) -> Int? {
        (value as? NSNumber)?.intValue
    }

    private static func iso(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }

        let dayOnly = ISO8601DateFormatter()
        dayOnly.formatOptions = [.withFullDate]
        return dayOnly.date(from: text)
    }

    // MARK: - 1. 日历

    func createCalendarEvent(_ args: [String: Any]) async -> NativeToolResult {
        if let denial = await require(.calendar, feature: "日历") { return denial }
        let action = args["action"] as? String ?? "query"
        let store = EKEventStore()

        if action == "create" {
            guard let title = args["title"] as? String, !title.isEmpty else {
                return .failure("缺少 title")
            }
            guard let startText = args["start"] as? String,
                  let start = Self.parseDate(startText) else {
                return .failure("start 需为 ISO8601 时间")
            }
            guard let endText = args["end"] as? String,
                  let end = Self.parseDate(endText) else {
                return .failure("end 需为 ISO8601 时间")
            }
            guard end > start else { return .failure("end 必须晚于 start") }
            guard let calendar = store.defaultCalendarForNewEvents else {
                return .failure("没有可写入的日历")
            }

            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = start
            event.endDate = end
            event.calendar = calendar
            if let location = args["location"] as? String { event.location = location }
            if let notes = args["notes"] as? String { event.notes = notes }

            do {
                try store.save(event, span: .thisEvent)
            } catch {
                return .failure(error.localizedDescription)
            }
            return .success([
                "eventId": event.eventIdentifier ?? "",
                "title": title,
                "start": Self.iso(start),
                "end": Self.iso(end)
            ])
        }

        // query
        let start = (args["start"] as? String).flatMap(Self.parseDate) ?? Date()
        let end: Date
        if let endText = args["end"] as? String, let parsed = Self.parseDate(endText) {
            end = parsed
        } else {
            let days = max(1, min(365, Self.int(args["days"]) ?? 7))
            end = Calendar.current.date(byAdding: .day, value: days, to: start)
                ?? start.addingTimeInterval(TimeInterval(days * 86_400))
        }
        let limit = max(1, min(100, Self.int(args["limit"]) ?? 20))
        let predicate = store.predicateForEvents(
            withStart: start, end: end, calendars: store.calendars(for: .event))
        let events = Array(store.events(matching: predicate).prefix(limit))

        var items: [[String: Any]] = []
        for event in events {
            items.append([
                "eventId": event.eventIdentifier ?? "",
                "title": event.title,
                "start": Self.iso(event.startDate),
                "end": Self.iso(event.endDate),
                "location": event.location ?? "",
                "calendar": event.calendar?.title ?? ""
            ])
        }
        return .success(["count": items.count, "events": items])
    }

    // MARK: - 2. 提醒事项

    func addReminder(_ args: [String: Any]) async -> NativeToolResult {
        if let denial = await require(.reminders, feature: "提醒事项") { return denial }
        guard let title = args["title"] as? String, !title.isEmpty else {
            return .failure("缺少 title")
        }
        let store = EKEventStore()
        guard let calendar = store.defaultCalendarForNewReminders() else {
            return .failure("没有可写入的提醒列表")
        }

        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = calendar
        if let notes = args["notes"] as? String { reminder.notes = notes }

        var dueText = ""
        if let dueTextArg = args["due"] as? String, let due = Self.parseDate(dueTextArg) {
            dueText = dueTextArg
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: due)
            reminder.addAlarm(EKAlarm(absoluteDate: due))
        }
        if let priority = Self.int(args["priority"]) {
            let clamped = max(0, min(9, priority))
            reminder.priority = Int32(clamped)
        }

        do {
            try store.commit()
        } catch {
            return .failure(error.localizedDescription)
        }
        return .success([
            "reminderId": reminder.calendarItemIdentifier,
            "title": title,
            "due": dueText
        ])
    }

    // MARK: - 3. 剪贴板

    func clipboard(_ args: [String: Any]) -> NativeToolResult {
        let action = args["action"] as? String ?? "read"
        if action == "write" {
            guard let text = args["text"] as? String else { return .failure("缺少 text") }
            UIPasteboard.general.string = text
            return .success(["length": text.count])
        }
        return .success(["text": UIPasteboard.general.string ?? ""])
    }

    // MARK: - 4. 本地通知

    func notification(_ args: [String: Any]) async -> NativeToolResult {
        let center = UNUserNotificationCenter.current()
        let action = args["action"] as? String ?? "schedule"

        if action == "cancel" {
            guard let id = args["id"] as? String, !id.isEmpty else { return .failure("缺少 id") }
            center.removePendingNotificationRequests(withIdentifiers: [id])
            return .success(["cancelled": id])
        }

        if let denial = await require(.notifications, feature: "通知") { return denial }
        guard let body = args["body"] as? String, !body.isEmpty else { return .failure("缺少 body") }

        let content = UNMutableNotificationContent()
        content.title = args["title"] as? String ?? "DSH 提醒"
        content.body = body
        content.sound = .default

        let trigger: UNNotificationTrigger
        if let atText = args["at"] as? String, let at = Self.parseDate(atText) {
            let parts = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second], from: at)
            trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        } else {
            let delay = max(1, (args["delay"] as? NSNumber)?.doubleValue ?? 5)
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        }

        let id = args["id"] as? String ?? "dsh-\(UUID().uuidString)"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                center.add(request) { error in
                    dshOnMain {
                        if let error {
                            cont.resume(throwing: error)
                        } else {
                            cont.resume(returning: ())
                        }
                    }
                }
            }
        } catch {
            return .failure(error.localizedDescription)
        }
        return .success(["id": id, "body": body])
    }

    // MARK: - 5. 通讯录

    func contacts(_ args: [String: Any]) async -> NativeToolResult {
        if let denial = await require(.contacts, feature: "通讯录") { return denial }
        let store = CNContactStore()
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor, CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor, CNContactEmailAddressesKey as CNKeyDescriptor
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        let query = args["query"] as? String ?? ""
        if !query.isEmpty {
            request.predicate = CNContact.predicateForContacts(matchingName: query)
        }
        let limit = max(1, min(50, Self.int(args["limit"]) ?? 10))

        var items: [[String: Any]] = []
        do {
            try store.enumerateContacts(with: request) { contact, _ in
                guard items.count < limit else { return }
                let name = [contact.familyName, contact.givenName]
                    .filter { !$0.isEmpty }.joined()
                items.append([
                    "id": contact.identifier,
                    "name": name.isEmpty ? "(无姓名)" : name,
                    "phones": contact.phoneNumbers.map { $0.value.stringValue },
                    "emails": contact.emailAddresses.map { String($0.value) }
                ])
            }
        } catch {
            return .failure(error.localizedDescription)
        }
        return .success(["count": items.count, "contacts": items])
    }

    // MARK: - 6. 打开 URL / 电话 / 邮件 / 快捷指令

    func openLink(_ args: [String: Any]) async -> NativeToolResult {
        var raw = ""
        if let url = args["url"] as? String, !url.isEmpty {
            raw = url
        } else if let shortcut = args["shortcut"] as? String, !shortcut.isEmpty {
            let encoded = shortcut.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? shortcut
            raw = "shortcuts://run-shortcut?name=\(encoded)"
        } else if let phone = args["phone"] as? String, !phone.isEmpty {
            let cleaned = phone.filter { $0.isNumber || "+,;*#() -".contains($0) }
            guard !cleaned.isEmpty else { return .failure("电话格式不合法") }
            raw = "tel:\(cleaned)"
        } else if let email = args["email"] as? String, !email.isEmpty {
            var components = URLComponents()
            components.scheme = "mailto"
            components.path = email
            var query: [URLQueryItem] = []
            if let subject = args["subject"] as? String, !subject.isEmpty {
                query.append(URLQueryItem(name: "subject", value: subject))
            }
            if let body = args["body"] as? String, !body.isEmpty {
                query.append(URLQueryItem(name: "body", value: body))
            }
            components.queryItems = query
            raw = components.string ?? "mailto:\(email)"
        }

        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "tel", "mailto", "sms", "shortcuts"].contains(scheme) else {
            return .failure("缺少合法的 url / phone / email / shortcut")
        }

        // 不使用 canOpenURL，避免 LSApplicationQueriesSchemes 白名单要求。
        let opened = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            UIApplication.shared.open(url, options: [:]) { success in
                dshOnMain { cont.resume(returning: success) }
            }
        }
        return .success(["opened": opened, "url": raw])
    }

    // MARK: - 7. 设备信息

    func deviceInfo(_ args: [String: Any]) async -> NativeToolResult {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true

        let batteryState: String
        switch device.batteryState {
        case .charging:  batteryState = "充电中"
        case .full:      batteryState = "已充满"
        case .unplugged: batteryState = "未充电"
        case .unknown:   batteryState = "未知"
        @unknown default: batteryState = "未知"
        }
        let percent = device.batteryLevel >= 0 ? Int(device.batteryLevel * 100) : -1
        let network = await Self.networkType()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

        return .success([
            "model": device.model,
            "deviceName": device.name,
            "system": "\(device.systemName) \(device.systemVersion)",
            "batteryPercent": percent,
            "batteryState": batteryState,
            "network": network,
            "appVersion": version,
            "locale": Locale.current.identifier,
            "timeZone": TimeZone.current.identifier,
            "physicalMemoryMB": Int(ProcessInfo.processInfo.physicalMemory / 1_048_576)
        ])
    }

    /// 一次性网络探测：锁保护 continuation，只 resume 一次。
    private final class NetProbe: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<String, Never>?
        private var monitor: NWPathMonitor?

        init(_ continuation: CheckedContinuation<String, Never>) {
            self.continuation = continuation
        }

        func attach(_ monitor: NWPathMonitor) {
            lock.lock()
            self.monitor = monitor
            lock.unlock()
        }

        func finish(_ value: String) {
            lock.lock()
            let cont = continuation
            let active = monitor
            continuation = nil
            monitor = nil
            lock.unlock()
            active?.cancel()
            cont?.resume(returning: value)
        }
    }

    private static func networkType() async -> String {
        await withCheckedContinuation { (cont: CheckedContinuation<String, Never>) in
            let probe = NetProbe(cont)
            let monitor = NWPathMonitor()
            probe.attach(monitor)
            monitor.pathUpdateHandler = { path in
                guard path.status == .satisfied else {
                    probe.finish("无网络")
                    return
                }
                if path.usesInterfaceType(.wifi) {
                    probe.finish("Wi-Fi")
                } else if path.usesInterfaceType(.cellular) {
                    probe.finish("蜂窝数据")
                } else if path.usesInterfaceType(.wiredEthernet) {
                    probe.finish("有线")
                } else {
                    probe.finish("其他")
                }
            }
            monitor.start(queue: DispatchQueue(label: "dsh.native.net"))
        }
    }

    // MARK: - 8. 语音播报

    func speak(_ args: [String: Any]) -> NativeToolResult {
        if (args["stop"] as? Bool) == true {
            synthesizer.stopSpeaking(at: .immediate)
            return .success(["stopped": true])
        }
        guard let text = args["text"] as? String, !text.isEmpty else {
            return .failure("缺少 text")
        }
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            ?? AVSpeechSynthesisVoice(language: "zh-Hans")
        utterance.rate = max(0, min(1, (args["rate"] as? NSNumber)?.floatValue ?? 0.5))
        synthesizer.speak(utterance)
        return .success(["speaking": true, "characters": text.count])
    }
}
