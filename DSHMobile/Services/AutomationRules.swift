import Foundation
import SwiftUI

// ============================================================================
// 快捷指令 / 自动化规则引擎
// ----------------------------------------------------------------------------
// 设计目标：把项目里已经分散存在的设置（角色、系统提示词前缀、无痕、思考档位、
// 记忆清理等）串成「触发器 + 动作」的规则。本文件只负责：
//   1. 规则模型（Codable，独立 UserDefaults 持久化，老数据升级不丢）
//   2. 触发器匹配 + 动作分发（RuleEngine）
//   3. 动作通过注入闭包执行，引擎不引用任何业务对象（ChatViewModel / 角色库 /
//      IncognitoService 等），因此完全解耦、可单独编译。
//
// 编译约束：Swift 5.9 / iOS 17+ / 仅系统框架 / @MainActor 单例 / 不用并发隔离新特性。
// ============================================================================

// MARK: - 触发器类型

enum RuleTriggerKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case keyword          // 用户输入包含关键词
    case persona          // 当前启用的角色匹配
    case timeWindow       // 当前时间落在区间内
    case firstOpenOfDay   // 每天首次打开 App

    var id: String { rawValue }

    var label: String {
        switch self {
        case .keyword: return "包含关键词"
        case .persona: return "特定角色"
        case .timeWindow: return "时间区间"
        case .firstOpenOfDay: return "每天首次打开"
        }
    }

    var icon: String {
        switch self {
        case .keyword: return "text.magnifyingglass"
        case .persona: return "person.crop.circle"
        case .timeWindow: return "clock"
        case .firstOpenOfDay: return "sun.and.horizon"
        }
    }
}

// MARK: - 触发器
// 用「类型 + 通用字段」的 struct 表达，而不是带关联值的 enum：
// 这样 Codable 直接可用、UI 用 @Binding 改字段简单、老版本缺字段也能安全升级。

struct RuleTrigger: Codable, Hashable {
    var kind: RuleTriggerKind
    var keywords: [String]   // keyword：关键词列表（大小写不敏感）
    var matchAll: Bool       // keyword：true=全部包含，false=任一包含
    var personaID: String    // persona：角色 UUID 字符串（可选）
    var personaName: String  // persona：角色名称（可选，模糊匹配）
    var startMinutes: Int    // timeWindow：起始分钟（0...1439）
    var endMinutes: Int      // timeWindow：结束分钟（0...1439，可小于起始表示跨零点）

    init(kind: RuleTriggerKind = .keyword,
         keywords: [String] = [],
         matchAll: Bool = false,
         personaID: String = "",
         personaName: String = "",
         startMinutes: Int = 0,
         endMinutes: Int = 0) {
        self.kind = kind
        self.keywords = keywords
        self.matchAll = matchAll
        self.personaID = personaID
        self.personaName = personaName
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }

    enum CodingKeys: String, CodingKey {
        case kind, keywords, matchAll, personaID, personaName, startMinutes, endMinutes
    }

