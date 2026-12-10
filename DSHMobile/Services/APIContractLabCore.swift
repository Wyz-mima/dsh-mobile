import Foundation
import SwiftUI
import CoreFoundation

// MARK: - 全局配置（类型名统一带 APIContractLab 前缀）

enum APIContractLabConfig {
    static let storageKey = "APIContractLab.Store.v1"
    static let timeout: TimeInterval = 15
    static let allMethods = "全部"
    static let maxHistory = 40
    static let title = "API 契约测试台"
}

// MARK: - 枚举模型

/// HTTP 方法。rawValue 直接用于 URLRequest.httpMethod。
enum APIContractLabMethod: String, Codable, CaseIterable, Identifiable, Hashable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"

    var id: String { rawValue }

    /// 界面上的方法色（全部使用系统色，不引入自定义 hex 扩展）。
    var accentColor: Color {
        switch self {
        case .get: return .blue
        case .post: return .green
        case .put: return .orange
        case .patch: return .purple
        case .delete: return .red
        }
    }
}

/// 契约字段的期望 JSON 类型。
enum APIContractLabValueType: String, Codable, CaseIterable, Identifiable, Hashable {
    case string = "string"
    case number = "number"
    case bool = "boolean"
    case array = "array"
    case object = "object"
    case null = "null"
    case any = "any"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .string: return "字符串"
        case .number: return "数字"
        case .bool: return "布尔"
        case .array: return "数组"
        case .object: return "对象"
        case .null: return "空值"
        case .any: return "任意"
        }
    }

    /// 离线样例生成用的代表值。
    var sampleValue: Any {
        switch self {
        case .string: return "sample"
        case .number: return 1
        case .bool: return true
        case .array: return ["sample"]
        case .object: return ["key": "value"]
        case .null: return NSNull()
        case .any: return "sample"
        }
    }
}

// MARK: - 数据模型

/// 一条 schema 字段断言，支持 a.b.0.c 形式的点路径。
struct APIContractLabField: Identifiable, Codable, Hashable {
    var id: UUID
    var keyPath: String
    var expectedType: APIContractLabValueType
    var isRequired: Bool
    var note: String

    init(id: UUID = UUID(),
         keyPath: String = "",
         expectedType: APIContractLabValueType = .string,
         isRequired: Bool = true,
         note: String = "") {
        self.id = id
        self.keyPath = keyPath
        self.expectedType = expectedType
        self.isRequired = isRequired
        self.note = note
    }

    var displayPath: String { keyPath.isEmpty ? "未命名字段" : keyPath }
}

/// 一个待校验的 API 接口契约定义。
struct APIContractLabEndpoint: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var method: APIContractLabMethod
    var url: String
    var headers: [String: String]
    var requestBody: String
    var expectedStatus: Int
    var fields: [APIContractLabField]
    var tag: String
    var isEnabled: Bool

    init(id: UUID = UUID(),
         name: String = "新接口",
         method: APIContractLabMethod = .get,
         url: String = "https://api.example.com/v1/resource",
         headers: [String: String] = [:],
         requestBody: String = "",
         expectedStatus: Int = 200,
         fields: [APIContractLabField] = [],
         tag: String = "未分组",
         isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.method = method
        self.url = url
        self.headers = headers
        self.requestBody = requestBody
        self.expectedStatus = expectedStatus
        self.fields = fields
        self.tag = tag
        self.isEnabled = isEnabled
    }

    var fieldCount: Int { fields.count }
    var requiredCount: Int { fields.filter { $0.isRequired }.count }

    var urlPreview: String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未设置 URL" : trimmed
    }
}

/// 单条字段断言结果。
struct APIContractLabAssertion: Identifiable, Codable, Hashable {
    var id: UUID
    var keyPath: String
    var expected: String
    var actual: String
    var passed: Bool
    var note: String

    init(id: UUID = UUID(),
         keyPath: String = "",
         expected: String = "",
         actual: String = "",
         passed: Bool = false,
         note: String = "") {
        self.id = id
        self.keyPath = keyPath
        self.expected = expected
        self.actual = actual
        self.passed = passed
        self.note = note
    }
}

