import Foundation
import SwiftUI

// MARK: - 配置常量

/// 每日灵感卡模块的接口配置与本地存储键。
/// 所有类型都带 DailyInspire 前缀，避免与其他模块全局命名冲突。
enum DailyInspireConfig {
    static let baseURL = "https://api.apisfreellm.com/v1"
    static let chatCompletionsPath = "/chat/completions"
    static let apiKey = "free"
    static let model = "free-ai"
    static let storageKey = "DailyInspire.Store.v1"
    static let requestTimeout: TimeInterval = 18
    static let maxHistoryCount = 40
    static let allCategoryLabel = "全部分类"
}

// MARK: - 语录分类

/// 本地语录库的四大分类。
enum DailyInspireCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case motivation = "励志"
    case philosophy = "哲思"
    case creation = "创作"
    case life = "生活"

    var id: String { return rawValue }

    var symbolName: String {
        switch self {
        case .motivation: return "flame.fill"
        case .philosophy: return "brain.head.profile"
        case .creation: return "paintbrush.fill"
        case .life: return "leaf.fill"
        }
    }

    var accentHex: String {
        switch self {
        case .motivation: return "FF8A5B"
        case .philosophy: return "7C8CFF"
        case .creation: return "C07BFF"
        case .life: return "3FBF9F"
        }
    }

    var summary: String {
        switch self {
        case .motivation: return "给自己一点向前的力气"
        case .philosophy: return "停下来，想一想"
        case .creation: return "点亮灵感的火花"
        case .life: return "把日常过成喜欢的样子"
        }
    }
}

// MARK: - 心情

/// 心情匹配推荐所用的心情枚举。
enum DailyInspireMood: String, Codable, CaseIterable, Identifiable, Hashable {
    case calm = "平静"
    case happy = "开心"
    case down = "低落"
    case anxious = "焦虑"
    case tired = "疲惫"
    case driven = "干劲"

    var id: String { return rawValue }

    var symbolName: String {
        switch self {
        case .calm: return "waveform.path.ecg"
        case .happy: return "sun.max.fill"
        case .down: return "cloud.rain.fill"
        case .anxious: return "wind"
        case .tired: return "moon.zzz.fill"
        case .driven: return "bolt.fill"
        }
    }

    /// 该心情优先匹配的语录分类。
    var preferredCategories: [DailyInspireCategory] {
        switch self {
        case .calm: return [.philosophy, .life]
        case .happy: return [.life, .creation]
        case .down: return [.motivation, .life]
        case .anxious: return [.philosophy, .life]
        case .tired: return [.life, .philosophy]
        case .driven: return [.motivation, .creation]
        }
    }

    /// 心情附带的关怀提示。
    var advice: String {
        switch self {
        case .calm: return "心静时，适合读一句有重量的话。"
        case .happy: return "好心情值得被认真记录。"
        case .down: return "慢一点没关系，先照顾好自己。"
        case .anxious: return "先做一次深呼吸，再看这张卡。"
        case .tired: return "允许自己休息，也是一种前进。"
        case .driven: return "趁热打铁，把劲头用在重要的事上。"
        }
    }
}

// MARK: - 语录模型

/// 一条可持久化的灵感语录。
struct DailyInspireQuote: Identifiable, Codable, Hashable {
    var id: String
    var text: String
    var author: String
    var category: DailyInspireCategory
    var tag: String

    /// 用于卡片展示的短标签拼接。
    var metaLine: String {
        return "\(category.rawValue) · \(tag)"
    }

    /// 是否像是一条 AI 定制语。
    var isCustom: Bool { return author == "AI 定制" }
}

/// 灵感卡的来源类型。
enum DailyInspireSource: String, Codable {
    case daily
    case random
    case mood
    case ai

    var label: String {
        switch self {
        case .daily: return "每日一签"
        case .random: return "随机抽取"
        case .mood: return "心情匹配"
        case .ai: return "AI 定制"
        }
    }

    var symbolName: String {
        switch self {
        case .daily: return "calendar.badge.clock"
        case .random: return "shuffle"
        case .mood: return "heart.fill"
        case .ai: return "sparkles"
        }
    }
}

/// 一条抽取历史记录。
struct DailyInspireHistoryEntry: Identifiable, Codable, Hashable {
    var id: UUID
    var quote: DailyInspireQuote
    var source: DailyInspireSource
    var mood: DailyInspireMood
    var createdAt: Date

