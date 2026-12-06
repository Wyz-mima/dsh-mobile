import Foundation

// 标准协议直连：POST /chat/completions + SSE 流式，兼容任意 OpenAI 兼容端点
struct APIService {

    struct StreamEvent {
        var content: String = ""
        var reasoning: String = ""
        var toolCalls: [[String: Any]] = []
        var error: String? = nil
    }

    // 逐行解析 SSE，回调每个事件
    static func stream(
        baseURL: String,
        apiKey: String,
        model: String,
        messages: [[String: Any]],
        reasoningEffort: String?,
        tools: [[String: Any]]?,
        localBackend: Bool,
        isCancelled: @escaping () -> Bool = { false },
        onEvent: @escaping (StreamEvent) -> Void
    ) async {
        let endpoint = localBackend
            ? baseURL.replacingOccurrences(of: "/$", with: "", options: .regularExpression) + "/api/chat"
            : baseURL.replacingOccurrences(of: "/$", with: "", options: .regularExpression) + "/chat/completions"

        var body: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": true,
            "temperature": 0.7
        ]
        if let e = reasoningEffort, e != "none" { body["reasoning_effort"] = e }
        if let t = tools, !t.isEmpty {
            body["tools"] = t
            body["tool_choice"] = "auto"
        }
        if localBackend {
            body["api_key"] = apiKey
            body["base_url"] = baseURL
        }

        guard let json = try? JSONSerialization.data(withJSONObject: body) else {
            onEvent(StreamEvent(error: "请求体序列化失败")); return
        }
        var req = URLRequest(url: URL(string: endpoint)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !localBackend && !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = json

        do {
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                onEvent(StreamEvent(error: "HTTP \(http.statusCode)")); return
            }
            for try await line in bytes.lines {
                if isCancelled() { onEvent(StreamEvent(error: "__cancelled__")); return }
                guard line.hasPrefix("data:") else { continue }
                let data = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if data == "[DONE]" { break }
                guard let d = data.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                if let err = obj["error"] as? String {
                    onEvent(StreamEvent(error: err)); continue
                }
                guard let choices = obj["choices"] as? [[String: Any]],
                      let first = choices.first,
                      let delta = first["delta"] as? [String: Any] else { continue }
                var ev = StreamEvent()
                ev.content = delta["content"] as? String ?? ""
                // 兼容两种思考字段名：DeepSeek 用 reasoning_content，OpenAI/vLLM 用 reasoning
                ev.reasoning = (delta["reasoning_content"] as? String ?? "") + (delta["reasoning"] as? String ?? "")
                if let tcs = delta["tool_calls"] as? [[String: Any]] { ev.toolCalls = tcs }
                onEvent(ev)
            }
        } catch {
            onEvent(StreamEvent(error: "网络错误：\(error.localizedDescription)"))
        }
    }

    // 单轮非流式调用（供 Agent 循环拿 tool_calls）
    static func once(
        baseURL: String, apiKey: String, model: String,
        messages: [[String: Any]], tools: [[String: Any]]?,
        localBackend: Bool, reasoningEffort: String?
    ) async -> [String: Any]? {
        let endpoint = localBackend
            ? baseURL.replacingOccurrences(of: "/$", with: "", options: .regularExpression) + "/api/agent"
            : baseURL.replacingOccurrences(of: "/$", with: "", options: .regularExpression) + "/chat/completions"
        var body: [String: Any] = ["model": model, "messages": messages, "stream": false, "temperature": 0.7]
        if let e = reasoningEffort, e != "none" { body["reasoning_effort"] = e }
        if let t = tools, !t.isEmpty { body["tools"] = t; body["tool_choice"] = "auto" }
        if localBackend { body["api_key"] = apiKey; body["base_url"] = baseURL }
        guard let json = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var req = URLRequest(url: URL(string: endpoint)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !localBackend && !apiKey.isEmpty { req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        req.httpBody = json
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            return try JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch { return nil }
    }
}
