//
//  AgentPlanner.swift
//  DSHMobile · Agent 计划模式（目标拆解 → 状态机执行 → 自我反思重试）
//
//  自包含：仅依赖 Foundation / SwiftUI。Swift 5.9 / iOS 17+，无第三方 SPM，无 iOS 26 专属 API。
//  不引用任何工程内类型（ChatViewModel / APIService / AppSettings），全部通过注入闭包接入：
//      planMaker : (String) async -> String   目标   -> 计划文本（JSON 或 "- " / "1. " 列表）
//      stepRunner: (String) async -> String   单步提示词 -> 该步结果文本
//  接入示例：
//      let planner = AgentPlanner(
//          planMaker: { goal in await vm.ask("把目标拆成 JSON 步骤：\(goal)") },
//          stepRunner: { prompt in await vm.ask(prompt) }
//      )
//
//  并发策略：所有可变状态集中在 @MainActor 的 Store / Planner 上；
//  跨边界只传 String / Bool / Int 等 Sendable 值，避免 actor 隔离编译错误。
//

import Foundation
import SwiftUI

// MARK: - 步骤状态

enum StepStatus: String, Codable, CaseIterable, Identifiable {
    case pending
    case running
    case done
    case failed

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pending: return "待执行"
        case .running: return "执行中"
        case .done: return "已完成"
        case .failed: return "失败"
        }
    }

    /// SF Symbol 状态图标
    var symbol: String {
        switch self {
        case .pending: return "circle"
        case .running: return "ellipsis.circle.fill"
        case .done: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    var isFinished: Bool { self == .done || self == .failed }
}

// MARK: - 单个步骤（Codable，逐字段容错解码）

struct PlanStep: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String          // 步骤描述
    var detail: String         // 执行要求 / 提示词
    var status: StepStatus
    var result: String         // 执行结果
    var error: String          // 最近一次失败原因
    var attempts: Int          // 已尝试次数
    var startedAt: Date?
    var finishedAt: Date?

    init(
        id: UUID = UUID(),
        title: String = "",
        detail: String = "",
        status: StepStatus = .pending,
        result: String = "",
        error: String = "",
        attempts: Int = 0,
        startedAt: Date? = nil,
        finishedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.status = status
        self.result = result
        self.error = error
        self.attempts = attempts
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, detail, status, result, error, attempts, startedAt, finishedAt
    }

    /// 老存档缺字段 / 字段类型变更时逐字段回退，不让整份计划解码失败。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        detail = (try? c.decode(String.self, forKey: .detail)) ?? ""
        status = (try? c.decode(StepStatus.self, forKey: .status)) ?? .pending
        result = (try? c.decode(String.self, forKey: .result)) ?? ""
        error = (try? c.decode(String.self, forKey: .error)) ?? ""
        attempts = (try? c.decode(Int.self, forKey: .attempts)) ?? 0
        startedAt = try? c.decode(Date.self, forKey: .startedAt)
        finishedAt = try? c.decode(Date.self, forKey: .finishedAt)
    }
}

// MARK: - 计划状态

enum PlanStatus: String, Codable, CaseIterable, Identifiable {
    case draft
    case active
    case completed
    case failed
    case cancelled

    var id: String { rawValue }

    var label: String {
        switch self {
        case .draft: return "待确认"
        case .active: return "执行中"
        case .completed: return "已完成"
        case .failed: return "部分失败"
        case .cancelled: return "已停止"
        }
    }
}

// MARK: - 计划（Codable，可持久化）

struct AgentPlan: Identifiable, Codable, Hashable {
    var id: UUID
    var goal: String
    var summary: String
    var steps: [PlanStep]
    var status: PlanStatus
    var createdAt: Date
    var updatedAt: Date
    var currentStepID: UUID?

    init(
        id: UUID = UUID(),
        goal: String = "",
        summary: String = "",
        steps: [PlanStep] = [],
        status: PlanStatus = .draft,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        currentStepID: UUID? = nil
    ) {
        self.id = id
        self.goal = goal
        self.summary = summary
        self.steps = steps
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.currentStepID = currentStepID
    }