    init(id: UUID = UUID(),
         quote: DailyInspireQuote,
         source: DailyInspireSource,
         mood: DailyInspireMood,
         createdAt: Date = Date()) {
        self.id = id
        self.quote = quote
        self.source = source
        self.mood = mood
        self.createdAt = createdAt
    }

    /// 历史列表里的时间描述。
    var timeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: createdAt)
    }
}

/// 网络请求失败原因，遵循 Error 协议，避免用 String 冒充 Error。
enum DailyInspireFetchError: Error {
    case invalidURL
    case serializationFailed
    case httpStatus(Int)
    case emptyResponse
    case transport(String)
    case api(String)

    var text: String {
        switch self {
        case .invalidURL:
            return "接口地址无效"
        case .serializationFailed:
            return "请求体序列化失败"
        case .httpStatus(let code):
            return "服务器返回 HTTP \(code)"
        case .emptyResponse:
            return "接口没有返回可用内容"
        case .transport(let message):
            return message
        case .api(let message):
            return "接口提示：\(message)"
        }
    }
}

/// 写入 UserDefaults 的完整持久化结构。
struct DailyInspireStore: Codable {
    var favorites: [DailyInspireQuote] = []
    var history: [DailyInspireHistoryEntry] = []
    var current: DailyInspireQuote? = nil
    var selectedCategory: DailyInspireCategory? = nil
    var currentMood: DailyInspireMood = .calm
    var showFavoritesOnly: Bool = false
    var aiEnabled: Bool = true
    var customPrompt: String = ""
    var lastDailyKey: String = ""
}

// MARK: - 本地语录库（60+ 条，四类）

/// 内置语录库：励志 / 哲思 / 创作 / 生活，每类 16 条，共 64 条。
enum DailyInspireLibrary {
    static let allQuotes: [DailyInspireQuote] = {
        let raw: [DailyInspireCategory: [(String, String)]] = [
            .motivation: [
                ("星光不问赶路人，时光不负有心人。", "佚名"),
                ("你今天的努力，是明天幸运的伏笔。", "佚名"),
                ("越努力，越幸运；越坚持，越接近。", "佚名"),
                ("种一棵树最好的时间是十年前，其次是现在。", "谚语"),
                ("所有的惊艳，都来自长久的准备。", "佚名"),
                ("不为失败找借口，只为成功找方法。", "佚名"),
                ("今天流下的汗水，会变成明天的徽章。", "佚名"),
                ("你远比自己想象的要坚强。", "佚名"),
                ("每一步都算数，哪怕走得很慢。", "佚名"),
                ("山再高，往上爬，总能登顶。", "佚名"),
                ("别让昨天的遗憾，占用今天的篇幅。", "佚名"),
                ("自律给你真正的自由。", "佚名"),
                ("把今天过好，明天自然明朗。", "佚名"),
                ("追光的人，终会身披万丈光芒。", "佚名"),
                ("没有人随随便便成功，但坚持会让你靠近。", "佚名"),
                ("你只管努力，剩下的交给时间。", "佚名")
            ],
            .philosophy: [
                ("未经审视的人生，不值得过。", "苏格拉底"),
                ("人不能两次踏进同一条河流。", "赫拉克利特"),
                ("我思，故我在。", "笛卡尔"),
                ("人生而自由，却无往不在枷锁之中。", "卢梭"),
                ("重要的不是你遭遇了什么，而是你记住了什么。", "马尔克斯"),
                ("我们都在阴沟里，但仍有人仰望星空。", "王尔德"),
                ("认识你自己。", "德尔斐神谕"),
                ("凡杀不死我的，必使我更强大。", "尼采"),
                ("人生如逆旅，我亦是行人。", "苏轼"),
                ("一切有为法，如梦幻泡影。", "金刚经"),
                ("知道自己的无知，是最大的智慧。", "苏格拉底"),
                ("我们无法选择风的方向，却能调整帆的角度。", "佚名"),
                ("幸福与不幸，取决于我们自己。", "亚里士多德"),
                ("时间是最公正的裁判。", "佚名"),
                ("当你凝视深渊时，深渊也在凝视你。", "尼采"),
                ("万物皆有裂痕，那是光照进来的地方。", "莱昂纳德·科恩")
            ],
            .creation: [
                ("创作，是把混乱整理成秩序。", "佚名"),
                ("灵感偏爱有准备的大脑。", "佚名"),
                ("先完成，再完美。", "佚名"),
                ("每个伟大的作品，都始于一个微小的念头。", "佚名"),
                ("写作，是把思考钉在纸上。", "佚名"),
                ("限制，是创造力的母亲。", "佚名"),
                ("好的作品，会自己说话。", "佚名"),
                ("模仿是学习的起点，创造才是终点。", "佚名"),
                ("把感受写下来，它才真正属于你。", "佚名"),
                ("留白，也是一种表达。", "佚名"),
                ("不要等灵感来了再动笔，动笔灵感才会来。", "佚名"),
                ("风格，是你反复选择的结果。", "佚名"),
                ("用最简单的形式，装最深的情感。", "佚名"),
                ("修改，是写作真正的开始。", "佚名"),
                ("好奇心，是创作最好的燃料。", "佚名"),
                ("作品完成那天，作者就该退场。", "佚名")
            ],
            .life: [
                ("认真生活，就是最好的修行。", "佚名"),
                ("一屋不扫，何以扫天下。", "佚名"),
                ("慢下来，才能看见生活的纹理。", "佚名"),
                ("把日子过成诗，需要一点松弛感。", "佚名"),
                ("好好吃饭，好好睡觉，是治愈的开始。", "佚名"),
                ("生活的答案，往往藏在小事里。", "佚名"),
                ("愿你出走半生，归来仍是少年。", "佚名"),
                ("心有猛虎，细嗅蔷薇。", "萨松"),
                ("所谓岁月静好，是有人替你负重前行。", "佚名"),
                ("把复杂的事情，简单地过。", "佚名"),
                ("每一步日常，都是生命的现场。", "佚名"),
                ("给生活留一点空白，惊喜才有地方落脚。", "佚名"),
                ("温柔地对待世界，也温柔地对待自己。", "佚名"),
                ("干净的语言，清净的心。", "佚名"),
                ("幸福不是拥有很多，而是计较很少。", "佚名"),
                ("今天，也要好好和自己打招呼。", "佚名")
            ]
        ]

        var result: [DailyInspireQuote] = []
        for category in DailyInspireCategory.allCases {
            let tag = DailyInspireLibrary.tagName(for: category)
            let pairs = raw[category] ?? []
            for (index, pair) in pairs.enumerated() {
                let quote = DailyInspireQuote(id: "\(category.rawValue)-\(index)",
                                              text: pair.0,
                                              author: pair.1,
                                              category: category,
                                              tag: tag)
                result.append(quote)
            }
        }
        return result
    }()

