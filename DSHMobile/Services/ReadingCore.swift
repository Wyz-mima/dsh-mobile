import Foundation
import Combine

// MARK: - 数据模型

/// 书籍阅读状态
enum BookStatus: String, Codable, CaseIterable, Identifiable {
    case want = "想读"
    case reading = "在读"
    case done = "已读"

    var id: String { rawValue }
    var displayName: String { rawValue }
}

/// 每月目标类型
enum GoalKind: String, Codable, CaseIterable, Identifiable {
    case books = "本数"
    case pages = "页数"

    var id: String { rawValue }
    var displayName: String { rawValue }
}

/// 一本书
struct ReadBook: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var author: String
    var totalPages: Int
    var currentPage: Int
    var coverHex: String
    var status: BookStatus
    var rating: Int
    var tags: [String]
    var notes: String
    var finishedDate: Date?
    var createdAt: Date

    init(id: UUID = UUID(),
         title: String = "",
         author: String = "",
         totalPages: Int = 200,
         currentPage: Int = 0,
         coverHex: String = "4A90E2",
         status: BookStatus = .want,
         rating: Int = 0,
         tags: [String] = [],
         notes: String = "",
         finishedDate: Date? = nil,
         createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.author = author
        self.totalPages = totalPages
        self.currentPage = currentPage
        self.coverHex = coverHex
        self.status = status
        self.rating = rating
        self.tags = tags
        self.notes = notes
        self.finishedDate = finishedDate
        self.createdAt = createdAt
    }

    /// 阅读进度 0...1
    var progress: Double {
        guard totalPages > 0 else { return 0 }
        return min(1, max(0, Double(currentPage) / Double(totalPages)))
    }

    var progressPercent: Int { Int((progress * 100).rounded()) }

    /// 主分类（取第一个标签）
    var category: String { tags.first ?? "未分类" }
}

/// 一次阅读记录
struct ReadingSession: Codable, Identifiable, Hashable {
    var id: UUID
    var bookID: UUID
    var pages: Int
    var date: Date

    init(id: UUID = UUID(), bookID: UUID, pages: Int, date: Date = Date()) {
        self.id = id
        self.bookID = bookID
        self.pages = pages
        self.date = date
    }
}

/// 月度目标
struct MonthlyGoal: Codable {
    var kind: GoalKind
    var target: Int

    init(kind: GoalKind = .books, target: Int = 4) {
        self.kind = kind
        self.target = target
    }
}

/// 单日页数（图表用）
struct DailyPages: Identifiable {
    var date: Date
    var pages: Int
    var id: Date { date }
}

/// 分类占比（图表用）
struct CategoryShare: Identifiable {
    var name: String
    var count: Int
    var ratio: Double
    var id: String { name }
}

// MARK: - 核心存储与计算

final class ReadingCore: ObservableObject {
    @Published private(set) var books: [ReadBook] = []
    @Published private(set) var sessions: [ReadingSession] = []
    @Published private(set) var goal: MonthlyGoal = MonthlyGoal()

    private let defaults: UserDefaults
    private let booksKey = "DSHMobile.Reading.Books.v1"
    private let sessionsKey = "DSHMobile.Reading.Sessions.v1"
    private let goalKey = "DSHMobile.Reading.Goal.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: 持久化

    private func load() {
        if let data = defaults.data(forKey: booksKey),
           let decoded = try? JSONDecoder().decode([ReadBook].self, from: data) {
            books = decoded
        } else {
            books = Self.sampleBooks()
            persistBooks()
        }

        if let data = defaults.data(forKey: sessionsKey),
           let decoded = try? JSONDecoder().decode([ReadingSession].self, from: data) {
            sessions = decoded
        } else {
            sessions = Self.sampleSessions(for: books)
            persistSessions()
        }

        if let data = defaults.data(forKey: goalKey),
           let decoded = try? JSONDecoder().decode(MonthlyGoal.self, from: data) {
            goal = decoded
        }
    }