    enum CodingKeys: String, CodingKey {
        case id, goal, summary, steps, status, createdAt, updatedAt, currentStepID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        goal = (try? c.decode(String.self, forKey: .goal)) ?? ""
        summary = (try? c.decode(String.self, forKey: .summary)) ?? ""
        steps = (try? c.decode([PlanStep].self, forKey: .steps)) ?? []
        status = (try? c.decode(PlanStatus.self, forKey: .status)) ?? .draft
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? Date()
        currentStepID = try? c.decode(UUID.self, forKey: .currentStepID)
    }

    /// 完成步数（失败不计入）
    var completedCount: Int { steps.filter { $0.status == .done }.count }

    /// 0.0 ~ 1.0，供进度环使用
    var progress: Double {
        guard !steps.isEmpty else { return 0 }
        return Double(completedCount) / Double(steps.count)
    }
}

// MARK: - 计划文本解析器（对模型输出高度容错）

enum AgentPlanParser {

    /// 从任意模型文本中提取计划；失败返回 nil。
    static func parse(_ text: String, goal: String, maxSteps: Int = 8) -> AgentPlan? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var steps: [PlanStep] = []
        var summary = ""

        if let dict = jsonObject(in: clean) {
            summary = stringValue(dict["summary"])
                ?? stringValue(dict["overview"])
                ?? stringValue(dict["reasoning"])
                ?? ""
            let array = (dict["steps"] as? [Any])
                ?? (dict["tasks"] as? [Any])
                ?? (dict["plan"] as? [Any])
                ?? []
            steps = array.compactMap { step(from: $0) }
        }

        if steps.isEmpty { steps = bulletSteps(from: clean) }

        steps = Array(steps.prefix(max(1, maxSteps)))
        guard !steps.isEmpty else { return nil }
        if summary.isEmpty { summary = String(goal.prefix(80)) }
        return AgentPlan(goal: goal, summary: summary, steps: steps)
    }

    private static func step(from any: Any) -> PlanStep? {
        // 纯字符串数组，如 {"steps":["搜索资料","整理结论"]}
        if let s = stringValue(any) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : PlanStep(title: t)
        }
        guard let d = any as? [String: Any] else { return nil }
        let title = (stringValue(d["title"])
            ?? stringValue(d["name"])
            ?? stringValue(d["step"])
            ?? stringValue(d["desc"])
            ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let detail = stringValue(d["detail"])
            ?? stringValue(d["description"])
            ?? stringValue(d["action"])
            ?? stringValue(d["prompt"])
            ?? ""
        return PlanStep(title: title, detail: detail)
    }

    private static func stringValue(_ any: Any?) -> String? {
        guard let any = any else { return nil }
        if let s = any as? String { return s }
        if let n = any as? NSNumber { return n.stringValue }
        return nil
    }

    /// 截取文本中第一段完整 JSON 对象（跳过 ```json 围栏与前后解释文字）。
    private static func jsonObject(in text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var end: String.Index? = nil
        for i in text[start...].indices {
            let ch = text[i]
            if inString {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inString = false }
                continue
            }
            if ch == "\"" { inString = true }
            else if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 { end = i; break }
            }
        }
        guard let end = end else { return nil }
        let candidate = String(text[start...end])
        guard let data = candidate.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let dict = obj as? [String: Any] else { return nil }
        return dict
    }

    /// JSON 解析失败时的纯文本兜底：支持 "- " / "* " / "• " / "1. " 列表。
    private static func bulletSteps(from text: String) -> [PlanStep] {
        var out: [PlanStep] = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            var body: String? = nil
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                body = String(line.dropFirst(2))
            } else if let range = line.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) {
                body = String(line[range.upperBound...])
            }
            guard var title = body else { continue }
            var detail = ""
            for sep in [Character("："), Character(":")] {
                if let i = title.firstIndex(of: sep) {
                    detail = String(title[title.index(after: i)...])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    title = String(title[..<i]).trimmingCharacters(in: .whitespacesAndNewlines)
                    break
                }
            }
            guard !title.isEmpty else { continue }
            out.append(PlanStep(title: title, detail: detail))
        }
        return out
    }
}

