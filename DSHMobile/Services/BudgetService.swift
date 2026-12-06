//
//  BudgetService.swift
//  DSHMobile
//
//  成本预算护栏：按 API profile 统计「本会话 / 本日」请求数、估算 token（字符数/4）、
//  估算费用（用户可配每千 token 单价），请求前拦截超限，并附带 BudgetView 成本面板。
//  纯本地计算，不联网、不上传任何内容。
//
//  Swift 5.9 / iOS 17+。落地时复制到 Services/BudgetService.swift 并登记 Package.swift sources。
//

import Foundation
import SwiftUI

// MARK: - token 粗估

/// 字符数 / 4 粗估，向上取整。中文实际 token 更多，故为“保守低估”，仅作护栏参考。
private func dshEstimateTokens(_ chars: Int) -> Int {
    max(0, chars + 3) / 4
}

// MARK: - 数据模型

/// 一个时间桶（今日 / 本会话）的用量。
struct BudgetUsage: Codable, Hashable {
    var requests: Int = 0
    var inputChars: Int = 0
    var outputChars: Int = 0

    var inputTokens: Int { dshEstimateTokens(inputChars) }
    var outputTokens: Int { dshEstimateTokens(outputChars) }
    var totalTokens: Int { inputTokens + outputTokens }

    mutating func add(inputChars: Int, outputChars: Int) {
        requests += 1
        self.inputChars += max(0, inputChars)
        self.outputChars += max(0, outputChars)
    }
}

/// 每个 profile 的单价与上限。0 表示“不限制该项”。
struct BudgetRule: Codable, Hashable, Identifiable {
    var profileID: UUID
    var pricePer1KInput: Double = 0.0
    var pricePer1KOutput: Double = 0.0
    var dailyCostLimit: Double = 0.0
    var sessionCostLimit: Double = 0.0

    var id: UUID { profileID }

    func cost(inputTokens: Int, outputTokens: Int) -> Double {
        Double(max(0, inputTokens)) / 1000.0 * pricePer1KInput
            + Double(max(0, outputTokens)) / 1000.0 * pricePer1KOutput
    }

    func cost(of usage: BudgetUsage) -> Double {
        cost(inputTokens: usage.inputTokens, outputTokens: usage.outputTokens)
    }
}

/// UserDefaults 持久化结构。用数组存字典，避免非 String key 的 JSON 兼容问题。
private struct BudgetUsageEntry: Codable {
    let profileID: UUID
    var usage: BudgetUsage
}

private struct BudgetStore: Codable {
    var version: Int = 1
    var dayKey: String = ""
    var daily: [BudgetUsageEntry] = []
    var rules: [BudgetRule] = []
}

// MARK: - BudgetService

final class BudgetService: ObservableObject {
    static let shared = BudgetService()

    /// 未选中任何 apiProfile 时（主设置里的默认 API）使用的虚拟桶 ID。
    static let defaultProfileID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    /// 请求前检查结果。
    struct CheckResult {
        let allowed: Bool
        let reason: String?
        var isBlocked: Bool { !allowed }
    }

    @Published private(set) var daily: [UUID: BudgetUsage] = [:]
    @Published private(set) var session: [UUID: BudgetUsage] = [:]
    @Published private(set) var rules: [BudgetRule] = []

    private let defaults: UserDefaults
    private let storeKey = "dsh_budget_v1"
    private var currentDayKey = ""

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: 日期

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func dayKey(_ date: Date = Date()) -> String {
        Self.dayFormatter.string(from: date)
    }

    /// 跨天自动清零日统计（会话统计保留）。
    private func refreshDay() {
        let key = dayKey()
        guard currentDayKey != key else { return }
        currentDayKey = key
        daily = [:]
        save()
    }

    // MARK: 持久化