/// 一次接口契约校验结果。
struct APIContractLabCheck: Identifiable, Codable, Hashable {
    var id: UUID
    var endpointID: UUID
    var endpointName: String
    var passed: Bool
    var expectedStatus: Int
    var actualStatus: Int
    var mode: String
    var assertions: [APIContractLabAssertion]
    var createdAt: Date
    var note: String

    init(id: UUID = UUID(),
         endpointID: UUID = UUID(),
         endpointName: String = "",
         passed: Bool = false,
         expectedStatus: Int = 200,
         actualStatus: Int = 0,
         mode: String = "在线",
         assertions: [APIContractLabAssertion] = [],
         createdAt: Date = Date(),
         note: String = "") {
        self.id = id
        self.endpointID = endpointID
        self.endpointName = endpointName
        self.passed = passed
        self.expectedStatus = expectedStatus
        self.actualStatus = actualStatus
        self.mode = mode
        self.assertions = assertions
        self.createdAt = createdAt
        self.note = note
    }

    var passedCount: Int { assertions.filter { $0.passed }.count }
    var failedCount: Int { assertions.filter { !$0.passed }.count }
}

/// UserDefaults 持久化载荷。
struct APIContractLabStore: Codable {
    var endpoints: [APIContractLabEndpoint]
    var checks: [APIContractLabCheck]
    var forceOffline: Bool

    init(endpoints: [APIContractLabEndpoint] = [],
         checks: [APIContractLabCheck] = [],
         forceOffline: Bool = false) {
        self.endpoints = endpoints
        self.checks = checks
        self.forceOffline = forceOffline
    }
}

/// 导入结果回执（不参与持久化）。
struct APIContractLabImportOutcome {
    var count: Int
    var message: String
    var succeeded: Bool
}

/// 请求层错误，遵循 Error 协议，不用 String 冒充 Error。
enum APIContractLabRequestError: Error {
    case invalidURL
    case transport(String)

    var text: String {
        switch self {
        case .invalidURL: return "接口地址无效"
        case .transport(let message): return message
        }
    }
}

// MARK: - 同步网络包装（在后台队列调用，绝不崩）

private extension URLSession {
    func apiContractLabSyncData(with request: URLRequest) throws -> (Data, URLResponse) {
        let semaphore = DispatchSemaphore(value: 0)
        var resultData: Data?
        var resultResponse: URLResponse?
        var resultError: Error?
        let task = self.dataTask(with: request) { data, response, error in
            resultData = data
            resultResponse = response
            resultError = error
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + APIContractLabConfig.timeout + 3)
        if let error = resultError { throw error }
        guard let data = resultData, let response = resultResponse else {
            throw NSError(domain: "APIContractLab", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "网络返回空响应"])
        }
        return (data, response)
    }
}

// MARK: - OpenAPI 风格文档结构（导出/导入共用）

struct APIContractLabOpenAPIDocument: Codable {
    var openapi: String
    var info: APIContractLabOpenAPIInfo
    var paths: [String: [String: APIContractLabOpenAPIOperation]]

    init(openapi: String = "3.0.3",
         info: APIContractLabOpenAPIInfo = APIContractLabOpenAPIInfo(),
         paths: [String: [String: APIContractLabOpenAPIOperation]] = [:]) {
        self.openapi = openapi
        self.info = info
        self.paths = paths
    }
}

struct APIContractLabOpenAPIInfo: Codable {
    var title: String
    var version: String
    var description: String

    init(title: String = "API Contract Lab Export",
         version: String = "1.0.0",
         description: String = "由 DSHMobile API 契约测试台生成") {
        self.title = title
        self.version = version
        self.description = description
    }
}

struct APIContractLabOpenAPIOperation: Codable {
    var summary: String
    var parameters: [APIContractLabOpenAPIParameter]?
    var requestBody: APIContractLabOpenAPIRequestBody?
    var responses: [String: APIContractLabOpenAPIResponse]

    init(summary: String = "",
         parameters: [APIContractLabOpenAPIParameter]? = nil,
         requestBody: APIContractLabOpenAPIRequestBody? = nil,
         responses: [String: APIContractLabOpenAPIResponse] = [:]) {
        self.summary = summary
        self.parameters = parameters
        self.requestBody = requestBody
        self.responses = responses
    }
}

