import Foundation
import SwiftUI

// MARK: - 常量配置

/// AI 联网搜索工作台的匿名接口配置与本地存储键。
/// 所有常量集中在此枚举，类型名带 AISearchDesk 前缀，避免全局命名空间冲突。
enum AISearchDeskConfig {
    static let baseURL = "https://api.apisfreellm.com/v1"
    static let chatCompletionsPath = "/chat/completions"
    static let apiKey = "free"
    static let model = "free-ai"
    static let storageKey = "AISearchDesk.Store.v1"
    static let requestTimeout: TimeInterval = 20
    static let allTagFilter = "全部"
}

// MARK: - 数据模型

/// 一条搜索问答记录。问题、回答、标签、来源均可持久化。
struct AISearchDeskRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var question: String
    var answer: String
    var createdAt: Date
    var tags: [String]
    var sources: [String]
    var isFavorite: Bool
    var isOffline: Bool

    init(id: UUID = UUID(),
         question: String = "",
         answer: String = "",
         createdAt: Date = Date(),
         tags: [String] = [],
         sources: [String] = [],
         isFavorite: Bool = false,
         isOffline: Bool = false) {
        self.id = id
        self.question = question
        self.answer = answer
        self.createdAt = createdAt
        self.tags = tags
        self.sources = sources
        self.isFavorite = isFavorite
        self.isOffline = isOffline
    }

    /// 列表用的回答摘要（去掉换行并截断）。
    var answerPreview: String {
        let flat = answer.replacingOccurrences(of: "\n", with: " ")
        if flat.count > 90 {
            return String(flat.prefix(90)) + "…"
        }
        return flat
    }

    /// 是否有可展示的引用来源。
    var hasSources: Bool { return !sources.isEmpty }
}

/// 一次联网请求的返回载荷（回答正文与从正文解析出的引用链接）。
struct AISearchDeskFetchPayload {
    var content: String
    var sources: [String]
}

/// 联网失败原因。遵循 Error 协议，避免用 String 冒充 Error。
enum AISearchDeskFetchError: Error {
    case invalidURL
    case serializationFailed
    case httpStatus(Int)
    case emptyResponse
    case transport(String)
    case api(String)

    /// 可读的错误描述（用于错误提示与离线降级说明）。
    var text: String {
        switch self {
        case .invalidURL:
            return "接口地址无效"
        case .serializationFailed:
            return "请求体序列化失败"
        case .httpStatus(let code):
            return "服务器返回 HTTP \(code)"
        case .emptyResponse:
            return "服务器返回了空回答"
        case .transport(let message):
            return message
        case .api(let message):
            return "接口提示：\(message)"
        }
    }
}

/// 写入 UserDefaults 的完整结构。
struct AISearchDeskStore: Codable {
    var records: [AISearchDeskRecord] = []
    var tagCatalog: [String] = []
    var searchHistory: [String] = []
    var requireWeb: Bool = true
    var requireCitations: Bool = true
    var activeTags: [String] = []
    var showFavoritesOnly: Bool = false
}

// MARK: - 核心状态管理

/// AI 联网搜索工作台核心：负责提问、联网/离线回答生成、历史/收藏/标签/全文过滤与持久化。
/// 所有 @Published 更新均在 @MainActor 方法中完成，保证主线程回更新。
final class AISearchDeskCore: ObservableObject {

    // MARK: 输入与选项

    /// 当前问题输入。
    @Published var question: String = ""
    /// 是否要求联网搜索（写入 system prompt）。
    @Published var requireWeb: Bool = true
    /// 是否要求回答附带引用来源（写入 system prompt）。
    @Published var requireCitations: Bool = true
    /// 关键词全文过滤。
    @Published var keywordFilter: String = ""
    /// 标签过滤；"全部" 表示不过滤。
    @Published var selectedTag: String = AISearchDeskConfig.allTagFilter
    /// 是否仅看收藏。
    @Published var showFavoritesOnly: Bool = false
    /// 打给下一条回答的标签集合。
    @Published var activeTags: [String] = []

    // MARK: 只读输出

    /// 全部问答记录（按时间倒序）。
    @Published private(set) var records: [AISearchDeskRecord] = []
    /// 最近一次生成的回答。
    @Published private(set) var lastResult: AISearchDeskRecord? = nil
    /// 最近提问关键词历史。
    @Published private(set) var searchHistory: [String] = []
    /// 标签目录（用户可增删）。
    @Published private(set) var tagCatalog: [String] = []
    /// 是否正在联网请求。
    @Published private(set) var isSearching: Bool = false
    /// 面向用户的错误/降级提示。
    @Published var errorMessage: String? = nil

