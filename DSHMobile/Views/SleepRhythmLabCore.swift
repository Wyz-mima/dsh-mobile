import Foundation
import SwiftUI

// MARK: - 质量文案（类型名带模块前缀，避免与工程已有符号冲突）
enum SleepRhythmLabQuality {
    static func label(_ value: Int) -> String {
        switch value {
        case 1: return "很差"
        case 2: return "较差"
        case 3: return "一般"
        case 4: return "良好"
        case 5: return "极佳"
        default: return "未知"
        }
    }
}

// MARK: - 睡眠记录模型
// 属性声明顺序即成员构造参数顺序，所有构造调用必须严格按此顺序传参。
struct SleepRhythmLabRecord: Codable, Identifiable, Equatable {
    var id: UUID
    var bedtime: Date       // 上床时刻
    var wakeTime: Date      // 起床时刻
    var quality: Int        // 1...5 分
    var note: String
    var createdAt: Date     // 记录创建日，用于连续打卡统计

    init(id: UUID = UUID(),
         bedtime: Date,
         wakeTime: Date,
         quality: Int,
         note: String,
         createdAt: Date = Date()) {
        self.id = id
        self.bedtime = bedtime
        self.wakeTime = wakeTime
        self.quality = quality
        self.note = note
        self.createdAt = createdAt
    }

    // 支持跨午夜：起床时刻早于上床时刻时顺延一天。
    var durationHours: Double {
        var seconds = wakeTime.timeIntervalSince(bedtime)
        if seconds <= 0 { seconds += 24 * 3600 }
        return seconds / 3600
    }

    var qualityLabel: String { SleepRhythmLabQuality.label(quality) }
}

// MARK: - 匿名 AI 响应模型
struct SleepRhythmLabChatResponse: Decodable {
    let choices: [SleepRhythmLabChoice]
}

struct SleepRhythmLabChoice: Decodable {
    let message: SleepRhythmLabMessage
}

struct SleepRhythmLabMessage: Decodable {
    let content: String
}

// MARK: - 错误类型（不用 Result<_, String>，自定义 Error 枚举）
enum SleepRhythmLabError: Error {
    case invalidEndpoint
    case badResponse
    case emptyContent
}

// MARK: - Core：数据、统计、持久化与个性化建议
final class SleepRhythmLabCore: ObservableObject {
    @Published private(set) var records: [SleepRhythmLabRecord]
    @Published var targetHours: Double
    @Published var advice: String
    @Published var isRequestingAdvice: Bool
    @Published var adviceError: String?