    /// 每个分类的检索标签。
    static func tagName(for category: DailyInspireCategory) -> String {
        switch category {
        case .motivation: return "成长"
        case .philosophy: return "思考"
        case .creation: return "灵感"
        case .life: return "日常"
        }
    }

    /// 按分类取语录；传入 nil 表示全部。
    static func quotes(in category: DailyInspireCategory?) -> [DailyInspireQuote] {
        guard let category = category else { return allQuotes }
        return allQuotes.filter { $0.category == category }
    }

    /// 按 id 找回一条语录（本地库内）。
    static func quote(withID id: String) -> DailyInspireQuote? {
        return allQuotes.first { $0.id == id }
    }

    static var totalCount: Int { return allQuotes.count }
}

// MARK: - 核心状态管理

/// 每日灵感卡核心：每日一签（按日期确定性）、随机抽取、心情匹配、收藏、分享文本、AI 定制与降级。
/// 所有会修改 @Published 状态的方法都标注 @MainActor，保证主线程更新。
final class DailyInspireCore: ObservableObject {

    // MARK: 输入与选项

    /// 当前展示的灵感卡。
    @Published private(set) var currentQuote: DailyInspireQuote = DailyInspireLibrary.allQuotes[0]
    /// 随机抽取的分类过滤；nil 表示全部。
    @Published var selectedCategory: DailyInspireCategory? = nil
    /// 当前心情，驱动心情匹配推荐。
    @Published var currentMood: DailyInspireMood = .calm
    /// 是否仅显示收藏。
    @Published var showFavoritesOnly: Bool = false
    /// 是否允许 AI 定制。
    @Published var aiEnabled: Bool = true
    /// AI 定制的自定义主题输入。
    @Published var customPrompt: String = ""
    /// 面向用户的状态与降级提示。
    @Published var statusMessage: String = ""

