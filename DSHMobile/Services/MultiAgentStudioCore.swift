//
//  MultiAgentStudioCore.swift
//  DSHMobile · 多 Agent 协作编排（数据层 / 引擎）
//  仅 Foundation；Swift 5.9 / iOS 17+；无 iOS 26 API，无需双保护。
//  修改 UI 状态的方法均 @MainActor；AI 走闭包注入，默认本地模板。
//
import Foundation

// MARK: - 协作策略

enum MultiAgentStrategy: String, CaseIterable, Identifiable, Hashable {
    case serial, parallel, debate
    var id: String { rawValue }
    var label: String { Self.labels[rawValue] ?? "" }
    var hint: String { Self.hints[rawValue] ?? "" }
    var rounds: Int { self == .debate ? 3 : 2 }
    private static let labels: [String: String] = ["serial": "串行", "parallel": "并行", "debate": "辩论"]
    private static let hints: [String: String] = [
        "serial": "观点依次流转，后一位基于前一位继续。",
        "parallel": "各角色同时独立判断，最后统一汇总。",
        "debate": "陈述与质疑交替进行，每轮结束投票选出主导观点。"
    ]
}

// MARK: - 角色预设类别

enum MultiAgentRoleKind: String, CaseIterable, Identifiable, Hashable {
    case researcher, critic, synthesizer, coder
    var id: String { rawValue }
    var label: String { Self.labels[rawValue] ?? "" }
    var defaultName: String { label }
    var defaultIcon: String { Self.icons[rawValue] ?? "circle" }
    var defaultTone: MultiAgentTone { Self.tones[rawValue] ?? .blue }
    var defaultPrompt: String { Self.prompts[rawValue] ?? "" }
    private static let labels: [String: String] = ["researcher": "研究员", "critic": "批评家", "synthesizer": "综合者", "coder": "编码者"]
    private static let icons: [String: String] = ["researcher": "magnifyingglass", "critic": "exclamationmark.triangle", "synthesizer": "sparkles", "coder": "chevron.left.forwardslash.chevron.right"]
    private static let tones: [String: MultiAgentTone] = ["researcher": .blue, "critic": .rose, "synthesizer": .violet, "coder": .green]
    private static let prompts: [String: String] = [
        "researcher": "收集与目标相关的事实、约束和可验证线索。",
        "critic": "质疑隐含假设、发现风险，并提出可改进之处。",
        "synthesizer": "归并各方观点，提炼共识与可执行结论。",
        "coder": "把结论转化为接口、数据结构和实现步骤。"
    ]
}

// MARK: - 色彩标识（Color 映射在 View 文件）

enum MultiAgentTone: String, CaseIterable, Hashable {
    case blue, violet, green, orange, rose, teal
    var label: String { Self.labels[rawValue] ?? "" }
    private static let labels: [String: String] = ["blue": "蓝", "violet": "紫", "green": "绿", "orange": "橙", "rose": "玫红", "teal": "青"]
}

// MARK: - 可编辑 Agent 角色

struct MultiAgentRole: Identifiable, Hashable {
    var id: UUID
    var name: String
    var systemPrompt: String
    var tone: MultiAgentTone
    var icon: String
    var isEnabled: Bool
    var kind: MultiAgentRoleKind

    init(id: UUID = UUID(), kind: MultiAgentRoleKind = .researcher, name: String? = nil,
         systemPrompt: String? = nil, tone: MultiAgentTone? = nil, icon: String? = nil, isEnabled: Bool = true) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.defaultName
        self.systemPrompt = systemPrompt ?? kind.defaultPrompt
        self.tone = tone ?? kind.defaultTone
        self.icon = icon ?? kind.defaultIcon
        self.isEnabled = isEnabled
    }

    static func == (lhs: MultiAgentRole, rhs: MultiAgentRole) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static let defaultSet: [MultiAgentRole] = [
        MultiAgentRole(kind: .researcher), MultiAgentRole(kind: .critic),
        MultiAgentRole(kind: .synthesizer), MultiAgentRole(kind: .coder)
    ]
}

// MARK: - 发言记录

enum MultiAgentUtteranceKind: String {
    case system, division, opinion, critique, vote, synthesis
    var label: String { Self.labels[rawValue] ?? "" }
    private static let labels: [String: String] = ["system": "流程", "division": "分工", "opinion": "观点", "critique": "质疑", "vote": "投票", "synthesis": "综合"]
}

struct MultiAgentUtterance: Identifiable {
    var id: UUID
    var round: Int
    var roleName: String
    var tone: MultiAgentTone
    var icon: String
    var kind: MultiAgentUtteranceKind
    var text: String
    var timestamp: Date

    init(round: Int, roleName: String, tone: MultiAgentTone, icon: String,
         kind: MultiAgentUtteranceKind, text: String) {
        self.id = UUID()
        self.round = round
        self.roleName = roleName
        self.tone = tone
        self.icon = icon
        self.kind = kind
        self.text = text
        self.timestamp = Date()
    }
}

// MARK: - AI 调用闭包（可注入）

// 自定义结果类型：String 不遵循 Swift.Error，不能用 Result<String, String>
enum MultiAgentAIResult {
    case success(String)
    case failure(String)
}

typealias MultiAgentAIHandler = (_ role: MultiAgentRole, _ goal: String, _ round: Int, _ context: String) async -> MultiAgentAIResult

