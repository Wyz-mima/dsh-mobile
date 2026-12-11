import Foundation
import SwiftUI

// MARK: - 生活维度（带模块前缀）；allCases 顺序即评分数组下标顺序
enum LifeBalanceWheelDimension: String, Codable, CaseIterable, Identifiable {
    case health = "健康", career = "事业", finance = "财务", emotion = "情感"
    case growth = "成长", social = "社交", leisure = "休闲", family = "家庭"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .health: return "heart.fill"
        case .career: return "briefcase.fill"
        case .finance: return "banknote.fill"
        case .emotion: return "face.smiling.fill"
        case .growth: return "book.fill"
        case .social: return "person.3.fill"
        case .leisure: return "gamecontroller.fill"
        case .family: return "house.fill"
        }
    }
    static let count = 8
}

// MARK: - 评分预设
enum LifeBalanceWheelPreset: String, CaseIterable, Identifiable {
    case balanced = "均衡发展", careerSprint = "事业冲刺", restReset = "休整恢复"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .balanced: return "scale.3d"
        case .careerSprint: return "bolt.fill"
        case .restReset: return "leaf.fill"
        }
    }
    // 顺序：健康/事业/财务/情感/成长/社交/休闲/家庭
    var current: [Int] {
        switch self {
        case .balanced: return [7, 7, 6, 7, 6, 6, 5, 7]
        case .careerSprint: return [5, 9, 6, 4, 7, 4, 3, 4]
        case .restReset: return [6, 4, 5, 6, 4, 5, 8, 7]
        }
    }
    var target: [Int] {
        switch self {
        case .balanced: return [8, 8, 8, 8, 8, 7, 7, 8]
        case .careerSprint: return [7, 10, 8, 6, 8, 5, 4, 5]
        case .restReset: return [8, 6, 7, 8, 6, 7, 9, 8]
        }
    }
}

// MARK: - 失衡诊断与快照
enum LifeBalanceWheelSeverity: String { case good, warn, danger }

struct LifeBalanceWheelInsight: Identifiable {
    var id: String { title }
    var title: String
    var detail: String
    var severity: LifeBalanceWheelSeverity
}

struct LifeBalanceWheelSnapshot: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var current: [Int]
    var target: [Int]
    var createdAt: Date
    init(id: UUID = UUID(), name: String, current: [Int], target: [Int], createdAt: Date = Date()) {
        self.id = id; self.name = name; self.current = current
        self.target = target; self.createdAt = createdAt
    }
}

// MARK: - 匿名 AI 模型与错误（自定义 Error 枚举，不使用字符串错误别名）
struct LifeBalanceWheelChatResponse: Decodable { let choices: [LifeBalanceWheelChoice] }
struct LifeBalanceWheelChoice: Decodable { let message: LifeBalanceWheelMessage }
struct LifeBalanceWheelMessage: Decodable { let content: String }
enum LifeBalanceWheelError: Error { case invalidEndpoint, badResponse, emptyContent }

// MARK: - Core：评分、指标、诊断、持久化、AI 建议
final class LifeBalanceWheelCore: ObservableObject {
    @Published private(set) var current: [Int]
    @Published private(set) var target: [Int]
    @Published private(set) var snapshots: [LifeBalanceWheelSnapshot]
    @Published var activePreset: LifeBalanceWheelPreset?
    @Published var advice: String
    @Published var isRequestingAdvice: Bool
    @Published var adviceError: String?

