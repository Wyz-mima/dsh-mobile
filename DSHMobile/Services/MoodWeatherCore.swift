import Foundation
import SwiftUI
import CoreGraphics

// MARK: - 心情等级（1-5 对应暴风雨/阴/多云/晴/艳阳）
enum MoodWeatherLevel: Int, CaseIterable, Identifiable {
    case storm = 1
    case overcast = 2
    case cloudy = 3
    case clear = 4
    case sunshine = 5
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .storm: return "暴风雨"
        case .overcast: return "阴"
        case .cloudy: return "多云"
        case .clear: return "晴"
        case .sunshine: return "艳阳"
        }
    }
    var symbol: String {
        switch self {
        case .storm: return "cloud.bolt.rain.fill"
        case .overcast: return "cloud.fill"
        case .cloudy: return "cloud.sun.fill"
        case .clear: return "sun.fill"
        case .sunshine: return "sun.max.fill"
        }
    }
    var color: Color {
        switch self {
        case .storm: return Color(red: 0.30, green: 0.34, blue: 0.58)
        case .overcast: return Color(red: 0.55, green: 0.59, blue: 0.64)
        case .cloudy: return Color(red: 0.56, green: 0.72, blue: 0.84)
        case .clear: return Color(red: 0.98, green: 0.78, blue: 0.30)
        case .sunshine: return Color(red: 0.98, green: 0.53, blue: 0.24)
        }
    }
    static func level(for value: Int) -> MoodWeatherLevel {
        return MoodWeatherLevel(rawValue: value) ?? .cloudy
    }
}

// MARK: - 日期工具（全部使用标准 Calendar / DateFormatter）
enum MoodWeatherDateHelper {
    static func key(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }
    static func date(fromKey key: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: key)
    }
    static func monthPrefix(for date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }
}

// MARK: - 每日记录模型（以日期键为唯一标识，保证一天一条）
struct MoodWeatherRecord: Identifiable, Codable, Hashable {
    var dateKey: String
    var level: Int
    var tags: [String]
    var note: String
    var id: String { dateKey }
    var levelEnum: MoodWeatherLevel { MoodWeatherLevel.level(for: level) }
}

// MARK: - 月历网格计算
enum MoodWeatherCalendar {
    struct Cell: Identifiable {
        let id: String
        let day: Int?
        let dateKey: String?
    }
    static func daysInMonth(for date: Date, calendar: Calendar = .current) -> Int {
        guard let range = calendar.range(of: .day, in: .month, for: date) else { return 30 }
        return range.count
    }
    // 返回 1...7，1 表示周日
    static func firstWeekday(for date: Date, calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.year, .month], from: date)
        guard let first = calendar.date(from: comps) else { return 1 }
        return calendar.component(.weekday, from: first)
    }
    static func grid(for date: Date, calendar: Calendar = .current) -> [Cell] {
        var cells: [Cell] = []
        let leading = firstWeekday(for: date, calendar: calendar) - 1
        for i in 0..<leading {
            cells.append(Cell(id: "blank-\(i)", day: nil, dateKey: nil))
        }
        let comps = calendar.dateComponents([.year, .month], from: date)
        let count = daysInMonth(for: date, calendar: calendar)
        for day in 1...count {
            var c = comps
            c.day = day
            guard let d = calendar.date(from: c) else { continue }
            let key = MoodWeatherDateHelper.key(for: d)
            cells.append(Cell(id: key, day: day, dateKey: key))
        }
        return cells
    }
}

