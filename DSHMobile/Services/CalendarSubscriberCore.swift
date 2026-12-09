import Foundation

// MARK: - 数据模型

/// ics 订阅源：只保存名称与 URL 字符串，全部离线模拟，绝不发起真实网络请求。
struct CalendarSubscriptionSource: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String = ""
    var urlString: String = ""
    var isEnabled: Bool = true

    init(id: UUID = UUID(),
         name: String = "",
         urlString: String = "",
         isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.isEnabled = isEnabled
    }

    /// 展示用名称，空名称时给出占位文案。
    var displayName: String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "未命名订阅源" : clean
    }
}

/// 从 ics 文本解析出来的单个事件（与"系统日程读取/时间块规划/纪念日倒计时"完全不同的角度）。
struct CalendarParsedEvent: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    /// ics 中的 UID，用于导入去重。
    var uid: String = ""
    var summary: String = ""
    /// 对应 ics 的 DESCRIPTION，避免与 CustomStringConvertible 的 description 混淆。
    var eventDescription: String = ""
    var start: Date = Date()
    var end: Date = Date()
    /// 关联的订阅源；nil 表示手动本地导入。
    var sourceID: UUID? = nil
    var sourceName: String = ""

    init(id: UUID = UUID(),
         uid: String = "",
         summary: String = "",
         eventDescription: String = "",
         start: Date = Date(),
         end: Date = Date(),
         sourceID: UUID? = nil,
         sourceName: String = "") {
        self.id = id
        self.uid = uid
        self.summary = summary
        self.eventDescription = eventDescription
        self.start = start
        self.end = end
        self.sourceID = sourceID
        self.sourceName = sourceName
    }

    /// 事件时长（分钟），至少为 0。
    var durationMinutes: Int {
        return max(0, Int(end.timeIntervalSince(start) / 60.0))
    }

    /// 中文时间范围文案，例如 "03-02 09:00 – 03-02 10:30"。
    var timeRangeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: start) + " – " + formatter.string(from: end)
    }

    /// 半开区间重叠判断：[start, end) 与 [other.start, other.end) 是否相交。
    func overlaps(with other: CalendarParsedEvent) -> Bool {
        return self.start < other.end && other.start < self.end
    }
}

/// 写入 UserDefaults 的完整数据。
struct CalendarSubscriberStore: Codable {
    var sources: [CalendarSubscriptionSource] = []
    var events: [CalendarParsedEvent] = []
}

// MARK: - 轻量 iCalendar 工具

/// 仅依赖 Foundation 的轻量 ics 解析 / 序列化工具，支持 VEVENT 的常用字段。
enum CalendarICSUtility {
    /// 解析过程中的临时草稿。
    private struct Draft {
        var uid: String = ""
        var summary: String = ""
        var description: String = ""
        var start: Date? = nil
        var end: Date? = nil
    }

    // MARK: 解析

    /// 把 ics 文本解析为事件列表；无法识别的内容会被安全忽略。
    /// - Parameter text: VCALENDAR 文本（支持 CRLF / LF、折行、属性参数）。
    /// - Returns: 解析出的事件数组，可能为空。
    static func parse(_ text: String) -> [CalendarParsedEvent] {
        // 1. 还原 RFC 5545 折行：以空格或制表符开头的行是上一行的延续。
        let rawLines = text.components(separatedBy: .newlines)
        var unfolded: [String] = []
        for raw in rawLines {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), let last = unfolded.last {
                let piece = line.dropFirst()
                unfolded[unfolded.count - 1] = last + String(piece)
            } else {
                unfolded.append(line)
            }
        }