    private let defaults: UserDefaults
    private static let currentKey = "LifeBalanceWheel.current.v1"
    private static let targetKey = "LifeBalanceWheel.target.v1"
    private static let snapshotsKey = "LifeBalanceWheel.snapshots.v1"
    private static let presetKey = "LifeBalanceWheel.preset.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 先取局部快照再赋给 @Published，避免 init 中 self 捕获顺序问题。
        let c = Self.normalize(defaults.array(forKey: Self.currentKey) as? [Int])
        let t = Self.normalize(defaults.array(forKey: Self.targetKey) as? [Int])
        let s = Self.decodeSnapshots(from: defaults)
        self.current = c; self.target = t; self.snapshots = s
        self.activePreset = LifeBalanceWheelPreset(rawValue: defaults.string(forKey: Self.presetKey) ?? "")
        self.advice = ""; self.isRequestingAdvice = false; self.adviceError = nil
    }

    // MARK: 评分操作
    func updateCurrent(at index: Int, value: Int) {
        guard current.indices.contains(index) else { return }
        current = Self.writeScore(current, at: index, value: value)
        activePreset = nil; persistScores()
    }

    func updateTarget(at index: Int, value: Int) {
        guard target.indices.contains(index) else { return }
        target = Self.writeScore(target, at: index, value: value)
        activePreset = nil; persistScores()
    }

    func applyPreset(_ preset: LifeBalanceWheelPreset) {
        current = preset.current; target = preset.target
        activePreset = preset; persistScores()
    }

    func bumpCurrent(at index: Int) {
        guard current.indices.contains(index) else { return }
        let wrapped = current[index] >= 10 ? 1 : current[index] + 1
        updateCurrent(at: index, value: wrapped)
    }

    // MARK: 快照管理
    func saveSnapshot(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let snapshot = LifeBalanceWheelSnapshot(
            id: UUID(), name: trimmed.isEmpty ? "未命名轮盘" : trimmed,
            current: current, target: target, createdAt: Date()
        )
        var next = snapshots; next.insert(snapshot, at: 0)
        snapshots = Array(next.prefix(10)); persistSnapshots()
    }

    func restore(snapshot: LifeBalanceWheelSnapshot) {
        current = Self.normalize(snapshot.current)
        target = Self.normalize(snapshot.target)
        activePreset = nil; persistScores()
    }

    func removeSnapshot(id: UUID) {
        snapshots.removeAll { $0.id == id }
        persistSnapshots()
    }

    // MARK: 指标（均衡度基于 8 项当前分的标准差）
    var balanceScore: Int {
        let values = current.map { Double($0) }
        guard values.count == LifeBalanceWheelDimension.count else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        return Int((max(0, 1 - sqrt(variance) / 4.5) * 100).rounded())
    }

    var fulfillmentScore: Int {
        let now = current.reduce(0, +), goal = target.reduce(0, +)
        guard goal > 0 else { return 0 }
        return min(100, Int((Double(now) / Double(goal) * 100).rounded()))
    }

    var averageGap: Double {
        guard current.count == target.count, !current.isEmpty else { return 0 }
        var total = 0
        for index in current.indices { total += target[index] - current[index] }
        return Double(total) / Double(current.count)
    }

    var weakestIndex: Int {
        return current.indices.min(by: { current[$0] < current[$1] }) ?? 0
    }

    var largestGapIndex: Int {
        let gaps = current.indices.map { target[$0] - current[$0] }
        return gaps.indices.max(by: { gaps[$0] < gaps[$1] }) ?? 0
    }

    var insights: [LifeBalanceWheelInsight] {
        let weak = LifeBalanceWheelDimension.allCases[weakestIndex]
        let gap = LifeBalanceWheelDimension.allCases[largestGapIndex]
        let gapValue = target[largestGapIndex] - current[largestGapIndex]
        let overview: LifeBalanceWheelInsight
        if balanceScore >= 80 {
            overview = LifeBalanceWheelInsight(title: "整体均衡", detail: String(format: "均衡度 %d 分，八项分布平稳，保持当前节奏即可。", balanceScore), severity: .good)
        } else if balanceScore >= 60 {
            overview = LifeBalanceWheelInsight(title: "轻度失衡", detail: String(format: "均衡度 %d 分，各维度略有倾斜，建议关注短板。", balanceScore), severity: .warn)
        } else {
            overview = LifeBalanceWheelInsight(title: "明显失衡", detail: String(format: "均衡度仅 %d 分，精力过度集中，建议重新分配时间。", balanceScore), severity: .danger)
        }
        let weakItem = LifeBalanceWheelInsight(title: "短板维度：\(weak.rawValue)", detail: String(format: "当前 %d 分，为八项最低，优先补强收益最大。", current[weakestIndex]), severity: .warn)
        let gapItem: LifeBalanceWheelInsight
        if gapValue > 0 {
            gapItem = LifeBalanceWheelInsight(title: "落差最大：\(gap.rawValue)", detail: String(format: "目标 %d 分，当前 %d 分，相差 %d 分，列为本周重点。", target[largestGapIndex], current[largestGapIndex], gapValue), severity: .danger)
        } else {
            gapItem = LifeBalanceWheelInsight(title: "目标已达成", detail: "所有维度均已达标，可适度上调目标。", severity: .good)
        }
        return [overview, weakItem, gapItem]
    }

    // MARK: AI 建议（匿名 API + 本地降级）
    func requestAdvice() async {
        guard !isRequestingAdvice else { return }
        isRequestingAdvice = true
        defer { isRequestingAdvice = false }
        do {
            advice = try await fetchAdvice(prompt: buildPrompt())
            adviceError = nil
        } catch {
            advice = localFallbackAdvice()
            adviceError = "AI 服务暂不可用，已显示本地建议"
        }
    }

    private func buildPrompt() -> String {
        let parts = LifeBalanceWheelDimension.allCases.enumerated().map { index, dimension in
            String(format: "%@ 当前%d/目标%d", dimension.rawValue, current[index], target[index])
        }
        return String(format: "我的生活平衡轮盘评分：%@。均衡度 %d 分，达成度 %d 分。请用中文给出简洁、具体、可执行的一周改进建议，指出最该投入精力的1-2个维度，不超过120字。",
                      parts.joined(separator: "，"), balanceScore, fulfillmentScore)
    }

    private func fetchAdvice(prompt: String) async throws -> String {
        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            throw LifeBalanceWheelError.invalidEndpoint
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 12
        let payload: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": "你是生活平衡教练，用中文给出简洁、具体、可执行的一周改进建议，不超过120字。"],
                ["role": "user", "content": prompt]
            ],
            "temperature": 0.7
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw LifeBalanceWheelError.badResponse
        }
        let decoded = try JSONDecoder().decode(LifeBalanceWheelChatResponse.self, from: data)
        let content = decoded.choices.first?.message.content
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !content.isEmpty else { throw LifeBalanceWheelError.emptyContent }
        return content
    }

    private func localFallbackAdvice() -> String {
        let weak = LifeBalanceWheelDimension.allCases[weakestIndex]
        let gap = LifeBalanceWheelDimension.allCases[largestGapIndex]
        return String(format: "本地建议：本周优先补强「%@」（当前%d分）与「%@」（落差%d分）。%@ 每天花10分钟复盘一个维度，周末重新打分。",
                      weak.rawValue, current[weakestIndex], gap.rawValue,
                      max(0, target[largestGapIndex] - current[largestGapIndex]), Self.localTip(for: weak))
    }

    private static func localTip(for dimension: LifeBalanceWheelDimension) -> String {
        switch dimension {
        case .health: return "安排三次30分钟有氧并保证7小时睡眠。"
        case .career: return "把最重要工作拆成三步，先完成第一步。"
        case .finance: return "记录一周支出并设定小额储蓄目标。"
        case .emotion: return "每天写下一件平静小事，睡前做五分钟呼吸。"
        case .growth: return "每天阅读20分钟或完成一节线上课程。"
        case .social: return "主动约一位久未联系的朋友通话。"
        case .leisure: return "安排一段完全不处理工作的休闲时间。"
        case .family: return "本周与家人共进两次晚餐并专注陪伴。"
        }
    }

    // MARK: 持久化
    private func persistScores() {
        defaults.set(current, forKey: Self.currentKey)
        defaults.set(target, forKey: Self.targetKey)
        defaults.set(activePreset?.rawValue ?? "", forKey: Self.presetKey)
    }

    private func persistSnapshots() {
        if let data = try? JSONEncoder().encode(snapshots) {
            defaults.set(data, forKey: Self.snapshotsKey)
        }
    }

    private static func decodeSnapshots(from defaults: UserDefaults) -> [LifeBalanceWheelSnapshot] {
        guard let data = defaults.data(forKey: snapshotsKey),
              let items = try? JSONDecoder().decode([LifeBalanceWheelSnapshot].self, from: data) else {
            return []
        }
        return items
    }

    // 长度归一到 8，每项钳制到 1...10，避免旧数据越界。
    private static func normalize(_ raw: [Int]?) -> [Int] {
        var base = Array(repeating: 5, count: LifeBalanceWheelDimension.count)
        guard let raw = raw else { return base }
        for index in 0..<LifeBalanceWheelDimension.count where index < raw.count {
            base[index] = min(max(raw[index], 1), 10)
        }
        return base
    }

    private static func writeScore(_ source: [Int], at index: Int, value: Int) -> [Int] {
        var next = source
        next[index] = min(max(value, 1), 10)
        return next
    }
}
