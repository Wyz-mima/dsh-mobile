import Foundation

/// MCP 服务器连通性探测结果，供 UI「测试连接」展示。
struct MCPProbeResult: Identifiable, Hashable {
    let id: UUID
    let ok: Bool
    let latencyMS: Int
    let toolCount: Int
    let message: String

    init(id: UUID = UUID(), ok: Bool, latencyMS: Int, toolCount: Int, message: String) {
        self.id = id
        self.ok = ok
        self.latencyMS = latencyMS
        self.toolCount = toolCount
        self.message = message
    }
}

// ============================================================================
// MCP 客户端（Codable 模型驱动版）
// 纯 Foundation 实现：JSON-RPC 2.0 over HTTP，支持自定义 Base URL + Bearer token。
// 兼容 Swift 5.9 / iOS 15+，无第三方库、无 any / _sendable 复杂并发。
// 默认走「请求-响应」；SSE 为可选增强（config.useSSE），用 URLSession bytes 手动解析。
// ============================================================================

// MARK: - 任意 JSON 值的 Codable 封装

/// 协议中的 inputSchema / capabilities 结构不固定，用间接枚举承载，
/// 彻底避免 [String: Any] 无法 Codable、以及 NSNumber 在 Bool/Int 间误判的问题。
indirect enum MCPJSONValue: Codable, Hashable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([MCPJSONValue])
    case object([String: MCPJSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        // Bool 优先，避免 JSON true 被当成整数 1
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([MCPJSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: MCPJSONValue].self) { self = .object(v); return }
        self = .null
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// 从 Data 解码；arguments 字典先经 JSONSerialization 转 Data，保证类型精确。
    static func from(data: Data) -> MCPJSONValue {
        (try? JSONDecoder().decode(MCPJSONValue.self, from: data)) ?? .object([:])
    }

    /// 转成 Any，供 function calling 的 parameters 字典使用。
    var anyValue: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let v): return v
        case .int(let v): return v
        case .double(let v): return v
        case .string(let v): return v
        case .array(let v): return v.map { $0.anyValue }
        case .object(let v): return v.mapValues { $0.anyValue }
        }
    }

    var objectValue: [String: Any] { anyValue as? [String: Any] ?? [:] }
}

// MARK: - JSON-RPC 2.0 模型

/// 请求：带 id，期望响应。params 为 nil 时 JSONEncoder 会省略该字段（符合规范）。
struct JSONRPCRequest: Encodable {
    let jsonrpc: String
    let id: Int
    let method: String
    let params: MCPJSONValue?

    init(id: Int, method: String, params: MCPJSONValue? = nil) {
        self.jsonrpc = "2.0"
        self.id = id
        self.method = method
        self.params = params
    }
}

/// 通知：无 id，服务端不返回结果（如 notifications/initialized）。
struct JSONRPCNotification: Encodable {
    let jsonrpc: String
    let method: String
    let params: MCPJSONValue?

    init(method: String, params: MCPJSONValue? = nil) {
        self.jsonrpc = "2.0"
        self.method = method
        self.params = params
    }
}

struct JSONRPCError: Codable {
    let code: Int
    let message: String
    let data: MCPJSONValue?

    enum CodingKeys: String, CodingKey { case code, message, data }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = (try? c.decode(Int.self, forKey: .code)) ?? -1
        message = (try? c.decode(String.self, forKey: .message)) ?? "未知 RPC 错误"
        data = try? c.decode(MCPJSONValue.self, forKey: .data)
    }
}

/// 通用响应：id 容错成 Int?（兼容服务端返回字符串 id），result / error 二选一。
struct JSONRPCResponse<T: Decodable>: Decodable {
    let jsonrpc: String
    let id: Int?
    let result: T?
    let error: JSONRPCError?

    enum CodingKeys: String, CodingKey { case jsonrpc, id, result, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jsonrpc = (try? c.decode(String.self, forKey: .jsonrpc)) ?? "2.0"
        if let n = try? c.decode(Int.self, forKey: .id) { id = n }
        else if let s = try? c.decode(String.self, forKey: .id) { id = Int(s) }
        else { id = nil }
        result = try? c.decode(T.self, forKey: .result)
        error = try? c.decode(JSONRPCError.self, forKey: .error)
    }
}

// MARK: - MCP 协议模型