/// 默认本地模板：不联网、不依赖真 API。
func multiAgentLocalTemplate(_ role: MultiAgentRole, _ goal: String, _ round: Int, _ context: String) async -> MultiAgentAIResult {
    let target = goal.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !target.isEmpty else { return .failure("目标为空") }
    let body: String
    switch role.kind {
    case .researcher: body = "梳理「\(target)」的关键事实与约束，列出三个可验证的切入点。"
    case .critic: body = "质疑「\(target)」的隐含假设：优先级是否冲突，是否存在更低成本的替代路径。"
    case .synthesizer: body = "归并各方观点，提取共识与分歧，给出「\(target)」的可执行摘要。"
    case .coder: body = "为「\(target)」规划最小实现路径：接口、数据结构与验证步骤。"
    }
    let prefix = context.isEmpty ? "" : "承接上文「\(context)」，"
    return .success("第 \(round) 轮 · \(prefix)\(body)")
}

// MARK: - 编排引擎

final class MultiAgentStudioEngine: ObservableObject {
    @Published var roles: [MultiAgentRole] = MultiAgentRole.defaultSet
    @Published var utterances: [MultiAgentUtterance] = []
    @Published var strategy: MultiAgentStrategy = .debate
    @Published var goal: String = ""
    @Published var isRunning: Bool = false
    @Published var round: Int = 0
    @Published var finalSummary: String = ""
    @Published var errorMessage: String = ""

    private var aiHandler: MultiAgentAIHandler

    init(aiHandler: @escaping MultiAgentAIHandler = multiAgentLocalTemplate) {
        self.aiHandler = aiHandler
    }

    @MainActor
    func resetRoles() { roles = MultiAgentRole.defaultSet; errorMessage = "" }

    @MainActor
    func clearTranscript() { utterances = []; finalSummary = ""; round = 0; errorMessage = "" }

    @MainActor
    func start() async {
        let target = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, !isRunning else { return }
        let active = roles.filter { $0.isEnabled }
        guard !active.isEmpty else { errorMessage = "请至少启用一个 Agent 角色。"; return }

        isRunning = true
        utterances = []
        finalSummary = ""
        errorMessage = ""
        round = 0
        append(roleName: "系统", tone: .teal, icon: "gearshape.2.fill", kind: .system, round: 0, text: "已接收目标：\(target)")
        let assignment = active.enumerated()
            .map { "\($0.offset + 1). \($0.element.name)（\($0.element.kind.label)）" }
            .joined(separator: "  ")
        append(roleName: "分工", tone: .blue, icon: "person.3.fill", kind: .division, round: 0, text: "按\(strategy.label)策略分配：\(assignment)")

        for currentRound in 1...strategy.rounds {
            round = currentRound
            let header: String
            switch strategy {
            case .serial: header = "串行传递：观点依次流转，后一位基于前一位继续。"
            case .parallel: header = "并行收集：各角色独立给出判断，互不干扰。"
            case .debate: header = "辩论交锋：陈述与质疑交替，本轮末将进行投票。"
            }
            append(roleName: "第 \(currentRound) 轮", tone: .orange, icon: "arrow.triangle.2.circlepath", kind: .system, round: currentRound, text: header)
            try? await Task.sleep(nanoseconds: 220_000_000)
            for role in active {
                await speak(role, goal: target, round: currentRound)
                try? await Task.sleep(nanoseconds: 110_000_000)
            }
            if strategy == .debate && currentRound < strategy.rounds {
                await vote(round: currentRound, candidates: active)
            }
        }
        await synthesize(goal: target, active: active)
        isRunning = false
    }

    @MainActor
    private func speak(_ role: MultiAgentRole, goal: String, round currentRound: Int) async {
        let context = utterances.suffix(3).map { $0.text }.joined(separator: " / ")
        let result = await aiHandler(role, goal, currentRound, context)
        let text: String
        switch result {
        case .success(let generated): text = generated
        case .failure(let reason): text = "（\(reason)）本轮暂未生成内容"
        }
        let kind: MultiAgentUtteranceKind = role.kind == .critic ? .critique : .opinion
        append(roleName: role.name, tone: role.tone, icon: role.icon, kind: kind, round: currentRound, text: text)
    }

    @MainActor
    private func vote(round currentRound: Int, candidates: [MultiAgentRole]) async {
        try? await Task.sleep(nanoseconds: 160_000_000)
        guard !candidates.isEmpty else { return }
        let winner = candidates[currentRound % candidates.count]
        append(roleName: "投票", tone: .orange, icon: "hand.raised.fill", kind: .vote, round: currentRound,
               text: "第 \(currentRound) 轮投票结束：\(winner.name) 获得 \(2 + currentRound) 票，主导观点被采纳。")
    }

    @MainActor
    private func synthesize(goal: String, active: [MultiAgentRole]) async {
        try? await Task.sleep(nanoseconds: 260_000_000)
        var lines: [String] = []
        for role in active {
            let result = await aiHandler(role, goal, strategy.rounds + 1, finalSummary)
            switch result {
            case .success(let text): lines.append("• \(role.name)：\(text)")
            case .failure(let reason): lines.append("• \(role.name)：未参与（\(reason)）")
            }
        }
        finalSummary = "最终综合 · \(goal)\n" + lines.joined(separator: "\n")
        append(roleName: "综合", tone: .violet, icon: "sparkles", kind: .synthesis, round: strategy.rounds + 1,
               text: "已完成 \(active.count) 位 Agent 的观点汇总，生成最终结论。")
    }

    @MainActor
    private func append(roleName: String, tone: MultiAgentTone, icon: String,
                        kind: MultiAgentUtteranceKind, round currentRound: Int, text: String) {
        utterances.append(MultiAgentUtterance(round: currentRound, roleName: roleName,
            tone: tone, icon: icon, kind: kind, text: text))
    }
}
