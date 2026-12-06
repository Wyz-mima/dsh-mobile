import Foundation
import SwiftUI

// MARK: - 媒体类型（图片/视频/音频）
enum MediaKind: String, Codable, Hashable, CaseIterable {
    case image, video, audio, file
    var icon: String {
        switch self {
        case .image: return "photo"
        case .video: return "video"
        case .audio: return "waveform"
        case .file: return "doc"
        }
    }
    var label: String {
        switch self {
        case .image: return "图片"
        case .video: return "视频"
        case .audio: return "音频"
        case .file: return "文件"
        }
    }
}

// 一个媒体附件：优先 url，其次 base64 内联数据
struct MediaAttachment: Identifiable, Codable, Hashable {
    let id: UUID
    var kind: MediaKind
    var url: String          // 远程地址（https/http/file/data）
    var base64: String       // 内联 base64（无 data: 前缀）
    var mime: String
    var name: String
    var alt: String

    init(id: UUID = UUID(), kind: MediaKind, url: String = "", base64: String = "",
         mime: String = "", name: String = "", alt: String = "") {
        self.id = id; self.kind = kind; self.url = url; self.base64 = base64
        self.mime = mime; self.name = name; self.alt = alt
    }

    // 真正可供 UI 加载的地址
    var loadURL: URL? {
        if !url.isEmpty { return URL(string: url) }
        if !base64.isEmpty {
            let prefix = "data:\(mime.isEmpty ? "application/octet-stream" : mime);base64,"
            return URL(string: prefix + base64)
        }
        return nil
    }
    var isRemote: Bool { !url.hasPrefix("data:") && (url.hasPrefix("http") || url.hasPrefix("file:")) }
}

// MARK: - 消息
struct ChatMessage: Identifiable, Codable, Hashable {
    let id: UUID
    var role: String          // user / assistant / system / tool
    var content: String
    var reasoning: String     // 思考过程
    var traces: [ToolTrace]   // 工具调用轨迹
    var attachments: [MediaAttachment]  // 多模态产物
    var createdAt: Date
    var streaming: Bool       // 正在流式输出

    init(id: UUID = UUID(), role: String, content: String = "", reasoning: String = "",
         traces: [ToolTrace] = [], attachments: [MediaAttachment] = [], streaming: Bool = false) {
        self.id = id; self.role = role; self.content = content
        self.reasoning = reasoning; self.traces = traces; self.attachments = attachments
        self.createdAt = Date(); self.streaming = streaming
    }

    enum CodingKeys: String, CodingKey {
        case id, role, content, reasoning, traces, attachments, createdAt, streaming
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(String.self, forKey: .role)
        content = (try? c.decode(String.self, forKey: .content)) ?? ""
        reasoning = (try? c.decode(String.self, forKey: .reasoning)) ?? ""
        traces = (try? c.decode([ToolTrace].self, forKey: .traces)) ?? []
        attachments = (try? c.decode([MediaAttachment].self, forKey: .attachments)) ?? []
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
        streaming = (try? c.decode(Bool.self, forKey: .streaming)) ?? false
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(role, forKey: .role)
        try c.encode(content, forKey: .content); try c.encode(reasoning, forKey: .reasoning)
        try c.encode(traces, forKey: .traces); try c.encode(attachments, forKey: .attachments)
        try c.encode(createdAt, forKey: .createdAt); try c.encode(streaming, forKey: .streaming)
    }
}

struct ToolTrace: Identifiable, Codable, Hashable {
    let id: UUID
    var type: String   // call / result
    var name: String
    var data: String
    init(id: UUID = UUID(), type: String, name: String, data: String) {
        self.id = id; self.type = type; self.name = name; self.data = data
    }
}

// MARK: - 会话
struct ChatSession: Identifiable, Codable {
    let id: UUID
    var title: String
    var messages: [ChatMessage]
    var createdAt: Date
    init(id: UUID = UUID(), title: String = "新会话", messages: [ChatMessage] = []) {
        self.id = id; self.title = title; self.messages = messages; self.createdAt = Date()
    }
    enum CodingKeys: String, CodingKey { case id, title, messages, createdAt }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = (try? c.decode(String.self, forKey: .title)) ?? "新会话"
        messages = (try? c.decode([ChatMessage].self, forKey: .messages)) ?? []
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }
}

