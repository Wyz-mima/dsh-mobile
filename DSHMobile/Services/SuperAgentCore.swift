//
//  SuperAgentCore.swift
//  DSHMobile · DeepSeek Super-agent 架构（Router / Worker 双层 + 事件驱动 + Watchdog）
//
//  参考 DeepSeek Harness 2026-10-31 开源的 Super-agent 架构：
//  - Router：常驻全局协调节点，统一接收事件、维护全局上下文、分派任务
//  - Worker：相互隔离的会话中并发执行具体任务，必要时派生 Subagent
//  - 事件驱动：监听 Trigger，无人 @ 也能主动推进值得处理的事项
//  - 面向人的交互：人负责定目标与验收，调度与执行交给系统
//  - 计算/状态/环境分离 + Watchdog：任务异常自动恢复，长期在线
//
//  仅 Foundation；Swift 5.9 / iOS 17+；全程 @MainActor 规避严格并发隔离错误。
//  AI 调用通过闭包注入（默认本地模板），不直接依赖 UI 层。
//

import Foundation

// MARK: - 任务与事件模型

/// 任务来源渠道（IM / GitHub / 邮件 / 手动）
enum SAChannel: String, CaseIterable, Identifiable, Hashable, Codable {
    case manual, im, github, mail, calendar
    var id: String { rawValue }
    var label: String {
        switch self {
        case .manual: return "手动"
        case .im: return "群聊"
        case .github: return "代码托管"
        case .mail: return "邮件"
        case .calendar: return "日程"
        }
    }
    var icon: String {
        switch self {
        case .manual: return "hand.tap"
        case .im: return "bubble.left.and.bubble.right"
        case .github: return "chevron.left.forwardslash.chevron.right"
        case .mail: return "envelope"
        case .calendar: return "calendar"
        }
    }
}

/// 任务状态
enum SATaskState: String, CaseIterable, Hashable, Codable {
    case pending    // Router 已接收，待分派
    case running    // Worker 执行中
    case needReview // 完成，等待人工验收
    case done       // 已验收
    case failed     // 失败，可由 Watchdog 重启
    case archived   // 归档（跨会话持久）

    var label: String {
        switch self {
        case .pending: return "待分派"
        case .running: return "执行中"
        case .needReview: return "待验收"
        case .done: return "已完成"
        case .failed: return "失败"
        case .archived: return "已归档"
        }
    }
    var icon: String {
        switch self {
        case .pending: return "clock"
        case .running: return "arrow.triangle.2.circlepath"
        case .needReview: return "eye"
        case .done: return "checkmark.circle"
        case .failed: return "exclamationmark.triangle"
        case .archived: return "archivebox"
        }
    }
}

/// Trigger：环境事件（群聊消息、代码审查评论、CI 结果等）
struct SATrigger: Identifiable, Codable, Hashable {
    let id: UUID
    var channel: SAChannel
    var text: String
    var source: String          // 来源标识（群名 / 仓库 / 邮箱）
    var createdAt: Date
    var autoDetected: Bool      // 是否无人 @、系统主动识别

    init(id: UUID = UUID(), channel: SAChannel, text: String, source: String = "",
         createdAt: Date = Date(), autoDetected: Bool = false) {
        self.id = id; self.channel = channel; self.text = text; self.source = source
        self.createdAt = createdAt; self.autoDetected = autoDetected
    }
}

/// Worker：隔离执行单元，各自维护独立上下文
struct SAWorker: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var role: String            // 职责（复现 / 审查 / 开发 / 调研）
    var icon: String
    var busy: Bool
    var taskID: UUID?
    var subagents: Int          // 派生的子代理数量
    var completedCount: Int

    init(id: UUID = UUID(), name: String, role: String, icon: String = "gearshape.2",
         busy: Bool = false, taskID: UUID? = nil, subagents: Int = 0, completedCount: Int = 0) {
        self.id = id; self.name = name; self.role = role; self.icon = icon
        self.busy = busy; self.taskID = taskID; self.subagents = subagents
        self.completedCount = completedCount
    }
}

/// 任务
struct SATask: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var detail: String
    var channel: SAChannel
    var state: SATaskState
    var workerID: UUID?
    var createdAt: Date
    var updatedAt: Date
    var result: String
    var triggerID: UUID?
    var retryCount: Int         // Watchdog 重启次数

    init(id: UUID = UUID(), title: String, detail: String = "", channel: SAChannel = .manual,
         state: SATaskState = .pending, workerID: UUID? = nil, createdAt: Date = Date(),
         updatedAt: Date = Date(), result: String = "", triggerID: UUID? = nil, retryCount: Int = 0) {
        self.id = id; self.title = title; self.detail = detail; self.channel = channel
        self.state = state; self.workerID = workerID; self.createdAt = createdAt
        self.updatedAt = updatedAt; self.result = result; self.triggerID = triggerID
        self.retryCount = retryCount
    }
}