// MARK: - 计划持久化 Store（UserDefaults）

@MainActor
final class AgentPlanStore: ObservableObject {
    static let shared = AgentPlanStore()

    @Published var plans: [AgentPlan] = []
    @Published var activePlanID: UUID? = nil

    private let storageKey = "dsh_agent_plans_v2"

    init() { load() }

    var activePlan: AgentPlan? {
        if let id = activePlanID { return plans.first { $0.id == id } }
        return plans.first
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return }
        if let arr = try? JSONDecoder().decode([AgentPlan].self, from: data) {
            plans = arr
        } else if let one = try? JSONDecoder().decode(AgentPlan.self, from: data) {
            // 兼容旧版只存单个计划对象的存档
            plans = [one]
        }
        activePlanID = plans.first(where: { $0.status == .active })?.id ?? plans.first?.id
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(plans) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    func upsert(_ plan: AgentPlan) {
        var p = plan
        p.updatedAt = Date()
        if let i = plans.firstIndex(where: { $0.id == p.id }) {
            plans[i] = p
        } else {
            plans.insert(p, at: 0)
        }
        activePlanID = p.id
        save()
    }

    func activate(_ id: UUID) {
        guard let i = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[i].status = .active
        plans[i].updatedAt = Date()
        activePlanID = id
        save()
    }

    func setCurrent(_ stepID: UUID?, in planID: UUID) {
        guard let i = plans.firstIndex(where: { $0.id == planID }) else { return }
        plans[i].currentStepID = stepID
        plans[i].updatedAt = Date()
        save()
    }

    func updateStep(_ stepID: UUID, in planID: UUID, _ block: (inout PlanStep) -> Void) {
        guard let pi = plans.firstIndex(where: { $0.id == planID }),
              let si = plans[pi].steps.firstIndex(where: { $0.id == stepID }) else { return }
        block(&plans[pi].steps[si])
        plans[pi].updatedAt = Date()
        if plans[pi].currentStepID == stepID && plans[pi].steps[si].status.isFinished {
            plans[pi].currentStepID = nil
        }
        save()
    }

    /// 把失败步骤复位，便于「重试本步」
    func resetStep(_ stepID: UUID, in planID: UUID) {
        updateStep(stepID, in: planID) { s in
            s.status = .pending
            s.result = ""
            s.error = ""
            s.attempts = 0
            s.startedAt = nil
            s.finishedAt = nil
        }
    }

    func finish(_ id: UUID, status: PlanStatus) {
        guard let i = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[i].status = status
        plans[i].currentStepID = nil
        plans[i].updatedAt = Date()
        save()
    }

    func delete(_ id: UUID) {
        plans.removeAll { $0.id == id }
        if activePlanID == id { activePlanID = plans.first?.id }
        save()
    }
}

// MARK: - AgentPlanner 服务（状态机 + 自我反思重试）

@MainActor
final class AgentPlanner: ObservableObject {
    static let shared = AgentPlanner()

    /// 目标 -> 计划文本。接入真实 LLM 时注入；默认空实现便于先验证 UI。
    private var planMaker: (String) async -> String
    /// 单步提示词 -> 结果文本。这是核心「单步执行器」注入点。
    private var stepRunner: (String) async -> String

    @Published var isRunning = false
    @Published var statusText = ""
    @Published var currentStepID: UUID? = nil

    private var cancelled = false

    init(
        planMaker: @escaping (String) async -> String = { _ in "" },
        stepRunner: @escaping (String) async -> String = { _ in "" }
    ) {
        self.planMaker = planMaker
        self.stepRunner = stepRunner
    }

    /// 运行时替换闭包（例如 SwiftUI 里拿到 EnvironmentObject 后再绑定 vm）
    func configure(
        planMaker: ((String) async -> String)? = nil,
        stepRunner: ((String) async -> String)? = nil
    ) {
        if let planMaker = planMaker { self.planMaker = planMaker }
        if let stepRunner = stepRunner { self.stepRunner = stepRunner }
    }

