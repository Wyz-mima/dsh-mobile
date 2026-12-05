import Foundation
import SwiftUI

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var sessions: [ChatSession] = []
    @Published var currentID: UUID
    @Published var settings: AppSettings
    @Published var isBusy = false
    @Published var statusText = ""

    let pluginStore = PluginStore()
    private let sandbox = SandboxService.default
    private let sessKey = "dsh_sessions"
    private let cfgKey = "dsh_settings"
    private let pendingKey = "dsh_pending"

    var current: ChatSession {
        get { sessions.first { $0.id == currentID } ?? sessions[0] }
        set { if let i = sessions.firstIndex(where: { $0.id == currentID }) { sessions[i] = newValue } }
    }

    init() {
        if let d = UserDefaults.standard.data(forKey: cfgKey),
           let s = try? JSONDecoder().decode(AppSettings.self, from: d) { settings = s } else { settings = AppSettings() }
        if let d = UserDefaults.standard.data(forKey: sessKey),
           let arr = try? JSONDecoder().decode([ChatSession].self, from: d), !arr.isEmpty {
            sessions = arr; currentID = arr[0].id
        } else {
            let s = ChatSession(); sessions = [s]; currentID = s.id
        }
    }

    func saveCfg() { if let d = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(d, forKey: cfgKey) } }
    func saveSessions() { if let d = try? JSONEncoder().encode(sessions) { UserDefaults.standard.set(d, forKey: sessKey) } }

    func newSession() { let s = ChatSession(); sessions.append(s); currentID = s.id; saveSessions() }
    func deleteSession(_ s: ChatSession) {
        sessions.removeAll { $0.id == s.id }
        if sessions.isEmpty { let n = ChatSession(); sessions.append(n) }
        if currentID == s.id { currentID = sessions[0].id }
        saveSessions()
    }

    // 发送消息：支持 Agent 工具循环、思考可见、断点续跑
    func send(_ text: String, resume: Bool = false) async {
        guard !text.isEmpty, !isBusy else { return }
        isBusy = true; defer { isBusy = false }
        if !resume {
            var s = current
            s.messages.append(ChatMessage(role: "user", content: text))
            if s.title == "新会话" { s.title = String(text.prefix(18)) }
            s.messages.append(ChatMessage(role: "assistant"))
            current = s; saveSessions()
        }
        // 断点标记
        UserDefaults.standard.set(try? JSONEncoder().encode(PendingTask(sessionID: currentID, text: text, at: Date())), forKey: pendingKey)

        var msgs: [[String: Any]] = [
            ["role": "system", "content": (settings.mode.systemHint + "\n" + settings.systemPrompt).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "你是 DeepSeek Harness 手机助手。" : (settings.mode.systemHint + "\n" + settings.systemPrompt)]
        ]
        let N = settings.maxContext
        let history = current.messages.filter { $0.role == "user" || ($0.role == "assistant" && !$0.content.isEmpty) }
        let clipped = history.count > N ? Array(history.suffix(N)) : history
        for m in clipped { msgs.append(["role": m.role, "content": m.content]) }

        let tools = settings.agentEnabled ? pluginStore.toolDefinitions() : []
        let base = settings.useLocalBackend ? settings.localBackendURL : settings.baseURL
        let effort = settings.useLocalBackend ? nil : settings.reasoningEffort

        if settings.agentEnabled && !tools.isEmpty {
            // 用非流式循环拿 tool_calls
            for _ in 0..<max(1, settings.maxToolTurns) {
                let resp = await APIService.once(baseURL: base, apiKey: settings.apiKey, model: settings.model,
                                                 messages: msgs, tools: tools, localBackend: settings.useLocalBackend,
                                                 reasoningEffort: effort)
                guard let obj = resp,
                      let choices = obj["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any] else { break }
                let reasoning = msg["reasoning_content"] as? String ?? ""
                let content = msg["content"] as? String ?? ""
                updateAssistant { a in a.reasoning = reasoning; a.content = content }
                let tcs = msg["tool_calls"] as? [[String: Any]] ?? []
                if tcs.isEmpty { break }
                var assistantToolCalls: [[String: Any]] = []
                for tc in tcs {
                    let fn = tc["function"] as? [String: Any] ?? [:]
                    let name = fn["name"] as? String ?? ""
                    let argStr = fn["arguments"] as? String ?? "{}"
                    let args = (try? JSONSerialization.jsonObject(with: Data(argStr.utf8)) as? [String: Any]) ?? [:]
                    updateAssistant { $0.traces.append(ToolTrace(type: "call", name: name, data: pretty(args))) }
                    guard let plugin = pluginStore.plugins.first(where: { $0.name == name }) else {
                        updateAssistant { $0.traces.append(ToolTrace(type: "result", name: name, data: "{\"error\":\"插件不存在\"}")) }
                        continue
                    }
                    // 按插件语言分派：Python 走 Pyodide，JS 走 JavaScriptCore
                    let payload: [String: Any]
                    if plugin.language == "python" {
                        let r = await PythonSandboxService.shared.run(code: plugin.code, input: args)
                        payload = ["ok": r.ok, "result": r.value ?? NSNull(), "logs": r.logs, "error": r.error ?? NSNull()]
                    } else {
                        let r = await sandbox.run(code: plugin.code, input: args)
                        payload = ["ok": r.ok, "result": r.value ?? NSNull(), "logs": r.logs, "error": r.error ?? NSNull()]
                    }
                    updateAssistant { $0.traces.append(ToolTrace(type: "result", name: name, data: pretty(payload))) }
                    assistantToolCalls.append(tc)
                    msgs.append(["role": "tool", "tool_call_id": tc["id"] as? String ?? "", "content": pretty(payload)])
                }
                msgs.append(["role": "assistant", "content": content, "tool_calls": assistantToolCalls])
                updateAssistant { a in a.content = ""; a.reasoning = "" }  // 下一轮重新生成最终答复
            }
        } else {
            // 纯流式对话
            await APIService.stream(baseURL: base, apiKey: settings.apiKey, model: settings.model,
                                    messages: msgs, reasoningEffort: effort, tools: nil,
                                    localBackend: settings.useLocalBackend) { ev in
                Task { @MainActor in
                    self.updateAssistant { a in
                        if let e = ev.error { a.content += "\n⚠️ \(e)" }
                        a.reasoning += ev.reasoning
                        a.content += ev.content
                    }
                }
            }
        }
        UserDefaults.standard.set(nil, forKey: pendingKey)
        saveSessions()
    }

    private func updateAssistant(_ block: (inout ChatMessage) -> Void) {
        var s = current
        guard var idx = s.messages.indices.last, s.messages[idx].role == "assistant" else { return }
        block(&s.messages[idx])
        current = s
    }
    private func pretty(_ obj: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]),
              let s = String(data: d, encoding: .utf8) else { return String(describing: obj) }
        return s
    }

    // 断点续跑：App 启动时检查未完成任务
    func resumeIfNeeded() {
        guard let d = UserDefaults.standard.data(forKey: pendingKey),
              let p = try? JSONDecoder().decode(PendingTask.self, from: d),
              Date().timeIntervalSince(p.at) < 86400,
              let s = sessions.first(where: { $0.id == p.sessionID }) else { return }
        currentID = s.id
        // 去掉中断时的空助手消息
        var s2 = s
        if let last = s2.messages.last, last.role == "assistant", last.content.isEmpty { s2.messages.removeLast() }
        if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s2 }
        saveSessions()
        statusText = "已恢复中断任务…"
        Task { await send(p.text, resume: true) }
    }
}