    // 自定义解码：任意字段缺失都给默认值，保证后续加字段不丢老数据
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decode(RuleTriggerKind.self, forKey: .kind)) ?? .keyword
        keywords = (try? c.decode([String].self, forKey: .keywords)) ?? []
        matchAll = (try? c.decode(Bool.self, forKey: .matchAll)) ?? false
        personaID = (try? c.decode(String.self, forKey: .personaID)) ?? ""
        personaName = (try? c.decode(String.self, forKey: .personaName)) ?? ""
        startMinutes = (try? c.decode(Int.self, forKey: .startMinutes)) ?? 0
        endMinutes = (try? c.decode(Int.self, forKey: .endMinutes)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(keywords, forKey: .keywords)
        try c.encode(matchAll, forKey: .matchAll)
        try c.encode(personaID, forKey: .personaID)
        try c.encode(personaName, forKey: .personaName)
        try c.encode(startMinutes, forKey: .startMinutes)
        try c.encode(endMinutes, forKey: .endMinutes)
    }

    /// 触发条件是否满足。时间用调用瞬间的 Date()，无后台定时器。
    func matches(_ event: RuleEvent) -> Bool {
        switch kind {
        case .keyword:
            // 关键词在「发送前」和「发送后」都能匹配（后者用于关键词触发的清理规则）
            let text: String
            switch event {
            case .beforeSend(let t, _, _), .afterSend(let t, _, _): text = t
            case .appOpen: return false
            }
            let lowered = text.lowercased()
            let keys = keywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                               .filter { !$0.isEmpty }
            guard !keys.isEmpty else { return false }
            return matchAll ? keys.allSatisfy { lowered.contains($0) }
                            : keys.contains { lowered.contains($0) }

        case .persona:
            let id: UUID?
            let name: String
            switch event {
            case .beforeSend(_, let i, let n), .afterSend(_, let i, let n):
                id = i; name = n
            case .appOpen:
                return false // 打开 App 时尚无「当前角色」语义，交给宿主自行判断
            }
            if !personaID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let want = UUID(uuidString: personaID), let id = id {
                return want == id
            }
            let wantName = personaName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !wantName.isEmpty {
                return name.localizedCaseInsensitiveContains(wantName)
                    || wantName.localizedCaseInsensitiveContains(name)
            }
            return false

        case .timeWindow:
            // 起止相同视为「未配置」，避免误触发全天
            guard startMinutes != endMinutes else { return false }
            let m = Self.minutes(of: Date())
            if startMinutes < endMinutes {
                return m >= startMinutes && m <= endMinutes
            } else {
                // 跨零点：例如 22:00 → 06:00
                return m >= startMinutes || m <= endMinutes
            }

        case .firstOpenOfDay:
            if case .appOpen(let first) = event { return first }
            return false
        }
    }

    /// 一行摘要，供管理界面展示
    var summary: String {
        switch kind {
        case .keyword:
            let k = keywords.joined(separator: "、")
            return k.isEmpty ? "关键词（未设置）" : "包含\(matchAll ? "全部" : "任一")：\(k)"
        case .persona:
            if !personaName.isEmpty { return "角色名含「\(personaName)」" }
            if !personaID.isEmpty { return "指定角色 UUID" }
            return "角色（未设置）"
        case .timeWindow:
            guard startMinutes != endMinutes else { return "时间区间（未设置）" }
            return "每天 \(Self.text(of: startMinutes))–\(Self.text(of: endMinutes))"
        case .firstOpenOfDay:
            return "每天首次打开 App"
        }
    }

    private static func minutes(of date: Date) -> Int {
        let cal = Calendar.current
        return cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
    }

    private static func text(of minutes: Int) -> String {
        let m = max(0, min(1439, minutes))
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

// MARK: - 动作类型 / 清理目标 / 执行阶段

enum RuleActionKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case switchPersona    // 自动切换角色
    case injectPrefix     // 自动注入前缀
    case enableIncognito  // 自动开启无痕
    case setEffort        // 自动调整思考档位
    case clearAfterSend   // 发送后自动清理

    var id: String { rawValue }

    var label: String {
        switch self {
        case .switchPersona: return "自动切换角色"
        case .injectPrefix: return "自动注入前缀"
        case .enableIncognito: return "自动开启无痕"
        case .setEffort: return "自动调整思考档位"
        case .clearAfterSend: return "发送后自动清理"
        }
    }

    var icon: String {
        switch self {
        case .switchPersona: return "person.crop.circle.badge.checkmark"
        case .injectPrefix: return "text.append"
        case .enableIncognito: return "eye.slash"
        case .setEffort: return "brain"
        case .clearAfterSend: return "trash"
        }
    }

    /// 执行阶段：setup 在「打开 App」和「发送前」都跑；beforeSend 仅发送前；
    /// afterSend 在发送完成后跑。这样「每天首次打开」也能配合角色/无痕/档位动作。
    var phase: RuleActionPhase {
        switch self {
        case .switchPersona, .enableIncognito, .setEffort: return .setup
        case .injectPrefix: return .beforeSend
        case .clearAfterSend: return .afterSend
        }
    }
}

