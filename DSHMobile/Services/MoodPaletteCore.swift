import Foundation
import SwiftUI

// MARK: - 情绪种类（emoji + 主题色）
enum MoodKind: String, CaseIterable, Codable, Identifiable {
    case happy
    case calm
    case anxious
    case sad
    case angry
    case tired
    case excited
    case bored

    var id: String { rawValue }

    var name: String {
        switch self {
        case .happy:   return "开心"
        case .calm:    return "平静"
        case .anxious: return "焦虑"
        case .sad:     return "难过"
        case .angry:   return "愤怒"
        case .tired:   return "疲惫"
        case .excited: return "兴奋"
        case .bored:   return "无聊"
        }
    }

    var emoji: String {
        switch self {
        case .happy:   return "😄"
        case .calm:    return "😌"
        case .anxious: return "😰"
        case .sad:     return "😢"
        case .angry:   return "😠"
        case .tired:   return "😩"
        case .excited: return "🤩"
        case .bored:   return "😑"
        }
    }

    /// 柔和主题色（仅用 SwiftUI Color，无第三方依赖）
    var color: Color {
        switch self {
        case .happy:   return Color(red: 0.96, green: 0.77, blue: 0.32)
        case .calm:    return Color(red: 0.56, green: 0.82, blue: 0.75)
        case .anxious: return Color(red: 0.66, green: 0.61, blue: 0.85)
        case .sad:     return Color(red: 0.56, green: 0.66, blue: 0.79)
        case .angry:   return Color(red: 0.91, green: 0.55, blue: 0.50)
        case .tired:   return Color(red: 0.60, green: 0.65, blue: 0.71)
        case .excited: return Color(red: 0.95, green: 0.57, blue: 0.42)
        case .bored:   return Color(red: 0.77, green: 0.73, blue: 0.68)
        }
    }
}

// MARK: - 单条情绪记录
struct MoodRecord: Codable, Identifiable, Equatable {
    var id: UUID
    var mood: MoodKind
    var note: String
    var intensity: Int   // 1 - 5
    var date: Date

    init(id: UUID = UUID(), mood: MoodKind, note: String = "", intensity: Int, date: Date = Date()) {
        self.id = id
        self.mood = mood
        self.note = note
        self.intensity = min(5, max(1, intensity))
        self.date = date
    }
}

// MARK: - 统计用数据类型（遵循 Identifiable，避免元组 keypath 编译问题）
struct MoodDayPoint: Identifiable {
    var id: Date { date }
    let date: Date
    let value: Double   // 当日平均强度 0 - 5
}

struct MoodDistributionItem: Identifiable {
    var id: MoodKind { mood }
    let mood: MoodKind
    let count: Int
    let ratio: Double
}

// MARK: - 核心存储与统计
final class MoodPaletteCore: ObservableObject {
    @Published var records: [MoodRecord] = []

    private let storageKey = "moodpalette.records.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: CRUD
    func addRecord(mood: MoodKind, note: String, intensity: Int) {
        let record = MoodRecord(mood: mood, note: note, intensity: intensity)
        records.insert(record, at: 0)
        save()
    }

    func deleteRecord(_ record: MoodRecord) {
        records.removeAll { $0.id == record.id }
        save()
    }

    func deleteRecords(at offsets: IndexSet) {
        records.remove(atOffsets: offsets)
        save()
    }

    func clearAll() {
        records.removeAll()
        save()
    }

    // MARK: 持久化（Codable + UserDefaults）
    private func save() {
        do {
            let data = try JSONEncoder().encode(records)
            defaults.set(data, forKey: storageKey)
        } catch {
            // 编码失败时保持内存数据，不崩溃
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey) else { return }
        do {
            records = try JSONDecoder().decode([MoodRecord].self, from: data)
        } catch {
            records = []
        }
    }

    // MARK: 查询
    func todayRecords() -> [MoodRecord] {
        records.filter { Calendar.current.isDateInToday($0.date) }
    }