    /// 单例。
    static let shared = AISearchDeskCore()

    private init() {
        load()
    }

    // MARK: - 持久化

    /// 从 UserDefaults 读取全部持久化状态。
    private func load() {
        guard let data = UserDefaults.standard.data(forKey: AISearchDeskConfig.storageKey),
              let decoded = try? JSONDecoder().decode(AISearchDeskStore.self, from: data) else {
            return
        }
        records = decoded.records
        tagCatalog = decoded.tagCatalog
        searchHistory = decoded.searchHistory
        requireWeb = decoded.requireWeb
        requireCitations = decoded.requireCitations
        activeTags = decoded.activeTags
        showFavoritesOnly = decoded.showFavoritesOnly
        lastResult = decoded.records.first
    }

    /// 将当前状态写回 UserDefaults。
    func save() {
        let store = AISearchDeskStore(records: records,
                                      tagCatalog: tagCatalog,
                                      searchHistory: searchHistory,
                                      requireWeb: requireWeb,
                                      requireCitations: requireCitations,
                                      activeTags: activeTags,
                                      showFavoritesOnly: showFavoritesOnly)
        guard let data = try? JSONEncoder().encode(store) else { return }
        UserDefaults.standard.set(data, forKey: AISearchDeskConfig.storageKey)
    }

    // MARK: - 派生数据

    /// 当前过滤条件下的记录列表。
    var filteredRecords: [AISearchDeskRecord] {
        var result = records
        if showFavoritesOnly {
            result = result.filter { $0.isFavorite }
        }
        if selectedTag != AISearchDeskConfig.allTagFilter && !selectedTag.isEmpty {
            result = result.filter { $0.tags.contains(selectedTag) }
        }
        let keyword = keywordFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        if !keyword.isEmpty {
            result = result.filter { AISearchDeskCore.matches(keyword: keyword, in: $0) }
        }
        return result
    }

    /// 全部可用标签（来自标签目录与历史记录，去重排序）。
    var allTags: [String] {
        var set = Set(tagCatalog)
        for record in records {
            for tag in record.tags { set.insert(tag) }
        }
        return set.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var totalCount: Int { return records.count }
    var favoriteCount: Int { return records.filter { $0.isFavorite }.count }
    var offlineCount: Int { return records.filter { $0.isOffline }.count }
    var filteredCount: Int { return filteredRecords.count }

    /// 记录列表在某标签下的数量。
    func count(forTag tag: String) -> Int {
        if tag == AISearchDeskConfig.allTagFilter { return records.count }
        return records.filter { $0.tags.contains(tag) }.count
    }

    // MARK: - 记录操作

    /// 切换收藏状态。
    func toggleFavorite(id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].isFavorite.toggle()
        if lastResult?.id == id { lastResult = records[index] }
        save()
    }

    /// 删除一条记录。
    func deleteRecord(id: UUID) {
        records.removeAll { $0.id == id }
        if lastResult?.id == id { lastResult = records.first }
        save()
    }

    /// 清空全部历史。
    func clearAll() {
        records.removeAll()
        lastResult = nil
        searchHistory.removeAll()
        errorMessage = nil
        save()
    }

    /// 切换某条记录上的标签（不存在则添加，存在则移除）。
    func toggleTag(_ tag: String, onRecord id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        if records[index].tags.contains(tag) {
            records[index].tags.removeAll { $0 == tag }
        } else {
            records[index].tags.append(tag)
        }
        if lastResult?.id == id { lastResult = records[index] }
        save()
    }

    /// 从历史记录套用问题到输入框与结果卡片。
    func applyRecord(id: UUID) {
        guard let record = records.first(where: { $0.id == id }) else { return }
        question = record.question
        lastResult = record
        errorMessage = nil
    }

    /// 新增标签到目录。
    func addTagToCatalog(_ raw: String) {
        let tag = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty, !tagCatalog.contains(tag) else { return }
        tagCatalog.append(tag)
        save()
    }

    /// 从目录移除标签（同时从当前待打标签集合与所有记录中移除）。
    func removeTagFromCatalog(_ tag: String) {
        tagCatalog.removeAll { $0 == tag }
        activeTags.removeAll { $0 == tag }
        for index in records.indices {
            records[index].tags.removeAll { $0 == tag }
        }
        if selectedTag == tag { selectedTag = AISearchDeskConfig.allTagFilter }
        if let last = lastResult, let index = records.firstIndex(where: { $0.id == last.id }) {
            lastResult = records[index]
        }
        save()
    }