struct MCPImplementation: Codable, Hashable {
    let name: String
    let version: String
}

/// initialize 请求参数（字段名与 MCP 规范一致）。
struct MCPInitializeParams: Encodable {
    let protocolVersion: String
    let capabilities: MCPJSONValue
    let clientInfo: MCPImplementation

    enum CodingKeys: String, CodingKey {
        case protocolVersion, capabilities, clientInfo
    }
}

/// initialize 结果。serverInfo 兼容下划线写法。
struct MCPInitializeResult: Decodable {
    let protocolVersion: String
    let capabilities: MCPJSONValue
    let serverInfo: MCPImplementation?
    let instructions: String?

    enum CodingKeys: String, CodingKey {
        case protocolVersion, capabilities, instructions
        case serverInfo = "serverInfo"
        case serverInfoLegacy = "server_info"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        protocolVersion = (try? c.decode(String.self, forKey: .protocolVersion)) ?? ""
        capabilities = (try? c.decode(MCPJSONValue.self, forKey: .capabilities)) ?? .object([:])
        serverInfo = (try? c.decode(MCPImplementation.self, forKey: .serverInfo))
            ?? (try? c.decode(MCPImplementation.self, forKey: .serverInfoLegacy))
        instructions = try? c.decode(String.self, forKey: .instructions)
    }
}

/// tools/list 中的一个工具。description 与 inputSchema 用 CodingKeys 兼容下划线别名。
struct MCPTool: Codable, Hashable {
    let name: String
    let desc: String
    let inputSchema: MCPJSONValue

    enum CodingKeys: String, CodingKey {
        case name
        case desc = "description"
        case inputSchema = "inputSchema"
        case inputSchemaLegacy = "input_schema"
    }

    init(name: String, desc: String, inputSchema: MCPJSONValue) {
        self.name = name
        self.desc = desc
        self.inputSchema = inputSchema
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        desc = (try? c.decode(String.self, forKey: .desc)) ?? ""
        inputSchema = (try? c.decode(MCPJSONValue.self, forKey: .inputSchema))
            ?? (try? c.decode(MCPJSONValue.self, forKey: .inputSchemaLegacy))
            ?? .object([:])
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(desc, forKey: .desc)
        try c.encode(inputSchema, forKey: .inputSchema)
    }
}

struct MCPToolListResult: Decodable {
    let tools: [MCPTool]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case tools
        case nextCursor = "nextCursor"
        case nextCursorLegacy = "next_cursor"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tools = (try? c.decode([MCPTool].self, forKey: .tools)) ?? []
        nextCursor = (try? c.decode(String.self, forKey: .nextCursor))
            ?? (try? c.decode(String.self, forKey: .nextCursorLegacy))
    }
}

/// tools/call 的 content 项。非 text 项（image/audio/resource）保留原始 JSON。
struct MCPContent: Codable, Hashable {
    let type: String
    let raw: MCPJSONValue

    enum CodingKeys: String, CodingKey { case type }

    init(type: String, raw: MCPJSONValue) {
        self.type = type
        self.raw = raw
    }

    init(from decoder: Decoder) throws {
        // 只向 decoder 请求一次 singleValueContainer，避免重复请求容器导致部分 JSONDecoder 失败。
        let value = (try? MCPJSONValue(from: decoder)) ?? .object([:])
        raw = value
        if case .object(let o) = value, case .string(let s)? = o["type"] {
            type = s
        } else {
            type = "text"
        }
    }

    func encode(to encoder: Encoder) throws { try raw.encode(to: encoder) }

    var text: String? {
        if case .object(let o) = raw, case .string(let s)? = o["text"] { return s }
        return nil
    }
}

struct MCPCallToolResult: Decodable {
    let content: [MCPContent]
    let isError: Bool

    enum CodingKeys: String, CodingKey {
        case content
        case isError = "isError"
        case isErrorLegacy = "is_error"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        content = (try? c.decode([MCPContent].self, forKey: .content)) ?? []
        isError = (try? c.decode(Bool.self, forKey: .isError))
            ?? (try? c.decode(Bool.self, forKey: .isErrorLegacy)) ?? false
    }
}

// MARK: - 服务器配置