    /// 近 7 天（含今天）的记录，按时间倒序
    func weekRecords() -> [MoodRecord] {
        guard let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: Date())) else {
            return records
        }
        return records.filter { $0.date >= start }
    }

    /// 近 7 天每天的平均强度（0 表示当天无记录），供折线图使用
    func dailyIntensityLast7Days() -> [MoodDayPoint] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var result: [MoodDayPoint] = []
        for offset in stride(from: -6, through: 0, by: 1) {
            let day = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            let items = records.filter { $0.date >= day && $0.date < next }
            let value = items.isEmpty ? 0 : Double(items.map { $0.intensity }.reduce(0, +)) / Double(items.count)
            result.append(MoodDayPoint(date: day, value: value))
        }
        return result
    }

    /// 各情绪占比（按记录次数），降序
    func moodDistribution() -> [MoodDistributionItem] {
        let items = weekRecords()
        guard !items.isEmpty else { return [] }
        var counts: [MoodKind: Int] = [:]
        for item in items { counts[item.mood, default: 0] += 1 }
        return counts.map {
            MoodDistributionItem(mood: $0.key, count: $0.value,
                                 ratio: Double($0.value) / Double(items.count))
        }
        .sorted { $0.count > $1.count }
    }

    /// 连续记录天数（今天没记录则从昨天起算）
    func streakDays() -> Int {
        let calendar = Calendar.current
        let days = Set(records.map { calendar.startOfDay(for: $0.date) })
        var cursor = calendar.startOfDay(for: Date())
        if !days.contains(cursor) {
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = previous
        }
        var streak = 0
        while days.contains(cursor) {
            streak += 1
            guard let earlier = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = earlier
        }
        return streak
    }

    /// 近 7 天主导情绪
    func dominantMood() -> MoodKind? {
        moodDistribution().first?.mood
    }

    // MARK: 本地温和建议规则
    func localAdvice(for mood: MoodKind?) -> String {
        guard let mood = mood else {
            return "还没有记录情绪。今天想先从哪一个心情开始呢？哪怕只是轻轻记下，也是照顾自己的一步。"
        }
        switch mood {
        case .happy:   return "最近的开心值得被好好收藏。把让你微笑的小事记下来，低落时它们会发光。"
        case .calm:    return "平静是一种很珍贵的状态。给自己留一点安静的时间，让这份安稳慢慢沉淀。"
        case .anxious: return "焦虑的时候，先试着慢慢吸气、再缓缓呼出。把担心写下来，也许它没有想象中那么重。"
        case .sad:     return "难过不需要被急着赶走。允许自己脆弱一会儿，喝口温水，和信任的人说说话。"
        case .angry:   return "愤怒在提醒你某些界限被触碰了。先离开让你激动的场景，等情绪缓一缓再表达。"
        case .tired:   return "疲惫说明你一直在努力。今天不妨把待办减少一点，早点休息也是一种前进。"
        case .excited: return "这份兴奋很有感染力。趁着手热，把想做的事往前推一小步吧。"
        case .bored:   return "无聊也许是好奇心的前奏。试试一件很久没做的小事，或者换个环境走走。"
        }
    }

    // MARK: 可选匿名 AI 建议（失败返回 nil，由界面降级到本地规则）
    private struct ChatResponse: Codable {
        struct Choice: Codable {
            struct Message: Codable { let content: String }
            let message: Message
        }
        let choices: [Choice]
    }

    func fetchRemoteAdvice(for mood: MoodKind) async -> String? {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let prompt = "用户最近的情绪是「\(mood.name)」，请用温柔、简短的中文给一句关照自己的建议，不要超过40字。"
        let body: [String: Any] = [
            "model": "free-ai",
            "messages": [["role": "user", "content": prompt]],
            "stream": false
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
            let text = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : text
        } catch {
            return nil
        }
    }
}