    // MARK: 只读输出

    /// 收藏的语录。
    @Published private(set) var favorites: [DailyInspireQuote] = []
    /// 抽取历史（倒序）。
    @Published private(set) var history: [DailyInspireHistoryEntry] = []
    /// 今天的每日一签（按日期确定性）。
    @Published private(set) var dailyQuote: DailyInspireQuote = DailyInspireLibrary.allQuotes[0]
    /// 是否正在生成 AI 定制语。
    @Published private(set) var isGenerating: Bool = false
    /// 当前日期键，用于判断是否需要刷新每日一签。
    @Published private(set) var lastDailyKey: String = ""

    /// 单例。
    static let shared = DailyInspireCore()

    private init() {
        load()
        recomputeDailyQuote()
        let key = DailyInspireCore.dateKey(for: Date())
        if lastDailyKey != key {
            lastDailyKey = key
            currentQuote = dailyQuote
            record(dailyQuote, source: .daily)
            save()
        }
    }

    // MARK: - 持久化

    /// 从 UserDefaults 读取状态。
    private func load() {
        guard let data = UserDefaults.standard.data(forKey: DailyInspireConfig.storageKey),
              let decoded = try? JSONDecoder().decode(DailyInspireStore.self, from: data) else {
            return
        }
        favorites = decoded.favorites
        history = decoded.history
        if let current = decoded.current { currentQuote = current }
        selectedCategory = decoded.selectedCategory
        currentMood = decoded.currentMood
        showFavoritesOnly = decoded.showFavoritesOnly
        aiEnabled = decoded.aiEnabled
        customPrompt = decoded.customPrompt
        lastDailyKey = decoded.lastDailyKey
    }

    /// 将当前状态写回 UserDefaults。
    func save() {
        let store = DailyInspireStore(favorites: favorites,
                                      history: history,
                                      current: currentQuote,
                                      selectedCategory: selectedCategory,
                                      currentMood: currentMood,
                                      showFavoritesOnly: showFavoritesOnly,
                                      aiEnabled: aiEnabled,
                                      customPrompt: customPrompt,
                                      lastDailyKey: lastDailyKey)
        guard let data = try? JSONEncoder().encode(store) else { return }
        UserDefaults.standard.set(data, forKey: DailyInspireConfig.storageKey)
    }

    // MARK: - 派生数据

    /// 当前心情下、按日期稳定排序的推荐语录。
    var moodRecommendations: [DailyInspireQuote] {
        return recommendedQuotes(for: currentMood)
    }

    /// 当前分类下的语录数量。
    var categoryQuoteCount: Int {
        return DailyInspireLibrary.quotes(in: selectedCategory).count
    }

    var favoriteCount: Int { return favorites.count }
    var historyCount: Int { return history.count }
    var libraryCount: Int { return DailyInspireLibrary.totalCount }

    /// 当前卡片是否已被收藏。
    func isFavorite(_ quote: DailyInspireQuote) -> Bool {
        return favorites.contains { $0.id == quote.id }
    }

    /// 分享文本。
    var currentShareText: String {
        return "「\(currentQuote.text)」— \(currentQuote.author)（DSHMobile 每日灵感卡）"
    }

    // MARK: - 日期确定性与抽取