/// 一个用户添加的 MCP server。整体 Codable，直接存 UserDefaults。
/// CodingKeys 同时兼容历史下划线字段，旧配置不会丢。
struct MCPServerConfig: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var baseURL: String        // 完整 MCP endpoint，如 http://127.0.0.1:3000/mcp
    var bearerToken: String
    var enabled: Bool
    var timeout: TimeInterval
    var useSSE: Bool           // 可选增强：强制按 SSE 逐行解析响应

    init(id: UUID = UUID(),
         name: String = "",
         baseURL: String = "",
         bearerToken: String = "",
         enabled: Bool = true,
         timeout: TimeInterval = 20,
         useSSE: Bool = false) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.bearerToken = bearerToken
        self.enabled = enabled
        self.timeout = timeout
        self.useSSE = useSSE
    }

    enum CodingKeys: String, CodingKey {
        case id, name, enabled, timeout
        case baseURL = "baseURL"
        case baseURLLegacy = "base_url"
        case bearerToken = "bearerToken"
        case bearerTokenLegacy = "bearer_token"
        case useSSE = "useSSE"
        case useSSELegacy = "sse"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        baseURL = (try? c.decode(String.self, forKey: .baseURL))
            ?? (try? c.decode(String.self, forKey: .baseURLLegacy)) ?? ""
        bearerToken = (try? c.decode(String.self, forKey: .bearerToken))
            ?? (try? c.decode(String.self, forKey: .bearerTokenLegacy)) ?? ""
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        timeout = (try? c.decode(Double.self, forKey: .timeout)) ?? 20
        useSSE = (try? c.decode(Bool.self, forKey: .useSSE))
            ?? (try? c.decode(Bool.self, forKey: .useSSELegacy)) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(baseURL, forKey: .baseURL)
        try c.encode(bearerToken, forKey: .bearerToken)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(timeout, forKey: .timeout)
        try c.encode(useSSE, forKey: .useSSE)
    }

    var displayName: String { name.isEmpty ? (baseURL.isEmpty ? "未命名 MCP" : baseURL) : name }

    /// 工具名前缀用的安全标识：仅保留 ASCII 字母数字，下划线转连字符。
    var slug: String {
        var raw = ""
        for scalar in name.unicodeScalars {
            let v = scalar.value
            let isAlpha = (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
            let isDigit = (v >= 48 && v <= 57)
            if isAlpha || isDigit || v == 95 { raw.unicodeScalars.append(scalar) }
        }
        let cleaned = raw.replacingOccurrences(of: "_", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return cleaned.isEmpty ? "server" : cleaned
    }
}

/// 发现的工具 + 来源 server，供视图与桥接层使用。
struct MCPDiscoveredTool: Identifiable, Codable, Hashable {
    let id: UUID
    var serverID: UUID
    var tool: MCPTool

    init(id: UUID = UUID(), serverID: UUID, tool: MCPTool) {
        self.id = id
        self.serverID = serverID
        self.tool = tool
    }
}

// MARK: - 错误类型

enum MCPClientError: LocalizedError {
    case invalidURL(String)
    case http(Int, String)
    case rpc(Int, String)
    case badResponse
    case emptyResponse
    case disconnected

    var errorDescription: String? {
        switch self {
        case .invalidURL(let u): return "MCP 地址无效：\(u)（请填完整 http:// 或 https:// 地址）"
        case .http(let code, let msg): return "HTTP \(code)：\(msg)"
        case .rpc(let code, let msg): return "JSON-RPC 错误 \(code)：\(msg)"
        case .badResponse: return "服务端返回的不是合法 JSON-RPC 响应"
        case .emptyResponse: return "服务端未返回匹配的 JSON-RPC 响应"
        case .disconnected: return "读取响应时连接中断"
        }
    }
}

// MARK: - 客户端

/// 单次 MCP 会话：持有 session id、自增请求 id、协商后的协议版本。
/// 标 @MainActor 与项目 ChatViewModel 的隔离方式一致，避免 Swift 并发隔离错误；
/// 所有网络等待均为 async，不阻塞 UI。
@MainActor
final class MCPClient {
    private let config: MCPServerConfig
    private var sessionID: String?
    private var nextID: Int = 1
    private var protocolVersion: String = "2024-11-05"
    private let decoder = JSONDecoder()

    init(config: MCPServerConfig) { self.config = config }

    /// 握手。返回服务端 result（含 capabilities / protocolVersion）。
    @discardableResult
    func initialize() async throws -> MCPInitializeResult {
        let params = MCPInitializeParams(
            protocolVersion: protocolVersion,
            capabilities: .object([:]),
            clientInfo: MCPImplementation(name: "DSHMobile", version: "1.0.0")
        )
        let paramsData = try JSONEncoder().encode(params)
        let result: MCPInitializeResult = try await perform(
            method: "initialize",
            params: MCPJSONValue.from(data: paramsData),
            id: nextID
        )
        nextID += 1
        if !result.protocolVersion.isEmpty { protocolVersion = result.protocolVersion }
        return result
    }

    /// 握手完成通知：JSON-RPC notification，服务端不回结果。
    func notifyInitialized() async throws {
        let body = try JSONEncoder().encode(JSONRPCNotification(method: "notifications/initialized"))
        let request = try makeRequest(body: body)
        let (_, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse {
            if let sid = http.value(forHTTPHeaderField: "Mcp-Session-Id"), !sid.isEmpty { sessionID = sid }
            if !(200..<300).contains(http.statusCode) {
                throw MCPClientError.http(http.statusCode, "初始化通知被拒绝")
            }
        }
    }

    /// 列出服务端工具。
    func listTools() async throws -> [MCPTool] {
        let result: MCPToolListResult = try await perform(method: "tools/list", params: nil, id: nextID)
        nextID += 1
        return result.tools
    }

    /// 调用工具，把 MCP content 压成一段可直接塞进 tool 消息的文本。
    func callTool(name: String, arguments: MCPJSONValue) async throws -> String {
        let params: MCPJSONValue = .object([
            "name": .string(name),
            "arguments": arguments
        ])
        let result: MCPCallToolResult = try await perform(method: "tools/call", params: params, id: nextID)
        nextID += 1
        return Self.flatten(result)
    }

    /// 连通性探测：initialize + initialized 通知 + tools/list，返回耗时毫秒。
    func probe() async throws -> MCPProbeResult {
        let start = Date()
        _ = try await initialize()
        try await notifyInitialized()
        let tools = try await listTools()
        return MCPProbeResult(ok: true,
                              latencyMS: Int(Date().timeIntervalSince(start) * 1000),
                              toolCount: tools.count,
                              message: "连接正常，发现 \(tools.count) 个工具")
    }

    // MARK: 底层传输

    private func makeRequest(body: Data) throws -> URLRequest {
        guard !config.baseURL.isEmpty, let url = URL(string: config.baseURL) else {
            throw MCPClientError.invalidURL(config.baseURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
        req.timeoutInterval = config.timeout
        if !config.bearerToken.isEmpty {
            req.setValue("Bearer \(config.bearerToken)", forHTTPHeaderField: "Authorization")
        }
        if let sid = sessionID, !sid.isEmpty { req.setValue(sid, forHTTPHeaderField: "Mcp-Session-Id") }
        req.httpBody = body
        return req
    }

    private func perform<T: Decodable>(method: String,
                                       params: MCPJSONValue?,
                                       id: Int) async throws -> T {
        let body = try JSONEncoder().encode(JSONRPCRequest(id: id, method: method, params: params))
        let request = try makeRequest(body: body)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let http = response as? HTTPURLResponse
        if let sid = http?.value(forHTTPHeaderField: "Mcp-Session-Id"), !sid.isEmpty { sessionID = sid }
        let contentType = http?.value(forHTTPHeaderField: "Content-Type") ?? ""

        if let code = http?.statusCode, !(200..<300).contains(code) {
            let detail = await Self.readLines(bytes, limit: 6).joined(separator: " ")
            throw MCPClientError.http(code, detail)
        }

        // 默认请求-响应；SSE 为可选增强，用 bytes.lines 手动解析。
        let isSSE = config.useSSE || contentType.contains("text/event-stream")
        let objects: [Data]
        if isSSE {
            objects = await Self.sseObjects(from: bytes, maxLines: 4000)
        } else {
            var data = Data()
            do {
                for try await byte in bytes { data.append(byte) }
            } catch {
                throw MCPClientError.disconnected
            }
            objects = data.isEmpty ? [] : [data]
        }

        for obj in objects {
            guard let resp = try? decoder.decode(JSONRPCResponse<T>.self, from: obj) else { continue }
            if let e = resp.error { throw MCPClientError.rpc(e.code, e.message) }
            if let result = resp.result, resp.id == nil || resp.id == id { return result }
        }
        throw MCPClientError.emptyResponse
    }

    /// SSE 逐行解析：累积 data: 行，遇空行视为一个事件结束；忽略注释/字段行。
    private static func sseObjects(from bytes: URLSession.AsyncBytes, maxLines: Int) async -> [Data] {
        var out: [Data] = []
        var dataLines: [String] = []

        func flush() {
            guard !dataLines.isEmpty else { return }
            let payload = dataLines.joined(separator: "\n")
            dataLines.removeAll()
            guard payload != "[DONE]", let d = payload.data(using: .utf8) else { return }
            out.append(d)
        }

        do {
            var count = 0
            for try await line in bytes.lines {
                count += 1
                if count > maxLines { break }
                if line.isEmpty { flush(); continue }
                if line.hasPrefix("data:") {
                    var v = String(line.dropFirst(5))
                    if v.hasPrefix(" ") { v.removeFirst() }
                    dataLines.append(v)
                }
            }
            flush()
        } catch {
            // 流中断时返回已解析到的部分，上层按 id 匹配或报 emptyResponse。
        }
        return out
    }

    /// HTTP 错误时读前几行作为详情。
    private static func readLines(_ bytes: URLSession.AsyncBytes, limit: Int) async -> [String] {
        var lines: [String] = []
        do {
            for try await line in bytes.lines {
                lines.append(line)
                if lines.count >= limit { break }
            }
        } catch {
            // 忽略读取错误，返回已拿到内容
        }
        return lines
    }

    /// content 压平：text 直接拼接；image/audio/resource 以 pretty JSON 保留。
    private static func flatten(_ result: MCPCallToolResult) -> String {
        var texts: [String] = []
        var extras: [String] = []
        for item in result.content {
            if item.type == "text", let t = item.text { texts.append(t) }
            else { extras.append(mcpJSONString(item.raw)) }
        }
        let joined = texts.joined(separator: "\n")
        let merged = extras.isEmpty ? joined : ([joined] + extras).filter { !$0.isEmpty }.joined(separator: "\n")
        return result.isError ? "MCP 工具报告错误：\(merged)" : merged
    }
}

// MARK: - 文件级工具函数

func mcpJSONString(_ value: MCPJSONValue) -> String {
    guard let d = try? JSONEncoder().encode(value) else { return "{}" }
    return String(data: d, encoding: .utf8) ?? "{}"
}

func mcpPrettyJSON(_ value: MCPJSONValue) -> String {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let d = try? enc.encode(value) else { return "{}" }
    return String(data: d, encoding: .utf8) ?? "{}"
}

// MARK: - 统一工具描述桥接

/// 与 OpenAI function calling 结构一致的 Codable 定义，
/// 字段形状与项目 PluginService.toolDefinitions() 完全相同。
struct MCPFunctionDefinition: Codable {
    let type: String
    let function: MCPFunctionBody

    struct MCPFunctionBody: Codable {
        let name: String
        let description: String
        let parameters: MCPJSONValue
    }
}

/// 把 MCP 工具映射成 App 内统一工具：加前缀避免跨 server 重名，并支持反解路由。
enum MCPToolBridge {
    static let prefix = "mcp__"

    /// 给大模型看到的工具名（OpenAI function.name 限 64 字符）。
    static func externalName(serverSlug: String, toolName: String) -> String {
        String((prefix + serverSlug + "__" + toolName).prefix(64))
    }

    /// 反解工具名，只切第一个 "__"（工具名本身可含 "__"）。
    static func parse(_ name: String) -> (slug: String, toolName: String)? {
        guard name.hasPrefix(prefix) else { return nil }
        let rest = String(name.dropFirst(prefix.count))
        guard let range = rest.range(of: "__") else { return nil }
        let slug = String(rest[..<range.lowerBound])
        let toolName = String(rest[range.upperBound...])
        guard !slug.isEmpty, !toolName.isEmpty else { return nil }
        return (slug, toolName)
    }

    /// 生成与 PluginService.toolDefinitions() 同格式的 [[String: Any]]。
    static func definitions(servers: [MCPServerConfig],
                            discovered: [MCPDiscoveredTool]) -> [[String: Any]] {
        discovered.compactMap { item in
            guard let server = servers.first(where: { $0.id == item.serverID }), server.enabled else { return nil }
            let name = externalName(serverSlug: server.slug, toolName: item.tool.name)
            let desc = "[\(server.displayName)] \(item.tool.desc)"
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let def = MCPFunctionDefinition(
                type: "function",
                function: .init(name: name, description: desc, parameters: item.tool.inputSchema)
            )
            guard let data = try? JSONEncoder().encode(def),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            return obj
        }
    }

    /// AI 传来的 arguments 字典 -> MCPJSONValue。先 JSONSerialization 再解码，
    /// 避免 NSNumber 在 Bool / Int 之间误判。
    static func makeArguments(_ dict: [String: Any]) -> MCPJSONValue {
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return .object([:]) }
        return MCPJSONValue.from(data: data)
    }
}

// MARK: - 服务器存储与调用入口

/// 与 PluginStore 持久化方式一致。整体 @MainActor：UI 直接观察，ChatViewModel 调用无需额外 Task 包裹。
@MainActor
final class MCPServerStore: ObservableObject {
    static let shared = MCPServerStore()

    @Published var servers: [MCPServerConfig] = []
    @Published var tools: [MCPDiscoveredTool] = []
    @Published var lastMessage: String = ""

    private let storageKey = "dsh_mcp_servers_v2"

    init() { load() }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let arr = try? JSONDecoder().decode([MCPServerConfig].self, from: data) else { return }
        servers = arr
    }

    func save() {
        guard let data = try? JSONEncoder().encode(servers) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    func add(_ server: MCPServerConfig) {
        servers.removeAll { $0.id == server.id }
        servers.append(server)
        save()
    }

    func update(_ server: MCPServerConfig) {
        if let i = servers.firstIndex(where: { $0.id == server.id }) { servers[i] = server }
        save()
    }

    func remove(_ server: MCPServerConfig) {
        servers.removeAll { $0.id == server.id }
        tools.removeAll { $0.serverID == server.id }
        save()
    }

    /// 逐个连接启用的 server 拉取 tools/list，合并进缓存；单个失败不影响其它。
    func refreshTools() async {
        var all: [MCPDiscoveredTool] = []
        var problems: [String] = []
        for server in servers where server.enabled {
            do {
                let client = MCPClient(config: server)
                _ = try await client.initialize()
                try await client.notifyInitialized()
                let list = try await client.listTools()
                for tool in list {
                    all.append(MCPDiscoveredTool(serverID: server.id, tool: tool))
                }
            } catch {
                problems.append("\(server.displayName)：\(error.localizedDescription)")
            }
        }
        tools = all
        lastMessage = problems.isEmpty
            ? "已加载 \(all.count) 个 MCP 工具"
            : "已加载 \(all.count) 个工具；失败：\(problems.joined(separator: "；"))"
    }

    /// 连通性测试 + 延迟测速，供 UI 的「测试连接」按钮使用。
    func test(_ server: MCPServerConfig) async -> MCPProbeResult {
        do { return try await MCPClient(config: server).probe() }
        catch {
            return MCPProbeResult(ok: false, latencyMS: 0, toolCount: 0,
                                  message: error.localizedDescription)
        }
    }

    /// 生成与 PluginService.toolDefinitions() 同格式的 tools 数组。
    func toolDefinitions() -> [[String: Any]] {
        MCPToolBridge.definitions(servers: servers, discovered: tools)
    }

    func isMCPTool(_ name: String) -> Bool { MCPToolBridge.parse(name) != nil }

    /// 按前缀路由到对应 server 调用，返回与内置插件一致的 payload 结构。
    func call(name: String, arguments: [String: Any]) async -> [String: Any] {
        guard let parsed = MCPToolBridge.parse(name),
              let server = servers.first(where: { $0.slug == parsed.slug && $0.enabled }) else {
            return ["ok": false, "error": "MCP 工具或服务不存在：\(name)"]
        }
        let client = MCPClient(config: server)
        do {
            try await client.initialize()
            try await client.notifyInitialized()
            let text = try await client.callTool(
                name: parsed.toolName,
                arguments: MCPToolBridge.makeArguments(arguments)
            )
            return ["ok": true, "result": text]
        } catch {
            return ["ok": false, "error": error.localizedDescription]
        }
    }
}
