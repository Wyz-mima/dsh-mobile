import Foundation
// MARK: - 模型
enum PoetryDeckCardKind: String, Codable, Hashable {
    case poem
    case idiom
}
/// 统一卡片模型：诗词与成语共用六个字段。
/// 诗词 -> 标题/作者/朝代/正文/赏析/标签
/// 成语 -> 成语/拼音/释义/出处/例句/近义反义
struct PoetryDeckCard: Identifiable, Codable, Hashable {
    let id: UUID
    var kind: PoetryDeckCardKind
    var title: String
    var author: String
    var dynasty: String
    var body: String
    var appreciation: String
    var tags: [String]
    init(id: UUID = UUID(),
         kind: PoetryDeckCardKind,
         title: String,
         author: String,
         dynasty: String,
         body: String,
         appreciation: String,
         tags: [String]) {
        self.id = id
        self.kind = kind
        self.title = title
        self.author = author
        self.dynasty = dynasty
        self.body = body
        self.appreciation = appreciation
        self.tags = tags
    }
}
struct PoetryDeckStat: Codable, Hashable {
    var attempts: Int = 0
    var correct: Int = 0
}
struct PoetryDeckFillTask {
    let card: PoetryDeckCard
    let prompt: String
    let answer: String
    let hint: String
}
// MARK: - 示例数据（8 诗 + 7 成语）
enum PoetryDeckSamples {
    static let cards: [PoetryDeckCard] = [
        PoetryDeckCard(kind: .poem, title: "静夜思", author: "李白", dynasty: "唐",
                       body: "床前明月光，疑是地上霜。举头望明月，低头思故乡。",
                       appreciation: "以明白如话的语言写游子思乡之情。月光与霜的错觉，举起与低下的动作，把乡愁写得真切动人。",
                       tags: ["唐诗", "思乡", "写景"]),
        PoetryDeckCard(kind: .poem, title: "春晓", author: "孟浩然", dynasty: "唐",
                       body: "春眠不觉晓，处处闻啼鸟。夜来风雨声，花落知多少。",
                       appreciation: "从听觉写春晨，由喜春转为惜春。末句一问，流露对落花的淡淡怜惜，意境清新自然。",
                       tags: ["唐诗", "写景", "春天"]),
        PoetryDeckCard(kind: .poem, title: "登高", author: "杜甫", dynasty: "唐",
                       body: "风急天高猿啸哀，渚清沙白鸟飞回。无边落木萧萧下，不尽长江滚滚来。万里悲秋常作客，百年多病独登台。艰难苦恨繁霜鬓，潦倒新停浊酒杯。",
                       appreciation: "被称为“古今七律第一”。前四句写景阔大苍凉，后四句抒情沉郁顿挫，身世之悲与家国之痛交融。",
                       tags: ["唐诗", "写景", "抒情"]),
        PoetryDeckCard(kind: .poem, title: "登鹳雀楼", author: "王之涣", dynasty: "唐",
                       body: "白日依山尽，黄河入海流。欲穷千里目，更上一层楼。",
                       appreciation: "前两句写登楼所见，气象雄浑；后两句转入说理，寓意站得高才能看得远，富有哲理。",
                       tags: ["唐诗", "写景", "哲理"]),
        PoetryDeckCard(kind: .poem, title: "相思", author: "王维", dynasty: "唐",
                       body: "红豆生南国，春来发几枝。愿君多采撷，此物最相思。",
                       appreciation: "借红豆寄托相思，语浅情深。又名《江上赠李龟年》，是咏相思的绝唱。",
                       tags: ["唐诗", "抒情", "相思"]),
        PoetryDeckCard(kind: .poem, title: "江雪", author: "柳宗元", dynasty: "唐",
                       body: "千山鸟飞绝，万径人踪灭。孤舟蓑笠翁，独钓寒江雪。",
                       appreciation: "以极简笔墨勾勒寒江雪景，烘托孤傲清高的渔翁形象，寄托诗人贬谪后的孤寂与坚守。",
                       tags: ["唐诗", "写景", "抒情"]),
        PoetryDeckCard(kind: .poem, title: "悯农", author: "李绅", dynasty: "唐",
                       body: "锄禾日当午，汗滴禾下土。谁知盘中餐，粒粒皆辛苦。",
                       appreciation: "语言朴实却震撼人心，写农民劳作艰辛，告诫人们珍惜粮食，体现深切的人文关怀。",
                       tags: ["唐诗", "田园", "哲理"]),
        PoetryDeckCard(kind: .poem, title: "绝句", author: "杜甫", dynasty: "唐",
                       body: "两个黄鹂鸣翠柳，一行白鹭上青天。窗含西岭千秋雪，门泊东吴万里船。",
                       appreciation: "四句四景，色彩明丽，对仗工整。由近及远，动静结合，展现春日生机与开阔胸襟。",
                       tags: ["唐诗", "写景", "春天"]),
        PoetryDeckCard(kind: .idiom, title: "画蛇添足", author: "huà shé tiān zú", dynasty: "《战国策·齐策二》",
                       body: "画蛇时给蛇添上脚。比喻做了多余的事，非但无益，反而不合适。",
                       appreciation: "这篇文章已经很完整了，再加一段就是画蛇添足。",
                       tags: ["寓言", "成语", "哲理"]),
        PoetryDeckCard(kind: .idiom, title: "守株待兔", author: "shǒu zhū dài tù", dynasty: "《韩非子·五蠹》",
                       body: "比喻死守狭隘经验，不知变通，或妄想不劳而获。",
                       appreciation: "学习不能守株待兔，要主动进取，勤于思考。",
                       tags: ["寓言", "成语", "哲理"]),
        PoetryDeckCard(kind: .idiom, title: "亡羊补牢", author: "wáng yáng bǔ láo", dynasty: "《战国策·楚策》",
                       body: "羊逃跑了再去修补羊圈还不算晚。比喻出了问题后想办法补救，可防止继续受损失。",
                       appreciation: "虽然这次考砸了，但亡羊补牢，为时未晚。",
                       tags: ["寓言", "成语", "劝勉"]),
        PoetryDeckCard(kind: .idiom, title: "掩耳盗铃", author: "yǎn ěr dào líng", dynasty: "《吕氏春秋·自知》",
                       body: "偷铃怕别人听见而捂住自己的耳朵。比喻自己欺骗自己。",
                       appreciation: "考试作弊就像掩耳盗铃，最终害的是自己。",
                       tags: ["寓言", "成语", "讽刺"]),
        PoetryDeckCard(kind: .idiom, title: "井底之蛙", author: "jǐng dǐ zhī wā", dynasty: "《庄子·秋水》",
                       body: "井底的蛙只能看到井口那么大的一块天。比喻见识狭窄的人。",
                       appreciation: "我们要多读书多出行，免得成为井底之蛙。",
                       tags: ["寓言", "成语", "讽刺"]),
        PoetryDeckCard(kind: .idiom, title: "胸有成竹", author: "xiōng yǒu chéng zhú", dynasty: "宋·苏轼《文与可画筼筜谷偃竹记》",
                       body: "原指画竹前心里已有竹的形象。后比喻做事之前已经拿定主意。",
                       appreciation: "经过充分准备，他对这次比赛胸有成竹。",
                       tags: ["成语", "褒义", "劝勉"]),
        PoetryDeckCard(kind: .idiom, title: "一鸣惊人", author: "yī míng jīng rén", dynasty: "《史记·滑稽列传》",
                       body: "比喻平时没有突出表现，一下子做出惊人的成绩。",
                       appreciation: "他平时默默无闻，这次竞赛却一鸣惊人。",
                       tags: ["成语", "褒义", "励志"])
    ]
}
// MARK: - AI 赏析（匿名 API + 本地降级）
func poetryDeckLocalAppreciation(_ card: PoetryDeckCard) -> String {
    switch card.kind {
    case .poem:
        return "《\(card.title)》是\(card.dynasty)代诗人\(card.author)的作品。全诗以凝练的语言描绘景象，情景交融，意境深远。\(card.body) 读来朗朗上口，余味悠长，体现了古典诗词独有的韵律与美感。"
    case .idiom:
        return "“\(card.title)”（\(card.author)）出自\(card.dynasty)。释义：\(card.body) 例句：\(card.appreciation) 这个成语以简洁的形式承载了深刻的道理，是使用频率很高的固定短语。"
    }
}
func poetryDeckGenerateAppreciation(_ card: PoetryDeckCard) async -> String {
    let prompt: String
    switch card.kind {
    case .poem:
        prompt = "请用中文赏析诗词《\(card.title)》（\(card.dynasty)·\(card.author)），结合诗句谈谈意境与情感，100字以内：\(card.body)"
    case .idiom:
        prompt = "请用中文讲解成语“\(card.title)”的意思、出处和使用场景，并给出一个例句，100字以内。"
    }
    guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
        return poetryDeckLocalAppreciation(card)
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = 15
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
    let payload: [String: Any] = [
        "model": "free-ai",
        "key": "free",
        "messages": [["role": "user", "content": prompt]]
    ]
    request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
    do {
        let (data, _) = try await URLSession.shared.data(for: request)
        if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = object["choices"] as? [[String: Any]],
           let first = choices.first,
           let message = first["message"] as? [String: Any],
           let content = message["content"] as? String,
           !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return content
        }
    } catch {
        return poetryDeckLocalAppreciation(card)
    }
    return poetryDeckLocalAppreciation(card)
}
// MARK: - Store
@MainActor
final class PoetryDeckStore: ObservableObject {
    @Published var cards: [PoetryDeckCard] = []
    @Published var favoriteIDs: Set<String> = []
    @Published var masteredIDs: Set<String> = []
    @Published var reviewStats: [String: PoetryDeckStat] = [:]
    @Published var fillStats: [String: PoetryDeckStat] = [:]
    @Published var rememberedDays: Set<String> = []
    @Published var selectedTag: String? = nil
    @Published var aiText: String = ""
    @Published var isGeneratingAI: Bool = false
    private enum Key {
        static let cards = "poetrydeck.cards.v1"
        static let favorites = "poetrydeck.favorites.v1"
        static let mastered = "poetrydeck.mastered.v1"
        static let review = "poetrydeck.review.v1"
        static let fill = "poetrydeck.fill.v1"
        static let days = "poetrydeck.days.v1"
    }
    @MainActor
    init() {
        cards = Self.load([PoetryDeckCard].self, Key.cards) ?? PoetryDeckSamples.cards
        favoriteIDs = Self.load(Set<String>.self, Key.favorites) ?? []
        masteredIDs = Self.load(Set<String>.self, Key.mastered) ?? []
        reviewStats = Self.load([String: PoetryDeckStat].self, Key.review) ?? [:]
        fillStats = Self.load([String: PoetryDeckStat].self, Key.fill) ?? [:]
        rememberedDays = Self.load(Set<String>.self, Key.days) ?? []
        saveAll()
    }
    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    private static func write<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
    func saveAll() {
        Self.write(cards, Key.cards)
        Self.write(favoriteIDs, Key.favorites)
        Self.write(masteredIDs, Key.mastered)
        Self.write(reviewStats, Key.review)
        Self.write(fillStats, Key.fill)
        Self.write(rememberedDays, Key.days)
    }
    private func cardKey(_ card: PoetryDeckCard) -> String { card.id.uuidString }
    func isFavorite(_ card: PoetryDeckCard) -> Bool { favoriteIDs.contains(cardKey(card)) }
    func isMastered(_ card: PoetryDeckCard) -> Bool { masteredIDs.contains(cardKey(card)) }
    func toggleFavorite(_ card: PoetryDeckCard) {
        let k = cardKey(card)
        if favoriteIDs.contains(k) { favoriteIDs.remove(k) } else { favoriteIDs.insert(k) }
        saveAll()
    }
    func toggleMastered(_ card: PoetryDeckCard) {
        let k = cardKey(card)
        if masteredIDs.contains(k) { masteredIDs.remove(k) } else { masteredIDs.insert(k) }
        saveAll()
    }
    func master(_ card: PoetryDeckCard) {
        masteredIDs.insert(cardKey(card))
        saveAll()
    }
    func addCard(_ card: PoetryDeckCard) {
        cards.append(card)
        saveAll()
    }
    func updateCard(_ card: PoetryDeckCard) {
        if let i = cards.firstIndex(where: { $0.id == card.id }) { cards[i] = card }
        saveAll()
    }
    func deleteCard(_ card: PoetryDeckCard) {
        let k = cardKey(card)
        cards.removeAll { $0.id == card.id }
        favoriteIDs.remove(k)
        masteredIDs.remove(k)
        reviewStats.removeValue(forKey: k)
        fillStats.removeValue(forKey: k)
        saveAll()
    }
    func allTags() -> [String] {
        var set = Set<String>()
        for card in cards { for tag in card.tags { set.insert(tag) } }
        return set.sorted()
    }
    func filteredCards(search: String) -> [PoetryDeckCard] {
        var result = cards
        if let tag = selectedTag { result = result.filter { $0.tags.contains(tag) } }
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            result = result.filter { card in
                card.title.localizedCaseInsensitiveContains(query) ||
                card.author.localizedCaseInsensitiveContains(query) ||
                card.body.localizedCaseInsensitiveContains(query) ||
                card.appreciation.localizedCaseInsensitiveContains(query)
            }
        }
        return result
    }
    func unmasteredCards() -> [PoetryDeckCard] {
        cards.filter { !masteredIDs.contains(cardKey($0)) }
    }
    func dateKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    /// 按日期确定性选择当天卡片（同一天恒定）。
    func dailyCard(_ date: Date) -> PoetryDeckCard? {
        guard !cards.isEmpty else { return nil }
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let seed = (parts.year ?? 0) * 372 + (parts.month ?? 0) * 31 + (parts.day ?? 0)
        return cards[abs(seed) % cards.count]
    }
    func isRememberedToday(_ date: Date = Date()) -> Bool {
        rememberedDays.contains(dateKey(date))
    }
    func toggleRememberedToday(_ date: Date = Date()) {
        let k = dateKey(date)
        if rememberedDays.contains(k) { rememberedDays.remove(k) } else { rememberedDays.insert(k) }
        saveAll()
    }
    func recordReview(_ card: PoetryDeckCard, knew: Bool) {
        let k = cardKey(card)
        var stat = reviewStats[k] ?? PoetryDeckStat()
        stat.attempts += 1
        if knew { stat.correct += 1 }
        reviewStats[k] = stat
        saveAll()
    }
    func recordFill(_ card: PoetryDeckCard, correct: Bool) {
        let k = cardKey(card)
        var stat = fillStats[k] ?? PoetryDeckStat()
        stat.attempts += 1
        if correct { stat.correct += 1 }
        fillStats[k] = stat
        saveAll()
    }
    func masteryPercent() -> Double {
        guard !cards.isEmpty else { return 0 }
        return Double(masteredIDs.count) / Double(cards.count) * 100
    }
    func fillAccuracy() -> Double {
        let attempts = fillStats.values.reduce(0) { $0 + $1.attempts }
        guard attempts > 0 else { return 0 }
        let correct = fillStats.values.reduce(0) { $0 + $1.correct }
        return Double(correct) / Double(attempts) * 100
    }
    func makeFillTask(_ card: PoetryDeckCard) -> PoetryDeckFillTask {
        switch card.kind {
        case .poem:
            let separators = CharacterSet(charactersIn: "，。！？；")
            let clauses = card.body.components(separatedBy: separators).filter { $0.count >= 2 }
            let target = clauses.max { $0.count < $1.count } ?? card.body
            var prompt = card.body
            if let range = prompt.range(of: target) { prompt.replaceSubrange(range, with: "＿＿") }
            return PoetryDeckFillTask(card: card, prompt: prompt, answer: target,
                                      hint: "\(card.dynasty)·\(card.author)")
        case .idiom:
            let chars = Array(card.title)
            let hidden = max(1, chars.count / 2)
            let answer = String(chars.suffix(hidden))
            let shown = String(chars.dropLast(hidden))
            return PoetryDeckFillTask(card: card, prompt: shown + "＿＿", answer: answer,
                                      hint: card.body)
        }
    }
    func judgeFill(_ input: String, answer: String) -> Bool {
        let a = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let b = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        return !a.isEmpty && a == b
    }
    func generateAI(_ card: PoetryDeckCard) async {
        isGeneratingAI = true
        aiText = ""
        let text = await poetryDeckGenerateAppreciation(card)
        aiText = text
        isGeneratingAI = false
    }
}
