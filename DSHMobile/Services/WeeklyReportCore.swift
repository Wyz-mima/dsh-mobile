import Foundation
import Combine

// MARK: - 数据模型

/// 工作条目分类
enum WorkCategory: String, Codable, CaseIterable, Identifiable {
    case completed = "完成"
    case inProgress = "进行中"
    case issue = "问题"
    case plan = "计划"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .completed: return "checkmark.circle.fill"
        case .inProgress: return "hourglass.circle.fill"
        case .issue: return "exclamationmark.triangle.fill"
        case .plan: return "calendar.badge.clock"
        }
    }
}

/// 单条工作记录
struct WorkEntry: Codable, Identifiable, Hashable {
    var id: UUID
    var date: Date
    var content: String
    var category: WorkCategory

    init(id: UUID = UUID(),
         date: Date = Date(),
         content: String = "",
         category: WorkCategory = .completed) {
        self.id = id
        self.date = date
        self.content = content
        self.category = category
    }
}

/// 归档的周报
struct WeekReport: Codable, Identifiable, Hashable {
    var id: UUID
    var weekStart: Date
    var title: String
    var markdown: String
    var generatedAt: Date
    var entryCount: Int
    var usedAI: Bool

    init(id: UUID = UUID(),
         weekStart: Date = Date(),
         title: String = "",
         markdown: String = "",
         generatedAt: Date = Date(),
         entryCount: Int = 0,
         usedAI: Bool = false) {
        self.id = id
        self.weekStart = weekStart
        self.title = title
        self.markdown = markdown
        self.generatedAt = generatedAt
        self.entryCount = entryCount
        self.usedAI = usedAI
    }
}

/// 一周统计结果
struct WeekStats {
    let total: Int
    let completed: Int
    let inProgress: Int
    let issues: Int
    let plans: Int
    let completionRate: Double
}

// MARK: - 核心存储与周报生成

final class WeeklyReportCore: ObservableObject {
    @Published private(set) var entries: [WorkEntry] = []
    @Published private(set) var archive: [WeekReport] = []

    private let defaults: UserDefaults
    private let entriesKey = "DSHMobile.WeeklyReport.Entries.v1"
    private let archiveKey = "DSHMobile.WeeklyReport.Archive.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: 持久化

    private func load() {
        if let data = defaults.data(forKey: entriesKey),
           let decoded = try? JSONDecoder().decode([WorkEntry].self, from: data) {
            entries = decoded
        } else {
            entries = Self.sampleEntries()
            persistEntries()
        }
        if let data = defaults.data(forKey: archiveKey),
           let decoded = try? JSONDecoder().decode([WeekReport].self, from: data) {
            archive = decoded
        } else {
            archive = []
        }
    }