    private func load() {
        guard let data = defaults.data(forKey: storeKey),
              let store = try? JSONDecoder().decode(BudgetStore.self, from: data) else {
            currentDayKey = dayKey()
            return
        }
        rules = store.rules
        currentDayKey = store.dayKey
        if store.dayKey == dayKey() {
            var map: [UUID: BudgetUsage] = [:]
            for entry in store.daily { map[entry.profileID] = entry.usage }
            daily = map
        } else {
            daily = [:]
            currentDayKey = dayKey()
            save()
        }
    }

    private func save() {
        let store = BudgetStore(
            dayKey: currentDayKey,
            daily: daily.map { BudgetUsageEntry(profileID: $0.key, usage: $0.value) },
            rules: rules
        )
        guard let data = try? JSONEncoder().encode(store) else { return }
        defaults.set(data, forKey: storeKey)
    }

    // MARK: 估算

    /// 把 messages（及可选 tools）序列化后统计字符数，作为输入量估算。
    static func estimateChars(_ messages: [[String: Any]], tools: [[String: Any]]? = nil) -> Int {
        var chars = 0
        for message in messages {
            if let text = message["content"] as? String {
                chars += text.count
            } else if let data = try? JSONSerialization.data(withJSONObject: message),
                      let text = String(data: data, encoding: .utf8) {
                chars += text.count
            } else {
                chars += 128
            }
        }
        if let tools, let data = try? JSONSerialization.data(withJSONObject: tools),
           let text = String(data: data, encoding: .utf8) {
            chars += text.count
        }
        return chars
    }

    static func tokens(fromChars chars: Int) -> Int { dshEstimateTokens(chars) }

    static func money(_ value: Double) -> String { String(format: "%.4f", value) }

    // MARK: 规则

    func rule(for profileID: UUID) -> BudgetRule {
        rules.first { $0.profileID == profileID } ?? BudgetRule(profileID: profileID)
    }

    func updateRule(_ rule: BudgetRule) {
        if let index = rules.firstIndex(where: { $0.profileID == rule.profileID }) {
            rules[index] = rule
        } else {
            rules.append(rule)
        }
        save()
    }

    // MARK: 请求前检查 / 记录

    /// 请求前调用。把“已累计用量 + 本次预估”与上限比较，超限直接拦截。
    /// - Parameters:
    ///   - profileID: 当前生效的 profile；传 nil 表示本地模型/自定义端点，不受预算约束。
    ///   - estimatedInputTokens: 本轮输入预估 token。
    ///   - estimatedOutputTokens: 本轮输出预估 token（默认 0，调用方可按模型最大输出估）。
    @discardableResult
    func check(profileID: UUID, estimatedInputTokens: Int, estimatedOutputTokens: Int = 0) -> CheckResult {
        refreshDay()
        let rule = rule(for: profileID)
        let day = daily[profileID] ?? BudgetUsage()
        let sess = session[profileID] ?? BudgetUsage()

        let dayCost = rule.cost(
            inputTokens: day.inputTokens + estimatedInputTokens,
            outputTokens: day.outputTokens + estimatedOutputTokens
        )
        let sessionCost = rule.cost(
            inputTokens: sess.inputTokens + estimatedInputTokens,
            outputTokens: sess.outputTokens + estimatedOutputTokens
        )

        if rule.dailyCostLimit > 0, dayCost > rule.dailyCostLimit {
            return CheckResult(
                allowed: false,
                reason: "今日预算将超限（预计 \(Self.money(dayCost)) / 上限 \(Self.money(rule.dailyCostLimit))），本次请求已拦截。请在「成本预算」调高上限或切换 API。"
            )
        }
        if rule.sessionCostLimit > 0, sessionCost > rule.sessionCostLimit {
            return CheckResult(
                allowed: false,
                reason: "本会话预算将超限（预计 \(Self.money(sessionCost)) / 上限 \(Self.money(rule.sessionCostLimit))），本次请求已拦截。请在「成本预算」调高上限或切换 API。"
            )
        }
        return CheckResult(allowed: true, reason: nil)
    }

