import Foundation
import SwiftUI

// MARK: - 占位符定义

/// 节点模板支持的占位符。
enum PromptChainPlaceholder {
    /// 用户输入的原始文本。
    static let input = "{{input}}"
    /// 上一条节点的输出文本（首条节点为空字符串）。
    static let prev = "{{prev}}"

    /// 根据模板内容生成简短的占位符说明文案。
    static func hint(for template: String) -> String {
        var parts: [String] = []
        if template.contains(input) {
            parts.append("原始输入")
        }
        if template.contains(prev) {
            parts.append("上一步输出")
        }
        if parts.isEmpty {
            return "未使用占位符（模板将原样发送）"
        }
        return "已使用：" + parts.joined(separator: "、")
    }
}

// MARK: - 节点执行状态

/// 单个节点在一次执行中的状态。以 Int 原始值存储，便于扩展与调试。
enum PromptChainNodeStatus: Int, Codable {
    case waiting = 0
    case running = 1
    case completed = 2
    case failed = 3

    /// 中文状态名。
    var displayName: String {
        switch self {
        case .waiting: return "等待"
        case .running: return "运行中"
        case .completed: return "完成"
        case .failed: return "失败/降级"
        }
    }

    /// 状态图标名。
    var symbolName: String {
        switch self {
        case .waiting: return "clock"
        case .running: return "arrow.triangle.2.circlepath"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }
}

// MARK: - 数据模型

/// 链中的一个提示词节点：名称 + System 提示词 + User 模板。
struct PromptChainNode: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var systemPrompt: String
    var userTemplate: String

    init(id: UUID = UUID(),
         name: String = "新节点",
         systemPrompt: String = "你是一位严谨的中文助手，请直接给出结果。",
         userTemplate: String = "{{input}}") {
        self.id = id
        self.name = name
        self.systemPrompt = systemPrompt
        self.userTemplate = userTemplate
    }
}

/// 一条完整的提示词链。
struct PromptChain: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var nodes: [PromptChainNode]
    var updatedAt: Date

    init(id: UUID = UUID(),
         name: String = "未命名链",
         nodes: [PromptChainNode] = [],
         updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.nodes = nodes
        self.updatedAt = updatedAt
    }

    /// 内置示例链：提炼要点 → 扩写说明 → 一句话总结。
    static func sample() -> PromptChain {
        let nodes = [
            PromptChainNode(
                name: "要点提炼",
                systemPrompt: "你是信息提炼助手，请分条列出要点，不要多余解释。",
                userTemplate: "请提炼以下内容的要点：\n{{input}}"
            ),
            PromptChainNode(
                name: "通俗扩写",
                systemPrompt: "你是科普写作者，请把要点改写成通俗易懂的段落。",
                userTemplate: "请把下面的要点扩写成一段通俗说明：\n{{prev}}"
            ),
            PromptChainNode(
                name: "一句话总结",
                systemPrompt: "你是编辑，请用一句话概括全文。",
                userTemplate: "请用一句话总结下面这段说明：\n{{prev}}"
            )
        ]
        return PromptChain(name: "示例：提炼→扩写→总结", nodes: nodes)
    }
}

/// UserDefaults 中保存的全部数据。
struct PromptChainStore: Codable {
    /// 用户保存的多条链。
    var chains: [PromptChain] = []
    /// 当前选中的链标识。
    var selectedChainID: UUID? = nil
}

/// 单次执行的节点运行记录（运行时数据，不持久化）。
struct PromptChainRunRecord: Identifiable {
    let id: UUID
    let nodeID: UUID
    let nodeName: String
    var status: PromptChainNodeStatus
    var renderedSystem: String
    var renderedUser: String
    var output: String
    var elapsed: TimeInterval
    var errorMessage: String?
    var usedFallback: Bool
    var finishedAt: Date?

    /// 耗时文案。
    var elapsedText: String {
        return String(format: "%.2f 秒", elapsed)
    }

    /// 输出预览（最多 120 个字符）。
    var outputPreview: String {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "（无输出）"
        }
        if trimmed.count > 120 {
            let end = trimmed.index(trimmed.startIndex, offsetBy: 120)
            return String(trimmed[..<end]) + "…"
        }
        return trimmed
    }
}

// MARK: - 网络错误

/// 匿名接口调用失败原因。String 不符合 Error，故使用自定义 enum。
enum PromptChainAPIError: Error {
    case invalidURL
    case badStatusCode(Int)
    case invalidResponse
    case emptyContent

    /// 面向用户的中文说明。
    var message: String {
        switch self {
        case .invalidURL: return "接口地址无效"
        case .badStatusCode(let code): return "接口返回状态码 \(code)"
        case .invalidResponse: return "接口响应格式异常"
        case .emptyContent: return "接口返回内容为空"
        }
    }
}

/// 聊天补全接口的最小响应结构（仅解析本模块所需字段）。
private struct PromptChainChatResponse: Codable {
    struct Choice: Codable {
        struct Message: Codable {
            let content: String?
        }
        let message: Message
    }
    let choices: [Choice]?
}

// MARK: - 状态管理