    private func persistBooks() {
        guard let data = try? JSONEncoder().encode(books) else { return }
        defaults.set(data, forKey: booksKey)
    }

    private func persistSessions() {
        guard let data = try? JSONEncoder().encode(sessions) else { return }
        defaults.set(data, forKey: sessionsKey)
    }

    private func persistGoal() {
        guard let data = try? JSONEncoder().encode(goal) else { return }
        defaults.set(data, forKey: goalKey)
    }

    // MARK: 增删改

    /// 新增或更新书籍（含状态规范化）
    func upsertBook(_ book: ReadBook) {
        var copy = book
        copy.title = copy.title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.author = copy.author.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.totalPages = max(1, copy.totalPages)
        copy.currentPage = min(copy.totalPages, max(0, copy.currentPage))
        copy.rating = min(5, max(0, copy.rating))
        copy.tags = copy.tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if copy.status == .done {
            copy.currentPage = copy.totalPages
            if copy.finishedDate == nil { copy.finishedDate = Date() }
        } else {
            copy.finishedDate = nil
        }

        if let index = books.firstIndex(where: { $0.id == copy.id }) {
            books[index] = copy
        } else {
            books.append(copy)
        }
        persistBooks()
    }

    func deleteBook(id: UUID) {
        books.removeAll { $0.id == id }
        sessions.removeAll { $0.bookID == id }
        persistBooks()
        persistSessions()
    }

    /// 记录一次阅读，同时推进当前页码
    func logReading(bookID: UUID, pages: Int, date: Date = Date()) {
        let validPages = max(0, pages)
        sessions.append(ReadingSession(bookID: bookID, pages: validPages, date: date))
        if let index = books.firstIndex(where: { $0.id == bookID }) {
            let newPage = min(books[index].totalPages, books[index].currentPage + validPages)
            books[index].currentPage = newPage
            if newPage >= books[index].totalPages {
                books[index].status = .done
                if books[index].finishedDate == nil { books[index].finishedDate = date }
            } else if books[index].status == .want {
                books[index].status = .reading
            }
        }
        persistBooks()
        persistSessions()
    }