/// Watchdog 事件日志
struct SALogEntry: Identifiable, Codable, Hashable {
    let id: UUID
    var at: Date
    var text: String
    var kind: String            // router / worker / trigger / watchdog

    init(id: UUID = UUID(), at: Date = Date(), text: String, kind: String = "router") {
        self.id = id; self.at = at; self.text = text; self.kind = kind
    }
}

// MARK: - Super-agent 引擎（常驻 Router）

@MainActor
final class SuperAgentEngine: ObservableObject {

    // 持久化键（跨会话持久）
    private let tasksKey = "sa_tasks_v1"
    private let workersKey = "sa_workers_v1"
    private let logsKey = "sa_logs_v1"
    private let triggersKey = "sa_triggers_v1"

    @Published var tasks: [SATask] = []
    @Published var workers: [SAWorker] = []
    @Published var logs: [SALogEntry] = []
    @Published var triggers: [SATrigger] = []
    @Published var isRunning = false
    @Published var statusText = "Router 待机"
    @Published var autoDetectEnabled = true      // 主动：无人 @ 也识别潜在任务
    @Published var watchdogEnabled = true        // 持久：异常自动恢复

    /// AI 调用闭包：由 UI 层注入（复用用户配置的 API）。返回任务执行结果文本。
    var aiHandler: ((_ role: String, _ prompt: String) async -> String)? = nil

    init() {
        load()
        if workers.isEmpty { workers = Self.defaultWorkers() }
        log("Super-agent 启动：Router 常驻，\(workers.count) 个 Worker 就绪", kind: "router")
    }

    static func defaultWorkers() -> [SAWorker] {
        [
            SAWorker(name: "研究员", role: "收集事实与线索", icon: "magnifyingglass"),
            SAWorker(name: "复现工程师", role: "复现并定位问题", icon: "ladybug"),
            SAWorker(name: "审查员", role: "代码审查与风险评估", icon: "doc.text.magnifyingglass"),
            SAWorker(name: "开发工程师", role: "编写修复与测试", icon: "hammer")
        ]
    }

    // MARK: 路由分派

    /// 接收一个目标，Router 生成任务工单并分派给空闲 Worker
    func submit(title: String, detail: String = "", channel: SAChannel = .manual) {
        let trig = SATrigger(channel: channel, text: "\(title) \(detail)",
                             source: channel.label, autoDetected: false)
        triggers.insert(trig, at: 0)
        let task = SATask(title: title, detail: detail, channel: channel, triggerID: trig.id)
        tasks.insert(task, at: 0)
        log("Router 接收任务：\(title)", kind: "router")
        dispatch()
        save()
    }

    /// 事件驱动：从环境事件中创建 Trigger，主动识别值得处理的任务
    func ingest(trigger: SATrigger) {
        triggers.insert(trigger, at: 0)
        log("监听到 \(trigger.channel.label) 事件：\(String(trigger.text.prefix(40)))", kind: "trigger")
        if trigger.autoDetected && autoDetectEnabled {
            // 两级过滤：简单关键词判断是否需要主动推进
            if Self.isActionable(trigger.text) {
                let task = SATask(title: String(trigger.text.prefix(36)),
                                  detail: trigger.text, channel: trigger.channel,
                                  triggerID: trigger.id)
                tasks.insert(task, at: 0)
                log("主动识别潜在任务，已建工单（无人 @）", kind: "trigger")
                dispatch()
            } else {
                log("事件过滤后无需处理，保持静默", kind: "trigger")
            }
        }
        save()
    }

    /// Router 分派：把 pending 任务分配给空闲 Worker
    func dispatch() {
        guard let pendingIdx = tasks.firstIndex(where: { $0.state == .pending }) else { return }
        guard let freeIdx = workers.firstIndex(where: { !$0.busy }) else {
            statusText = "所有 Worker 忙碌，任务排队中"
            return
        }
        var task = tasks[pendingIdx]
        var worker = workers[freeIdx]
        worker.busy = true
        worker.taskID = task.id
        task.state = .running
        task.workerID = worker.id
        task.updatedAt = Date()
        workers[freeIdx] = worker
        tasks[pendingIdx] = task
        log("分派「\(task.title)」→ Worker「\(worker.name)」", kind: "router")
        statusText = "\(worker.name) 执行中"
        save()
        Task { await run(taskID: task.id, workerID: worker.id) }
    }

