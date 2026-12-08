//
//  FocusTimerStore.swift
//  DSHMobile
//
//  专注番茄钟：数据模型 + UserDefaults 持久化 + 会话统计。
//  仅 Foundation；Swift 5.9 / iOS 17+；无第三方依赖、无 iOS 26 API。
//

import Foundation

/// 专注标签（类型名统一 Focus 前缀，避免与工程既有类型冲突）
enum FocusTag: String, CaseIterable, Identifiable, Codable, Hashable {
    case reading = "阅读"
    case coding = "编码"
    case writing = "写作"
    case study = "学习"

    var id: String { rawValue }
}

/// 一次已完成的专注会话
struct FocusSession: Identifiable, Codable, Hashable {
    let id: UUID
    let startedAt: Date
    let finishedAt: Date
    let durationSeconds: Int
    let tag: FocusTag

    init(id: UUID = UUID(),
         startedAt: Date,
         finishedAt: Date = Date(),
         durationSeconds: Int,
         tag: FocusTag) {
        self.id = id
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.durationSeconds = max(0, durationSeconds)
        self.tag = tag
    }
}

/// 计时数据仓：独立 UserDefaults 键，不触碰工程已有设置
@MainActor
final class FocusTimerStore: ObservableObject {
    static let shared = FocusTimerStore()

    @Published private(set) var sessions: [FocusSession] = []
    @Published private(set) var focusMinutes: Int = 25
    @Published private(set) var breakMinutes: Int = 5
    @Published private(set) var soundEnabled: Bool = true

    private let sessionsKey = "dsh_focus_sessions_v1"
    private let settingsKey = "dsh_focus_settings_v1"

    private struct Settings: Codable {
        var focus: Int
        var rest: Int
        var sound: Bool

        enum CodingKeys: String, CodingKey {
            case focus, rest, sound
        }

        init(focus: Int, rest: Int, sound: Bool) {
            self.focus = focus
            self.rest = rest
            self.sound = sound
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            focus = (try? c.decode(Int.self, forKey: .focus)) ?? 25
            rest = (try? c.decode(Int.self, forKey: .rest)) ?? 5
            sound = (try? c.decode(Bool.self, forKey: .sound)) ?? true
        }
    }

    private init() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: sessionsKey),
           let decoded = try? JSONDecoder().decode([FocusSession].self, from: data) {
            sessions = decoded
        }
        if let data = ud.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(Settings.self, from: data) {
            focusMinutes = decoded.focus
            breakMinutes = decoded.rest
            soundEnabled = decoded.sound
        }
    }

    // MARK: - 设置写入

    func setFocusMinutes(_ value: Int) {
        focusMinutes = min(120, max(1, value))
        saveSettings()
    }

    func setBreakMinutes(_ value: Int) {
        breakMinutes = min(60, max(1, value))
        saveSettings()
    }

    func setSoundEnabled(_ value: Bool) {
        soundEnabled = value
        saveSettings()
    }

    // MARK: - 会话写入

    func addSession(startedAt: Date, durationSeconds: Int, tag: FocusTag) {
        let session = FocusSession(startedAt: startedAt,
                                   finishedAt: Date(),
                                   durationSeconds: durationSeconds,
                                   tag: tag)
        sessions.insert(session, at: 0)
        if sessions.count > 200 { sessions = Array(sessions.prefix(200)) }
        saveSessions()
    }

    func clearHistory() {
        sessions = []
        saveSessions()
    }

    // MARK: - 统计

    var todaySessions: [FocusSession] {
        let start = Calendar.current.startOfDay(for: Date())
        return sessions.filter { $0.finishedAt >= start }
    }

    var todayCount: Int { todaySessions.count }

    var todaySeconds: Int { todaySessions.reduce(0) { $0 + $1.durationSeconds } }

    /// 连续天数：今天有记录则从今天倒数，否则允许从昨天起算（今天尚未完成不算断签）
    var streakDays: Int {
        let calendar = Calendar.current
        let days = Set(sessions.map { calendar.startOfDay(for: $0.finishedAt) })
        var cursor = calendar.startOfDay(for: Date())
        if !days.contains(cursor) {
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = previous
        }
        var result = 0
        while days.contains(cursor) {
            result += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return result
    }

    // MARK: - 持久化

    private func saveSessions() {
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        UserDefaults.standard.set(data, forKey: sessionsKey)
    }

    private func saveSettings() {
        let settings = Settings(focus: focusMinutes, rest: breakMinutes, sound: soundEnabled)
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: settingsKey)
    }
}