/// 提示词链式编排器核心：节点增删改排序、顺序执行、网络调用与本地降级、配置持久化。
class PromptChainCore: ObservableObject {
    /// 全部链与选中项（只读对外，修改统一走方法）。
    @Published private(set) var store: PromptChainStore
    /// 原始输入文本。
    @Published var inputText: String = ""
    /// 是否正在执行链。
    @Published private(set) var isRunning: Bool = false
    /// 逐节点执行记录。
    @Published private(set) var records: [PromptChainRunRecord] = []
    /// 全局提示信息。
    @Published var lastErrorMessage: String? = nil

    private let storageKey = "PromptChain.Store.v1"
    private let requestTimeout: TimeInterval = 20

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(PromptChainStore.self, from: data) {
            self.store = decoded
        } else {
            self.store = PromptChainStore(chains: [PromptChain.sample()], selectedChainID: nil)
        }
        if store.selectedChainID == nil {
            store.selectedChainID = store.chains.first?.id
        }
    }

    // MARK: 查询

    /// 当前选中的链。
    var currentChain: PromptChain? {
        return store.chains.first { $0.id == store.selectedChainID }
    }

    /// 当前链的节点数量。
    var currentNodeCount: Int {
        return currentChain?.nodes.count ?? 0
    }

    /// 已完成（含降级完成）的节点数量。
    var completedCount: Int {
        return records.filter { $0.status == .completed || $0.status == .failed }.count
    }

    /// 本次执行累计耗时。
    var totalElapsed: TimeInterval {
        return records.reduce(0) { $0 + $1.elapsed }
    }

    /// 指定节点的执行记录。
    func record(for nodeID: UUID) -> PromptChainRunRecord? {
        return records.first { $0.nodeID == nodeID }
    }

    // MARK: 持久化

    /// 把当前配置写入 UserDefaults。
    private func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// 导出当前链为格式化 JSON 字符串。
    func exportCurrentJSON() -> String {
        guard let chain = currentChain else { return "" }
        return PromptChainCore.prettyJSON(chain)
    }

    /// 导出全部链为格式化 JSON 字符串。
    func exportAllJSON() -> String {
        return PromptChainCore.prettyJSON(store.chains)
    }

    /// 从 JSON 数组导入链，返回成功导入的条数。
    func importChains(from json: String) -> Int {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([PromptChain].self, from: data),
              !decoded.isEmpty else {
            return 0
        }
        store.chains.append(contentsOf: decoded)
        if store.selectedChainID == nil {
            store.selectedChainID = decoded.first?.id
        }
        save()
        return decoded.count
    }

    /// 通用格式化编码。
    private static func prettyJSON<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value),
              let text = String(data: data, encoding: .utf8) else {
            return ""
        }
        return text
    }

    // MARK: 链管理

    /// 选中一条链。
    func selectChain(id: UUID) {
        guard store.chains.contains(where: { $0.id == id }) else { return }
        store.selectedChainID = id
        resetRecords()
        save()
    }

    /// 新建一条空链。
    func createChain(name: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let chain = PromptChain(name: cleanName.isEmpty ? "未命名链" : cleanName, nodes: [])
        store.chains.append(chain)
        store.selectedChainID = chain.id
        resetRecords()
        save()
    }

    /// 复制一条链（节点重新分配标识）。
    func duplicateChain(id: UUID) {
        guard let source = store.chains.first(where: { $0.id == id }) else { return }
        let freshNodes = source.nodes.map { node in
            return PromptChainNode(id: UUID(),
                                   name: node.name,
                                   systemPrompt: node.systemPrompt,
                                   userTemplate: node.userTemplate)
        }
        let copy = PromptChain(name: source.name + " 副本", nodes: freshNodes)
        store.chains.append(copy)
        store.selectedChainID = copy.id
        resetRecords()
        save()
    }

    /// 重命名指定链。
    func renameChain(id: UUID, name: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        if let index = store.chains.firstIndex(where: { $0.id == id }) {
            store.chains[index].name = cleanName
            store.chains[index].updatedAt = Date()
            save()
        }
    }

    /// 删除指定链；若删除的是当前链，则自动选中第一条。
    func deleteChain(id: UUID) {
        store.chains.removeAll { $0.id == id }
        if store.selectedChainID == id {
            store.selectedChainID = store.chains.first?.id
            resetRecords()
        }
        save()
    }

    // MARK: 节点增删改排序

    /// 修改当前链，并统一更新时间戳、持久化、清空旧结果。
    private func updateCurrentChain(_ change: (inout PromptChain) -> Void) {
        guard let chainID = store.selectedChainID,
              let index = store.chains.firstIndex(where: { $0.id == chainID }) else {
            return
        }
        change(&store.chains[index])
        store.chains[index].updatedAt = Date()
        resetRecords()
        save()
    }

    /// 在链尾追加节点。
    func addNode(name: String, systemPrompt: String, userTemplate: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let template = userTemplate.isEmpty ? PromptChainPlaceholder.input : userTemplate
        let node = PromptChainNode(name: cleanName.isEmpty ? "新节点" : cleanName,
                                   systemPrompt: systemPrompt,
                                   userTemplate: template)
        updateCurrentChain { $0.nodes.append(node) }
    }

    /// 更新指定节点。
    func updateNode(id: UUID, name: String, systemPrompt: String, userTemplate: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        updateCurrentChain { chain in
            if let index = chain.nodes.firstIndex(where: { $0.id == id }) {
                chain.nodes[index].name = cleanName
                chain.nodes[index].systemPrompt = systemPrompt
                chain.nodes[index].userTemplate = userTemplate
            }
        }
    }

    /// 删除指定节点。
    func deleteNode(id: UUID) {
        updateCurrentChain { $0.nodes.removeAll { $0.id == id } }
    }

    /// 按偏移量移动节点（offset 为 -1 上移、1 下移）。
    func moveNode(id: UUID, offset: Int) {
        updateCurrentChain { chain in
            guard let from = chain.nodes.firstIndex(where: { $0.id == id }) else { return }
            let to = from + offset
            guard to >= 0, to < chain.nodes.count else { return }
            let item = chain.nodes.remove(at: from)
            chain.nodes.insert(item, at: to)
        }
    }

    /// 清空执行记录与提示信息。
    func resetRecords() {
        records = []
        lastErrorMessage = nil
    }

    // MARK: 执行引擎

    /// 顺序执行整条链。标注 @MainActor，保证 @Published 更新回到主线程。
    @MainActor
    func runChain() async {
        guard !isRunning else { return }
        guard let chain = currentChain, !chain.nodes.isEmpty else {
            lastErrorMessage = "请先选择一条链并添加节点"
            return
        }

        isRunning = true
        lastErrorMessage = nil
        records = chain.nodes.map { node in
            return PromptChainRunRecord(id: UUID(),
                                        nodeID: node.id,
                                        nodeName: node.name,
                                        status: .waiting,
                                        renderedSystem: "",
                                        renderedUser: "",
                                        output: "",
                                        elapsed: 0,
                                        errorMessage: nil,
                                        usedFallback: false,
                                        finishedAt: nil)
        }
        defer {
            isRunning = false
        }

        let originalInput = inputText
        var previousOutput = ""

        for (index, node) in chain.nodes.enumerated() {
            if Task.isCancelled {
                break
            }

            let systemText = render(node.systemPrompt, input: originalInput, prev: previousOutput)
            let userText = render(node.userTemplate, input: originalInput, prev: previousOutput)
            updateRecord(at: index) { record in
                record.status = .running
                record.renderedSystem = systemText
                record.renderedUser = userText
            }

            let startedAt = Date()
            var outputText = ""
            var usedFallback = false
            var failureMessage: String? = nil

            do {
                outputText = try await callAPI(system: systemText, user: userText)
            } catch let error as PromptChainAPIError {
                failureMessage = error.message
            } catch {
                failureMessage = "网络请求失败：\(error.localizedDescription)"
            }

            if outputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                outputText = PromptChainCore.localFallback(nodeName: node.name, user: userText)
                usedFallback = true
                if failureMessage == nil {
                    failureMessage = "接口返回为空，已使用本地回显"
                }
            }

            let elapsed = Date().timeIntervalSince(startedAt)
            // 无论是否降级，都把输出传给下一节点，保证断网也能跑完整条链。
            previousOutput = outputText

            updateRecord(at: index) { record in
                record.output = outputText
                record.elapsed = elapsed
                record.usedFallback = usedFallback
                record.errorMessage = failureMessage
                record.status = failureMessage == nil ? .completed : .failed
                record.finishedAt = Date()
            }
        }
    }

    /// 替换模板中的占位符。
    private func render(_ template: String, input: String, prev: String) -> String {
        return template
            .replacingOccurrences(of: PromptChainPlaceholder.input, with: input)
            .replacingOccurrences(of: PromptChainPlaceholder.prev, with: prev)
    }

    /// 更新指定下标的记录。
    private func updateRecord(at index: Int, _ change: (inout PromptChainRunRecord) -> Void) {
        guard records.indices.contains(index) else { return }
        change(&records[index])
    }

    /// 本地模拟回显：把输入原样加工展示，保证无网络时可用。
    private static func localFallback(nodeName: String, user: String) -> String {
        let trimmed = user.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = trimmed.isEmpty ? "（节点模板内容为空）" : trimmed
        return "【本地模拟回显 · \(nodeName)】\n网络不可用，以下为输入内容的本地加工展示：\n\n\(body)\n\n（降级输出，未经过远端模型处理。）"
    }

    /// 调用匿名聊天补全接口；失败时抛出异常，由调用方降级处理。
    private func callAPI(system: String, user: String) async throws -> String {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            throw PromptChainAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let messages: [[String: String]] = [
            ["role": "system", "content": system],
            ["role": "user", "content": user]
        ]
        let payload: [String: Any] = [
            "model": "free-ai",
            "messages": messages,
            "temperature": 0.7
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PromptChainAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw PromptChainAPIError.badStatusCode(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(PromptChainChatResponse.self, from: data)
        let raw = decoded.choices?.first?.message.content ?? ""
        let content = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else {
            throw PromptChainAPIError.emptyContent
        }
        return content
    }
}