// MARK: - 插件
// parameters 内部存 JSON 字符串（Codable 安全），用 params 计算属性拿字典
struct Plugin: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var desc: String
    var code: String
    var language: String      // "js" 或 "python"
    var paramsJSON: String    // 参数 schema 的 JSON 字符串

    var parameters: [String: Any] {
        get {
            guard let d = paramsJSON.data(using: .utf8),
                  let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [:] }
            return o
        }
        set {
            paramsJSON = (try? JSONSerialization.data(withJSONObject: newValue)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        }
    }

    init(id: UUID = UUID(), name: String, desc: String = "", code: String, language: String = "js", parameters: [String: Any] = [:]) {
        self.id = id; self.name = name; self.desc = desc; self.code = code; self.language = language
        self.paramsJSON = (try? JSONSerialization.data(withJSONObject: parameters)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

// MARK: - 自定义能力端点（图像/视频/音频/任意 OpenAI 兼容模型）
enum CapabilityKind: String, Codable, CaseIterable, Identifiable {
    case chat, image, video, audio, whisper, embedding
    var id: String { rawValue }
    var label: String {
        switch self {
        case .chat: return "对话"
        case .image: return "绘图"
        case .video: return "视频"
        case .audio: return "语音合成"
        case .whisper: return "语音识别"
        case .embedding: return "向量"
        }
    }
    var icon: String {
        switch self {
        case .chat: return "bubble.left"
        case .image: return "photo"
        case .video: return "video"
        case .audio: return "speaker.wave.2"
        case .whisper: return "mic"
        case .embedding: return "number"
        }
    }
}

struct CustomEndpoint: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var kind: CapabilityKind
    var baseURL: String       // 例 https://api.xxx.com/v1
    var apiKey: String
    var model: String
    var path: String          // 例 /images/generations，留空则按 kind 自动推断
    var extraBody: String     // 额外 JSON 字段字符串，如 {"size":"1024x1024"}
    var enabled: Bool

    init(id: UUID = UUID(), name: String, kind: CapabilityKind, baseURL: String,
         apiKey: String = "", model: String = "", path: String = "",
         extraBody: String = "", enabled: Bool = true) {
        self.id = id; self.name = name; self.kind = kind; self.baseURL = baseURL
        self.apiKey = apiKey; self.model = model; self.path = path
        self.extraBody = extraBody; self.enabled = enabled
    }

    // 自动推断默认路径
    var resolvedPath: String {
        if !path.isEmpty { return path }
        switch kind {
        case .chat: return "/chat/completions"
        case .image: return "/images/generations"
        case .video: return "/videos/generations"
        case .audio: return "/audio/speech"
        case .whisper: return "/audio/transcriptions"
        case .embedding: return "/embeddings"
        }
    }
    var fullURL: String {
        let b = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let p = resolvedPath.hasPrefix("/") ? resolvedPath : "/" + resolvedPath
        return b + p
    }
}

// MARK: - 主对话 API 配置（可添加多个，切换使用）
struct ApiProfile: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var baseURL: String
    var apiKey: String
    var model: String
    var effort: String       // 思考档位自定义值（不同模型档位不同，留空/none 表示不启用）
    var enabled: Bool
    init(id: UUID = UUID(), name: String = "", baseURL: String = "", apiKey: String = "",
         model: String = "", effort: String = "none", enabled: Bool = true) {
        self.id = id; self.name = name; self.baseURL = baseURL; self.apiKey = apiKey
        self.model = model; self.effort = effort; self.enabled = enabled
    }
    var displayName: String { name.isEmpty ? (model.isEmpty ? "未命名 API" : model) : name }
}

// MARK: - 运行模式
enum RunMode: String, Codable, CaseIterable, Identifiable {
    case standard = "标准"
    case ptc = "PTC 工具"
    case minimal = "极简"
    case creator = "创造"
    var id: String { rawValue }
    var systemHint: String {
        switch self {
        case .standard: return ""
        case .ptc: return "【PTC 模式】把可执行动作写成清晰的工具调用步骤，说明工具名、参数与预期结果。"
        case .minimal: return "【极简模式】回答尽可能简短，直击要点，不铺垫。"
        case .creator: return "【创造模式】像插件工程师一样，主动设计可复用插件/技能来解决问题，并给出结构化方案。"
        }
    }
}