    private let defaults: UserDefaults
    private static let recordsKey = "SleepRhythmLab.records.v1"
    private static let targetKey = "SleepRhythmLab.target.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 先取局部快照再赋给 @Published，避免 init 中 self 捕获顺序问题。
        let snapshot = Self.decodeRecords(from: defaults)
        self.records = snapshot
        self.targetHours = defaults.object(forKey: Self.targetKey) as? Double ?? 8.0
        self.advice = ""
        self.isRequestingAdvice = false
        self.adviceError = nil
    }

    // MARK: 记录操作
    func addRecord(bedtime: Date, wakeTime: Date, quality: Int, note: String) {
        let safeQuality = min(max(quality, 1), 5)
        let record = SleepRhythmLabRecord(
            id: UUID(),
            bedtime: bedtime,
            wakeTime: wakeTime,
            quality: safeQuality,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: Date()
        )
        records.insert(record, at: 0)
        persistRecords()
    }

    func deleteRecord(id: UUID) {
        records.removeAll { $0.id == id }
        persistRecords()
    }

    func updateTarget(_ value: Double) {
        let clamped = min(max(value, 4), 12)
        targetHours = clamped
        defaults.set(clamped, forKey: Self.targetKey)
    }

    // MARK: 统计
    func recentRecords(limit: Int) -> [SleepRhythmLabRecord] {
        let sorted = records.sorted { $0.createdAt > $1.createdAt }
        return Array(sorted.prefix(max(0, limit)))
    }

    var weeklyAverageHours: Double {
        let items = recentRecords(limit: 7)
        guard !items.isEmpty else { return 0 }
        let total = items.reduce(0) { $0 + $1.durationHours }
        return total / Double(items.count)
    }

    var streakDays: Int {
        let cal = Calendar.current
        var cursor = cal.startOfDay(for: Date())
        var count = 0
        while count < 365 {
            let hit = records.contains { cal.isDate($0.createdAt, inSameDayAs: cursor) }
            if !hit { break }
            count += 1
            guard let previous = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    // MARK: 个性化建议（匿名 API + 本地降级）
    func requestAdvice() async {
        guard !isRequestingAdvice else { return }
        isRequestingAdvice = true
        defer { isRequestingAdvice = false }
        do {
            let text = try await fetchAdvice(prompt: buildPrompt())
            advice = text
            adviceError = nil
        } catch {
            advice = localFallbackAdvice()
            adviceError = "AI 服务暂不可用，已显示本地建议"
        }
    }

    private func buildPrompt() -> String {
        let recent = recentRecords(limit: 7)
        let lines = recent.map { rec in
            String(format: "时长 %.1f 小时，质量 %d 分，备注：%@",
                   rec.durationHours, rec.quality, rec.note.isEmpty ? "无" : rec.note)
        }
        let joined = lines.isEmpty ? "暂无记录" : lines.joined(separator: "；")
        return String(format: "我近期的睡眠记录：%@。平均 %.1f 小时，目标 %.1f 小时。请用中文给出简洁、具体、可执行的个性化睡眠改进建议，不超过120字。",
                      joined, weeklyAverageHours, targetHours)
    }

    private func fetchAdvice(prompt: String) async throws -> String {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            throw SleepRhythmLabError.invalidEndpoint
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 12
        let payload: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": "你是睡眠健康顾问，用中文给出简洁、具体、可执行的个性化睡眠建议，不超过120字。"],
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.7
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw SleepRhythmLabError.badResponse
        }
        let decoded = try JSONDecoder().decode(SleepRhythmLabChatResponse.self, from: data)
        let content = decoded.choices.first?.message.content
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !content.isEmpty else { throw SleepRhythmLabError.emptyContent }
        return content
    }

    private func localFallbackAdvice() -> String {
        let avg = weeklyAverageHours
        if avg < targetHours - 0.5 {
            return String(format: "本地建议：你近期平均睡眠 %.1f 小时，低于目标。建议提前 30 分钟上床，睡前 1 小时远离屏幕，并保持固定起床时间。", avg)
        } else if avg > targetHours + 0.5 {
            return String(format: "本地建议：你近期平均睡眠 %.1f 小时，已超出目标。注意避免过度补觉，保持规律作息并增加日间活动。", avg)
        }
        return String(format: "本地建议：你近期平均睡眠 %.1f 小时，接近目标。继续保持固定的入睡与起床节奏，睡前可做 5 分钟放松呼吸。", avg)
    }

    // MARK: 持久化
    private func persistRecords() {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: Self.recordsKey)
        }
    }

    private static func decodeRecords(from defaults: UserDefaults) -> [SleepRhythmLabRecord] {
        guard let data = defaults.data(forKey: recordsKey),
              let items = try? JSONDecoder().decode([SleepRhythmLabRecord].self, from: data) else {
            return SleepRhythmLabCore.demoRecords()
        }
        return items
    }

    // 首次启动的演示数据，保证界面永不空白；用户新增/删除后即被真实数据覆盖。
    private static func demoRecords() -> [SleepRhythmLabRecord] {
        let cal = Calendar.current
        let now = Date()
        let presets: [(bed: Int, wake: Int, quality: Int, daysAgo: Int, note: String)] = [
            (23, 7, 4, 0, "工作日正常作息"),
            (22, 6, 5, 1, "睡得很沉，醒来精神不错"),
            (24, 8, 3, 2, "深夜追剧，略疲劳"),
            (23, 7, 4, 3, "睡前做了放松呼吸"),
            (1, 9, 2, 4, "入睡偏晚，白天有点困")
        ]
        var result: [SleepRhythmLabRecord] = []
        for (index, item) in presets.enumerated() {
            let day = cal.date(byAdding: .day, value: -item.daysAgo, to: now) ?? now
            let bedHour = item.bed % 24
            let bedtime = cal.date(bySettingHour: bedHour, minute: 0, second: 0, of: day) ?? day
            // 起床时刻早于/等于上床时刻视为次日，避免演示数据出现超长时长。
            let wakeOffset = item.wake <= bedHour ? 1 : 0
            let wakeDay = cal.date(byAdding: .day, value: wakeOffset, to: day) ?? day
            let wakeTime = cal.date(bySettingHour: item.wake, minute: 0, second: 0, of: wakeDay) ?? wakeDay
            let created = cal.date(byAdding: .second, value: index, to: day) ?? day
            let record = SleepRhythmLabRecord(
                id: UUID(),
                bedtime: bedtime,
                wakeTime: wakeTime,
                quality: item.quality,
                note: item.note,
                createdAt: created
            )
            result.append(record)
        }
        return result
    }
}