// MARK: - 统计
struct MoodWeatherTrendPoint {
    let day: Int      // 相对今天的偏移，0 表示今天
    let value: Double // 心情等级 1-5
}
struct MoodWeatherStatistics {
    let distribution: [Int] // 索引 0...4 对应等级 1...5
    let streak: Int
    let average: Double
    let recordCount: Int
    let trend: [MoodWeatherTrendPoint]
    static func calculate(records: [MoodWeatherRecord], monthDate: Date, calendar: Calendar = .current) -> MoodWeatherStatistics {
        let prefix = MoodWeatherDateHelper.monthPrefix(for: monthDate)
        let monthRecords = records.filter { $0.dateKey.hasPrefix(prefix) }
        var dist = Array(repeating: 0, count: 5)
        var sum = 0
        for r in monthRecords {
            let idx = min(max(r.level - 1, 0), 4)
            dist[idx] += 1
            sum += r.level
        }
        let avg = monthRecords.isEmpty ? 0 : Double(sum) / Double(monthRecords.count)
        var byKey: [String: MoodWeatherRecord] = [:]
        for r in records { byKey[r.dateKey] = r }
        let streak = streakCount(byKey: byKey, calendar: calendar)
        var trend: [MoodWeatherTrendPoint] = []
        let today = calendar.startOfDay(for: Date())
        for offset in stride(from: -29, through: 0, by: 1) {
            guard let d = calendar.date(byAdding: .day, value: offset, to: today),
                  let r = byKey[MoodWeatherDateHelper.key(for: d)] else { continue }
            trend.append(MoodWeatherTrendPoint(day: offset, value: Double(r.level)))
        }
        return MoodWeatherStatistics(
            distribution: dist,
            streak: streak,
            average: avg,
            recordCount: monthRecords.count,
            trend: trend
        )
    }
    private static func streakCount(byKey: [String: MoodWeatherRecord], calendar: Calendar) -> Int {
        let today = calendar.startOfDay(for: Date())
        var cursor = today
        if byKey[MoodWeatherDateHelper.key(for: cursor)] == nil {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }
        var count = 0
        while byKey[MoodWeatherDateHelper.key(for: cursor)] != nil {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }
}

// MARK: - 关键词云
struct MoodWeatherKeyword: Identifiable, Hashable {
    var word: String
    var count: Int
    var id: String { word }
}
enum MoodWeatherKeywordCloud {
    static func topWords(from records: [MoodWeatherRecord], limit: Int) -> [MoodWeatherKeyword] {
        let stop = Set(["一个", "这个", "那个", "自己", "今天", "就是", "没有", "但是", "所以"])
        var freq: [String: Int] = [:]
        for r in records {
            for token in tokens(from: r.note) {
                if token.count < 2 || stop.contains(token) { continue }
                freq[token, default: 0] += 1
            }
        }
        let keywords: [MoodWeatherKeyword] = freq.map { (key: String, value: Int) in
            MoodWeatherKeyword(word: key, count: value)
        }
        let sorted = keywords.sorted { (a: MoodWeatherKeyword, b: MoodWeatherKeyword) -> Bool in
            if a.count != b.count { return a.count > b.count }
            return a.word < b.word
        }
        return Array(sorted.prefix(limit))
    }
    private static func tokens(from text: String) -> [String] {
        var raw: [String] = []
        var buffer = ""
        let separators = "，。！？、；：,.!?;:/\\()（）\"'“”"
        for ch in text {
            if ch.isWhitespace || separators.contains(ch) {
                if !buffer.isEmpty { raw.append(buffer); buffer = "" }
            } else {
                buffer.append(ch)
            }
        }
        if !buffer.isEmpty { raw.append(buffer) }
        var expanded: [String] = []
        for token in raw {
            let chars = Array(token)
            if chars.count > 3 {
                for i in 0..<(chars.count - 1) {
                    expanded.append(String([chars[i], chars[i + 1]]))
                }
            } else {
                expanded.append(token)
            }
        }
        return expanded
    }
}

// MARK: - 周报生成（本地模板拼装）
struct MoodWeatherWeeklyReport {
    static func generate(records: [MoodWeatherRecord], weekOf date: Date, calendar: Calendar = .current) -> String {
        var byKey: [String: MoodWeatherRecord] = [:]
        for r in records { byKey[r.dateKey] = r }
        var start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start)
        if let s = calendar.date(byAdding: .day, value: -(weekday - 1), to: start) { start = s }
        var weekRecords: [MoodWeatherRecord] = []
        for i in 0..<7 {
            if let d = calendar.date(byAdding: .day, value: i, to: start),
               let r = byKey[MoodWeatherDateHelper.key(for: d)] {
                weekRecords.append(r)
            }
        }
        let f = DateFormatter()
        f.dateFormat = "M'月'd'日'"
        f.locale = Locale(identifier: "zh_CN")
        let startText = f.string(from: start)
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let endText = f.string(from: end)
        if weekRecords.isEmpty {
            return "心情周报（\(startText) - \(endText)）\n本周还没有心情记录。挑一天记下此刻的心情，让气象日历慢慢丰富起来吧。"
        }
        let sum = weekRecords.reduce(0) { $0 + $1.level }
        let avg = Double(sum) / Double(weekRecords.count)
        var dist = Array(repeating: 0, count: 5)
        for r in weekRecords { dist[min(max(r.level - 1, 0), 4)] += 1 }
        let topIndex = dist.indices.max { dist[$0] < dist[$1] } ?? 2
        let topLevel = MoodWeatherLevel(rawValue: topIndex + 1) ?? .cloudy
        let keywords = MoodWeatherKeywordCloud.topWords(from: weekRecords, limit: 4).map { $0.word }
        let keywordText = keywords.isEmpty ? "暂无关键词" : keywords.joined(separator: "、")
        let summary: String
        if avg >= 4 {
            summary = "本周整体晴空万里，状态在线，记得把好心情延续下去。"
        } else if avg >= 3 {
            summary = "本周心情多云转晴，起伏平稳，保持节奏就好。"
        } else {
            summary = "本周有些阴雨，允许自己慢下来，照顾好情绪。"
        }
        return """
        心情周报（\(startText) - \(endText)）
        记录天数：\(weekRecords.count) 天
        平均心情指数：\(String(format: "%.1f", avg)) / 5（\(topLevel.title)为主）
        情绪分布：\(dist[0])暴风雨 / \(dist[1])阴 / \(dist[2])多云 / \(dist[3])晴 / \(dist[4])艳阳
        高频关键词：\(keywordText)
        小结：\(summary)
        """
    }
}

// MARK: - 本地持久化 Store
@MainActor
final class MoodWeatherStore: ObservableObject {
    @Published var records: [String: MoodWeatherRecord] = [:]
    private let storageKey = "MoodWeather.records.v1"
    init() {
        load()
    }
    func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let list = try? JSONDecoder().decode([MoodWeatherRecord].self, from: data) else {
            records = [:]
            return
        }
        var map: [String: MoodWeatherRecord] = [:]
        for r in list { map[r.dateKey] = r }
        records = map
    }
    func save() {
        let list = records.values.sorted { $0.dateKey < $1.dateKey }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
    func upsert(_ record: MoodWeatherRecord) {
        records[record.dateKey] = record
        save()
    }
    func delete(dateKey: String) {
        records.removeValue(forKey: dateKey)
        save()
    }
    func clearAll() {
        records.removeAll()
        save()
    }
    func exportJSON() -> String {
        let list = records.values.sorted { $0.dateKey < $1.dateKey }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(list),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }
    @discardableResult
    func importJSON(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8),
              let list = try? JSONDecoder().decode([MoodWeatherRecord].self, from: data) else {
            return false
        }
        var map: [String: MoodWeatherRecord] = [:]
        for r in list { map[r.dateKey] = r }
        records = map
        save()
        return true
    }
}