    /// 稳定的日期键 yyyy-MM-dd。
    static func dateKey(for date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 2000
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// FNV-1a 64 位哈希：同样的输入永远得到同样的结果，用于每日一签。
    static func dailySeed(for key: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return hash
    }

    /// 按日期与分类确定性地取一条语录。
    static func dailyQuote(for date: Date, category: DailyInspireCategory?) -> DailyInspireQuote {
        let pool = DailyInspireLibrary.quotes(in: category)
        guard !pool.isEmpty else { return DailyInspireLibrary.allQuotes[0] }
        let seed = dailySeed(for: dateKey(for: date))
        let index = Int(seed % UInt64(pool.count))
        return pool[index]
    }

    /// 重新计算今日一签。
    private func recomputeDailyQuote() {
        dailyQuote = DailyInspireCore.dailyQuote(for: Date(), category: selectedCategory)
    }

    /// 按心情推荐若干条语录，同一天同一心情结果稳定。
    func recommendedQuotes(for mood: DailyInspireMood) -> [DailyInspireQuote] {
        let preferred = mood.preferredCategories
        let pool = DailyInspireLibrary.allQuotes.filter { preferred.contains($0.category) }
        guard !pool.isEmpty else { return [] }
        let seed = DailyInspireCore.dailySeed(for: DailyInspireCore.dateKey(for: Date()) + mood.rawValue)
        var cursor = Int(seed % UInt64(pool.count))
        var used = Set<String>()
        var result: [DailyInspireQuote] = []
        for _ in 0..<pool.count {
            let quote = pool[cursor % pool.count]
            if used.insert(quote.id).inserted {
                result.append(quote)
            }
            cursor += 1
            if result.count >= 6 { break }
        }
        return result
    }

    /// 插入一条抽取历史并限制长度。
    private func record(_ quote: DailyInspireQuote, source: DailyInspireSource) {
        let entry = DailyInspireHistoryEntry(quote: quote,
                                              source: source,
                                              mood: currentMood)
        history.insert(entry, at: 0)
        if history.count > DailyInspireConfig.maxHistoryCount {
            history = Array(history.prefix(DailyInspireConfig.maxHistoryCount))
        }
    }

    /// 应用一张卡片：更新当前卡、写历史、持久化。
    @MainActor
    private func apply(_ quote: DailyInspireQuote, source: DailyInspireSource) {
        currentQuote = quote
        record(quote, source: source)
        save()
    }

    // MARK: - 交互动作

    /// 切换当前分类，并同步刷新每日一签。
    @MainActor
    func selectCategory(_ category: DailyInspireCategory?) {
        selectedCategory = category
        recomputeDailyQuote()
        save()
    }

    /// 切换心情。
    @MainActor
    func selectMood(_ mood: DailyInspireMood) {
        currentMood = mood
        statusMessage = mood.advice
        save()
    }

    /// 随机抽取一条（尽量避开当前卡片）。
    @MainActor
    func drawRandom() {
        let pool = DailyInspireLibrary.quotes(in: selectedCategory)
        guard !pool.isEmpty else { return }
        var picked = pool.randomElement() ?? pool[0]
        if pool.count > 1, picked.id == currentQuote.id {
            picked = pool.randomElement() ?? picked
        }
        apply(picked, source: .random)
    }

    /// 回到今天的每日一签。
    @MainActor
    func showDailyQuote() {
        recomputeDailyQuote()
        apply(dailyQuote, source: .daily)
    }

    /// 采用某条心情推荐。
    @MainActor
    func applyMoodRecommendation(_ quote: DailyInspireQuote) {
        apply(quote, source: .mood)
    }

    /// 采用某条语录库条目。
    @MainActor
    func applyLibraryQuote(_ quote: DailyInspireQuote) {
        apply(quote, source: .random)
    }

    /// 收藏/取消收藏当前卡片，返回操作后的收藏状态。
    @MainActor
    @discardableResult
    func toggleFavorite(_ quote: DailyInspireQuote) -> Bool {
        if let index = favorites.firstIndex(where: { $0.id == quote.id }) {
            favorites.remove(at: index)
            save()
            return false
        }
        favorites.insert(quote, at: 0)
        save()
        return true
    }

    /// 删除指定收藏。
    @MainActor
    func removeFavorite(id: String) {
        favorites.removeAll { $0.id == id }
        save()
    }

    /// 删除指定历史。
    @MainActor
    func removeHistory(id: UUID) {
        history.removeAll { $0.id == id }
        save()
    }

    /// 清空历史。
    @MainActor
    func clearHistory() {
        history.removeAll()
        save()
    }

    // MARK: - AI 定制灵感（失败降级本地，绝不崩）

    /// 生成一条定制灵感：联网成功用 AI 结果，失败则降级为本地随机语录。
    @MainActor
    func generateCustomInspiration() async {
        guard aiEnabled else {
            statusMessage = "AI 定制已关闭，已为你抽取一条本地语录"
            drawRandom()
            return
        }
        isGenerating = true
        statusMessage = "正在生成定制灵感…"
        let prompt = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = await DailyInspireCore.requestInspiration(prompt: prompt,
                                                              mood: currentMood,
                                                              category: selectedCategory)
        isGenerating = false
        switch result {
        case .success(let text):
            let quote = DailyInspireQuote(id: "AI-" + UUID().uuidString,
                                          text: text,
                                          author: "AI 定制",
                                          category: selectedCategory ?? .life,
                                          tag: currentMood.rawValue)
            apply(quote, source: .ai)
            statusMessage = "AI 定制灵感已生成"
        case .failure(let error):
            drawRandom()
            statusMessage = "AI 生成失败，已降级本地语录：\(error.text)"
        }
    }

    // MARK: - 网络层（纯静态，在主线程之外完成）

    /// 构造给匿名接口的提示词。
    private static func buildUserContent(prompt: String,
                                         mood: DailyInspireMood,
                                         category: DailyInspireCategory?) -> String {
        let moodPart = "适合「\(mood.rawValue)」心情"
        let categoryPart: String
        if let category = category {
            categoryPart = "，主题偏「\(category.rawValue)」"
        } else {
            categoryPart = ""
        }
        if prompt.isEmpty {
            return "请写一句\(moodPart)\(categoryPart)的中文灵感短句，20 字以内，温暖有力。"
        }
        return "围绕「\(prompt)」，写一句\(moodPart)\(categoryPart)的中文灵感短句，20 字以内，温暖有力。"
    }

    /// 调用匿名 chat/completions 接口，返回纯文本结果或错误。
    private static func requestInspiration(prompt: String,
                                           mood: DailyInspireMood,
                                           category: DailyInspireCategory?) async -> Result<String, DailyInspireFetchError> {
        let endpoint = DailyInspireConfig.baseURL + DailyInspireConfig.chatCompletionsPath
        guard let url = URL(string: endpoint) else { return .failure(.invalidURL) }

        let body: [String: Any] = [
            "model": DailyInspireConfig.model,
            "messages": [
                ["role": "system", "content": "你是 DSHMobile 的灵感卡文案助手。只输出一句简洁、温暖、有力量的中文短句，不要解释、不要引号、不超过 20 个字。"],
                ["role": "user", "content": buildUserContent(prompt: prompt, mood: mood, category: category)]
            ],
            "stream": false,
            "temperature": 0.9
        ]
        guard let json = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure(.serializationFailed)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = DailyInspireConfig.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(DailyInspireConfig.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = json

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                return .failure(.httpStatus(http.statusCode))
            }
            return parseInspiration(data: data)
        } catch {
            return .failure(.transport(friendlyTransportMessage(for: error)))
        }
    }