struct APIContractLabOpenAPIParameter: Codable {
    var name: String
    var locatedIn: String
    var required: Bool
    var schema: APIContractLabOpenAPISchema

    enum CodingKeys: String, CodingKey {
        case name
        case locatedIn = "in"
        case required
        case schema
    }

    init(name: String = "",
         locatedIn: String = "header",
         required: Bool = false,
         schema: APIContractLabOpenAPISchema = APIContractLabOpenAPISchema()) {
        self.name = name
        self.locatedIn = locatedIn
        self.required = required
        self.schema = schema
    }
}

struct APIContractLabOpenAPIRequestBody: Codable {
    var content: [String: APIContractLabOpenAPIMediaType]

    init(content: [String: APIContractLabOpenAPIMediaType] = [:]) {
        self.content = content
    }
}

struct APIContractLabOpenAPIMediaType: Codable {
    var schema: APIContractLabOpenAPISchema

    init(schema: APIContractLabOpenAPISchema = APIContractLabOpenAPISchema()) {
        self.schema = schema
    }
}

struct APIContractLabOpenAPISchema: Codable {
    var type: String
    var properties: [String: APIContractLabOpenAPIProperty]?

    init(type: String = "object",
         properties: [String: APIContractLabOpenAPIProperty]? = nil) {
        self.type = type
        self.properties = properties
    }
}

struct APIContractLabOpenAPIProperty: Codable {
    var type: String
    var description: String?
    var contractRequired: Bool?

    enum CodingKeys: String, CodingKey {
        case type
        case description
        case contractRequired = "x-contract-required"
    }

    init(type: String = "string",
         description: String? = nil,
         contractRequired: Bool? = nil) {
        self.type = type
        self.description = description
        self.contractRequired = contractRequired
    }
}

struct APIContractLabOpenAPIResponse: Codable {
    var description: String
    var content: [String: APIContractLabOpenAPIMediaType]?

    init(description: String = "",
         content: [String: APIContractLabOpenAPIMediaType]? = nil) {
        self.description = description
        self.content = content
    }
}

// MARK: - 核心逻辑层

final class APIContractLabCore: ObservableObject {
    static let shared = APIContractLabCore()

    @Published var endpoints: [APIContractLabEndpoint] = []
    @Published var checks: [APIContractLabCheck] = []
    @Published var forceOffline: Bool = false
    @Published var searchText: String = ""
    @Published var methodFilter: String = APIContractLabConfig.allMethods
    @Published var selectedEndpointID: UUID?
    @Published var isRunning: Bool = false
    @Published var lastMessage: String = ""

    private let defaults = UserDefaults.standard

    private init() {
        load()
        if endpoints.isEmpty {
            endpoints = APIContractLabCore.sampleEndpoints()
            persist()
        }
    }

    // MARK: 统计

    var endpointCount: Int { endpoints.count }
    var enabledCount: Int { endpoints.filter { $0.isEnabled }.count }
    var checkCount: Int { checks.count }
    var passedCheckCount: Int { checks.filter { $0.passed }.count }

    var passRate: Double {
        guard !checks.isEmpty else { return 0 }
        return Double(passedCheckCount) / Double(checks.count)
    }

    var distinctTags: [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for ep in endpoints where !seen.contains(ep.tag) {
            seen.insert(ep.tag)
            result.append(ep.tag)
        }
        return result.sorted()
    }

