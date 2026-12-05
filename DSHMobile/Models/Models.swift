import Foundation
import SwiftUI

// MARK: - 消息
struct ChatMessage: Identifiable, Codable, Hashable {
    let id: UUID
    var role: String          // user / assistant / system / tool
    var content: String
    var reasoning: String     // 思考过程
    var traces: [ToolTrace]   // 工具调用轨迹
    var createdAt: Date

    init(id: UUID = UUID(), role: String, content: String = "", reasoning: String = "", traces: [ToolTrace] = []) {
        self.id = id; self.role = role; self.content = content
        self.reasoning = reasoning; self.traces = traces; self.createdAt = Date()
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

// MARK: - 运行模式
enum RunMode: String, CaseIterable, Identifiable {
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
}

// MARK: - 断点标记
struct PendingTask: Codable {
    var sessionID: UUID
    var text: String
    var at: Date
}