    /// Worker 在隔离上下文中执行任务，必要时派生 Subagent
    private func run(taskID: UUID, workerID: UUID) async {
        guard let tIdx = tasks.firstIndex(where: { $0.id == taskID }),
              let wIdx = workers.firstIndex(where: { $0.id == workerID }) else { return }
        var worker = workers[wIdx]
        let task = tasks[tIdx]

        let result: String
        if let handler = aiHandler {
            result = await handler(worker.role, "任务：\(task.title)\n\(task.detail)")
        } else {
            // 默认本地模板（离线可用）
            result = "【\(worker.role)】已处理「\(task.title)」：\n1. 已梳理上下文与约束\n2. 已制定执行步骤\n3. 结果待人工验收"
        }

        // 复杂任务派生 Subagent（演示：detail 超过 120 字视为需拆分）
        if task.detail.count > 120 {
            worker.subagents += 1
            log("Worker「\(worker.name)」派生 1 个 Subagent 并行处理子任务", kind: "worker")
        }

        worker.busy = false
        worker.taskID = nil
        worker.completedCount += 1
        workers[wIdx] = worker

        if let idx = tasks.firstIndex(where: { $0.id == taskID }) {
            tasks[idx].state = .needReview
            tasks[idx].result = result
            tasks[idx].updatedAt = Date()
        }
        log("Worker「\(worker.name)」完成「\(task.title)」，等待验收", kind: "worker")
        statusText = "任务完成，等待验收"
        save()

        // Router 继续分派下一个
        dispatch()
    }

    // MARK: 人工验收

    func approve(_ taskID: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[idx].state = .done
        tasks[idx].updatedAt = Date()
        log("人工验收通过：「\(tasks[idx].title)」", kind: "router")
        save()
    }

    func archive(_ taskID: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[idx].state = .archived
        tasks[idx].updatedAt = Date()
        save()
    }

    // MARK: Watchdog：异常恢复

    /// 重启失败任务（持久：异常自动恢复）
    func watchdogRecover() {
        guard watchdogEnabled else { return }
        let failed = tasks.filter { $0.state == .failed }
        guard !failed.isEmpty else {
            log("Watchdog 巡检：无异常任务", kind: "watchdog")
            return
        }
        for f in failed {
            guard let idx = tasks.firstIndex(where: { $0.id == f.id }) else { continue }
            tasks[idx].state = .pending
            tasks[idx].retryCount += 1
            tasks[idx].updatedAt = Date()
            log("Watchdog 重启失败任务「\(f.title)」（第 \(tasks[idx].retryCount) 次）", kind: "watchdog")
        }
        dispatch()
        save()
    }

    /// 模拟任务失败（用于演示 Watchdog）
    func simulateFailure(_ taskID: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        tasks[idx].state = .failed
        if let wIdx = workers.firstIndex(where: { $0.id == tasks[idx].workerID }) {
            workers[wIdx].busy = false
            workers[wIdx].taskID = nil
        }
        log("检测到 Worker 异常，任务「\(tasks[idx].title)」标记失败", kind: "watchdog")
        save()
    }

    func clearLogs() {
        logs.removeAll()
        save()
    }

    // MARK: 关键词过滤（两级过滤简化版）

    private static func isActionable(_ text: String) -> Bool {
        let keywords = ["bug", "缺陷", "报错", "失败", "修复", "review", "审查", "崩溃", "error", "crash", "优化"]
        let lower = text.lowercased()
        return keywords.contains { lower.contains($0) }
    }

    // MARK: 日志

    private func log(_ text: String, kind: String) {
        logs.insert(SALogEntry(text: text, kind: kind), at: 0)
        if logs.count > 120 { logs = Array(logs.prefix(120)) }
    }

    // MARK: 持久化（跨会话连续 / 持久）

    private func load() {
        let d = UserDefaults.standard
        if let x = d.data(forKey: tasksKey), let v = try? JSONDecoder().decode([SATask].self, from: x) { tasks = v }
        if let x = d.data(forKey: workersKey), let v = try? JSONDecoder().decode([SAWorker].self, from: x) { workers = v }
        if let x = d.data(forKey: logsKey), let v = try? JSONDecoder().decode([SALogEntry].self, from: x) { logs = v }
        if let x = d.data(forKey: triggersKey), let v = try? JSONDecoder().decode([SATrigger].self, from: x) { triggers = v }
    }

    private func save() {
        let d = UserDefaults.standard
        if let x = try? JSONEncoder().encode(tasks) { d.set(x, forKey: tasksKey) }
        if let x = try? JSONEncoder().encode(workers) { d.set(x, forKey: workersKey) }
        if let x = try? JSONEncoder().encode(logs) { d.set(x, forKey: logsKey) }
        if let x = try? JSONEncoder().encode(triggers) { d.set(x, forKey: triggersKey) }
    }
}