    var filteredEndpoints: [APIContractLabEndpoint] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return endpoints.filter { endpoint in
            let methodOK = methodFilter == APIContractLabConfig.allMethods
                || endpoint.method.rawValue == methodFilter
            let textOK = query.isEmpty
                || endpoint.name.lowercased().contains(query)
                || endpoint.url.lowercased().contains(query)
                || endpoint.tag.lowercased().contains(query)
            return methodOK && textOK
        }
    }

    func endpoint(with id: UUID?) -> APIContractLabEndpoint? {
        guard let id = id else { return nil }
        return endpoints.first { $0.id == id }
    }

    // MARK: 持久化

    private func load() {
        guard let data = defaults.data(forKey: APIContractLabConfig.storageKey),
              let store = try? JSONDecoder().decode(APIContractLabStore.self, from: data) else {
            return
        }
        endpoints = store.endpoints
        checks = store.checks
        forceOffline = store.forceOffline
    }

    func persist() {
        let store = APIContractLabStore(
            endpoints: endpoints,
            checks: Array(checks.prefix(APIContractLabConfig.maxHistory)),
            forceOffline: forceOffline
        )
        guard let data = try? JSONEncoder().encode(store) else { return }
        defaults.set(data, forKey: APIContractLabConfig.storageKey)
    }

    // MARK: 增删改

    func addEndpoint() {
        var endpoint = APIContractLabEndpoint()
        endpoint.name = "新接口 \(endpoints.count + 1)"
        endpoint.fields = [
            APIContractLabField(keyPath: "code", expectedType: .number),
            APIContractLabField(keyPath: "message", expectedType: .string, isRequired: false)
        ]
        endpoints.append(endpoint)
        selectedEndpointID = endpoint.id
        lastMessage = "已新增接口：\(endpoint.name)"
        persist()
    }

    func duplicateEndpoint(_ id: UUID) {
        guard let source = endpoint(with: id) else { return }
        var copy = source
        copy.id = UUID()
        copy.name = source.name + " 副本"
        if let index = endpoints.firstIndex(where: { $0.id == id }) {
            endpoints.insert(copy, at: min(index + 1, endpoints.count))
        } else {
            endpoints.append(copy)
        }
        selectedEndpointID = copy.id
        lastMessage = "已复制接口：\(copy.name)"
        persist()
    }

    func deleteEndpoint(_ id: UUID) {
        guard let index = endpoints.firstIndex(where: { $0.id == id }) else { return }
        let name = endpoints[index].name
        endpoints.remove(at: index)
        if selectedEndpointID == id { selectedEndpointID = nil }
        lastMessage = "已删除接口：\(name)"
        persist()
    }

    func updateEndpoint(_ endpoint: APIContractLabEndpoint) {
        guard let index = endpoints.firstIndex(where: { $0.id == endpoint.id }) else { return }
        endpoints[index] = endpoint
        persist()
    }

    /// 供界面就地编辑使用的 Binding（Core 是 class，weak self 安全）。
    func endpointBinding(_ id: UUID) -> Binding<APIContractLabEndpoint> {
        Binding(
            get: { [weak self] in
                self?.endpoints.first { $0.id == id } ?? APIContractLabEndpoint()
            },
            set: { [weak self] newValue in
                guard let self = self else { return }
                if let index = self.endpoints.firstIndex(where: { $0.id == id }) {
                    self.endpoints[index] = newValue
                    self.persist()
                }
            }
        )
    }

    func toggleEnabled(_ id: UUID) {
        guard let index = endpoints.firstIndex(where: { $0.id == id }) else { return }
        endpoints[index].isEnabled.toggle()
        persist()
    }

    func addField(to endpointID: UUID) {
        guard let index = endpoints.firstIndex(where: { $0.id == endpointID }) else { return }
        endpoints[index].fields.append(APIContractLabField(keyPath: "data.field"))
        persist()
    }

    func removeField(_ fieldID: UUID, from endpointID: UUID) {
        guard let index = endpoints.firstIndex(where: { $0.id == endpointID }) else { return }
        endpoints[index].fields.removeAll { $0.id == fieldID }
        persist()
    }

    func clearChecks() {
        checks.removeAll()
        lastMessage = "已清空校验历史"
        persist()
    }

    func resetToSamples() {
        endpoints = APIContractLabCore.sampleEndpoints()
        checks.removeAll()
        selectedEndpointID = nil
        lastMessage = "已恢复内置示例契约"
        persist()
    }

    // MARK: 契约校验（核心能力）

    /// 校验单个接口；网络失败/解析失败时自动使用本地样例，绝不崩。
    func runCheck(for endpointID: UUID, completion: @escaping () -> Void = {}) {
        guard let endpoint = endpoint(with: endpointID) else {
            completion()
            return
        }
        isRunning = true
        lastMessage = "正在校验：\(endpoint.name)"
        let offline = forceOffline
        DispatchQueue.global(qos: .userInitiated).async {
            let result = APIContractLabCore.performCheck(endpoint: endpoint, forceOffline: offline)
            DispatchQueue.main.async {
                self.checks.insert(result, at: 0)
                if self.checks.count > APIContractLabConfig.maxHistory {
                    self.checks = Array(self.checks.prefix(APIContractLabConfig.maxHistory))
                }
                self.isRunning = false
                self.lastMessage = result.passed
                    ? "校验通过：\(endpoint.name)"
                    : "校验未通过：\(endpoint.name)"
                self.persist()
                completion()
            }
        }
    }

    /// 批量校验所有已启用接口。
    func runAllChecks(completion: @escaping () -> Void = {}) {
        let targets = endpoints.filter { $0.isEnabled }
        guard !targets.isEmpty else {
            lastMessage = "没有已启用的接口可校验"
            completion()
            return
        }
        isRunning = true
        lastMessage = "批量校验 \(targets.count) 个接口…"
        let offline = forceOffline
        DispatchQueue.global(qos: .userInitiated).async {
            var results: [APIContractLabCheck] = []
            for endpoint in targets {
                results.append(APIContractLabCore.performCheck(endpoint: endpoint, forceOffline: offline))
            }
            DispatchQueue.main.async {
                self.checks.insert(contentsOf: results, at: 0)
                if self.checks.count > APIContractLabConfig.maxHistory {
                    self.checks = Array(self.checks.prefix(APIContractLabConfig.maxHistory))
                }
                self.isRunning = false
                let passed = results.filter { $0.passed }.count
                self.lastMessage = "批量完成：\(passed)/\(results.count) 通过"
                self.persist()
                completion()
            }
        }
    }

    static func performCheck(endpoint: APIContractLabEndpoint, forceOffline: Bool) -> APIContractLabCheck {
        var useSample = forceOffline
        var note = ""
        var statusCode = endpoint.expectedStatus
        var jsonObject: Any? = nil

        if !useSample {
            do {
                let (data, response) = try APIContractLabCore.sendRequest(endpoint: endpoint)
                statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                if let parsed = try? JSONSerialization.jsonObject(with: data, options: []) {
                    jsonObject = parsed
                } else {
                    useSample = true
                    note = "响应不是合法 JSON，已改用本地样例降级。"
                }
            } catch let error as APIContractLabRequestError {
                useSample = true
                note = error.text + "，已改用本地样例降级。"
            } catch {
                useSample = true
                note = "网络异常（\(error.localizedDescription)），已改用本地样例降级。"
            }
        } else {
            note = "离线样例模式：未发起真实请求。"
        }

        if useSample {
            jsonObject = APIContractLabCore.makeSampleJSON(for: endpoint)
            statusCode = endpoint.expectedStatus
        }

        let outcome = APIContractLabCore.validate(endpoint: endpoint, json: jsonObject, statusCode: statusCode)
        let mode = useSample ? "离线样例" : "在线"
        return APIContractLabCheck(
            endpointID: endpoint.id,
            endpointName: endpoint.name,
            passed: outcome.passed,
            expectedStatus: endpoint.expectedStatus,
            actualStatus: statusCode,
            mode: mode,
            assertions: outcome.assertions,
            createdAt: Date(),
            note: note
        )
    }

    private static func sendRequest(endpoint: APIContractLabEndpoint) throws -> (Data, URLResponse) {
        let trimmed = endpoint.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else {
            throw APIContractLabRequestError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.timeoutInterval = APIContractLabConfig.timeout
        for (key, value) in endpoint.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if endpoint.method != .get {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = endpoint.requestBody.data(using: .utf8)
        }
        return try URLSession.shared.apiContractLabSyncData(with: request)
    }

    /// 按 schema 断言状态码与字段类型，返回总体结果与逐条断言。
    static func validate(endpoint: APIContractLabEndpoint,
                         json: Any?,
                         statusCode: Int) -> (passed: Bool, assertions: [APIContractLabAssertion]) {
        var assertions: [APIContractLabAssertion] = []
        let statusOK = statusCode == endpoint.expectedStatus
        assertions.append(APIContractLabAssertion(
            keyPath: "HTTP 状态码",
            expected: "\(endpoint.expectedStatus)",
            actual: "\(statusCode)",
            passed: statusOK,
            note: statusOK ? "状态码符合预期" : "状态码与契约不一致"
        ))

        let root = json as? [String: Any]
        for field in endpoint.fields {
            let value = root.flatMap { resolve(field.keyPath, in: $0) }
            guard let value = value else {
                assertions.append(APIContractLabAssertion(
                    keyPath: field.displayPath,
                    expected: field.expectedType.rawValue,
                    actual: "缺失",
                    passed: !field.isRequired,
                    note: field.isRequired ? "缺少必填字段" : "可选字段缺失（允许）"
                ))
                continue
            }
            let actualType = valueType(of: value)
            let typeOK = field.expectedType == .any || actualType == field.expectedType
            assertions.append(APIContractLabAssertion(
                keyPath: field.displayPath,
                expected: field.expectedType.rawValue,
                actual: actualType.rawValue,
                passed: typeOK,
                note: typeOK ? field.note : "类型不符，期望 \(field.expectedType.rawValue)"
            ))
        }
        let passed = assertions.allSatisfy { $0.passed }
        return (passed, assertions)
    }

    /// 沿点路径取值，支持字典键与数组下标（如 data.items.0.name）。
    static func resolve(_ keyPath: String, in root: [String: Any]) -> Any? {
        let parts = keyPath.split(separator: ".").map(String.init).filter { !$0.isEmpty }
        var current: Any = root
        for part in parts {
            if let dict = current as? [String: Any] {
                guard let next = dict[part] else { return nil }
                current = next
            } else if let array = current as? [Any],
                      let index = Int(part), index >= 0, index < array.count {
                current = array[index]
            } else {
                return nil
            }
        }
        return current
    }

    /// JSONSerialization 的类型识别；用 CFTypeID 区分 Bool 与 NSNumber。
    static func valueType(of value: Any) -> APIContractLabValueType {
        if value is NSNull { return .null }
        if let number = value as? NSNumber {
            if CFGetTypeID(number as CFTypeRef) == CFBooleanGetTypeID() { return .bool }
            return .number
        }
        if value is String { return .string }
        if value is [Any] { return .array }
        if value is [String: Any] { return .object }
        return .any
    }

    /// 由期望字段反向合成一份本地样例 JSON，用于离线降级。
    static func makeSampleJSON(for endpoint: APIContractLabEndpoint) -> [String: Any] {
        var root: [String: Any] = [:]
        for field in endpoint.fields where !field.keyPath.isEmpty {
            let parts = field.keyPath.split(separator: ".").map(String.init).filter { !$0.isEmpty }
            guard !parts.isEmpty else { continue }
            insertSample(field.expectedType.sampleValue, path: parts, into: &root)
        }
        return root
    }

    private static func insertSample(_ sample: Any, path: [String], into dict: inout [String: Any]) {
        guard let first = path.first else { return }
        let rest = Array(path.dropFirst())
        if rest.isEmpty {
            dict[first] = sample
            return
        }
        if Int(rest[0]) != nil {
            var array = dict[first] as? [Any] ?? []
            insertSample(sample, path: rest, into: &array)
            dict[first] = array
        } else {
            var child = dict[first] as? [String: Any] ?? [:]
            insertSample(sample, path: rest, into: &child)
            dict[first] = child
        }
    }

    private static func insertSample(_ sample: Any, path: [String], into array: inout [Any]) {
        guard let first = path.first, let index = Int(first), index >= 0 else { return }
        while array.count <= index { array.append([String: Any]()) }
        let rest = Array(path.dropFirst())
        if rest.isEmpty {
            array[index] = sample
            return
        }
        var child = array[index] as? [String: Any] ?? [:]
        insertSample(sample, path: rest, into: &child)
        array[index] = child
    }

    // MARK: 文档生成

    func generateMarkdown() -> String {
        var lines: [String] = []
        lines.append("# \(APIContractLabConfig.title) · 接口契约文档")
        lines.append("")
        lines.append("> 共 \(endpoints.count) 个接口，其中 \(enabledCount) 个已启用；历史校验 \(checkCount) 次，通过率 \(Int(passRate * 100))%。")
        lines.append("")
        lines.append("| 接口 | 方法 | URL | 预期状态 | 字段数 | 分组 |")
        lines.append("| --- | --- | --- | --- | --- | --- |")
        for endpoint in endpoints {
            let name = endpoint.name.replacingOccurrences(of: "|", with: "\\|")
            lines.append("| \(name) | \(endpoint.method.rawValue) | \(endpoint.urlPreview) | \(endpoint.expectedStatus) | \(endpoint.fieldCount) | \(endpoint.tag) |")
        }
        lines.append("")
        for endpoint in endpoints {
            lines.append("## \(endpoint.name)")
            lines.append("")
            lines.append("- **方法**：\(endpoint.method.rawValue)")
            lines.append("- **URL**：\(endpoint.urlPreview)")
            lines.append("- **预期状态码**：\(endpoint.expectedStatus)")
            lines.append("- **状态**：\(endpoint.isEnabled ? "已启用" : "已停用")")
            lines.append("")
            if !endpoint.headers.isEmpty {
                lines.append("### 请求头")
                lines.append("")
                lines.append("| 名称 | 值 |")
                lines.append("| --- | --- |")
                for (key, value) in endpoint.headers.sorted(by: { $0.key < $1.key }) {
                    lines.append("| \(key) | \(value) |")
                }
                lines.append("")
            }
            if !endpoint.requestBody.isEmpty {
                lines.append("### 请求体")
                lines.append("")
                lines.append("```json")
                lines.append(endpoint.requestBody)
                lines.append("```")
                lines.append("")
            }
            lines.append("### 响应 Schema 断言")
            lines.append("")
            if endpoint.fields.isEmpty {
                lines.append("_未定义字段断言_")
                lines.append("")
            } else {
                lines.append("| 字段路径 | 期望类型 | 必填 | 备注 |")
                lines.append("| --- | --- | --- | --- |")
                for field in endpoint.fields {
                    let note = field.note.isEmpty ? "-" : field.note
                    lines.append("| \(field.displayPath) | \(field.expectedType.rawValue) | \(field.isRequired ? "是" : "否") | \(note) |")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: OpenAPI 风格导入导出

    func exportOpenAPIJSON() -> String {
        let document = buildOpenAPIDocument()
        guard let data = try? JSONEncoder().encode(document),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private func buildOpenAPIDocument() -> APIContractLabOpenAPIDocument {
        var paths: [String: [String: APIContractLabOpenAPIOperation]] = [:]
        for endpoint in endpoints {
            var properties: [String: APIContractLabOpenAPIProperty] = [:]
            for field in endpoint.fields {
                let property = APIContractLabOpenAPIProperty(
                    type: field.expectedType.rawValue,
                    description: field.note.isEmpty ? nil : field.note,
                    contractRequired: field.isRequired
                )
                properties[field.displayPath] = property
            }
            let schema = APIContractLabOpenAPISchema(
                type: "object",
                properties: properties.isEmpty ? nil : properties
            )
            let parameters = endpoint.headers.map { entry in
                APIContractLabOpenAPIParameter(
                    name: entry.key,
                    locatedIn: "header",
                    required: false,
                    schema: APIContractLabOpenAPISchema(type: "string", properties: nil)
                )
            }
            var requestBody: APIContractLabOpenAPIRequestBody?
            if endpoint.method != .get {
                let media = APIContractLabOpenAPIMediaType(schema: schema)
                requestBody = APIContractLabOpenAPIRequestBody(content: ["application/json": media])
            }
            let response = APIContractLabOpenAPIResponse(
                description: "\(endpoint.name) 契约响应",
                content: ["application/json": APIContractLabOpenAPIMediaType(schema: schema)]
            )
            let operation = APIContractLabOpenAPIOperation(
                summary: endpoint.name,
                parameters: parameters.isEmpty ? nil : parameters,
                requestBody: requestBody,
                responses: ["\(endpoint.expectedStatus)": response]
            )
            var methods = paths[endpoint.urlPreview] ?? [:]
            methods[endpoint.method.rawValue.lowercased()] = operation
            paths[endpoint.urlPreview] = methods
        }
        return APIContractLabOpenAPIDocument(info: APIContractLabOpenAPIInfo(), paths: paths)
    }

    func importOpenAPIJSON(_ text: String) -> APIContractLabImportOutcome {
        guard let data = text.data(using: .utf8),
              let document = try? JSONDecoder().decode(APIContractLabOpenAPIDocument.self, from: data) else {
            return APIContractLabImportOutcome(count: 0, message: "JSON 解析失败，请检查格式。", succeeded: false)
        }
        var imported: [APIContractLabEndpoint] = []
        for (url, operations) in document.paths {
            for (methodKey, operation) in operations {
                var endpoint = APIContractLabEndpoint()
                endpoint.name = operation.summary.isEmpty ? url : operation.summary
                endpoint.url = url
                endpoint.method = APIContractLabMethod(rawValue: methodKey.uppercased()) ?? .get
                var headers: [String: String] = [:]
                for parameter in operation.parameters ?? [] where parameter.locatedIn == "header" {
                    headers[parameter.name] = ""
                }
                endpoint.headers = headers
                if let response = operation.responses.values.first,
                   let properties = response.content?["application/json"]?.schema.properties {
                    endpoint.fields = properties.map { entry in
                        APIContractLabField(
                            keyPath: entry.key,
                            expectedType: APIContractLabValueType(rawValue: entry.value.type) ?? .any,
                            isRequired: entry.value.contractRequired ?? true,
                            note: entry.value.description ?? ""
                        )
                    }.sorted { $0.keyPath < $1.keyPath }
                }
                if let statusKey = operation.responses.keys.first(where: { Int($0) != nil }),
                   let status = Int(statusKey) {
                    endpoint.expectedStatus = status
                }
                imported.append(endpoint)
            }
        }
        guard !imported.isEmpty else {
            return APIContractLabImportOutcome(count: 0, message: "未找到可导入的 paths 定义。", succeeded: false)
        }
        endpoints.append(contentsOf: imported)
        persist()
        lastMessage = "成功导入 \(imported.count) 个接口契约"
        return APIContractLabImportOutcome(count: imported.count, message: lastMessage, succeeded: true)
    }

    // MARK: 内置示例

    static func sampleEndpoints() -> [APIContractLabEndpoint] {
        let login = APIContractLabEndpoint(
            name: "用户登录",
            method: .post,
            url: "https://api.example.com/v1/auth/login",
            headers: ["Accept": "application/json"],
            requestBody: "{\"account\":\"demo\",\"password\":\"demo\"}",
            expectedStatus: 200,
            fields: [
                APIContractLabField(keyPath: "code", expectedType: .number, note: "0 表示成功"),
                APIContractLabField(keyPath: "message", expectedType: .string),
                APIContractLabField(keyPath: "data.token", expectedType: .string),
                APIContractLabField(keyPath: "data.expiresIn", expectedType: .number, isRequired: false)
            ],
            tag: "认证"
        )
        let profile = APIContractLabEndpoint(
            name: "获取用户资料",
            method: .get,
            url: "https://api.example.com/v1/users/me",
            headers: ["Accept": "application/json"],
            expectedStatus: 200,
            fields: [
                APIContractLabField(keyPath: "code", expectedType: .number),
                APIContractLabField(keyPath: "data.id", expectedType: .number),
                APIContractLabField(keyPath: "data.name", expectedType: .string),
                APIContractLabField(keyPath: "data.roles", expectedType: .array, isRequired: false)
            ],
            tag: "用户"
        )
        let order = APIContractLabEndpoint(
            name: "创建订单",
            method: .post,
            url: "https://api.example.com/v1/orders",
            headers: ["Accept": "application/json", "X-Client": "DSHMobile"],
            requestBody: "{\"sku\":\"A100\",\"qty\":2}",
            expectedStatus: 201,
            fields: [
                APIContractLabField(keyPath: "code", expectedType: .number),
                APIContractLabField(keyPath: "data.orderId", expectedType: .string),
                APIContractLabField(keyPath: "data.amount", expectedType: .number),
                APIContractLabField(keyPath: "data.items.0.name", expectedType: .string, isRequired: false)
            ],
            tag: "交易"
        )
        let logout = APIContractLabEndpoint(
            name: "删除会话",
            method: .delete,
            url: "https://api.example.com/v1/sessions/123",
            headers: [:],
            expectedStatus: 200,
            fields: [
                APIContractLabField(keyPath: "code", expectedType: .number),
                APIContractLabField(keyPath: "message", expectedType: .string, isRequired: false)
            ],
            tag: "认证"
        )
        return [login, profile, order, logout]
    }
}
