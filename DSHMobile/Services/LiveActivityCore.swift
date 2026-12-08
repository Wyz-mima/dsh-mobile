//
//  LiveActivityCore.swift
//  DSHMobile — 苹果生态深度功能（第二轮）：实时活动 / 动态岛 核心模型层
//
//  设计取舍：
//  - 本模块只做"配置中心 + 本地模拟预览"，不启动真实 Live Activity、不加 App Extension、
//    不 import ActivityKit、不要求任何新权限或 Info.plist 键。
//  - 因此它可在主 App target 原样编译；真实接入的 ActivityKit 模板只写在 README。
//  - 全部类型为 Sendable 值（或 @MainActor 隔离的 store），Swift 5.9 严格并发下安全。
//  - 未使用任何 iOS 26 API；若后续追加，必须 #if compiler(>=6.2) + if #available(iOS 26, *) 双保护。
//
//  仅依赖 Foundation。
//

import Foundation

// MARK: - 一、阶段状态机

/// 一次 AI 生成任务在实时活动里可呈现的阶段。
/// 原始值直接作为导出给快捷指令 / 推送 payload 的 phase 字段，保持稳定。
enum DSHAActivityPhase: String, Codable, CaseIterable, Sendable {
    case idle              // 待机，没有进行中的任务
    case queued            // 已提交，排队中
    case connecting        // 正在连接所选端点
    case streaming         // 生成中（有进度）
    case awaitingApproval  // 工具调用等待用户确认
    case finished          // 已完成
    case failed            // 失败

    var label: String {
        switch self {
        case .idle: return "待机"
        case .queued: return "排队中"
        case .connecting: return "连接中"
        case .streaming: return "生成中"
        case .awaitingApproval: return "待确认"
        case .finished: return "已完成"
        case .failed: return "失败"
        }
    }

