//
//  AppleEcosystemCore.swift
//  DSHMobile — 苹果生态深度功能（第二轮）：核心逻辑层
//
//  覆盖三项能力：
//    1) SessionSpotlight  —— CoreSpotlight 索引 / 重建 / 删除，点击结果可回到会话
//    2) SessionExportShare —— 会话导出 Markdown + PDF 临时文件（供系统分享面板使用）
//    3) NativeDeepLink     —— URL Scheme 解析、持久化队列、打开指定会话 / 新建对话
//
//  编译约束（已按此设计）：
//    - iOS 17 部署目标 / Swift 5.9 语言模式 / Xcode 16.4 + iPhoneOS18.5 SDK
//    - 仅系统框架：Foundation / CoreSpotlight / UIKit
//    - CoreSpotlight 写删完成回调为 @Sendable：回调体内只做简单值构造，
//      再用 DispatchQueue.main.async 切回主线程，绝不在回调里碰 UI 或 ViewModel。
//    - 不引入 App Intents（编译风险高），本轮 Focus 上述三项稳定能力。
//

import Foundation
import CoreSpotlight
import UIKit

// MARK: - 一、CoreSpotlight 会话索引

/// 索引操作的极简结果。全为 Sendable 值，可安全跨线程传递。
struct SpotlightIndexResult: Sendable {
    let succeeded: Bool
    let count: Int
}

/// 把 ChatSession 写进系统聚焦搜索索引。
///
/// 整体标 @MainActor：会话数据来自 @MainActor 的 ChatViewModel，
/// 这样 [ChatSession]（非 Sendable）不会跨 actor 边界。
/// 所有写删 API 都用 completion handler 版本（iOS 9 起稳定），不用 async 重载，
/// 避免 iPhoneOS18.5 SDK 上重载签名差异导致的编译问题。
@MainActor
enum SessionSpotlightIndexer {
    /// 独立 domain：清空时只清本 App 的条目，不影响其它 App 的索引。
    private static let domain = "com.dshmobile.sessions"

    /// 全量重建：先删本 domain，再写入全部会话。
    /// - Parameters:
    ///   - sessions: 当前全部会话
    ///   - completion: 可选回调，已在主线程执行，只用于简单 UI 提示
    static func rebuildIndex(sessions: [ChatSession],
                             completion: (@Sendable (SpotlightIndexResult) -> Void)? = nil) {
        let items = sessions.map(makeItem)
        let count = items.count
        let index = CSSearchableIndex.default()

        // 删除失败不阻断重建：最坏情况是旧条目被新条目覆盖。
        index.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
            index.indexSearchableItems(items) { error in
                let result = SpotlightIndexResult(succeeded: error == nil, count: count)
                DispatchQueue.main.async { completion?(result) }
            }
        }
    }

    /// 增量更新单个会话（消息变化后调用，避免全量重建）。
    static func update(_ session: ChatSession,
                       completion: (@Sendable (SpotlightIndexResult) -> Void)? = nil) {
        let item = makeItem(session)
        CSSearchableIndex.default().indexSearchableItems([item]) { error in
            let result = SpotlightIndexResult(succeeded: error == nil, count: 1)
            DispatchQueue.main.async { completion?(result) }
        }
    }

    /// 删除单个会话的索引（会话被删除时调用）。
    static func remove(id: UUID,
                       completion: (@Sendable (SpotlightIndexResult) -> Void)? = nil) {
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [id.uuidString]) { error in
            let result = SpotlightIndexResult(succeeded: error == nil, count: 0)
            DispatchQueue.main.async { completion?(result) }
        }
    }

    /// 清空本 App 的全部索引（设置页"重建索引"前可先调用）。
    static func removeAll(completion: (@Sendable (SpotlightIndexResult) -> Void)? = nil) {
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { error in
            let result = SpotlightIndexResult(succeeded: error == nil, count: 0)
            DispatchQueue.main.async { completion?(result) }
        }
    }

    /// 从 Spotlight 点击产生的 NSUserActivity 中解析会话 ID。
    /// nonisolated：只读系统常量与 userInfo，不触碰 MainActor 状态。
    nonisolated static func sessionID(from activity: NSUserActivity) -> UUID? {
        guard activity.activityType == CSSearchableItemActionType,
              let raw = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
              let id = UUID(uuidString: raw) else { return nil }
        return id
    }

    // MARK: 内部实现

    private static func makeItem(_ s: ChatSession) -> CSSearchableItem {
        // 用字符串版 initializer（itemContentType:）而非 UTType.plainText，
        // 避免额外 import UniformTypeIdentifiers；iOS 17/18 均可用（deprecated 但可编译）。
        let attr = CSSearchableItemAttributeSet(itemContentType: "public.plain-text")
        attr.title = s.title
        attr.displayName = s.title
        attr.contentDescription = String(preview(of: s).prefix(1500))
        attr.keywords = ["DSH", "对话", "AI"] + uniqueRoles(in: s)
        attr.timestamp = s.createdAt
        return CSSearchableItem(
            uniqueIdentifier: s.id.uuidString,
            domainIdentifier: domain,
            attributeSet: attr
        )
    }

    private static func preview(of s: ChatSession) -> String {
        s.messages
            .filter { $0.role == "user" || $0.role == "assistant" }
            .map(\.content)
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private static func uniqueRoles(in s: ChatSession) -> [String] {
        var seen = Set<String>()
        return s.messages.map(\.role).filter { seen.insert($0).inserted }
    }
}