    func setNotes(bookID: UUID, notes: String) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[index].notes = notes
        persistBooks()
    }

    func setGoal(kind: GoalKind, target: Int) {
        goal = MonthlyGoal(kind: kind, target: max(1, target))
        persistGoal()
    }

    func book(id: UUID) -> ReadBook? {
        books.first { $0.id == id }
    }

    // MARK: 统计计算

    /// 累计阅读页数
    var totalPagesRead: Int {
        sessions.reduce(0) { $0 + $1.pages }
    }

    /// 最近 n 天（含今天）阅读页数
    func pages(inLastDays days: Int) -> Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let threshold = cal.date(byAdding: .day, value: -(days - 1), to: today) else { return 0 }
        return sessions.filter { $0.date >= threshold }.reduce(0) { $0 + $1.pages }
    }

    /// 本月阅读页数
    var pagesThisMonth: Int {
        sessions.filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month) }
            .reduce(0) { $0 + $1.pages }
    }

    /// 近 7 日日均页数
    var recentDailyAverage: Double {
        Double(pages(inLastDays: 7)) / 7.0
    }

    /// 连续阅读天数（今天没读则从昨天起算）
    var streakDays: Int {
        let cal = Calendar.current
        let days = Set(sessions.map { cal.startOfDay(for: $0.date) })
        guard !days.isEmpty else { return 0 }
        var cursor = cal.startOfDay(for: Date())
        if !days.contains(cursor) {
            guard let yesterday = cal.date(byAdding: .day, value: -1, to: cursor),
                  days.contains(yesterday) else { return 0 }
            cursor = yesterday
        }
        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    /// 本月读完本数
    var finishedThisMonth: Int {
        books.filter { book in
            guard let date = book.finishedDate else { return false }
            return Calendar.current.isDate(date, equalTo: Date(), toGranularity: .month)
        }.count
    }

    /// 按近期速度预计读完日期
    func estimatedFinishDate(for book: ReadBook) -> Date? {
        let remaining = max(0, book.totalPages - book.currentPage)
        if remaining == 0 { return Date() }
        let average = recentDailyAverage
        guard average > 0 else { return nil }
        let days = Int(ceil(Double(remaining) / average))
        return Calendar.current.date(byAdding: .day, value: days, to: Date())
    }

    /// 近 30 日每日页数
    var last30Days: [DailyPages] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var result: [DailyPages] = []
        for offset in stride(from: 29, through: 0, by: -1) {
            let date = cal.date(byAdding: .day, value: -offset, to: today) ?? today
            let count = sessions.filter { cal.isDate($0.date, inSameDayAs: date) }
                .reduce(0) { $0 + $1.pages }
            result.append(DailyPages(date: date, pages: count))
        }
        return result
    }

    /// 各分类占比
    var categoryShares: [CategoryShare] {
        var counts: [String: Int] = [:]
        for book in books { counts[book.category, default: 0] += 1 }
        let total = books.count
        return counts.map { entry in
            CategoryShare(name: entry.key,
                          count: entry.value,
                          ratio: total > 0 ? Double(entry.value) / Double(total) : 0)
        }
        .sorted { $0.count > $1.count }
    }

    /// 目标当前完成量
    var goalCurrent: Int {
        goal.kind == .books ? finishedThisMonth : pagesThisMonth
    }

    /// 目标进度 0...1
    var goalProgress: Double {
        guard goal.target > 0 else { return 0 }
        return min(1, Double(goalCurrent) / Double(goal.target))
    }

    // MARK: 首次启动示例

    private static func sampleBooks() -> [ReadBook] {
        let now = Date()
        return [
            ReadBook(title: "置身事内", author: "兰小欢", totalPages: 320, currentPage: 200,
                     coverHex: "4A90E2", status: .reading, rating: 5,
                     tags: ["社科", "经济"], notes: "地方政府与经济发展的关系讲得很透彻。",
                     createdAt: now.addingTimeInterval(-30 * 86400)),
            ReadBook(title: "人类简史", author: "尤瓦尔·赫拉利", totalPages: 440, currentPage: 440,
                     coverHex: "F5A623", status: .done, rating: 4, tags: ["历史"],
                     notes: "认知革命到科学革命，视角宏大。",
                     finishedDate: now.addingTimeInterval(-3 * 86400),
                     createdAt: now.addingTimeInterval(-60 * 86400)),
            ReadBook(title: "小王子", author: "圣埃克苏佩里", totalPages: 120, currentPage: 0,
                     coverHex: "7ED321", status: .want, rating: 0, tags: ["文学"],
                     createdAt: now.addingTimeInterval(-5 * 86400)),
            ReadBook(title: "原则", author: "瑞·达利欧", totalPages: 576, currentPage: 120,
                     coverHex: "9013FE", status: .reading, rating: 3, tags: ["商业", "成长"],
                     notes: "把决策原则写下来，反复迭代。",
                     createdAt: now.addingTimeInterval(-12 * 86400))
        ]
    }

    private static func sampleSessions(for books: [ReadBook]) -> [ReadingSession] {
        guard !books.isEmpty else { return [] }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let offsets = [9, 8, 7, 6, 5, 4, 3, 2, 1, 0]
        let pagesList = [20, 35, 12, 40, 25, 30, 18, 45, 22, 28]
        var result: [ReadingSession] = []
        for (index, offset) in offsets.enumerated() {
            guard let date = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            let book = books[index % max(1, books.count)]
            let time = cal.date(byAdding: .hour, value: 20, to: date) ?? date
            result.append(ReadingSession(bookID: book.id, pages: pagesList[index], date: time))
        }
        return result
    }
}
