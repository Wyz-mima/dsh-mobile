import Foundation
import Combine

// MARK: - 数据模型

/// 单张卡片：正面问题、背面答案、标签，以及简化间隔重复所需的复习状态。
struct FlashcardCard: Identifiable, Codable {
    var id: UUID
    var question: String
    var answer: String
    var tag: String
    var nextReviewDate: Date
    var level: Int
    var interval: Int

    init(
        id: UUID = UUID(),
        question: String,
        answer: String,
        tag: String = "",
        nextReviewDate: Date = Date(),
        level: Int = 0,
        interval: Int = 1
    ) {
        self.id = id
        self.question = question
        self.answer = answer
        self.tag = tag
        self.nextReviewDate = nextReviewDate
        self.level = level
        self.interval = interval
    }

    var isDue: Bool {
        nextReviewDate <= Date()
    }
}

/// 卡组：名称、图标（emoji）与卡片列表。
struct FlashcardDeck: Identifiable, Codable {
    var id: UUID
    var name: String
    var emoji: String
    var cards: [FlashcardCard]
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        emoji: String = "📚",
        cards: [FlashcardCard] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.cards = cards
        self.createdAt = createdAt
    }
}

// MARK: - 存储与业务逻辑

/// 抽认卡数据仓：负责增删改查、间隔重复打分、JSON 导入导出与 UserDefaults 持久化。
final class FlashcardStore: ObservableObject {
    @Published var decks: [FlashcardDeck] = []

    private let defaults: UserDefaults
    private let storageKey = "DSHMobile.FlashcardDeck.v1"

    /// 艾宾浩斯简化复习间隔（单位：天）。
    private static let intervals: [Int] = [1, 2, 4, 7, 15, 30, 60]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: 持久化

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([FlashcardDeck].self, from: data) else {
            decks = FlashcardStore.sampleDecks()
            save()
            return
        }
        decks = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(decks) else { return }
        defaults.set(data, forKey: storageKey)
    }

    // MARK: 卡组管理

    @discardableResult
    func addDeck(name: String, emoji: String = "📚") -> UUID {
        let deck = FlashcardDeck(name: name, emoji: emoji)
        decks.append(deck)
        save()
        return deck.id
    }

    func deleteDeck(id: UUID) {
        decks.removeAll { $0.id == id }
        save()
    }

    func renameDeck(id: UUID, name: String) {
        guard let index = decks.firstIndex(where: { $0.id == id }) else { return }
        decks[index].name = name
        save()
    }

    // MARK: 卡片增删改

    func addCard(deckID: UUID, question: String, answer: String, tag: String = "") {
        guard let index = decks.firstIndex(where: { $0.id == deckID }) else { return }
        let card = FlashcardCard(question: question, answer: answer, tag: tag)
        decks[index].cards.append(card)
        save()
    }

    func updateCard(deckID: UUID, cardID: UUID, question: String, answer: String, tag: String = "") {
        guard let di = decks.firstIndex(where: { $0.id == deckID }),
              let ci = decks[di].cards.firstIndex(where: { $0.id == cardID }) else { return }
        decks[di].cards[ci].question = question
        decks[di].cards[ci].answer = answer
        decks[di].cards[ci].tag = tag
        save()
    }

    func deleteCard(deckID: UUID, cardID: UUID) {
        guard let di = decks.firstIndex(where: { $0.id == deckID }) else { return }
        decks[di].cards.removeAll { $0.id == cardID }
        save()
    }

    func deleteCards(deckID: UUID, at offsets: IndexSet) {
        guard let di = decks.firstIndex(where: { $0.id == deckID }) else { return }
        decks[di].cards.remove(atOffsets: offsets)
        save()
    }

    // MARK: 复习与统计

    func deck(withID id: UUID) -> FlashcardDeck? {
        decks.first { $0.id == id }
    }

    func dueCount(in deck: FlashcardDeck) -> Int {
        deck.cards.filter { $0.isDue }.count
    }

    var totalDueCount: Int {
        decks.reduce(0) { $0 + $1.cards.filter { $0.isDue }.count }
    }

    func dueCards(in deck: FlashcardDeck) -> [FlashcardCard] {
        deck.cards.filter { $0.isDue }
    }

    /// 按「认识 / 不认识」调整等级并重排下次复习时间。
    func grade(cardID: UUID, in deckID: UUID, known: Bool) {
        guard let di = decks.firstIndex(where: { $0.id == deckID }),
              let ci = decks[di].cards.firstIndex(where: { $0.id == cardID }) else { return }

        if known {
            decks[di].cards[ci].level = min(decks[di].cards[ci].level + 1, FlashcardStore.intervals.count - 1)
        } else {
            decks[di].cards[ci].level = 0
        }

        let days = FlashcardStore.intervals[decks[di].cards[ci].level]
        decks[di].cards[ci].interval = days
        decks[di].cards[ci].nextReviewDate = Date().addingTimeInterval(Double(days) * 24 * 60 * 60)
        save()
    }

    // MARK: 导入导出

    /// 将所有卡组编码为格式化 JSON 文本，供 ShareLink 分享。
    func exportJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(decks),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }

    /// 从 JSON 文本导入卡组；为避免冲突，导入的卡组与卡片都会分配新 ID。
    @discardableResult
    func importJSON(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8),
              var incoming = try? JSONDecoder().decode([FlashcardDeck].self, from: data) else { return false }
        for i in incoming.indices {
            incoming[i].id = UUID()
            for j in incoming[i].cards.indices {
                incoming[i].cards[j].id = UUID()
            }
        }
        decks.append(contentsOf: incoming)
        save()
        return true
    }

    // MARK: 示例卡组

    private static func sampleDecks() -> [FlashcardDeck] {
        let now = Date()
        func makeCard(_ q: String, _ a: String, _ tag: String) -> FlashcardCard {
            FlashcardCard(question: q, answer: a, tag: tag, nextReviewDate: now)
        }

        return [
            FlashcardDeck(name: "英语单词", emoji: "🔤", cards: [
                makeCard("abandon", "放弃；抛弃", "动词"),
                makeCard("benefit", "益处；有益于", "名词/动词"),
                makeCard("curious", "好奇的；求知欲强的", "形容词"),
                makeCard("diligent", "勤奋的；用功的", "形容词"),
                makeCard("efficient", "效率高的", "形容词")
            ]),
            FlashcardDeck(name: "编程概念", emoji: "💻", cards: [
                makeCard("什么是闭包？", "能够捕获并保存其周围上下文中变量的函数", "Swift"),
                makeCard("ARC 是什么？", "自动引用计数，通过引用计数自动管理内存", "iOS"),
                makeCard("HTTPS 的作用？", "通过 TLS 对通信加密，保障传输安全", "网络"),
                makeCard("什么是时间复杂度？", "算法运行时间随输入规模增长的量级", "算法")
            ]),
            FlashcardDeck(name: "历史上的今天", emoji: "📅", cards: [
                makeCard("1969 年 7 月 20 日", "阿波罗 11 号实现人类首次登月", "科技"),
                makeCard("1879 年 10 月 21 日", "爱迪生展示实用白炽灯", "科技"),
                makeCard("1928 年 9 月 3 日", "弗莱明发现青霉素", "医学"),
                makeCard("1957 年 10 月 4 日", "第一颗人造卫星斯普特尼克 1 号发射", "科技")
            ])
        ]
    }
}