    var symbol: String {
        switch self {
        case .idle: return "sparkles"
        case .queued: return "clock.badge"
        case .connecting: return "bolt.horizontal"
        case .streaming: return "bubble.left.and.bubble.right"
        case .awaitingApproval: return "hand.raised.fingers.spread"
        case .finished: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    /// 是否在动态岛上持续展示（完成后系统默认会移除，除非 keepAfterFinish）。
    var isLive: Bool {
        switch self {
        case .idle, .finished, .failed: return false
        default: return true
        }
    }

    /// 是否展示进度条（只有生成中与其后的确认态有可有意义的手头进度）。
    var showsProgress: Bool {
        switch self {
        case .streaming, .awaitingApproval: return true
        default: return false
        }
    }
}

/// 驱动状态机的事件。纯值类型、无副作用，便于回放与单测。
enum DSHAActivityEvent: Sendable {
    case start(title: String, model: String)
    case queued(position: Int)
    case connected
    case progress(value: Double, token: Int)
    case toolApproval(name: String)
    case approvalGranted
    case finish(token: Int, elapsed: TimeInterval)
    case fail(message: String)
    case reset

    /// 时间轴上展示的短标签。
    var label: String {
        switch self {
        case .start: return "提交任务"
        case .queued(let position): return "排队 · 第 \(position) 位"
        case .connected: return "连接端点"
        case .progress(let value, _): return "生成 \(Int(value * 100))%"
        case .toolApproval(let name): return "审批工具 \(name)"
        case .approvalGranted: return "授权继续"
        case .finish: return "生成完成"
        case .fail: return "触发失败"
        case .reset: return "重置"
        }
    }
}

// MARK: - 二、快照

/// 驱动所有预览视图的唯一数据源。
/// 字段刻意与 Live Activity 的 ContentState 对齐，便于将来替换为真实 ActivityKit 数据。
struct DSHActivitySnapshot: Codable, Hashable, Sendable {
    var phase: DSHAActivityPhase = .idle
    var title: String = "DeepSeek 对话"
    var model: String = "deepseek-chat"
    var subtitle: String = "准备生成"
    var progress: Double = 0
    var tokenCount: Int = 0
    var toolName: String = ""
    var errorMessage: String = ""
    var startedAt: Date = Date()
    var updatedAt: Date = Date()
    var elapsed: TimeInterval = 0

    /// 全默认值构造：调用时参数按上方声明顺序排列。
    init(phase: DSHAActivityPhase = .idle,
         title: String = "DeepSeek 对话",
         model: String = "deepseek-chat",
         subtitle: String = "准备生成",
         progress: Double = 0,
         tokenCount: Int = 0,
         toolName: String = "",
         errorMessage: String = "",
         startedAt: Date = Date(),
         updatedAt: Date = Date(),
         elapsed: TimeInterval = 0) {
        self.phase = phase
        self.title = title
        self.model = model
        self.subtitle = subtitle
        self.progress = progress
        self.tokenCount = tokenCount
        self.toolName = toolName
        self.errorMessage = errorMessage
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.elapsed = elapsed
    }
}

extension DSHActivitySnapshot {
    /// 纯函数状态转移。不碰 UI、不碰 actor，任何线程都可调用。
    static func reduce(_ snapshot: DSHActivitySnapshot,
                       event: DSHAActivityEvent,
                       now: Date = Date()) -> DSHActivitySnapshot {
        var out = snapshot

        switch event {
        case .start(let title, let model):
            out.phase = .queued
            out.title = title
            out.model = model
            out.subtitle = "已提交，等待执行"
            out.progress = 0
            out.tokenCount = 0
            out.toolName = ""
            out.errorMessage = ""
            out.startedAt = now
            out.elapsed = 0

        case .queued(let position):
            out.phase = .queued
            out.subtitle = position <= 1 ? "即将开始" : "排队中 · 第 \(position) 位"

        case .connected:
            out.phase = .connecting
            out.subtitle = "正在连接 \(out.model)"

        case .progress(let value, let token):
            out.phase = .streaming
            out.progress = min(max(value, 0), 1)
            out.tokenCount = max(token, 0)
            out.subtitle = "正在生成 · \(out.tokenCount) tokens"

        case .toolApproval(let name):
            out.phase = .awaitingApproval
            out.toolName = name
            out.subtitle = "等待确认工具：\(name)"

        case .approvalGranted:
            out.phase = .streaming
            out.toolName = ""
            out.subtitle = "已授权，继续生成"

        case .finish(let token, let elapsed):
            out.phase = .finished
            out.tokenCount = max(token, 0)
            out.elapsed = max(elapsed, 0)
            out.progress = 1
            out.subtitle = "已完成 · \(out.tokenCount) tokens"

        case .fail(let message):
            out.phase = .failed
            out.errorMessage = message
            out.subtitle = "生成失败：\(message)"

        case .reset:
            return DSHActivitySnapshot(startedAt: now,
                                      updatedAt: now)
        }

        out.updatedAt = now
        return out
    }
}

// MARK: - 三、配置

/// 持久化配置。老数据缺字段时由 Codable 默认值兜底，不需要迁移逻辑。
struct DSHActivityPreferences: Codable, Hashable, Sendable {
    var enabled: Bool = true
    var showTokenCount: Bool = true
    var showToolName: Bool = true
    var showProgress: Bool = true
    var keepAfterFinish: Bool = false
    var hidePromptText: Bool = true
    var compactStyle: CompactStyle = .standard
    var refreshInterval: Double = 1.0

    enum CompactStyle: String, Codable, CaseIterable, Sendable {
        case standard   // 图标 + 两行文字 + 尾部数值
        case minimal    // 单行标题 + 进度
        case detailed   // 三行：标题 / 模型 / 工具
    }
}

/// 配置持久化。标 @MainActor：全部读写都发生在 SwiftUI 回调里。
@MainActor
final class DSHActivityPreferencesStore {
    static let shared = DSHActivityPreferencesStore()

    private let defaults: UserDefaults
    private let key = "dsh_live_activity_prefs"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var value: DSHActivityPreferences {
        get {
            guard let data = defaults.data(forKey: key),
                  let decoded = try? JSONDecoder().decode(DSHActivityPreferences.self, from: data)
            else { return DSHActivityPreferences() }
            return decoded
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: key)
        }
    }
}

// MARK: - 四、文案模板

/// 紧凑 / 展开 / 锁屏三种视图共用的文案生成规则，保证各处口径一致。
enum DSHActivityText {
    static func title(_ s: DSHActivitySnapshot, prefs: DSHActivityPreferences) -> String {
        switch s.phase {
        case .idle: return "DSH 待机"
        case .queued: return "DSH · 排队中"
        case .connecting: return "DSH · 连接中"
        case .streaming:
            return prefs.showTokenCount ? "已生成 \(s.tokenCount) tokens" : "DSH 正在生成"
        case .awaitingApproval: return "需要你的确认"
        case .finished: return "生成完成"
        case .failed: return "生成失败"
        }
    }

