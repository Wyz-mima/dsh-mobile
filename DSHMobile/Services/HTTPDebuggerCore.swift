import Foundation
import SwiftUI

// MARK: - 请求方法

/// HTTP 请求方法。以字符串原始值存储，便于 Codable 持久化。
enum HTTPDebuggerMethod: String, Codable, CaseIterable, Identifiable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"

    var id: String { return rawValue }

    /// 展示用名称。
    var displayName: String { return rawValue }

    /// 方法的标记色（十六进制字符串，避免 Color 参与编解码）。
    var colorHex: String {
        switch self {
        case .get: return "#2ED47A"
        case .post: return "#4F7CFF"
        case .put: return "#FF9F43"
        case .delete: return "#FF5E5B"
        }
    }

    /// 保守处理：GET 不发送请求体，其余方法允许携带请求体。
    var allowsBody: Bool {
        return self != .get
    }
}

// MARK: - 数据模型

/// 单个请求头键值对。isEnabled 便于临时禁用某一行而不必删除。
struct HTTPDebuggerHeader: Identifiable, Codable, Equatable {
    var id: UUID
    var key: String
    var value: String
    var isEnabled: Bool

    init(id: UUID = UUID(),
         key: String = "",
         value: String = "",
         isEnabled: Bool = true) {
        self.id = id
        self.key = key
        self.value = value
        self.isEnabled = isEnabled
    }
}

/// 可保存到本地集合的一条命名请求。
struct HTTPDebuggerRequest: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var method: HTTPDebuggerMethod
    var urlString: String
    var headers: [HTTPDebuggerHeader]
    var body: String

    init(id: UUID = UUID(),
         name: String = "未命名请求",
         method: HTTPDebuggerMethod = .get,
         urlString: String = "",
         headers: [HTTPDebuggerHeader] = [],
         body: String = "") {
        self.id = id
        self.name = name
        self.method = method
        self.urlString = urlString
        self.headers = headers
        self.body = body
    }
}

/// 一次请求的响应快照（不持久化，仅用于展示）。
struct HTTPDebuggerResponse: Identifiable {
    let id: UUID
    let statusCode: Int
    let statusText: String
    let durationSeconds: Double
    let headerSummary: String
    let bodyRaw: String
    let bodyPretty: String
    let isJSON: Bool
    let urlString: String
    let method: HTTPDebuggerMethod
    let responseSize: Int

    /// 是否为 2xx 成功响应。
    var isSuccess: Bool {
        return (200..<300).contains(statusCode)
    }

    /// 状态码文案。
    var statusDescription: String {
        return statusText.isEmpty ? "\(statusCode)" : "\(statusCode) \(statusText)"
    }

    /// 耗时文案。
    var durationText: String {
        return String(format: "%.3f 秒", durationSeconds)
    }

    /// 响应体大小文案。
    var sizeText: String {
        if responseSize < 1024 { return "\(responseSize) B" }
        return String(format: "%.1f KB", Double(responseSize) / 1024.0)
    }
}

/// 写入 UserDefaults 的完整数据结构。
struct HTTPDebuggerStore: Codable {
    var requests: [HTTPDebuggerRequest] = []
}

// MARK: - 快捷预设

/// 内置示例请求（匿名免费接口，无需真实账号密钥）。
struct HTTPDebuggerPreset: Identifiable {
    let id: String
    let name: String
    let summary: String
    let request: HTTPDebuggerRequest

    static let presets: [HTTPDebuggerPreset] = [
        HTTPDebuggerPreset(
            id: "free-ai-chat-completions",
            name: "免费 AI 对话",
            summary: "api.apisfreellm.com · key=free · model=free-ai",
            request: HTTPDebuggerRequest(
                name: "免费 AI 对话示例",
                method: .post,
                urlString: "https://api.apisfreellm.com/v1/chat/completions",
                headers: [
                    HTTPDebuggerHeader(key: "Content-Type", value: "application/json"),
                    HTTPDebuggerHeader(key: "Authorization", value: "Bearer free")
                ],
                body: """
{
  "model": "free-ai",
  "messages": [
    {"role": "user", "content": "你好，请用一句话介绍自己"}
  ],
  "temperature": 0.7
}
"""
            )
        )
    ]
}

// MARK: - 状态管理