    /// 解析接口返回，兼容 content 为字符串或分段数组。
    private static func parseInspiration(data: Data) -> Result<String, DailyInspireFetchError> {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(.emptyResponse)
        }
        if let errorObject = object["error"] as? [String: Any],
           let message = errorObject["message"] as? String {
            return .failure(.api(message))
        } else if let message = object["error"] as? String {
            return .failure(.api(message))
        }
        guard let choices = object["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            return .failure(.emptyResponse)
        }
        let text = extractContent(from: message["content"])
        let cleaned = sanitize(text)
        guard !cleaned.isEmpty else { return .failure(.emptyResponse) }
        return .success(cleaned)
    }

    /// 兼容 content 为 String 或 [{ "type": "text", "text": "..." }]。
    private static func extractContent(from value: Any?) -> String {
        if let text = value as? String { return text }
        if let parts = value as? [[String: Any]] {
            var pieces: [String] = []
            for part in parts {
                if let text = part["text"] as? String { pieces.append(text) }
                else if let text = part["content"] as? String { pieces.append(text) }
            }
            return pieces.joined(separator: "\n")
        }
        return ""
    }

    /// 清洗生成文本：去首尾引号与空白，限制长度，避免出现多句。
    private static func sanitize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let quoteCharacters = CharacterSet(charactersIn: "\"“”'‘’「」《》")
        text = text.trimmingCharacters(in: quoteCharacters)
        if let newline = text.firstIndex(of: "\n") {
            text = String(text[..<newline])
        }
        if text.count > 60 {
            text = String(text.prefix(60))
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 把系统网络错误翻译成用户可读提示。
    private static func friendlyTransportMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            if nsError.code == URLError.Code.timedOut.rawValue { return "网络超时" }
            if nsError.code == URLError.Code.notConnectedToInternet.rawValue { return "当前无网络连接" }
            if nsError.code == URLError.Code.cannotFindHost.rawValue { return "无法连接服务器" }
            return "网络请求失败"
        }
        return "请求发生异常"
    }
}
