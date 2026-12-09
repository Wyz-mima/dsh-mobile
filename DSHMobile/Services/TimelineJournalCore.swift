import Foundation
import SwiftUI

// MARK: - 心情类型（模块前缀 TJM，避免与工程内类型重名）
enum TJMMood: String, Codable, CaseIterable, Identifiable, Hashable {
    case joy = "😄"
    case calm = "😌"
    case excited = "🤩"
    case sad = "😢"
    case angry = "😠"
    case tired = "😴"
    case neutral = "😐"

    var id: String { rawValue }

    /// 心情对应的 emoji
    var emoji: String { rawValue }

    /// 心情的中文名称
    var label: String {
        switch self {
        case .joy: return "开心"
        case .calm: return "平静"
        case .excited: return "兴奋"
        case .sad: return "低落"
        case .angry: return "生气"
        case .tired: return "疲惫"
        case .neutral: return "一般"
        }
    }

    /// 心情的展示色
    var color: Color {
        switch self {
        case .joy: return Color.orange
        case .calm: return Color.teal
        case .excited: return Color.pink
        case .sad: return Color.blue
        case .angry: return Color.red
        case .tired: return Color.purple
        case .neutral: return Color.gray
        }
    }
}

// MARK: - 图片附件占位描述（仅存文字描述，不存真实图片数据）
struct TJMImageNote: Codable, Hashable, Identifiable {
    var id: UUID
    var note: String

    init(note: String, id: UUID = UUID()) {
        self.note = note
        self.id = id
    }
}

// MARK: - 日记条目
struct TJMJournalEntry: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var body: String
    var mood: TJMMood
    var tags: [String]
    var imageNotes: [TJMImageNote]
    var createdAt: Date

    // 必填参数在前，带默认值的参数放最后，严格按声明顺序传参
    init(
        title: String,
        body: String,
        mood: TJMMood,
        tags: [String] = [],
        imageNotes: [TJMImageNote] = [],
        id: UUID = UUID(),
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.mood = mood
        self.tags = tags
        self.imageNotes = imageNotes
        self.createdAt = createdAt
    }
}

// MARK: - 按日期分组的时间线分组模型
struct TJMDateGroup: Identifiable {
    var id: String
    var title: String
    var date: Date
    var entries: [TJMJournalEntry]

    init(title: String, date: Date, entries: [TJMJournalEntry]) {
        self.id = title
        self.title = title
        self.date = date
        self.entries = entries
    }
}

// MARK: - 核心状态与业务逻辑
final class TimelineJournalCore: ObservableObject {
    @Published private(set) var entries: [TJMJournalEntry] = []
    @Published private(set) var isLoaded: Bool = false

    /// Documents 目录下的本地 JSON 文件地址
    private let fileURL: URL

    /// 日期格式化器（中文日期，按天分组标题使用）
    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 EEEE"
        return formatter
    }()

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        if let documents = documents {
            self.fileURL = documents.appendingPathComponent("timeline_journal.json")
        } else {
            self.fileURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("timeline_journal.json")
        }
        loadEntries()
    }

    // MARK: 增
    func addEntry(title: String, body: String, mood: TJMMood, tags: [String], imageNotes: [TJMImageNote]) {
        let entry = TJMJournalEntry(
            title: title,
            body: body,
            mood: mood,
            tags: tags,
            imageNotes: imageNotes
        )
        entries.insert(entry, at: 0)
        saveEntries()
    }

    // MARK: 改
    func updateEntry(_ entry: TJMJournalEntry) {
        guard let index = entries.firstIndex(where: { (item: TJMJournalEntry) in item.id == entry.id }) else {
            return
        }
        entries[index] = entry
        saveEntries()
    }

    // MARK: 删
    func deleteEntry(id: UUID) {
        entries.removeAll { (item: TJMJournalEntry) in item.id == id }
        saveEntries()
    }

    // MARK: 全文搜索（标题/正文/标签/图片描述）
    func search(query: String) -> [TJMJournalEntry] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return entries }
        return entries.filter { (entry: TJMJournalEntry) in
            if entry.title.localizedCaseInsensitiveContains(keyword) { return true }
            if entry.body.localizedCaseInsensitiveContains(keyword) { return true }
            if entry.tags.contains(where: { (tag: String) in tag.localizedCaseInsensitiveContains(keyword) }) { return true }
            if entry.imageNotes.contains(where: { (note: TJMImageNote) in note.note.localizedCaseInsensitiveContains(keyword) }) { return true }
            return false
        }
    }

    // MARK: 按日期分组时间线（新日期在前，同一天内新条目在前）
    func dateGroups(entries source: [TJMJournalEntry]) -> [TJMDateGroup] {
        let calendar = Calendar.current
        var buckets: [Date: [TJMJournalEntry]] = [:]
        for entry in source {
            let day = calendar.startOfDay(for: entry.createdAt)
            buckets[day, default: []].append(entry)
        }
        let sortedDays = buckets.keys.sorted(by: { (a: Date, b: Date) in a > b })
        var result: [TJMDateGroup] = []
        for day in sortedDays {
            guard let items = buckets[day] else { continue }
            let sortedItems = items.sorted(by: { (a: TJMJournalEntry, b: TJMJournalEntry) in a.createdAt > b.createdAt })
            let title = dayFormatter.string(from: day)
            result.append(TJMDateGroup(title: title, date: day, entries: sortedItems))
        }
        return result
    }

    // MARK: 心情分布统计
    func moodDistribution() -> [TJMMood: Int] {
        var result: [TJMMood: Int] = [:]
        for mood in TJMMood.allCases {
            result[mood] = 0
        }
        for entry in entries {
            result[entry.mood, default: 0] += 1
        }
        return result
    }

    // MARK: 连续记录天数（streak）
    func currentStreak() -> Int {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var recordedDays = Set<Date>()
        for entry in entries {
            recordedDays.insert(calendar.startOfDay(for: entry.createdAt))
        }

        var cursor = today
        if !recordedDays.contains(cursor) {
            // 今天还没写，从昨天开始判断，保证 streak 不会因当天未记录而误清零
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else {
                return 0
            }
            cursor = yesterday
        }

        var streak = 0
        while recordedDays.contains(cursor) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else {
                break
            }
            cursor = previous
        }
        return streak
    }

    // MARK: JSON 导出（返回格式化后的 JSON 字符串）
    func exportJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    // MARK: 私有持久化
    private func loadEntries() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([TJMJournalEntry].self, from: data) else {
            entries = []
            isLoaded = true
            return
        }
        entries = decoded.sorted(by: { (a: TJMJournalEntry, b: TJMJournalEntry) in a.createdAt > b.createdAt })
        isLoaded = true
    }

    private func saveEntries() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