/// HTTP 请求调试台核心：编辑请求、URLSession async/await 发送、响应解析、集合持久化。
class HTTPDebuggerCore: ObservableObject {
    /// 当前选中的方法。
    @Published var method: HTTPDebuggerMethod = .get
    /// 当前 URL 输入。
    @Published var urlString: String = ""
    /// 当前请求头列表（至少保留一行便于编辑）。
    @Published var headers: [HTTPDebuggerHeader] = [HTTPDebuggerHeader()]
    /// 当前请求体文本。
    @Published var body: String = ""
    /// 本地保存的命名请求（只读对外，增删改走方法）。
    @Published private(set) var savedRequests: [HTTPDebuggerRequest] = []
    /// 是否正在发送。
    @Published private(set) var isSending = false
    /// 最近一次响应。
    @Published private(set) var lastResponse: HTTPDebuggerResponse? = nil
    /// 面向用户的错误提示（校验失败 / 无网 / 超时 / 其他异常）。
    @Published var errorMessage: String? = nil

    private let storageKey = "HTTPDebugger.Store.v1"
    private let timeoutInterval: TimeInterval = 20

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(HTTPDebuggerStore.self, from: data) {
            self.savedRequests = decoded.requests
        }
    }

    // MARK: 本地持久化

    /// 将集合写入 UserDefaults。
    func save() {
        let store = HTTPDebuggerStore(requests: savedRequests)
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 集合操作

    /// 保存当前编辑器内容为命名请求。
    func saveCurrentRequest(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let urlFallback = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? (urlFallback.isEmpty ? "未命名请求" : urlFallback) : trimmed
        let item = HTTPDebuggerRequest(name: finalName,
                                       method: method,
                                       urlString: urlString,
                                       headers: headers,
                                       body: body)
        savedRequests.append(item)
        save()
    }

    /// 套用已保存的请求。
    func applySavedRequest(id: UUID) {
        guard let item = savedRequests.first(where: { $0.id == id }) else { return }
        apply(item)
    }

    /// 删除已保存的请求。
    func deleteSavedRequest(id: UUID) {
        savedRequests.removeAll { $0.id == id }
        save()
    }

    /// 套用内置预设。
    func applyPreset(id: String) {
        guard let preset = HTTPDebuggerPreset.presets.first(where: { $0.id == id }) else { return }
        apply(preset.request)
    }

    /// 统一的套用逻辑：重新生成请求头 id，避免列表复用时出现重复标识。
    private func apply(_ item: HTTPDebuggerRequest) {
        method = item.method
        urlString = item.urlString
        headers = item.headers.map { header in
            return HTTPDebuggerHeader(id: UUID(),
                                      key: header.key,
                                      value: header.value,
                                      isEnabled: header.isEnabled)
        }
        body = item.body
        errorMessage = nil
        lastResponse = nil
    }

    // MARK: 编辑器操作

    /// 新增一行请求头。
    func addHeader() {
        headers.append(HTTPDebuggerHeader())
    }

    /// 删除指定请求头。
    func removeHeader(id: UUID) {
        headers.removeAll { $0.id == id }
    }

    /// 清空编辑器（不影响已保存集合）。
    func clearEditor() {
        method = .get
        urlString = ""
        headers = [HTTPDebuggerHeader()]
        body = ""
        errorMessage = nil
        lastResponse = nil
    }

    // MARK: 发送请求

    /// 发送请求。使用 async/await，主线程调用；所有 @Published 更新均在主线程完成。
    /// - Note: 非 2xx 不算异常，仍会记录响应并在 UI 中标红；网络层错误才进入 errorMessage。
    @MainActor
    func send() async {
        errorMessage = nil
        lastResponse = nil

        let prepared = HTTPDebuggerCore.buildRequest(method: method,
                                                      urlString: urlString,
                                                      headers: headers,
                                                      body: body,
                                                      timeout: timeoutInterval)
        guard let request = prepared.request else {
            errorMessage = prepared.message
            return
        }

        isSending = true
        let start = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let elapsed = Date().timeIntervalSince(start)
            lastResponse = HTTPDebuggerCore.buildResponse(data: data,
                                                          response: response,
                                                          elapsed: elapsed,
                                                          method: method,
                                                          urlString: urlString)
            isSending = false
        } catch {
            isSending = false
            errorMessage = HTTPDebuggerCore.friendlyMessage(for: error, timeout: timeoutInterval)
        }
    }

    // MARK: 纯函数工具（无 self 状态，便于主/后台线程安全调用）

    /// 由编辑器内容构造 URLRequest；失败时返回 nil 与友好提示。
    private static func buildRequest(method: HTTPDebuggerMethod,
                                     urlString: String,
                                     headers: [HTTPDebuggerHeader],
                                     body: String,
                                     timeout: TimeInterval) -> (request: URLRequest?, message: String?) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (nil, "请输入请求 URL")
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return (nil, "URL 格式无效，请使用 http:// 或 https:// 开头的完整地址")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.timeoutInterval = timeout

        for header in headers {
            guard header.isEnabled else { continue }
            let key = header.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            request.setValue(header.value, forHTTPHeaderField: key)
        }

        if method.allowsBody && !body.isEmpty {
            request.httpBody = body.data(using: .utf8)
        }
        return (request, nil)
    }

    /// 将 URLResponse + Data 组装为展示用响应快照。
    private static func buildResponse(data: Data,
                                      response: URLResponse,
                                      elapsed: Double,
                                      method: HTTPDebuggerMethod,
                                      urlString: String) -> HTTPDebuggerResponse {
        let http = response as? HTTPURLResponse
        let code = http?.statusCode ?? -1
        let status = http.map { HTTPURLResponse.localizedString(forStatusCode: $0.statusCode) } ?? "非 HTTP 响应"

        var headerLines: [String] = []
        if let allFields = http?.allHeaderFields {
            let pairs = allFields.map { (key: "\($0.key)", value: "\($0.value)") }
                                 .sorted { $0.key < $1.key }
            for pair in pairs.prefix(12) {
                headerLines.append("\(pair.key): \(pair.value)")
            }
            if pairs.count > 12 {
                headerLines.append("… 其余 \(pairs.count - 12) 项已省略")
            }
        }
        let summary = headerLines.isEmpty ? "（无响应头）" : headerLines.joined(separator: "\n")

        let raw = decodeText(data)
        let pretty = beautifyJSON(data)

        return HTTPDebuggerResponse(id: UUID(),
                                    statusCode: code,
                                    statusText: status,
                                    durationSeconds: elapsed,
                                    headerSummary: summary,
                                    bodyRaw: raw,
                                    bodyPretty: pretty.text,
                                    isJSON: pretty.isJSON,
                                    urlString: urlString,
                                    method: method,
                                    responseSize: data.count)
    }

    /// UTF-8 解码；非文本响应给出说明，超长文本做截断保护。
    private static func decodeText(_ data: Data) -> String {
        guard let text = String(data: data, encoding: .utf8) else {
            return "（二进制响应，共 \(data.count) 字节，无法以 UTF-8 显示）"
        }
        let limit = 20000
        if text.count > limit {
            return String(text.prefix(limit)) + "\n… 响应内容过长，仅显示前 \(limit) 个字符"
        }
        return text
    }

    /// JSON 美化：仅对对象/数组生效；失败则保持原始文本。
    private static func beautifyJSON(_ data: Data) -> (text: String, isJSON: Bool) {
        do {
            let object = try JSONSerialization.jsonObject(with: data, options: [])
            guard object is [String: Any] || object is [Any] else {
                return (text: "", isJSON: false)
            }
            let prettyData = try JSONSerialization.data(withJSONObject: object,
                                                        options: [.prettyPrinted, .sortedKeys])
            if let text = String(data: prettyData, encoding: .utf8) {
                return (text: text, isJSON: true)
            }
            return (text: "", isJSON: false)
        } catch {
            return (text: "", isJSON: false)
        }
    }

    /// 把网络异常映射为可读的中文提示。
    private static func friendlyMessage(for error: Error, timeout: TimeInterval) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet:
                return "当前无网络连接，请检查网络后重试"
            case .timedOut:
                return "请求超时（超过 \(Int(timeout)) 秒），请稍后重试"
            case .cannotConnectToHost:
                return "无法连接服务器，请检查地址或网络"
            case .networkConnectionLost:
                return "网络连接中断，请重试"
            case .cannotFindHost:
                return "找不到服务器域名，请检查 URL 是否正确"
            case .secureConnectionFailed:
                return "HTTPS 安全连接失败，请检查站点证书或 ATS 配置"
            default:
                break
            }
        }
        return "请求失败：\(error.localizedDescription)"
    }
}