enum RuleActionPhase: String, Codable, Hashable {
    case setup, beforeSend, afterSend

    var label: String {
        switch self {
        case .setup: return "打开/发送前"
        case .beforeSend: return "发送前"
        case .afterSend: return "发送后"
        }
    }
}

enum ClearTarget: String, Codable, CaseIterable, Identifiable, Hashable {
    case memory   // 长期记忆
    case session  // 当前会话消息
    case queue    // 待发送队列
    case all      // 以上全部

    var id: String { rawValue }

    var label: String {
        switch self {
        case .memory: return "长期记忆"
        case .session: return "当前会话"
        case .queue: return "发送队列"
        case .all: return "全部"
        }
    }
}

// MARK: - 动作（Codable）

struct RuleAction: Identifiable, Codable, Hashable {
    let id: UUID
    var kind: RuleActionKind
    var personaID: String       // switchPersona：角色 UUID，留空 = 关闭角色
    var prefix: String          // injectPrefix：注入到用户消息前方的文本
    var effort: String          // setEffort：none / low / medium / high
    var clearTarget: ClearTarget // clearAfterSend：清理目标

    init(id: UUID = UUID(),
         kind: RuleActionKind = .injectPrefix,
         personaID: String = "",
         prefix: String = "",
         effort: String = "high",
         clearTarget: ClearTarget = .memory) {
        self.id = id
        self.kind = kind
        self.personaID = personaID
        self.prefix = prefix
        self.effort = effort
        self.clearTarget = clearTarget
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, personaID, prefix, effort, clearTarget
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        kind = (try? c.decode(RuleActionKind.self, forKey: .kind)) ?? .injectPrefix
        personaID = (try? c.decode(String.self, forKey: .personaID)) ?? ""
        prefix = (try? c.decode(String.self, forKey: .prefix)) ?? ""
        effort = (try? c.decode(String.self, forKey: .effort)) ?? "high"
        clearTarget = (try? c.decode(ClearTarget.self, forKey: .clearTarget)) ?? .memory
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(personaID, forKey: .personaID)
        try c.encode(prefix, forKey: .prefix)
        try c.encode(effort, forKey: .effort)
        try c.encode(clearTarget, forKey: .clearTarget)
    }

    var summary: String {
        switch kind {
        case .switchPersona: return personaID.isEmpty ? "关闭角色" : "切换角色"
        case .injectPrefix: return prefix.isEmpty ? "前缀（空）" : "前缀「\(String(prefix.prefix(12)))」"
        case .enableIncognito: return "开启无痕"
        case .setEffort: return "思考档位 \(effort)"
        case .clearAfterSend: return "发送后清理\(clearTarget.label)"
        }
    }
}

// MARK: - 规则

struct AutomationRule: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var enabled: Bool
    var priority: Int       // 数字越小越优先；管理界面上下移动会重排
    var trigger: RuleTrigger
    var actions: [RuleAction]
    var createdAt: Date

    init(id: UUID = UUID(),
         name: String = "新规则",
         enabled: Bool = true,
         priority: Int = 0,
         trigger: RuleTrigger = RuleTrigger(),
         actions: [RuleAction] = [],
         createdAt: Date = Date()) {
        self.id = id
        self.name = name.isEmpty ? "新规则" : name
        self.enabled = enabled
        self.priority = priority
        self.trigger = trigger
        self.actions = actions
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, enabled, priority, trigger, actions, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "新规则"
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        priority = (try? c.decode(Int.self, forKey: .priority)) ?? 0
        trigger = (try? c.decode(RuleTrigger.self, forKey: .trigger)) ?? RuleTrigger()
        actions = (try? c.decode([RuleAction].self, forKey: .actions)) ?? []
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(priority, forKey: .priority)
        try c.encode(trigger, forKey: .trigger)
        try c.encode(actions, forKey: .actions)
        try c.encode(createdAt, forKey: .createdAt)
    }

    var actionsSummary: String {
        actions.isEmpty ? "（无动作）" : actions.map { $0.summary }.joined(separator: " → ")
    }
}