// MARK: - 二、会话导出（Markdown / PDF）

/// 导出产物：两个临时文件 URL，调用方应立即交给系统分享面板。
struct SessionExportFiles {
    let markdown: URL
    let pdf: URL
}

/// 把 ChatSession 渲染成 Markdown 和 A4 PDF。
/// 标 @MainActor：UIKit 绘图（UIGraphicsPDFRenderer）需要主线程。
@MainActor
enum SessionExporter {
    /// 会话转 Markdown：保留标题、角色、正文、思考过程、工具轨迹与附件。
    static func markdown(_ s: ChatSession) -> String {
        var out = "# \(s.title)\n\n"
        out += "> 创建：\(formatted(s.createdAt))　·　消息 \(s.messages.count) 条\n\n"
        out += "---\n\n"

        for m in s.messages {
            out += "### \(roleName(m.role))\n\n"
            out += m.content.isEmpty ? "_（无正文）_\n\n" : "\(m.content)\n\n"
            if !m.reasoning.isEmpty {
                out += "> **思考**：\(oneLine(m.reasoning))\n\n"
            }
            if !m.traces.isEmpty {
                out += "<details><summary>工具调用 \(m.traces.count) 条</summary>\n\n"
                for t in m.traces {
                    out += "- \(t.name)（\(t.type)）：\(oneLine(t.data))\n"
                }
                out += "\n</details>\n\n"
            }
            if !m.attachments.isEmpty {
                out += "附件：\n"
                for a in m.attachments {
                    let name = a.name.isEmpty ? a.kind.label : a.name
                    out += "- \(name)"
                    if let url = a.loadURL { out += " — \(url.absoluteString)" }
                    out += "\n"
                }
                out += "\n"
            }
        }
        return out
    }

    /// 生成 .md 与 .pdf 临时文件。文件位于系统临时目录，可能被随时清理，勿长期持有。
    static func exportFiles(for s: ChatSession) -> SessionExportFiles? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("dsh-export-\(s.id.uuidString)", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let base = safeName(s.title)
        let mdURL = dir.appendingPathComponent("\(base).md")
        let pdfURL = dir.appendingPathComponent("\(base).pdf")

        let text = markdown(s)
        guard let data = text.data(using: .utf8),
              (try? data.write(to: mdURL, options: .atomic)) != nil else { return nil }
        let pdf = pdfData(title: s.title, markdown: text)
        guard (try? pdf.write(to: pdfURL, options: .atomic)) != nil else { return nil }

        return SessionExportFiles(markdown: mdURL, pdf: pdfURL)
    }