// MARK: - 设置
struct AppSettings: Codable {
    var baseURL: String = "https://api.deepseek.com"
    var apiKey: String = ""
    var model: String = "deepseek-chat"
    var reasoningEffort: String = "none"   // none/low/medium/high
    var maxContext: Int = 20
    var maxToolTurns: Int = 5
    var systemPrompt: String = ""
    var mode: RunMode = .standard
    var agentEnabled: Bool = true
    var keepAlive: Bool = true
    var useLocalBackend: Bool = false
    var localBackendURL: String = "http://127.0.0.1:8000"
    var endpoints: [CustomEndpoint] = []       // 用户自定义能力
    var activeEndpointID: UUID? = nil          // 当前选中的对话端点
    var autoDetectMedia: Bool = true           // 自动识别文本中的媒体链接
    var streamQueue: Bool = true               // 队列逐条发送
    var useLocalModel: Bool = false            // 用导入的本地大模型（走本地推理服务）
    var localModels: [LocalModel] = []         // 导入的本地模型
    var activeLocalModelID: UUID? = nil        // 当前选中的本地模型
    var apiProfiles: [ApiProfile] = []         // 多个可切换的主 API 配置
    var activeApiID: UUID? = nil               // 当前选中的主 API

    // 新增个性化 / 隐私设置（均有默认值，老数据升级不丢）
    var theme: AppTheme = .midnight             // 主题配色
    var speechEnabled: Bool = true             // 显示语音输入按钮
    var autoSpeak: Bool = false                // 回答完成后自动朗读
    var speechRate: Double = 0.5              // 朗读语速
    var showCodeHighlight: Bool = true        // 代码块语法高亮
    var fontScale: Double = 1.0              // 正文字体缩放
    var knowledgeEnabled: Bool = true        // 本地知识库 RAG 总开关（老数据默认开）

    enum CodingKeys: String, CodingKey {
        case baseURL, apiKey, model, reasoningEffort, maxContext, maxToolTurns
        case systemPrompt, mode, agentEnabled, keepAlive, useLocalBackend
        case localBackendURL, endpoints, activeEndpointID, autoDetectMedia, streamQueue
        case useLocalModel, localModels, activeLocalModelID, apiProfiles, activeApiID
        case theme, speechEnabled, autoSpeak, speechRate, showCodeHighlight, fontScale
        case knowledgeEnabled
    }
    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = (try? c.decode(String.self, forKey: .baseURL)) ?? "https://api.deepseek.com"
        apiKey = (try? c.decode(String.self, forKey: .apiKey)) ?? ""
        model = (try? c.decode(String.self, forKey: .model)) ?? "deepseek-chat"
        reasoningEffort = (try? c.decode(String.self, forKey: .reasoningEffort)) ?? "none"
        maxContext = (try? c.decode(Int.self, forKey: .maxContext)) ?? 20
        maxToolTurns = (try? c.decode(Int.self, forKey: .maxToolTurns)) ?? 5
        systemPrompt = (try? c.decode(String.self, forKey: .systemPrompt)) ?? ""
        mode = (try? c.decode(RunMode.self, forKey: .mode)) ?? .standard
        agentEnabled = (try? c.decode(Bool.self, forKey: .agentEnabled)) ?? true
        keepAlive = (try? c.decode(Bool.self, forKey: .keepAlive)) ?? true
        useLocalBackend = (try? c.decode(Bool.self, forKey: .useLocalBackend)) ?? false
        localBackendURL = (try? c.decode(String.self, forKey: .localBackendURL)) ?? "http://127.0.0.1:8000"
        endpoints = (try? c.decode([CustomEndpoint].self, forKey: .endpoints)) ?? []
        activeEndpointID = (try? c.decode(UUID.self, forKey: .activeEndpointID))
        autoDetectMedia = (try? c.decode(Bool.self, forKey: .autoDetectMedia)) ?? true
        streamQueue = (try? c.decode(Bool.self, forKey: .streamQueue)) ?? true
        useLocalModel = (try? c.decode(Bool.self, forKey: .useLocalModel)) ?? false
        localModels = (try? c.decode([LocalModel].self, forKey: .localModels)) ?? []
        activeLocalModelID = (try? c.decode(UUID.self, forKey: .activeLocalModelID))
        apiProfiles = (try? c.decode([ApiProfile].self, forKey: .apiProfiles)) ?? []
        activeApiID = (try? c.decode(UUID.self, forKey: .activeApiID))
        theme = (try? c.decode(AppTheme.self, forKey: .theme)) ?? .midnight
        speechEnabled = (try? c.decode(Bool.self, forKey: .speechEnabled)) ?? true
        autoSpeak = (try? c.decode(Bool.self, forKey: .autoSpeak)) ?? false
        speechRate = (try? c.decode(Double.self, forKey: .speechRate)) ?? 0.5
        showCodeHighlight = (try? c.decode(Bool.self, forKey: .showCodeHighlight)) ?? true
        fontScale = (try? c.decode(Double.self, forKey: .fontScale)) ?? 1.0
        knowledgeEnabled = (try? c.decode(Bool.self, forKey: .knowledgeEnabled)) ?? true
    }
}

