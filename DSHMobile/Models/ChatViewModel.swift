import Foundation
import SwiftUI

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var sessions: [ChatSession] = []
    @Published var currentID: UUID
    @Published var settings: AppSettings
    @Published var isBusy = false
    @Published var statusText = ""
    @Published var queue: [QueueItem] = []          // 待发送队列（可视化）
    @Published var generatingKind: String = ""      // 当前生成类型提示

    // 生成打断：点停止后置 true，流式解析与 agent 循环都会检查并提前退出
    @Published var cancelRequested = false
    let memory = MemoryService.shared
    let pluginStore = PluginStore()
    private let sandbox = SandboxService.default
    private let sessKey = "dsh_sessions"
    private let cfgKey = "dsh_settings"
    private let pendingKey = "dsh_pending"
    private let queueKey = "dsh_queue"
    private var processing = false

    var current: ChatSession {
        get { sessions.first { $0.id == currentID } ?? sessions[0] }
        set { if let i = sessions.firstIndex(where: { $0.id == currentID }) { sessions[i] = newValue } }
    }

    // 当前选中的对话端点（若选了自定义 chat 端点则用它，否则用主设置）
    var activeChatEndpoint: CustomEndpoint? {
        guard let id = settings.activeEndpointID else { return nil }
        return settings.endpoints.first { $0.id == id && $0.enabled && $0.kind == .chat }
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
        if let d = UserDefaults.standard.data(forKey: queueKey),
           let q = try? JSONDecoder().decode([QueueItem].self, from: d) { queue = q }
    }

    func saveCfg() { if let d = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(d, forKey: cfgKey) } }
    func saveSessions() {
        guard let d = try? JSONEncoder().encode(sessions) else { return }
        UserDefaults.standard.set(d, forKey: sessKey)
        StateSnapshotStore.shared.record(self)   // 即时快照 + 刷新崩溃缓冲
    }
    private func saveQueue() { if let d = try? JSONEncoder().encode(queue) { UserDefaults.standard.set(d, forKey: queueKey) } }

    func newSession() { let s = ChatSession(); sessions.append(s); currentID = s.id; saveSessions() }
    func deleteSession(_ s: ChatSession) {
        sessions.removeAll { $0.id == s.id }
        if sessions.isEmpty { let n = ChatSession(); sessions.append(n) }
        if currentID == s.id { currentID = sessions[0].id }
        saveSessions()
    }
    func clearQueue() { queue.removeAll(); saveQueue(); statusText = "已清空队列" }

    // 回答到一半点停止：置标志，正在跑的流/agent 循环会在下一个 chunk 退出
    func stopGeneration() {
        guard isBusy else { return }
        cancelRequested = true
        statusText = "已停止生成"
        finalizeAssistant()
    }

    // 入口：入队（流式逐条），或直接执行
    // 支持 slash 指令：/绘图 描述 → 第一个启用的 image 端点；/视频、/语音 同理；/模型名 或 @模型名 → 指定端点
    func enqueue(_ text: String, endpointID: UUID? = nil, attachments: [MediaAttachment] = []) {
        var finalText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var finalEndpoint = endpointID
        if finalEndpoint == nil, let parsed = parseCommand(finalText) {
            finalText = parsed.text
            finalEndpoint = parsed.endpointID
        }
        // 允许只发附件不带文字（配一句占位，便于模型理解）
        if finalText.isEmpty && !attachments.isEmpty { finalText = "（见附件）" }
        guard !finalText.isEmpty else { return }
        queue.append(QueueItem(text: finalText, endpointID: finalEndpoint, attachments: attachments))
        saveQueue()
        statusText = "已入队 \(queue.count) 条"
        if settings.streamQueue { Task { await drainQueue() } }
    }

    // 解析 /绘图 /视频 /语音 /图片 /聊天 /@模型名 指令，返回剥离指令后的正文和目标端点
    private func parseCommand(_ raw: String) -> (text: String, endpointID: UUID?)? {
        guard raw.hasPrefix("/") || raw.hasPrefix("@") else { return nil }
        let body = String(raw.dropFirst())
        let parts = body.split(separator: " ", maxSplits: 1)
        let cmd = String(parts.first ?? "").lowercased()
        let prompt = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""

        let kindMap: [String: CapabilityKind] = [
            "绘图": .image, "画图": .image, "图片": .image, "生图": .image, "image": .image, "画": .image,
            "视频": .video, "video": .video, "片": .video,
            "语音": .audio, "配音": .audio, "音频": .audio, "tts": .audio, "audio": .audio,
            "对话": .chat, "聊天": .chat, "chat": .chat
        ]
        if let k = kindMap[cmd] {
            if let ep = settings.endpoints.first(where: { $0.enabled && $0.kind == k }) {
                return (prompt, ep.id)
            }
            statusText = "没有启用的\(k.label)能力，去设置里加一个"
            return nil
        }
        // /模型名 或 @模型名：按名字模糊匹配
        if let ep = settings.endpoints.first(where: { $0.enabled && cmd.contains($0.name.lowercased()) }) ??
                    settings.endpoints.first(where: { $0.enabled && $0.name.lowercased().contains(cmd) }) {
            return (prompt, ep.id)
        }
        return nil
    }

    // 单独发送（立即执行，跳过队列）——保留兼容
    func send(_ text: String, resume: Bool = false) async {
        await perform(text, resume: resume, endpointID: nil)
    }

    // 串行消费队列
    private func drainQueue() async {
        guard !processing else { return }
        processing = true
        defer { processing = false }
        while !queue.isEmpty {
            let item = queue.removeFirst(); saveQueue()
            statusText = "处理中 · 还剩 \(queue.count) 条"
            await perform(item.text, resume: false, endpointID: item.endpointID, attachments: item.attachments)
        }
        statusText = isBusy ? "" : "就绪"
    }

    // 核心执行：判断是生成端点还是普通对话
    private func perform(_ text: String, resume: Bool, endpointID: UUID?, attachments: [MediaAttachment] = []) async {
        guard !text.isEmpty, !isBusy else { return }
        isBusy = true; cancelRequested = false; defer { isBusy = false; cancelRequested = false }

        // 生成类端点（图片/视频/音频）
        if let eid = endpointID,
           let ep = settings.endpoints.first(where: { $0.id == eid }), ep.enabled {
            await runGeneration(text, endpoint: ep, resume: resume)
            return
        }

        // 普通对话（含自定义 chat 端点）
        var s = current
        if !resume {
            s.messages.append(ChatMessage(role: "user", content: text, attachments: attachments))
            if s.title == "新会话" { s.title = String(text.prefix(18)) }
            s.messages.append(ChatMessage(role: "assistant", streaming: true))
            current = s; saveSessions()
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(PendingTask(sessionID: currentID, text: text, at: Date())), forKey: pendingKey)

        // 本地大模型优先级最高：导入的模型指向自己的推理服务
        let localModel = settings.useLocalModel ? settings.localModels.first(where: { $0.id == settings.activeLocalModelID }) : nil
        let activeApi = settings.apiProfiles.first { $0.id == settings.activeApiID && $0.enabled }
        let useCustom = activeChatEndpoint != nil && !settings.useLocalBackend && localModel == nil && activeApi == nil
        let base: String
        let key: String
        let model: String
        if let lm = localModel {
            base = lm.endpoint; key = lm.apiKey; model = lm.modelID
        } else if useCustom {
            base = activeChatEndpoint!.baseURL; key = activeChatEndpoint!.apiKey; model = activeChatEndpoint!.model
        } else if settings.useLocalBackend {
            base = settings.localBackendURL; key = settings.apiKey; model = settings.model
        } else if let api = activeApi {
            base = api.baseURL; key = api.apiKey; model = api.model
        } else {
            base = settings.baseURL; key = settings.apiKey; model = settings.model
        }
        // 思考档位：本地模型/自建后端/自定义端点不套档位；选中 API 用它自己的档位（不同模型档位不同）
        let effort: String?
        if let lm = localModel {
            effort = nil
        } else if let api = activeApi, api.effort.lowercased() != "none" && !api.effort.isEmpty {
            effort = api.effort
        } else if settings.useLocalBackend || useCustom {
            effort = nil
        } else {
            effort = settings.reasoningEffort == "none" ? nil : settings.reasoningEffort
        }
        let useCompatProtocol = localModel == nil   // 本地模型走标准 OpenAI /chat/completions，不走自建后端的 /api/chat

        let baseSystem = (settings.mode.systemHint + "\n" + settings.systemPrompt).trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackSystem = baseSystem.isEmpty ? "你是 DeepSeek Harness 手机助手。" : baseSystem
        let query = current.messages.last(where: { $0.role == "user" })?.content ?? text
        let ragBlock = settings.knowledgeEnabled ? knowledgeBlock(for: query) : ""
        let systemText = fallbackSystem + memory.promptBlock() + ragBlock
        var msgs: [[String: Any]] = [["role": "system", "content": systemText]]
        let N = settings.maxContext
        let history = current.messages.filter { $0.role == "user" || ($0.role == "assistant" && !$0.content.isEmpty) }
        // 上下文压缩：超限时把早期消息折叠成摘要，而不是硬丢弃（保留早期约束）
        let assembled = ContextCompressor.assemble(history, maxMessages: N)
        if let summary = assembled.summary {
            msgs.append(["role": "system", "content": summary])
        }
        let clipped = assembled.kept
        for m in clipped {
            if m.role == "user" && !m.attachments.isEmpty {
                // 图片走 image_url（data URI），其它文件走文本 base64；标准 OpenAI 多模态格式
                msgs.append(["role": "user", "content": FileAttachmentService.multimodalContent(text: m.content, attachments: m.attachments)])
            } else {
                msgs.append(["role": m.role, "content": m.content])
            }
        }

        let tools = settings.agentEnabled && !useCustom ? pluginStore.toolDefinitions() : []
        if settings.agentEnabled && !tools.isEmpty {
            for _ in 0..<max(1, settings.maxToolTurns) {
                if cancelRequested { break }
                let resp = await APIService.once(baseURL: base, apiKey: key, model: model,
                                                 messages: msgs, tools: tools, localBackend: useCompatProtocol ? settings.useLocalBackend : false,
                                                 reasoningEffort: effort)
                guard let obj = resp,
                      let choices = obj["choices"] as? [[String: Any]],
                      let msg = choices.first?["message"] as? [String: Any] else { break }
                let reasoning = (msg["reasoning_content"] as? String ?? "") + (msg["reasoning"] as? String ?? "")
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
                    // 内置配置工具：AI 直接帮用户读改设置（存沙盒 UserDefaults）
                    if name == "app_config" {
                        let result = applyConfigAction(args)
                        updateAssistant { $0.traces.append(ToolTrace(type: "result", name: name, data: pretty(result))) }
                        assistantToolCalls.append(tc)
                        msgs.append(["role": "tool", "tool_call_id": tc["id"] as? String ?? "", "content": pretty(result)])
                        continue
                    }
                    guard let plugin = pluginStore.plugins.first(where: { $0.name == name }) else {
                        updateAssistant { $0.traces.append(ToolTrace(type: "result", name: name, data: "{\"error\":\"插件不存在\"}")) }
                        continue
                    }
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
                updateAssistant { a in a.content = ""; a.reasoning = "" }
            }
        } else {
            await APIService.stream(baseURL: base, apiKey: key, model: model,
                                    messages: msgs, reasoningEffort: effort, tools: nil,
                                    localBackend: useCompatProtocol ? settings.useLocalBackend : false,
                                    isCancelled: { [weak self] in self?.cancelRequested ?? false }) { [weak self] ev in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let e = ev.error {
                        if e == "__cancelled__" {
                            self.updateAssistant { a in
                                if a.content.isEmpty && a.reasoning.isEmpty { a.content = "（已停止）" }
                                else if !a.content.isEmpty { a.content += "\n\n（已停止）" }
                            }
                            return
                        }
                        self.updateAssistant { a in a.content += "\n⚠️ \(e)" }
                        return
                    }
                    self.updateAssistant { a in
                        a.reasoning += ev.reasoning
                        a.content += ev.content
                    }
                }
            }
        }
        finalizeAssistant()
    }

    private func runGeneration(_ text: String, endpoint: CustomEndpoint, resume: Bool) async {
        generatingKind = endpoint.kind.label
        defer { generatingKind = "" }
        var s = current
        if !resume {
            s.messages.append(ChatMessage(role: "user", content: text))
            if s.title == "新会话" { s.title = String(text.prefix(18)) }
            s.messages.append(ChatMessage(role: "assistant", content: "🎨 正在\(endpoint.kind.label)…", streaming: true))
            current = s; saveSessions()
        }
        let r = await GenerationService.generate(prompt: text, endpoint: endpoint)
        updateAssistant { a in
            a.streaming = false
            if let e = r.error { a.content = "⚠️ \(e)" }
            else {
                a.content = r.text.isEmpty ? "✅ 已生成 \(r.attachments.count) 个\(endpoint.kind.label)" : r.text
                a.attachments = r.attachments
                if self.settings.autoDetectMedia {
                    let extra = MediaDetector.detect(from: a.content)
                    var ids = Set(a.attachments.map { $0.id })
                    for x in extra where !ids.contains(x.id) { a.attachments.append(x); ids.insert(x.id) }
                }
            }
        }
        UserDefaults.standard.set(nil, forKey: pendingKey)
        saveSessions()
    }

    private func finalizeAssistant() {
        updateAssistant { a in
            a.streaming = false
            if self.settings.autoDetectMedia {
                let found = MediaDetector.detect(from: a.content)
                var ids = Set(a.attachments.map { $0.id })
                for x in found where !ids.contains(x.id) { a.attachments.append(x); ids.insert(x.id) }
            }
        }
        UserDefaults.standard.set(nil, forKey: pendingKey)
        saveSessions()
    }

    private func updateAssistant(_ block: (inout ChatMessage) -> Void) {
        var s = current
        guard let idx = s.messages.indices.last, s.messages[idx].role == "assistant" else { return }
        block(&s.messages[idx])
        current = s
    }
    // 内置配置工具：让 AI 在对话里直接帮用户读改 App 设置
    private func applyConfigAction(_ args: [String: Any]) -> [String: Any] {
        let action = args["action"] as? String ?? "list"
        let keys = ["baseURL", "apiKey", "model", "reasoningEffort", "maxContext", "maxToolTurns",
                    "systemPrompt", "mode", "agentEnabled", "keepAlive", "useLocalModel",
                    "useLocalBackend", "localBackendURL", "autoDetectMedia", "streamQueue"]
        func value(for k: String) -> Any {
            switch k {
            case "baseURL": return settings.baseURL
            case "apiKey": return settings.apiKey
            case "model": return settings.model
            case "reasoningEffort": return settings.reasoningEffort
            case "maxContext": return settings.maxContext
            case "maxToolTurns": return settings.maxToolTurns
            case "systemPrompt": return settings.systemPrompt
            case "mode": return settings.mode.rawValue
            case "agentEnabled": return settings.agentEnabled
            case "keepAlive": return settings.keepAlive
            case "useLocalModel": return settings.useLocalModel
            case "useLocalBackend": return settings.useLocalBackend
            case "localBackendURL": return settings.localBackendURL
            case "autoDetectMedia": return settings.autoDetectMedia
            case "streamQueue": return settings.streamQueue
            default: return NSNull()
            }
        }
        if action == "list" {
            var d: [String: Any] = [:]
            for k in keys { d[k] = value(for: k) }
            d["apiProfiles"] = settings.apiProfiles.map { ["name": $0.displayName, "baseURL": $0.baseURL, "model": $0.model, "effort": $0.effort] }
            return ["ok": true, "result": d]
        }
        guard let key = args["key"] as? String else { return ["ok": false, "error": "缺少 key"] }
        if action == "get" {
            return ["ok": true, "result": ["key": key, "value": value(for: key)]]
        }
        if action == "set" {
            guard let v = args["value"] else { return ["ok": false, "error": "缺少 value"] }
            switch key {
            case "baseURL": if let s = v as? String { settings.baseURL = s } else { return ["ok": false, "error": "value 需为字符串"] }
            case "apiKey": if let s = v as? String { settings.apiKey = s }
            case "model": if let s = v as? String { settings.model = s }
            case "reasoningEffort": if let s = v as? String { settings.reasoningEffort = s }
            case "systemPrompt": if let s = v as? String { settings.systemPrompt = s }
            case "localBackendURL": if let s = v as? String { settings.localBackendURL = s }
            case "maxContext": if let n = v as? Int { settings.maxContext = n }
            case "maxToolTurns": if let n = v as? Int { settings.maxToolTurns = n }
            case "agentEnabled": if let b = v as? Bool { settings.agentEnabled = b }
            case "keepAlive": if let b = v as? Bool { settings.keepAlive = b }
            case "useLocalModel": if let b = v as? Bool { settings.useLocalModel = b }
            case "useLocalBackend": if let b = v as? Bool { settings.useLocalBackend = b }
            case "autoDetectMedia": if let b = v as? Bool { settings.autoDetectMedia = b }
            case "streamQueue": if let b = v as? Bool { settings.streamQueue = b }
            case "mode": if let s = v as? String, let m = RunMode(rawValue: s) { settings.mode = m }
            default: return ["ok": false, "error": "不支持的 key：\(key)"]
            }
            saveCfg()
            statusText = "AI 已更新配置：\(key)"
            return ["ok": true, "result": ["key": key, "value": value(for: key)]]
        }
        return ["ok": false, "error": "未知 action"]
    }

    // 本地知识库 RAG：按文档去重、每篇最多 2 块、上限 4 条 / 3000 字符
    private func knowledgeBlock(for query: String) -> String {
        let hits = LocalKnowledgeService.shared.search(query, topK: 8)
        guard !hits.isEmpty else { return "" }
        var lines: [String] = []
        var used: [UUID: Int] = [:]
        var total = 0
        for hit in hits {
            let count = used[hit.document.id, default: 0]
            guard count < 2 else { continue }
            used[hit.document.id] = count + 1
            let piece = "[\(lines.count + 1)] \(hit.document.name)：\(hit.chunk.text)"
            guard total + piece.count <= 3000 else { break }
            lines.append(piece)
            total += piece.count
            if lines.count >= 4 { break }
        }
        guard !lines.isEmpty else { return "" }
        return "\n【参考资料 · 仅据此回答并标注[编号]；与问题无关则忽略】\n" + lines.joined(separator: "\n")
    }

    private func pretty(_ obj: Any) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]),
              let s = String(data: d, encoding: .utf8) else { return String(describing: obj) }
        return s
    }

    // 断点续跑
    func resumeIfNeeded() {
        guard let d = UserDefaults.standard.data(forKey: pendingKey),
              let p = try? JSONDecoder().decode(PendingTask.self, from: d),
              Date().timeIntervalSince(p.at) < 86400,
              let s = sessions.first(where: { $0.id == p.sessionID }) else { return }
        currentID = s.id
        var s2 = s
        if let last = s2.messages.last, last.role == "assistant", last.content.isEmpty { s2.messages.removeLast() }
        if let i = sessions.firstIndex(where: { $0.id == s.id }) { sessions[i] = s2 }
        saveSessions()
        statusText = "已恢复中断任务…"
        Task { await send(p.text, resume: true) }
    }
}