    /// 用 UIGraphicsPDFRenderer 生成 A4 PDF（单位 pt）。
    static func pdfData(title: String, markdown: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        let plain = pdfText(from: markdown)
        let body: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11),
            .foregroundColor: UIColor.label
        ]
        let head: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 18),
            .foregroundColor: UIColor.label
        ]

        return renderer.pdfData { ctx in
            var y: CGFloat = 48
            func ensureSpace(_ h: CGFloat) {
                if y + h > 800 { ctx.beginPage(); y = 48 }
            }
            ctx.beginPage()
            (title as NSString).draw(at: CGPoint(x: 44, y: y), withAttributes: head)
            y += 36
            for raw in plain.components(separatedBy: .newlines) {
                for line in wrap(raw) {
                    ensureSpace(16)
                    (line as NSString).draw(at: CGPoint(x: 44, y: y), withAttributes: body)
                    y += 16
                }
            }
        }
    }

    // MARK: 私有工具

    private static func roleName(_ role: String) -> String {
        switch role {
        case "user": return "我"
        case "assistant": return "DSH"
        case "system": return "系统"
        case "tool": return "工具"
        default: return role
        }
    }

    private static func formatted(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.locale = Locale(identifier: "zh_CN")
        return f.string(from: date)
    }

    /// 工具轨迹数据常含换行，压成单行以免破坏 Markdown 列表结构。
    private static func oneLine(_ s: String) -> String {
        s.components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// PDF 里去掉轻量 Markdown 标记，保留可读正文。
    private static func pdfText(from markdown: String) -> String {
        markdown.components(separatedBy: .newlines).map { line in
            var l = line
            for prefix in ["### ", "## ", "# ", "> ", "- "] {
                if l.hasPrefix(prefix) { l = String(l.dropFirst(prefix.count)); break }
            }
            return l.replacingOccurrences(of: "**", with: "")
        }.joined(separator: "\n")
    }

    /// 按字符数粗折行：中文按宽度折行足够可读，不引入第三方排版引擎。
    private static func wrap(_ line: String, width: Int = 90) -> [String] {
        guard line.count > width else { return [line] }
        var result: [String] = []
        var current = ""
        for ch in line {
            current.append(ch)
            if current.count >= width {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func safeName(_ s: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = s.components(separatedBy: invalid).joined(separator: "_")
        let name = String(cleaned.prefix(60))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "DSH会话" : name
    }
}

// MARK: - 三、URL Scheme 深链

/// 一条外部动作请求。可 Codable 持久化，便于 App 未挂载视图时不丢事件。
struct DeepLinkRequest: Codable, Identifiable, Sendable {
    let id: UUID
    var kind: String          // open / new / ask
    var sessionID: UUID?      // kind == open 时有效
    var text: String          // new / ask 时附带的问题
    var createdAt: Date

    init(id: UUID = UUID(),
         kind: String,
         sessionID: UUID? = nil,
         text: String = "",
         createdAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.sessionID = sessionID
        self.text = text
        self.createdAt = createdAt
    }

    /// 转成强类型动作供处理视图分发。
    var action: DeepLinkAction {
        switch kind {
        case "open":
            if let id = sessionID { return .openSession(id) }
            return text.isEmpty ? .newSession(nil) : .ask(text)
        case "new":
            return .newSession(text.isEmpty ? nil : text)
        default:
            return .ask(text)
        }
    }
}

/// 外部动作（仅在主线程消费）。
enum DeepLinkAction {
    case openSession(UUID)
    case newSession(String?)
    case ask(String)
}

/// 纯解析：无副作用，便于单测。
/// 支持格式：
///   dshmobile://session?id=UUID        打开指定会话
///   dshmobile://session/UUID           path 形式，同上
///   dshmobile://new?q=文本             新建对话并提问（q 可省略）
///   dshmobile://ask?q=文本             当前会话提问
///   dshmobile://文本                   默认按提问处理（百分号自动解码）
enum DeepLinkParser {
    static let scheme = "dshmobile"

    static func parse(_ url: URL) -> DeepLinkRequest? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme?.lowercased() == scheme else { return nil }

        var params: [String: String] = [:]
        for item in c.queryItems ?? [] {
            if let value = item.value { params[item.name.lowercased()] = value }
        }
        let host = (c.host ?? "").lowercased()
        let path = c.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let text = (params["q"] ?? params["text"] ?? params["prompt"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 打开指定会话
        if host == "session" || host == "open" || host == "s" {
            let rawID = params["id"] ?? params["session"] ?? path
            if let id = UUID(uuidString: rawID) {
                return DeepLinkRequest(kind: "open", sessionID: id, text: text)
            }
            // id 无效但有文本时，退化为在当前会话提问
            if !text.isEmpty { return DeepLinkRequest(kind: "ask", text: text) }
            return nil
        }

        // 新建对话
        if host == "new" || host == "create" {
            return DeepLinkRequest(kind: "new", text: text)
        }

        // 当前会话提问（含 path 形式）
        if host == "ask" || host.isEmpty {
            let raw = text.isEmpty ? (path.removingPercentEncoding ?? path) : text
            let body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }
            return DeepLinkRequest(kind: "ask", text: body)
        }
        return nil
    }

    /// 生成"打开指定会话"的深链（供分享 / 快捷指令使用）。
    static func makeOpenURL(sessionID: UUID) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "session"
        c.queryItems = [URLQueryItem(name: "id", value: sessionID.uuidString)]
        return c.url
    }

    /// 生成"新建对话并提问"的深链。
    static func makeNewURL(text: String) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "new"
        c.queryItems = [URLQueryItem(name: "q", value: text)]
        return c.url
    }

    /// 生成"当前会话提问"的深链。
    static func makeAskURL(text: String) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "ask"
        c.queryItems = [URLQueryItem(name: "q", value: text)]
        return c.url
    }
}