// MARK: - 事件

/// 规则引擎的输入事件。宿主在三个时机调用 `RuleEngine.shared.process(event)`：
///   · .appOpen         —— App 启动 / 进入前台
///   · .beforeSend      —— 用户消息入队前（可改文本、角色、无痕、档位）
///   · .afterSend       —— 一次回答完成后（清理类动作）
enum RuleEvent {
    case beforeSend(text: String, personaID: UUID?, personaName: String)
    case afterSend(text: String, personaID: UUID?, personaName: String)
    case appOpen(isFirstToday: Bool)

    var text: String {
        switch self {
        case .beforeSend(let t, _, _), .afterSend(let t, _, _): return t
        case .appOpen: return ""
        }
    }

    func accepts(_ phase: RuleActionPhase) -> Bool {
        switch self {
        case .appOpen: return phase == .setup
        case .beforeSend: return phase == .setup || phase == .beforeSend
        case .afterSend: return phase == .afterSend
        }
    }
}

// MARK: - 动作执行闭包（解耦关键）

/// 宿主在 App 启动时设置一次；引擎只调用闭包，不认识任何业务类型。
/// 闭包会随单例长期存活，捕获宿主时请使用 `[weak]`（例如 `[weak vm]`）。
struct RuleActionHandlers {
    var switchPersona: ((UUID?) -> Void)?
    var injectPrefix: ((String) -> Void)?
    var enableIncognito: (() -> Void)?
    var setEffort: ((String) -> Void)?
    var clearAfterSend: ((ClearTarget) -> Void)?
    var log: ((String) -> Void)?
}

// MARK: - 引擎（持久化 + 匹配 + 分发）

@MainActor
final class RuleEngine: ObservableObject {
    static let shared = RuleEngine()

    @Published var rules: [AutomationRule] = []
    @Published var enabled: Bool = true
    @Published private(set) var recentMatches: [String] = []
    /// injectPrefix 动作会把文本累积到这里；宿主调用 consumePrefix() 取出并清空即可前缀化。
    /// 同时也触发 handlers.injectPrefix，方便宿主做自定义 UI 提示。
    @Published private(set) var pendingPrefix: String = ""

    var handlers = RuleActionHandlers()

    private let rulesKey = "dsh_automation_rules"
    private let enabledKey = "dsh_automation_enabled"
    private let firstOpenKey = "dsh_automation_first_open"
    private let sampleID = UUID(uuidString: "C1000000-0000-4000-8000-000000000001")!