    /// 锁屏 / 动态岛上的提问正文。隐私开关打开时不落地任何用户原文。
    static func detail(_ s: DSHActivitySnapshot, prefs: DSHActivityPreferences) -> String {
        if prefs.hidePromptText { return "提问内容已隐藏" }
        return s.title
    }

    static func trailing(_ s: DSHActivitySnapshot, prefs: DSHActivityPreferences) -> String {
        switch s.phase {
        case .idle: return "就绪"
        case .queued: return "···"
        case .connecting: return "⚡"
        case .streaming: return prefs.showTokenCount ? "\(s.tokenCount)" : "→"
        case .awaitingApproval: return "点按"
        case .finished: return String(format: "%.0fs", s.elapsed)
        case .failed: return "!"
        }
    }

    static func modelLine(_ s: DSHActivitySnapshot, prefs: DSHActivityPreferences) -> String {
        guard prefs.showToolName, !s.toolName.isEmpty else { return s.model }
        return "\(s.model) · \(s.toolName)"
    }

    static func accessibility(_ s: DSHActivitySnapshot, prefs: DSHActivityPreferences) -> String {
        "\(s.phase.label)，\(title(s, prefs: prefs))，\(s.subtitle)"
    }
}

// MARK: - 五、导出 payload

/// 给快捷指令 / 服务端推送参考的 payload 生成。纯字符串，无网络请求。
enum DSHActivityPayload {
    /// 与 README 中 ActivityKit 模板的 ContentState 字段一一对应。
    static func contentStateJSON(_ s: DSHActivitySnapshot,
                                 prefs: DSHActivityPreferences) -> String {
        var object: [String: Any] = [
            "phase": s.phase.rawValue,
            "title": prefs.hidePromptText ? "" : s.title,
            "model": s.model,
            "progress": s.progress,
            "tokenCount": s.tokenCount,
            "updatedAt": ISO8601DateFormatter().string(from: s.updatedAt)
        ]
        if prefs.showToolName && !s.toolName.isEmpty {
            object["toolName"] = s.toolName
        }
        if !s.errorMessage.isEmpty {
            object["errorMessage"] = s.errorMessage
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object,
                                                     options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else { return "{}" }
        return text
    }

    /// 审批桥接：复用工程已有的 dshmobile://ask?q= 入口（DeepLinkParser 已支持 host=ask）。
    static func approvalDeepLink(toolName: String) -> URL? {
        var components = URLComponents()
        components.scheme = "dshmobile"
        components.host = "ask"
        components.queryItems = [
            URLQueryItem(name: "q", value: "允许工具调用：\(toolName)")
        ]
        return components.url
    }
}

// MARK: - 六、预览位置

enum DSHAPresentation: String, Codable, CaseIterable, Identifiable, Sendable {
    case islandCompact = "动态岛·紧凑"
    case islandExpanded = "动态岛·展开"
    case lockScreen = "锁屏 / 通知中心"

    var id: String { rawValue }
}
