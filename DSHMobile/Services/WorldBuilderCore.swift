import Foundation
import SwiftUI
// MARK: - 类型枚举（全部按 String 原始值 Codable，便于 JSON 导入导出）
enum WorldBuilderGenre: String, Codable, CaseIterable, Identifiable {
    case fantasy = "奇幻"
    case scifi = "科幻"
    case mystery = "悬疑"
    case realistic = "现实"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .fantasy: return "✨"
        case .scifi: return "🚀"
        case .mystery: return "🔍"
        case .realistic: return "🌍"
        }
    }
}
enum WorldBuilderCategory: String, Codable, CaseIterable, Identifiable {
    case character = "人物"
    case location = "地点"
    case organization = "组织"
    case item = "物品"
    case law = "法则"
    case event = "历史事件"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .character: return "🧙"
        case .location: return "🏰"
        case .organization: return "🏛️"
        case .item: return "🗡️"
        case .law: return "📜"
        case .event: return "⌛"
        }
    }
}
// MARK: - 设定条目 / 世界观项目模型
struct WorldBuilderEntry: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String = ""
    var category: WorldBuilderCategory = .character
    var desc: String = ""
    var tags: [String] = []
    var relatedIDs: [UUID] = []
    var time: String = ""   // 历史事件的时间显示文本
    var year: Int = 0       // 时间线排序键，负数表示纪元前
}
struct WorldBuilderProject: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String = ""
    var genre: WorldBuilderGenre = .fantasy
    var summary: String = ""
    var coverEmoji: String = "🌌"
    var entries: [WorldBuilderEntry] = []
}
// MARK: - 关联查询 / 筛选 / 时间线
enum WorldBuilderRelations {
    static func byID(_ id: UUID, in entries: [WorldBuilderEntry]) -> WorldBuilderEntry? {
        entries.first { $0.id == id }
    }
    // 正向：本条目引用了谁
    static func forward(from entry: WorldBuilderEntry, in entries: [WorldBuilderEntry]) -> [WorldBuilderEntry] {
        entry.relatedIDs.compactMap { byID($0, in: entries) }
    }
    // 反向：谁引用了本条目
    static func reverse(for entry: WorldBuilderEntry, in entries: [WorldBuilderEntry]) -> [WorldBuilderEntry] {
        entries.filter { $0.relatedIDs.contains(entry.id) }
    }
    // 去重合并正向 + 反向，用于"选中条目→显示关联它的条目"
    static func neighbors(of entry: WorldBuilderEntry, in entries: [WorldBuilderEntry]) -> [WorldBuilderEntry] {
        var seen = Set<UUID>()
        var result: [WorldBuilderEntry] = []
        for e in forward(from: entry, in: entries) + reverse(for: entry, in: entries) {
            if !seen.contains(e.id) { seen.insert(e.id); result.append(e) }
        }
        return result
    }
    static func allTags(in entries: [WorldBuilderEntry]) -> [String] {
        var set = Set<String>()
        for e in entries {
            for t in e.tags {
                let v = t.trimmingCharacters(in: .whitespaces)
                if !v.isEmpty { set.insert(v) }
            }
        }
        return set.sorted()
    }
    static func filter(_ entries: [WorldBuilderEntry], query: String, tag: String, category: WorldBuilderCategory?) -> [WorldBuilderEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return entries.filter { e in
            if let c = category, e.category != c { return false }
            if !tag.isEmpty && !e.tags.contains(tag) { return false }
            if q.isEmpty { return true }
            return e.name.lowercased().contains(q)
                || e.desc.lowercased().contains(q)
                || e.tags.joined(separator: " ").lowercased().contains(q)
        }
    }
    static func sortedEvents(in entries: [WorldBuilderEntry]) -> [WorldBuilderEntry] {
        entries.filter { $0.category == .event }.sorted { $0.year < $1.year }
    }
}
// MARK: - AI 请求 / 响应载荷
struct WorldBuilderChatMessage: Codable { var role: String; var content: String }
struct WorldBuilderChatRequest: Codable {
    var model: String
    var messages: [WorldBuilderChatMessage]
    var stream: Bool
}
struct WorldBuilderChatResponse: Decodable {
    var choices: [WorldBuilderChoice]?
    struct WorldBuilderChoice: Decodable { var message: WorldBuilderChatMessage? }
}
// MARK: - 三类 prompt（角色 / 地点 / 法则）+ 本地降级模板
enum WorldBuilderPromptStyle {
    case character, location, law, generic
    static func forCategory(_ c: WorldBuilderCategory) -> WorldBuilderPromptStyle {
        switch c {
        case .character: return .character
        case .location: return .location
        case .law: return .law
        default: return .generic
        }
    }
    var system: String {
        switch self {
        case .character: return "你是小说世界观设定助手，擅长塑造有冲突与动机的角色。只返回设定描述正文。"
        case .location: return "你是小说世界观设定助手，擅长描写有氛围与秘密的地点。只返回设定描述正文。"
        case .law: return "你是小说世界观设定助手，擅长设计自洽的世界法则与代价机制。只返回设定描述正文。"
        case .generic: return "你是小说世界观设定助手，擅长编写简洁可信的世界观设定。只返回设定描述正文。"
        }
    }
    func userPrompt(keyword: String) -> String {
        let kw = keyword.isEmpty ? "未命名设定" : keyword
        switch self {
        case .character:
            return "请基于关键词「\(kw)」创作一个小说角色设定，包含：身份背景、外貌气质、核心动机、一个秘密。约 150 字。"
        case .location:
            return "请基于关键词「\(kw)」创作一个小说地点设定，包含：地理位置、视觉氛围、居民与生活规则、一处隐秘。约 150 字。"
        case .law:
            return "请基于关键词「\(kw)」创作一条世界法则，包含：规则内容、运作代价、例外情况、对普通人生活的影响。约 150 字。"
        case .generic:
            return "请基于关键词「\(kw)」创作一段小说世界观设定描述，包含背景与关键细节。约 150 字。"
        }
    }
    func local(keyword: String) -> String {
        let kw = keyword.isEmpty ? "无名之地" : keyword
        switch self {
        case .character:
            return "「\(kw)」是一位来历成谜的角色。年少时经历变故，因而对信任格外谨慎；表面上沉着寡言，内里却藏着不为人知的执念。其行动始终围绕一个秘密展开，这使他在关键时刻做出旁人无法理解的选择。"
        case .location:
            return "「\(kw)」坐落在世界边缘，终年被奇异天象笼罩。城中街巷依地势层叠而上，居民遵循世代相传的规矩生活。最深处保留着一处少有人知的遗迹，据说与这座城市的起源息息相关。"
        case .law:
            return "「\(kw)」是维系世界运转的根本法则：任何违背它的力量都需付出同等代价。法则存在极少数的例外，而正是这些例外推动着历史的转折，也让普通人既敬畏又依赖它。"
        case .generic:
            return "「\(kw)」是世界观中一处关键设定。它承载着独特的背景与规则，与周边的人物和事件紧密相连，是理解整个世界不可忽视的一环。"
        }
    }
}
// MARK: - AI 生成（匿名 API，失败降级为本地模板，保证离线可用）
enum WorldBuilderAIService {
    static func generate(keyword: String, category: WorldBuilderCategory) async -> String {
        let style = WorldBuilderPromptStyle.forCategory(category)
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = style.local(keyword: kw)
        guard var comps = URLComponents(string: "https://api.apisfreellm.com/v1/chat/completions") else { return fallback }
        comps.queryItems = [
            URLQueryItem(name: "key", value: "free"),
            URLQueryItem(name: "model", value: "free-ai")
        ]
        guard let url = comps.url else { return fallback }
        let body = WorldBuilderChatRequest(model: "free-ai", messages: [
            WorldBuilderChatMessage(role: "system", content: style.system),
            WorldBuilderChatMessage(role: "user", content: style.userPrompt(keyword: kw))
        ], stream: false)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 12
        request.httpBody = try? JSONEncoder().encode(body)
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(WorldBuilderChatResponse.self, from: data)
            let text = (decoded.choices?.first?.message?.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? fallback : text
        } catch {
            return fallback
        }
    }
}
// MARK: - 本地持久化 Store（@MainActor + ObservableObject + @Published）
@MainActor
final class WorldBuilderStore: ObservableObject {
    @Published var projects: [WorldBuilderProject] = []
    @Published var query: String = ""
    @Published var tagFilter: String = ""
    @Published var status: String = ""
    private let storageKey = "WorldBuilder.projects.v1"
    init() { load() }
    func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else {
            projects = [WorldBuilderSamples.project]
            save()
            return
        }
        projects = (try? JSONDecoder().decode([WorldBuilderProject].self, from: data)) ?? []
    }
    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(projects) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
    func project(byID id: UUID) -> WorldBuilderProject? {
        projects.first { $0.id == id }
    }
    func saveProject(id: UUID?, title: String, summary: String, emoji: String, genre: WorldBuilderGenre) {
        let tid = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tid.isEmpty else { return }
        if let id, let i = projects.firstIndex(where: { $0.id == id }) {
            projects[i].title = tid
            projects[i].summary = summary
            projects[i].coverEmoji = emoji
            projects[i].genre = genre
        } else {
            var p = WorldBuilderProject()
            p.title = tid
            p.summary = summary
            p.coverEmoji = emoji
            p.genre = genre
            projects.append(p)
        }
        save()
    }
    func deleteProject(_ id: UUID) {
        projects.removeAll { $0.id == id }
        save()
    }
    func saveEntry(projectID: UUID, entryID: UUID?, name: String, category: WorldBuilderCategory,
                   desc: String, tags: [String], time: String, year: Int) {
        guard let pi = projects.firstIndex(where: { $0.id == projectID }) else { return }
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        var entry = WorldBuilderEntry()
        entry.name = n
        entry.category = category
        entry.desc = desc
        entry.tags = tags
        entry.time = time
        entry.year = year
        if let entryID, let ei = projects[pi].entries.firstIndex(where: { $0.id == entryID }) {
            entry.id = entryID
            entry.relatedIDs = projects[pi].entries[ei].relatedIDs
            projects[pi].entries[ei] = entry
        } else {
            projects[pi].entries.append(entry)
        }
        save()
    }
    func deleteEntry(projectID: UUID, entryID: UUID) {
        guard let pi = projects.firstIndex(where: { $0.id == projectID }) else { return }
        projects[pi].entries.removeAll { $0.id == entryID }
        // 同步清理其它条目中的悬空引用
        for i in projects[pi].entries.indices {
            projects[pi].entries[i].relatedIDs.removeAll { $0 == entryID }
        }
        save()
    }
    func updateEntryDesc(projectID: UUID, entryID: UUID, desc: String) {
        guard let pi = projects.firstIndex(where: { $0.id == projectID }),
              let ei = projects[pi].entries.firstIndex(where: { $0.id == entryID }) else { return }
        projects[pi].entries[ei].desc = desc
        save()
    }
    func addEntryFromAI(projectID: UUID, name: String, category: WorldBuilderCategory, desc: String) {
        var entry = WorldBuilderEntry()
        entry.name = name
        entry.category = category
        entry.desc = desc
        entry.tags = ["AI生成"]
        saveEntry(projectID: projectID, entryID: nil, name: entry.name, category: category,
                  desc: desc, tags: entry.tags, time: "", year: 0)
    }
    func exportJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(projects),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }
    @discardableResult
    func importJSON(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8),
              let list = try? JSONDecoder().decode([WorldBuilderProject].self, from: data) else { return false }
        projects = list
        save()
        return true
    }
}
// 内置示例世界观：8 个设定条目，含双向关联与两条时间线事件（普通 enum，避免 main-actor 静态访问）
enum WorldBuilderSamples {
    static let project: WorldBuilderProject = {
        var char = WorldBuilderEntry(id: UUID(), name: "艾琳娜", category: .character,
            desc: "银月骑士团最年轻的斥候，身手敏捷却总在夜里独自徘徊。", tags: ["主角", "骑士"])
        var place = WorldBuilderEntry(id: UUID(), name: "圣辉城", category: .location,
            desc: "建立在古代星陨坑之上的都城，城墙由发光黑石砌成。", tags: ["都城", "圣地"])
        var org = WorldBuilderEntry(id: UUID(), name: "银月骑士团", category: .organization,
            desc: "守护圣辉城的古老骑士组织，只对星象议会负责。", tags: ["组织", "守护"])
        var item = WorldBuilderEntry(id: UUID(), name: "星陨剑", category: .item,
            desc: "以坠落星辰锻造的佩剑，挥动时会留下银色残光。", tags: ["神器", "武器"])
        var law = WorldBuilderEntry(id: UUID(), name: "魔力守恒律", category: .law,
            desc: "任何魔法都需等价交换，力量不会凭空产生。", tags: ["法则", "代价"])
        let curse = WorldBuilderEntry(id: UUID(), name: "昼夜禁咒", category: .law,
            desc: "禁止在日蚀之夜施法，违者将被星象议会除名。", tags: ["法则", "禁令"])
        var event1 = WorldBuilderEntry(id: UUID(), name: "星陨之夜", category: .event,
            desc: "一颗星辰坠入大陆，带来魔力，也带来牧民的恐慌。", tags: ["起源"], time: "纪元前 1024 年", year: -1024)
        var event2 = WorldBuilderEntry(id: UUID(), name: "圣辉城建立", category: .event,
            desc: "幸存者在陨坑边缘筑城，银月骑士团随之成立。", tags: ["建国"], time: "纪元 12 年", year: 12)
        char.relatedIDs = [org.id, item.id, place.id]
        place.relatedIDs = [event2.id, org.id]
        item.relatedIDs = [event1.id, char.id]
        org.relatedIDs = [char.id, law.id]
        law.relatedIDs = [curse.id, event1.id]
        event1.relatedIDs = [item.id, law.id]
        event2.relatedIDs = [place.id]
        var p = WorldBuilderProject()
        p.title = "星陨纪元"
        p.genre = .fantasy
        p.summary = "星辰坠落之后，魔力与代价共同支配着大陆的命运。"
        p.coverEmoji = "🌌"
        p.entries = [char, place, org, item, law, curse, event1, event2]
        return p
    }()
}