    private func persistEntries() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: entriesKey)
    }

    private func persistArchive() {
        guard let data = try? JSONEncoder().encode(archive) else { return }
        defaults.set(data, forKey: archiveKey)
    }

    // MARK: 自然周（周一至周日）计算

    static func startOfWeek(_ date: Date) -> Date {
        var calendar = Calendar.current
        calendar.firstWeekday = 2 // 2 = 周一
        return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }

    static func date(byAddingDays days: Int, to date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }

    static func weekday(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEE"
        let raw = formatter.string(from: date)
        return raw.hasPrefix("周") ? raw : "周" + raw
    }

    /// 返回某一自然周内的全部条目（按时间升序）
    func entries(inWeekOf date: Date) -> [WorkEntry] {
        let start = Self.startOfWeek(date)
        let end = Self.date(byAddingDays: 7, to: start)
        return entries.filter { $0.date >= start && $0.date < end }
            .sorted { $0.date < $1.date }
    }

    // MARK: 条目增删改

    @discardableResult
    func addEntry(date: Date, content: String, category: WorkCategory) -> WorkEntry? {
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let entry = WorkEntry(date: date, content: clean, category: category)
        entries.append(entry)
        persistEntries()
        return entry
    }

    func updateEntry(_ entry: WorkEntry) {
        var copy = entry
        copy.content = copy.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !copy.content.isEmpty else { return }
        if let index = entries.firstIndex(where: { $0.id == copy.id }) {
            entries[index] = copy
        } else {
            entries.append(copy)
        }
        persistEntries()
    }

    func deleteEntry(id: UUID) {
        entries.removeAll { $0.id == id }
        persistEntries()
    }

    // MARK: 统计

    func stats(forWeekOf date: Date) -> WeekStats {
        let items = entries(inWeekOf: date)
        let completed = items.filter { $0.category == .completed }.count
        let inProgress = items.filter { $0.category == .inProgress }.count
        let issues = items.filter { $0.category == .issue }.count
        let plans = items.filter { $0.category == .plan }.count
        let rate = items.isEmpty ? 0 : Double(completed) / Double(items.count) * 100
        return WeekStats(total: items.count,
                         completed: completed,
                         inProgress: inProgress,
                         issues: issues,
                         plans: plans,
                         completionRate: rate)
    }

    /// 连续记录天数：从今天（若无则从昨天）向前累计有记录的天数
    func streakDays() -> Int {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var cursor = today
        let hasToday = entries.contains { calendar.startOfDay(for: $0.date) == today }
        if !hasToday {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }
            cursor = yesterday
        }
        var streak = 0
        while true {
            let day = cursor
            let recorded = entries.contains { calendar.startOfDay(for: $0.date) == day }
            if !recorded { break }
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            cursor = previous
        }
        return streak
    }

    // MARK: 本地生成周报 Markdown

    func generateMarkdown(forWeekOf date: Date) -> String {
        let start = Self.startOfWeek(date)
        let end = Self.date(byAddingDays: 6, to: start)
        let items = entries(inWeekOf: date)
        let stats = stats(forWeekOf: date)

        var lines: [String] = [
            "# 工作周报（\(Self.shortDate(start)) - \(Self.shortDate(end))）",
            "",
            "> 统计口径：完成率 = 完成条目 / 本周总条目",
            "",
            "## 一、本周概览",
            "- 本周条目：\(stats.total) 条",
            "- 完成：\(stats.completed) 条",
            "- 进行中：\(stats.inProgress) 条",
            "- 遗留问题：\(stats.issues) 条",
            "- 下周计划：\(stats.plans) 条",
            "- 完成率：\(Int(stats.completionRate))%",
            ""
        ]

        let sections: [(String, WorkCategory)] = [
            ("二、本周完成", .completed),
            ("三、进行中", .inProgress),
            ("四、遗留问题", .issue),
            ("五、下周计划", .plan)
        ]
        for (title, category) in sections {
            lines.append("## \(title)")
            let group = items.filter { $0.category == category }
            if group.isEmpty {
                lines.append("- 暂无")
            } else {
                for item in group {
                    lines.append("- \(item.content)（\(Self.weekday(item.date))）")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: AI 润色（任何失败均降级为本地原文）

    private struct AIChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String?
            }
            let message: Message?
        }
        let choices: [Choice]?
    }

    func polish(_ markdown: String) async -> (text: String, usedAI: Bool) {
        let fallback = (text: markdown, usedAI: false)
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else { return fallback }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20

        let prompt = "请把下面的中文工作周报润色成专业、简洁的周报，保持原有章节结构与事实，直接返回 Markdown 文本，不要额外解释：\n\n" + markdown
        let payload: [String: Any] = [
            "model": "free-ai",
            "messages": [["role": "user", "content": prompt]],
            "stream": false
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            return fallback
        }
        request.httpBody = httpBody

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { return fallback }
            let decoded = try JSONDecoder().decode(AIChatResponse.self, from: data)
            guard let content = decoded.choices?.first?.message?.content?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                  !content.isEmpty else { return fallback }
            return (text: content, usedAI: true)
        } catch {
            return fallback
        }
    }

    // MARK: 归档管理

    func saveToArchive(_ report: WeekReport) {
        let calendar = Calendar.current
        if let index = archive.firstIndex(where: {
            calendar.isDate($0.weekStart, inSameDayAs: report.weekStart)
        }) {
            var updated = report
            updated.id = archive[index].id
            archive[index] = updated
        } else {
            archive.append(report)
        }
        persistArchive()
    }

    func deleteArchive(id: UUID) {
        archive.removeAll { $0.id == id }
        persistArchive()
    }

    // MARK: 首次启动示例数据

    private static func sampleEntries() -> [WorkEntry] {
        let monday = startOfWeek(Date())
        let calendar = Calendar.current
        func at(_ day: Int, _ hour: Int, _ content: String, _ category: WorkCategory) -> WorkEntry {
            let base = calendar.date(byAdding: .day, value: day, to: monday) ?? monday
            let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base
            return WorkEntry(date: date, content: content, category: category)
        }
        return [
            at(0, 10, "完成需求评审与技术方案定稿", .completed),
            at(0, 15, "梳理周报模块数据模型", .inProgress),
            at(1, 11, "修复登录页偶发闪退问题", .completed),
            at(1, 16, "接口偶发超时，需联调排查", .issue),
            at(2, 9, "补齐核心流程单元测试", .completed),
            at(2, 14, "推进 AI 润色接口联调", .inProgress),
            at(3, 10, "整理下周迭代计划与排期", .plan),
            at(4, 17, "完成版本自测并提测", .completed)
        ]
    }
}