// MARK: - 本地大模型
// 只负责"导入模型文件 + 指向一个推理服务"，能否运行取决于用户自己的运行时（llama.cpp/Ollama/Core ML 服务等）
struct LocalModel: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String            // 显示名
    var fileName: String        // 沙盒内文件名
    var sizeBytes: Int64
    var format: String          // gguf / mlmodelc / safetensors / other
    var endpoint: String        // 推理服务 base URL，如 http://127.0.0.1:8080/v1 或局域网地址
    var modelID: String         // 传给 /chat/completions 的 model 字段
    var apiKey: String          // 可选，多数本地服务不用
    var addedAt: Date

    init(id: UUID = UUID(), name: String, fileName: String, sizeBytes: Int64 = 0,
         format: String = "other", endpoint: String = "http://127.0.0.1:8080/v1",
         modelID: String = "local-model", apiKey: String = "", addedAt: Date = Date()) {
        self.id = id; self.name = name; self.fileName = fileName; self.sizeBytes = sizeBytes
        self.format = format; self.endpoint = endpoint; self.modelID = modelID
        self.apiKey = apiKey; self.addedAt = addedAt
    }
    var sizeText: String {
        if sizeBytes >= 1_073_741_824 { return String(format: "%.1f GB", Double(sizeBytes)/1_073_741_824) }
        if sizeBytes >= 1_048_576 { return String(format: "%.1f MB", Double(sizeBytes)/1_048_576) }
        return "\(sizeBytes / 1024) KB"
    }
    // 推断格式
    static func format(of fileName: String) -> String {
        let e = (fileName as NSString).pathExtension.lowercased()
        if e == "gguf" { return "gguf" }
        if e == "mlmodelc" || e == "mlmodel" { return "mlmodelc" }
        if e == "safetensors" || e == "bin" { return "safetensors" }
        if e == "onnx" { return "onnx" }
        return e.isEmpty ? "other" : e
    }
}

// MARK: - 断点标记
struct PendingTask: Codable {
    var sessionID: UUID
    var text: String
    var at: Date
}

// MARK: - 发送队列项
struct QueueItem: Identifiable, Codable {
    let id: UUID
    var text: String
    var endpointID: UUID?
    var at: Date
    var attachments: [MediaAttachment]
    init(id: UUID = UUID(), text: String, endpointID: UUID? = nil, at: Date = Date(), attachments: [MediaAttachment] = []) {
        self.id = id; self.text = text; self.endpointID = endpointID; self.at = at; self.attachments = attachments
    }
    enum CodingKeys: String, CodingKey { case id, text, endpointID, at, attachments }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        endpointID = try? c.decode(UUID.self, forKey: .endpointID)
        at = (try? c.decode(Date.self, forKey: .at)) ?? Date()
        attachments = (try? c.decode([MediaAttachment].self, forKey: .attachments)) ?? []
    }
}