    // MARK: 1. 生成计划草稿（不执行）

    @discardableResult
    func generatePlan(goal: String, maxSteps: Int = 8) async -> AgentPlan? {
        statusText = "正在拆解任务…"
        let text = await planMaker(goal)
        guard let plan = AgentPlanParser.parse(text, goal: goal, maxSteps: maxSteps) else {
            statusText = "计划生成失败：模型未返回可识别的步骤"
            return nil
        }
        AgentPlanStore.shared.upsert(plan)
        statusText = "已生成 \(plan.steps.count) 步计划，待确认"
        return plan
    }

    /// 没有 LLM 时手动建计划，方便预览与联调。
    @discardableResult
    func createManualPlan(goal: String, stepTitles: [String]) -> AgentPlan {
        let plan = AgentPlan(
            goal: goal,
            summary: "手动创建的步骤清单",
            steps: stepTitles.map { PlanStep(title: $0) }
        )
        AgentPlanStore.shared.upsert(plan)
        return plan
    }

    /// 一步到位：生成 + 执行
    @discardableResult
    func start(goal: String, maxSteps: Int = 8, maxRetries: Int = 2) async -> AgentPlan? {
        guard let plan = await generatePlan(goal: goal, maxSteps: maxSteps) else { return nil }
        await run(planID: plan.id, maxRetries: maxRetries)
        return plan
    }

    // MARK: 2. 执行整份计划

    @discardableResult
    func run(planID: UUID, maxRetries: Int = 2) async -> PlanStatus {
        guard !isRunning else { return .active }
        guard let plan = AgentPlanStore.shared.plans.first(where: { $0.id == planID }),
              !plan.steps.isEmpty else { return .draft }

        // ID 快照：执行期间只会追加步骤（审查补步），不会重排，故 ID 稳定。
        let stepIDs = plan.steps.map { $0.id }

        isRunning = true
        cancelled = false
        defer {
            isRunning = false
            currentStepID = nil
            statusText = ""
        }

        AgentPlanStore.shared.activate(planID)
        let retries = max(0, maxRetries)

        for stepID in stepIDs {
            if cancelled { break }
            guard let current = AgentPlanStore.shared.plans.first(where: { $0.id == planID }),
                  let step = current.steps.first(where: { $0.id == stepID }) else { continue }
            if step.status == .done { continue }   // 已完成步骤跳过，支持断点续跑
            _ = await executeStep(planID: planID, stepID: stepID, maxRetries: retries)
        }

        let allDone = AgentPlanStore.shared.plans
            .first(where: { $0.id == planID })?
            .steps.allSatisfy { $0.status == .done } ?? false
        let final: PlanStatus = cancelled ? .cancelled : (allDone ? .completed : .failed)
        AgentPlanStore.shared.finish(planID, status: final)
        return final
    }

    // MARK: 3. 重试单个失败步骤

    @discardableResult
    func retryStep(stepID: UUID, in planID: UUID, maxRetries: Int = 2) async -> Bool {
        guard !isRunning else { return false }
        AgentPlanStore.shared.resetStep(stepID, in: planID)
        AgentPlanStore.shared.activate(planID)

        isRunning = true
        cancelled = false
        defer {
            isRunning = false
            currentStepID = nil
            statusText = ""
        }

        let ok = await executeStep(planID: planID, stepID: stepID, maxRetries: max(0, maxRetries))
        let allDone = AgentPlanStore.shared.plans
            .first(where: { $0.id == planID })?
            .steps.allSatisfy { $0.status == .done } ?? false
        AgentPlanStore.shared.finish(planID, status: allDone ? .completed : .failed)
        return ok
    }

    // MARK: 4. 停止

    func cancel() {
        cancelled = true
        statusText = "正在停止…"
    }

    func cancelPlan(_ planID: UUID) {
        cancel()
        AgentPlanStore.shared.finish(planID, status: .cancelled)
    }