    /// 切换待打给下一条回答的标签。
    func toggleActiveTag(_ tag: String) {
        if activeTags.contains(tag) {
            activeTags.removeAll { $0 == tag }
        } else {
            activeTags.append(tag)
        }
        save()
    }

    /// 记录一次提问关键词（去重，最多保留 12 条）。
    func addSearchQuery(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searchHistory.removeAll { $0 == text }
        searchHistory.insert(text, at: 0)
        if searchHistory.count > 12 {
            searchHistory = Array(searchHistory.prefix(12))
        }
        save()
    }

    /// 清空提问关键词历史。
    func clearSearchHistory() {
        searchHistory.removeAll()
        save()
    }

    // MARK: - 搜索主流程

    /// 发起一次搜索：联网成功则写入在线回答，失败则降级为本地离线回答并写入离线记录。
    /// 使用 async/await，UI 调用方通过 Task 触发；状态更新全部在主线程完成。
    @MainActor
    func performSearch() async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "请先输入一个问题"
            return
        }
        question = trimmed
        errorMessage = nil
        isSearching = true
        addSearchQuery(trimmed)

        let result = await AISearchDeskCore.requestAnswer(question: trimmed,
                                                          requireWeb: requireWeb,
                                                          requireCitations: requireCitations)
        isSearching = false

        switch result {
        case .success(let payload):
            let record = AISearchDeskRecord(question: trimmed,
                                            answer: payload.content,
                                            tags: activeTags,
                                            sources: payload.sources,
                                            isFavorite: false,
                                            isOffline: false)
            commit(record)
        case .failure(let error):
            let offlineText = AISearchDeskCore.offlineAnswer(for: trimmed, in: records)
            let record = AISearchDeskRecord(question: trimmed,
                                            answer: offlineText,
                                            tags: activeTags,
                                            sources: [],
                                            isFavorite: false,
                                            isOffline: true)
            commit(record)
            errorMessage = "联网失败，已降级为本地离线检索：\(error.text)"
        }
    }

    /// 纯本地检索：不发起网络请求，基于历史记录生成离线回答。
    @MainActor
    func performOfflineSearch() {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "请先输入一个问题"
            return
        }
        question = trimmed
        errorMessage = nil
        addSearchQuery(trimmed)
        let offlineText = AISearchDeskCore.offlineAnswer(for: trimmed, in: records)
        let record = AISearchDeskRecord(question: trimmed,
                                        answer: offlineText,
                                        tags: activeTags,
                                        sources: [],
                                        isFavorite: false,
                                        isOffline: true)
        commit(record)
    }

    /// 将记录插入历史并刷新结果卡片。
    @MainActor
    private func commit(_ record: AISearchDeskRecord) {
        records.insert(record, at: 0)
        lastResult = record
        save()
    }

    // MARK: - 网络层（纯静态，主线程之外完成）

    /// 构造 system prompt，根据开关注入"联网搜索"与"引用来源"要求。
    private static func buildSystemPrompt(requireWeb: Bool, requireCitations: Bool) -> String {
        var parts: [String] = ["你是 DSHMobile 的搜索式问答助手，回答要简洁、结构化、可执行。"]
        if requireWeb {
            parts.append("请尽可能结合最新联网信息作答，并说明信息的时效性。")
        } else {
            parts.append("仅基于你的已有知识作答，不要声称访问了互联网。")
        }
        if requireCitations {
            parts.append("请给出引用来源或参考链接；若无法提供，请明确说明来源未知。")
        }
        parts.append("回答使用中文，分点列出关键结论。")
        return parts.joined(separator: " ")
    }

    /// 调用匿名 chat/completions 接口。返回 Result，绝不抛出异常到调用方。
    private static func requestAnswer(question: String,
                                      requireWeb: Bool,
                                      requireCitations: Bool) async -> Result<AISearchDeskFetchPayload, AISearchDeskFetchError> {
        let endpoint = AISearchDeskConfig.baseURL + AISearchDeskConfig.chatCompletionsPath
        guard let url = URL(string: endpoint) else { return .failure(.invalidURL) }

        let systemPrompt = buildSystemPrompt(requireWeb: requireWeb, requireCitations: requireCitations)
        let body: [String: Any] = [
            "model": AISearchDeskConfig.model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": question]
            ],
            "stream": false,
            "temperature": 0.7
        ]
        guard let json = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure(.serializationFailed)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = AISearchDeskConfig.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(AISearchDeskConfig.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = json

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                return .failure(.httpStatus(http.statusCode))
            }
            return parseAnswer(data: data)
        } catch {
            return .failure(.transport(friendlyTransportMessage(for: error)))
        }
    }

    /// 解析接口响应：支持 choices[0].message.content 为字符串或分段数组。
    private static func parseAnswer(data: Data) -> Result<AISearchDeskFetchPayload, AISearchDeskFetchError> {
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
        let content = extractContent(from: message["content"])
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.emptyResponse) }
        return .success(AISearchDeskFetchPayload(content: trimmed,
                                                 sources: extractSources(from: trimmed)))
    }

    /// 兼容 content 为 String 或 [{ "type": "text", "text": "..." }] 的情况。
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

    /// 从回答文本中提取 http/https 引用链接并去重。
    private static func extractSources(from text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "https?://[A-Za-z0-9._~:/?#\\[\\]@!$&'()*+,;=%-]+",
                                                   options: []) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var results: [String] = []
        var seen = Set<String>()
        for match in regex.matches(in: text, options: [], range: range) {
            guard let swiftRange = Range(match.range, in: text) else { continue }
            var url = String(text[swiftRange])
            while url.hasSuffix(".") || url.hasSuffix("，") || url.hasSuffix("。") {
                url.removeLast()
            }
            if !url.isEmpty && !seen.contains(url) {
                seen.insert(url)
                results.append(url)
            }
        }
        return Array(results.prefix(8))
    }

    /// 把网络异常映射为中文提示。
    private static func friendlyTransportMessage(for error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet:
                return "当前无网络连接"
            case .timedOut:
                return "请求超时（超过 \(Int(AISearchDeskConfig.requestTimeout)) 秒）"
            case .cannotConnectToHost, .cannotFindHost:
                return "无法连接服务器"
            case .networkConnectionLost:
                return "网络连接中断"
            case .secureConnectionFailed:
                return "HTTPS 安全连接失败"
            default:
                break
            }
        }
        return "网络错误：\(error.localizedDescription)"
    }

    // MARK: - 离线降级与全文检索

    /// 离线回答：给出明确提示，并在本地历史中执行关键词检索。
    private static func offlineAnswer(for question: String, in history: [AISearchDeskRecord]) -> String {
        var lines: [String] = []
        lines.append("【离线模式】当前无法连接联网搜索服务，以下为本地可用结果。")
        lines.append("")
        lines.append("你的问题：\(question)")
        lines.append("")
        let keywords = tokenize(question)
        let hits = history.filter { record in
            keywords.contains { keyword in
                record.question.localizedCaseInsensitiveContains(keyword)
                    || record.answer.localizedCaseInsensitiveContains(keyword)
                    || record.tags.contains(where: { $0.localizedCaseInsensitiveContains(keyword) })
            }
        }
        if hits.isEmpty {
            lines.append("本地历史中未找到与“\(question)”相关的记录。")
            lines.append("恢复网络后可重新发起联网搜索，或换一个关键词再试。")
        } else {
            lines.append("本地历史命中 \(hits.count) 条相关记录：")
            for (index, record) in hits.prefix(3).enumerated() {
                lines.append("\(index + 1). \(record.question)")
                lines.append("   \(record.answerPreview)")
            }
        }
        lines.append("")
        lines.append("提示：可关闭“要求联网/引用来源”后重试，或使用纯本地检索按钮。")
        return lines.joined(separator: "\n")
    }

    /// 简单中文/英文分词：按空白与常见标点切分，保留长度不小于 2 的词。
    private static func tokenize(_ text: String) -> [String] {
        let separators = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        let raw = text.components(separatedBy: separators).filter { $0.count >= 2 }
        return raw.isEmpty ? [text] : Array(raw.prefix(8))
    }

    /// 全文匹配：问题、回答、标签、来源任一命中关键词即为匹配（大小写不敏感）。
    private static func matches(keyword: String, in record: AISearchDeskRecord) -> Bool {
        if record.question.localizedCaseInsensitiveContains(keyword) { return true }
        if record.answer.localizedCaseInsensitiveContains(keyword) { return true }
        if record.tags.contains(where: { $0.localizedCaseInsensitiveContains(keyword) }) { return true }
        if record.sources.contains(where: { $0.localizedCaseInsensitiveContains(keyword) }) { return true }
        return false
    }
}