    /// 请求完成后记录实际（估算）用量，请求数 +1。
    func record(profileID: UUID, inputChars: Int, outputChars: Int) {
        refreshDay()
        var day = daily[profileID] ?? BudgetUsage()
        day.add(inputChars: inputChars, outputChars: outputChars)
        daily[profileID] = day

        var sess = session[profileID] ?? BudgetUsage()
        sess.add(inputChars: inputChars, outputChars: outputChars)
        session[profileID] = sess
        save()
    }

    // MARK: 重置

    func reset(profileID: UUID) {
        daily[profileID] = nil
        session[profileID] = nil
        save()
    }

    func resetAll() {
        daily = [:]
        session = [:]
        save()
    }
}

// MARK: - BudgetView

/// 轻量 profile 描述，避免视图直接耦合 ApiProfile。
struct BudgetProfile: Identifiable, Hashable {
    let id: UUID
    var name: String
    var model: String
}

struct BudgetView: View {
    @ObservedObject private var budget = BudgetService.shared
    let profiles: [BudgetProfile]

    init(profiles: [BudgetProfile]) {
        self.profiles = profiles
    }

    private func binding(for id: UUID, _ keyPath: WritableKeyPath<BudgetRule, Double>) -> Binding<Double> {
        Binding(
            get: { budget.rule(for: id)[keyPath: keyPath] },
            set: { newValue in
                var rule = budget.rule(for: id)
                rule[keyPath: keyPath] = newValue
                budget.updateRule(rule)
            }
        )
    }

    var body: some View {
        List {
            Section("说明") {
                Text("token 为「字符数 / 4」的本地粗估，费用只在本机计算，不联网。上限填 0 表示不限制。当前版本为统计展示，请求拦截将在后续版本接入。")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            ForEach(profiles) { profile in
                Section {
                    let usage = budget.daily[profile.id] ?? BudgetUsage()
                    let sessionUsage = budget.session[profile.id] ?? BudgetUsage()
                    let rule = budget.rule(for: profile.id)

                    LabeledContent("今日请求") { Text("\(usage.requests) 次") }
                    LabeledContent("今日 token（入 / 出）") {
                        Text("\(usage.inputTokens) / \(usage.outputTokens)")
                    }
                    LabeledContent("今日估算费用") {
                        Text(BudgetService.money(rule.cost(of: usage)))
                            .foregroundStyle(rule.dailyCostLimit > 0 && rule.cost(of: usage) >= rule.dailyCostLimit
                                             ? Color.red : Color.primary)
                    }
                    LabeledContent("本会话（请求 / 费用）") {
                        Text("\(sessionUsage.requests) 次 · \(BudgetService.money(rule.cost(of: sessionUsage)))")
                    }

                    HStack {
                        Text("输入单价 / 千 token")
                        Spacer()
                        TextField("0", value: binding(for: profile.id, \.pricePer1KInput), format: .number)
                            .frame(width: 90)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.decimalPad)
                    }
                    HStack {
                        Text("输出单价 / 千 token")
                        Spacer()
                        TextField("0", value: binding(for: profile.id, \.pricePer1KOutput), format: .number)
                            .frame(width: 90)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.decimalPad)
                    }
                    HStack {
                        Text("今日费用上限（0=不限）")
                        Spacer()
                        TextField("0", value: binding(for: profile.id, \.dailyCostLimit), format: .number)
                            .frame(width: 90)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.decimalPad)
                    }
                    HStack {
                        Text("会话费用上限（0=不限）")
                        Spacer()
                        TextField("0", value: binding(for: profile.id, \.sessionCostLimit), format: .number)
                            .frame(width: 90)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.decimalPad)
                    }

                    Button("清零该 API 统计") { budget.reset(profileID: profile.id) }
                        .font(.caption)
                } header: {
                    HStack {
                        Text(profile.name)
                        Spacer()
                        Text(profile.model).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button("清零全部统计（不删除单价与上限）") { budget.resetAll() }
            }
        }
        .navigationTitle("成本预算")
    }
}