extension Notification.Name {
    /// 外部动作入队时发出，处理视图监听后即时 drain。
    static let dshDeepLinkSubmitted = Notification.Name("dshDeepLinkSubmitted")
}

/// 外部动作的低耦合持久化队列。
/// 用 UserDefaults 而非直接通知：App 可能在视图挂载前就被深链唤醒，
/// 写队列后由 onAppear / 回前台统一消费，事件不会丢。
/// 标 @MainActor：所有读写都发生在 SwiftUI 回调（主线程）上。
@MainActor
final class DeepLinkStore {
    static let shared = DeepLinkStore()

    private let defaults: UserDefaults
    private let queueKey = "dsh_deeplink_queue"
    private let maxCount = 30

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var queued: [DeepLinkRequest] {
        guard let data = defaults.data(forKey: queueKey),
              let list = try? JSONDecoder().decode([DeepLinkRequest].self, from: data) else { return [] }
        return list
    }

    /// 入队。末尾同类型同内容直接忽略，避免重复 wake 造成重复提问。
    @discardableResult
    func submit(_ request: DeepLinkRequest) -> Bool {
        var list = queued
        if let last = list.last,
           last.kind == request.kind,
           last.sessionID == request.sessionID,
           last.text == request.text { return false }
        list.append(request)
        if list.count > maxCount { list = Array(list.suffix(maxCount)) }
        guard let data = try? JSONEncoder().encode(list) else { return false }
        defaults.set(data, forKey: queueKey)
        NotificationCenter.default.post(name: .dshDeepLinkSubmitted, object: nil)
        return true
    }

    /// 取出并清空全部待处理动作。
    @discardableResult
    func drain() -> [DeepLinkRequest] {
        let list = queued
        guard !list.isEmpty else { return [] }
        defaults.removeObject(forKey: queueKey)
        return list
    }

    var pendingCount: Int { queued.count }
}

/// 深链入口：解析 URL 并入队。
/// 标 @MainActor：内部访问同样 @MainActor 的 DeepLinkStore，避免隔离错误。
@MainActor
enum DeepLinkHandler {
    /// 处理外部 URL，返回是否成功入队。
    @discardableResult
    static func handle(_ url: URL) -> Bool {
        guard let request = DeepLinkParser.parse(url) else { return false }
        return DeepLinkStore.shared.submit(request)
    }

    /// 供 Spotlight 点击 / 设置页主动投递"打开会话"动作。
    @discardableResult
    static func submitOpenSession(id: UUID) -> Bool {
        DeepLinkStore.shared.submit(DeepLinkRequest(kind: "open", sessionID: id))
    }

    /// 供外部入口主动投递"新建对话并提问"动作。
    @discardableResult
    static func submitNewSession(text: String) -> Bool {
        DeepLinkStore.shared.submit(DeepLinkRequest(kind: "new", text: text))
    }
}