        // 2. 逐行读取 VEVENT 属性。
        var result: [CalendarParsedEvent] = []
        var draft: Draft? = nil
        for line in unfolded {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let head = String(line[..<colon])
            let value = String(line[line.index(after: colon)...])
            let name = (head.components(separatedBy: ";").first ?? "").uppercased()
            let zoneID = parameter("TZID", in: head)

            switch name {
            case "BEGIN":
                if value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "VEVENT" {
                    draft = Draft()
                }
            case "END":
                if value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "VEVENT",
                   let finished = draft {
                    result.append(makeEvent(from: finished))
                    draft = nil
                }
            case "UID":
                draft?.uid = value.trimmingCharacters(in: .whitespacesAndNewlines)
            case "DTSTART":
                draft?.start = date(from: value, tzID: zoneID)
            case "DTEND":
                draft?.end = date(from: value, tzID: zoneID)
            case "SUMMARY":
                draft?.summary = unescape(value)
            case "DESCRIPTION":
                draft?.description = unescape(value)
            default:
                break
            }
        }
        // 兼容缺少 END:VEVENT 的文本。
        if let finished = draft {
            result.append(makeEvent(from: finished))
        }
        return result
    }

    /// 把草稿整理成合法事件：缺省时间用当前时间与一小时时长兜底。
    private static func makeEvent(from draft: Draft) -> CalendarParsedEvent {
        let start = draft.start ?? Date()
        var end = draft.end ?? start.addingTimeInterval(3600)
        if end <= start {
            end = start.addingTimeInterval(3600)
        }
        let title = draft.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        return CalendarParsedEvent(uid: draft.uid,
                                   summary: title.isEmpty ? "（无标题事件）" : title,
                                   eventDescription: draft.description,
                                   start: start,
                                   end: end)
    }

    /// 解析 ics 日期：UTC(Z)、带 TZID 的浮点时间、以及 yyyyMMdd 全日时间。
    private static func date(from raw: String, tzID: String?) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)

        if value.uppercased().hasSuffix("Z") {
            formatter.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone.current
            formatter.dateFormat = "yyyyMMdd'T'HHmmss"
            return formatter.date(from: String(value.dropLast()))
        }
        if value.count == 8 {
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = "yyyyMMdd"
            return formatter.date(from: value)
        }
        if let tzID = tzID, let zone = TimeZone(identifier: tzID) {
            formatter.timeZone = zone
        } else {
            formatter.timeZone = TimeZone.current
        }
        formatter.dateFormat = "yyyyMMdd'T'HHmmss"
        return formatter.date(from: value)
    }

    /// 从属性头（如 "DTSTART;TZID=Asia/Shanghai"）中提取指定参数值。
    private static func parameter(_ key: String, in head: String) -> String? {
        let segments = head.components(separatedBy: ";")
        for segment in segments.dropFirst() {
            let pair = segment.components(separatedBy: "=")
            if pair.count == 2 && pair[0].uppercased() == key.uppercased() {
                return pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        return nil
    }

    /// 还原 ics 文本转义：\\ \; \, \n \N。
    private static func unescape(_ value: String) -> String {
        var result = ""
        var pendingBackslash = false
        for ch in value {
            if pendingBackslash {
                switch ch {
                case "n", "N":
                    result.append("\n")
                case ",", ";", "\\":
                    result.append(ch)
                default:
                    result.append("\\")
                    result.append(ch)
                }
                pendingBackslash = false
            } else if ch == "\\" {
                pendingBackslash = true
            } else {
                result.append(ch)
            }
        }
        if pendingBackslash {
            result.append("\\")
        }
        return result
    }

    // MARK: 导出

    /// 把事件序列化为标准 .ics 文本，日期统一为 yyyyMMdd'T'HHmmss'Z'（UTC）。
    static func serialize(_ events: [CalendarParsedEvent]) -> String {
        var lines: [String] = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//DSHMobile//CalendarSubscriber//ZH",
            "CALSCALE:GREGORIAN",
            "METHOD:PUBLISH"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone.current
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = formatter.string(from: Date())

        for event in events {
            lines.append("BEGIN:VEVENT")
            lines.append("UID:" + (event.uid.isEmpty ? UUID().uuidString : event.uid))
            lines.append("DTSTAMP:" + stamp)
            lines.append("DTSTART:" + formatter.string(from: event.start))
            lines.append("DTEND:" + formatter.string(from: event.end))
            lines.append("SUMMARY:" + escape(event.summary))
            lines.append("DESCRIPTION:" + escape(event.eventDescription))
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// ics 文本转义：先处理反斜杠，再处理换行、逗号与分号。
    private static func escape(_ value: String) -> String {
        var result = value.replacingOccurrences(of: "\\", with: "\\\\")
        result = result.replacingOccurrences(of: "\n", with: "\\n")
        result = result.replacingOccurrences(of: "\r", with: "")
        result = result.replacingOccurrences(of: ",", with: "\\,")
        result = result.replacingOccurrences(of: ";", with: "\\;")
        return result
    }

    /// 内置离线示例：两个重叠事件 + 一个独立事件，便于演示冲突检测。
    static func sampleText() -> String {
        return [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//DSHMobile//CalendarSubscriber//ZH",
            "CALSCALE:GREGORIAN",
            "BEGIN:VEVENT",
            "UID:demo-1001@dshmobile.local",
            "DTSTART:20260302T090000Z",
            "DTEND:20260302T103000Z",
            "SUMMARY:产品评审会议",
            "DESCRIPTION:评审新版日历订阅模块\\, 讨论导出格式",
            "END:VEVENT",
            "BEGIN:VEVENT",
            "UID:demo-1002@dshmobile.local",
            "DTSTART:20260302T100000Z",
            "DTEND:20260302T110000Z",
            "SUMMARY:设计同步",
            "DESCRIPTION:与设计团队对齐交互细节",
            "END:VEVENT",
            "BEGIN:VEVENT",
            "UID:demo-1003@dshmobile.local",
            "DTSTART:20260303T140000Z",
            "DTEND:20260303T150000Z",
            "SUMMARY:周计划梳理",
            "DESCRIPTION:整理本周订阅源清单",
            "END:VEVENT",
            "END:VCALENDAR"
        ].joined(separator: "\r\n")
    }
}

// MARK: - 状态管理

/// 日历订阅管理核心：订阅源增删启用、ics 解析导入、ics 导出、冲突检测与本地持久化。
class CalendarSubscriberCore: ObservableObject {
    /// 已持久化的订阅源与解析事件（只读对外）。
    @Published private(set) var store: CalendarSubscriberStore = CalendarSubscriberStore()
    /// 面向界面的提示文案。
    @Published var statusMessage: String = "全部数据仅保存在本机，演示用，不会联网。"
    /// 新导入事件所关联的订阅源；nil 表示本地导入。
    @Published var selectedSourceID: UUID? = nil

    private let storageKey = "CalendarSubscriber.Store.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(CalendarSubscriberStore.self, from: data) {
            self.store = decoded
        }
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 订阅源管理

    var sources: [CalendarSubscriptionSource] {
        return store.sources
    }

    /// 添加订阅源；名称或 URL 为空、以及完全重复时拒绝。
    @discardableResult
    func addSource(name: String, urlString: String) -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanURL.isEmpty else {
            statusMessage = "名称和 URL 都不能为空。"
            return false
        }
        if store.sources.contains(where: { $0.name == cleanName && $0.urlString == cleanURL }) {
            statusMessage = "该订阅源已存在。"
            return false
        }
        let source = CalendarSubscriptionSource(name: cleanName, urlString: cleanURL, isEnabled: true)
        store.sources.append(source)
        save()
        statusMessage = "已添加订阅源「\(cleanName)」。"
        return true
    }

    /// 删除订阅源，并级联删除其导入的事件。
    func deleteSource(id: UUID) {
        guard let source = store.sources.first(where: { $0.id == id }) else { return }
        let title = source.displayName
        store.sources.removeAll { $0.id == id }
        store.events.removeAll { $0.sourceID == id }
        if selectedSourceID == id {
            selectedSourceID = nil
        }
        save()
        statusMessage = "已删除订阅源「\(title)」及其事件。"
    }

    /// 启用 / 停用订阅源。停用的订阅源其事件不会出现在事件列表中。
    func toggleSource(id: UUID) {
        guard let index = store.sources.firstIndex(where: { $0.id == id }) else { return }
        store.sources[index].isEnabled.toggle()
        let isOn = store.sources[index].isEnabled
        let title = store.sources[index].displayName
        save()
        statusMessage = "订阅源「\(title)」已" + (isOn ? "启用" : "停用") + "。"
    }

    /// 离线模拟刷新：仅更新提示文案，不发起任何网络请求。
    func simulateRefresh() {
        statusMessage = "已完成离线模拟刷新，未发起网络请求。"
    }

    // MARK: ics 导入导出

    /// 返回内置示例 ics 文本。
    func sampleICS() -> String {
        return CalendarICSUtility.sampleText()
    }

    /// 解析 ics 文本并按 UID 去重导入；成功时返回新增事件数量。
    @discardableResult
    func importICS(_ text: String) -> Int {
        let parsed = CalendarICSUtility.parse(text)
        guard !parsed.isEmpty else {
            statusMessage = "未解析到 VEVENT 事件，请检查 ics 文本。"
            return 0
        }

        let source = store.sources.first { $0.id == selectedSourceID }
        var incoming = parsed
        for index in incoming.indices {
            incoming[index].sourceID = source?.id
            incoming[index].sourceName = source?.displayName ?? "本地导入"
            if incoming[index].uid.isEmpty {
                incoming[index].uid = "local-" + UUID().uuidString
            }
        }

        var merged = store.events
        var seenUIDs = Set(merged.map { $0.uid })
        var added = 0
        for item in incoming where !seenUIDs.contains(item.uid) {
            seenUIDs.insert(item.uid)
            merged.append(item)
            added += 1
        }
        store.events = merged
        save()
        if added > 0 {
            statusMessage = "导入成功，新增 \(added) 个事件。"
        } else {
            statusMessage = "这些事件已存在，未重复导入。"
        }
        return added
    }

    /// 导出当前可见事件为标准 .ics 文本。
    func exportedText() -> String {
        return CalendarICSUtility.serialize(visibleEvents)
    }

    /// 清空全部已解析事件。
    func clearEvents() {
        let count = store.events.count
        store.events.removeAll()
        save()
        statusMessage = "已清空 \(count) 个事件。"
    }

    // MARK: 事件查询与冲突检测

    /// 停用订阅源的事件会被隐藏；结果按开始时间升序。
    var visibleEvents: [CalendarParsedEvent] {
        let disabledIDs = Set(store.sources.filter { !$0.isEnabled }.map { $0.id })
        return store.events.filter { item in
            guard let sourceID = item.sourceID else { return true }
            return !disabledIDs.contains(sourceID)
        }.sorted { $0.start < $1.start }
    }

    /// 解析事件中发生时间重叠的全部事件标识集合。
    func conflictingEventIDs() -> Set<UUID> {
        let items = visibleEvents
        var result = Set<UUID>()
        for i in items.indices {
            for j in items.indices where j > i {
                if items[i].overlaps(with: items[j]) {
                    result.insert(items[i].id)
                    result.insert(items[j].id)
                }
            }
        }
        return result
    }
}