    private init() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: rulesKey),
           let arr = try? JSONDecoder().decode([AutomationRule].self, from: data) {
            rules = arr
        } else {
            rules = []
            save()
        }
        if ud.object(forKey: enabledKey) != nil { enabled = ud.bool(forKey: enabledKey) }
    }

    // MARK: 规则管理

    var orderedRules: [AutomationRule] {
        rules.sorted { a, b in
            if a.priority != b.priority { return a.priority < b.priority }
            return a.createdAt < b.createdAt
        }
    }

    var activeCount: Int { rules.filter { $0.enabled }.count }

    func setEnabled(_ on: Bool) { enabled = on; save() }

    func upsert(_ rule: AutomationRule) {
        if let i = rules.firstIndex(where: { $0.id == rule.id }) { rules[i] = rule }
        else { rules.append(rule) }
        save()
    }

    func delete(_ id: UUID) { rules.removeAll { $0.id == id }; save() }

    func delete(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        rules.removeAll { ids.contains($0.id) }
        save()
    }

    func setRule(_ id: UUID, enabled: Bool) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[i].enabled = enabled
        save()
    }

    /// 上移/下移：先按当前顺序把 priority 规范化为 0..n-1，再交换，避免重复优先级导致移动无效。
    func move(_ id: UUID, up: Bool) {
        var ordered = orderedRules
        guard !ordered.isEmpty else { return }
        for i in ordered.indices { ordered[i].priority = i }
        guard let from = ordered.firstIndex(where: { $0.id == id }) else { return }
        let to = from + (up ? -1 : 1)
        guard ordered.indices.contains(to) else { return }
        ordered.swapAt(from, to)
        for i in ordered.indices { ordered[i].priority = i }
        rules = ordered
        save()
    }

    /// 一条默认关闭的示例规则，帮助理解配置方式；重复点击不会重复插入。
    func loadSample() {
        guard !rules.contains(where: { $0.id == sampleID }) else { return }
        let rule = AutomationRule(
            id: sampleID,
            name: "示例：关键词自动加前缀",
            enabled: false,
            priority: rules.count,
            trigger: RuleTrigger(kind: .keyword, keywords: ["解释", "总结"], matchAll: false),
            actions: [RuleAction(kind: .injectPrefix, prefix: "请用简洁中文回答：\n")]
        )
        rules.append(rule)
        save()
    }

    // MARK: 运行

    /// App 启动/进入前台时调用。记录「今天首次打开」并驱动 firstOpenOfDay 触发器。
    func appDidOpen() {
        let now = Date()
        let last = UserDefaults.standard.object(forKey: firstOpenKey) as? Date
        let isFirst = last.map { !Calendar.current.isDate($0, inSameDayAs: now) } ?? true
        UserDefaults.standard.set(now, forKey: firstOpenKey)
        process(.appOpen(isFirstToday: isFirst))
    }

    /// 匹配并按优先级执行所有命中规则的动作。
    @discardableResult
    func process(_ event: RuleEvent) -> [String] {
        guard enabled else { return [] }
        let matched = orderedRules.filter { $0.enabled && $0.trigger.matches(event) }
        guard !matched.isEmpty else { return [] }

        var names: [String] = []
        for rule in matched {
            names.append(rule.name)
            for action in rule.actions where event.accepts(action.kind.phase) {
                perform(action, ruleName: rule.name)
            }
            appendLog("命中规则：\(rule.name)")
        }
        return names
    }

    /// 取出并清空累积的前缀。发送入口用：finalText = engine.consumePrefix() + finalText
    func consumePrefix() -> String {
        let value = pendingPrefix
        pendingPrefix = ""
        return value
    }

    func clearLog() { recentMatches.removeAll() }

    private func perform(_ action: RuleAction, ruleName: String) {
        switch action.kind {
        case .switchPersona:
            handlers.switchPersona?(UUID(uuidString: action.personaID))
        case .injectPrefix:
            pendingPrefix += action.prefix
            handlers.injectPrefix?(action.prefix)
        case .enableIncognito:
            handlers.enableIncognito?()
        case .setEffort:
            handlers.setEffort?(action.effort)
        case .clearAfterSend:
            handlers.clearAfterSend?(action.clearTarget)
        }
        appendLog("「\(ruleName)」→ \(action.kind.label)")
    }

    private func appendLog(_ line: String) {
        recentMatches.insert(line, at: 0)
        if recentMatches.count > 12 { recentMatches.removeLast(recentMatches.count - 12) }
        handlers.log?(line)
    }

    private func save() {
        let ud = UserDefaults.standard
        ud.set(try? JSONEncoder().encode(rules), forKey: rulesKey)
        ud.set(enabled, forKey: enabledKey)
    }
}