    // MARK: - 内部：执行单步（含最多 maxRetries 次自我反思重试）

    @discardableResult
    private func executeStep(planID: UUID, stepID: UUID, maxRetries: Int) async -> Bool {
        guard let plan = AgentPlanStore.shared.plans.first(where: { $0.id == planID }),
              let step = plan.steps.first(where: { $0.id == stepID }),
              let index = plan.steps.firstIndex(where: { $0.id == stepID }) else { return false }

        AgentPlanStore.shared.updateStep(stepID, in: planID) { s in
            s.status = .running
            s.startedAt = Date()
            s.finishedAt = nil
            s.error = ""
        }
        AgentPlanStore.shared.setCurrent(stepID, in: planID)
        currentStepID = stepID

        let total = plan.steps.count
        let retries = max(0, maxRetries)
        var lastError = ""
        var success = false

        for attempt in 0...retries {
            if cancelled { break }
            let note = attempt == 0
                ? ""
                : "\n\n【自我反思重试 · 第 \(attempt) 次】上次未达标：\(lastError)\n请换一种策略完成本步，并在结果里说明最终做法。"
            let prompt = Self.stepPrompt(
                plan: plan, step: step, index: index, total: total, retryNote: note
            )
            statusText = "执行 \(index + 1)/\(total)：\(step.title)"
                + (attempt > 0 ? "（重试 \(attempt)/\(retries)）" : "")

            // 唯一的外部依赖点：注入的单步执行器
            let output = await stepRunner(prompt)
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)

            if !Self.looksFailed(trimmed) {
                AgentPlanStore.shared.updateStep(stepID, in: planID) { s in
                    s.status = .done
                    s.attempts = attempt + 1
                    s.result = output
                    s.error = ""
                    s.finishedAt = Date()
                }
                success = true
                break
            }

            lastError = trimmed.isEmpty ? "未获得结果" : String(trimmed.prefix(300))
            AgentPlanStore.shared.updateStep(stepID, in: planID) { s in
                s.attempts = attempt + 1
                s.result = output
                s.error = lastError
                s.finishedAt = Date()
            }
        }

        if !success {
            AgentPlanStore.shared.updateStep(stepID, in: planID) { s in
                s.status = .failed
                if cancelled {
                    s.error = "用户已取消"
                } else if s.error.isEmpty {
                    s.error = "执行失败"
                }
                s.finishedAt = Date()
            }
        }
        AgentPlanStore.shared.setCurrent(nil, in: planID)
        currentStepID = nil
        return success
    }

    /// 组装单步提示词：带总目标、前置步骤结果与重试反思段落。
    static func stepPrompt(
        plan: AgentPlan,
        step: PlanStep,
        index: Int,
        total: Int,
        retryNote: String
    ) -> String {
        let prior = plan.steps.prefix(index).filter { $0.status == .done }
        let priorText = prior.isEmpty
            ? "无"
            : prior.map { "• \($0.title)：\(String($0.result.prefix(300)))" }
                   .joined(separator: "\n")
        return """
        【任务执行 · 第 \(index + 1)/\(total) 步】
        总目标：\(plan.goal)
        本步任务：\(step.title)
        执行要求：\(step.detail.isEmpty ? "按总目标完成本步。" : step.detail)
        前置步骤结果：
        \(priorText)
        规则：只完成本步；如实报告结果；失败时说明原因。
        \(retryNote)
        """
    }

    /// 失败识别启发式：可按接入的工具返回格式改这里。
    static func looksFailed(_ text: String) -> Bool {
        if text.isEmpty { return true }
        let l = text.lowercased()
        if l.contains("⚠️") || l.contains("请求失败") || l.contains("网络错误")
            || l.contains("__cancelled__") { return true }
        if l.contains("\"ok\": false") || l.contains("\"ok\":false")
            || l.contains("\"ok\" : false") { return true }
        if l.contains("\"error\"")
            && !l.contains("\"error\": null") && !l.contains("\"error\":null")
            && !l.contains("\"error\" : null") { return true }
        return false
    }
}
