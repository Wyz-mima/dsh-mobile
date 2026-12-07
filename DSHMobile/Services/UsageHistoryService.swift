//
//  UsageHistoryService.swift
//  DSHMobile
//
//  独立用量历史采集层：BudgetService 只有「今日/本会话」聚合值，没有时间序列，
//  因此这里自建 UserDefaults 持久化，按请求追加记录，并提供按天/按模型聚合。
//  不修改 BudgetService.swift；接入时在原 budget.record(...) 旁并列调用本服务。
//  Swift 5.9 / iOS 17+。新增文件，未修改工程原文件。
//

import Foundation

/// 单次请求用量。计算属性不参与 Codable，只持久化存储属性。
struct UsageRecord: Codable, Hashable, Identifiable {
    let id: UUID
    var at: Date
    var dayKey: String
    var profileID: UUID
    var model: String
    var inputTokens: Int
    var outputTokens: Int
    var cost: Double

    var totalTokens: Int { inputTokens + outputTokens }
}

private struct UsageStore: Codable {
    var version: Int = 1
    var records: [UsageRecord] = []
}

@MainActor
final class UsageHistoryService: ObservableObject {
    static let shared = UsageHistoryService()

    @Published private(set) var records: [UsageRecord] = []

    private let defaults: UserDefaults
    private let storeKey = "dsh_usage_history_v1"
    private let maxRecords = 3000

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storeKey),
           let store = try? JSONDecoder().decode(UsageStore.self, from: data) {
            records = store.records
        }
    }

    /// 字符数入口：与 BudgetService 的「字符数/4」口径一致，避免调用方重复估算。
    func record(profileID: UUID, model: String, inputChars: Int, outputChars: Int, cost: Double) {
        record(profileID: profileID,
               model: model,
               inputTokens: Self.estimateTokens(inputChars),
               outputTokens: Self.estimateTokens(outputChars),
               cost: cost)
    }

    /// token 入口：若上游已经拿到精确 usage，用这个。
    func record(profileID: UUID, model: String, inputTokens: Int, outputTokens: Int, cost: Double) {
        let now = Date()
        let rec = UsageRecord(
            id: UUID(),
            at: now,
            dayKey: Self.dayKey(now),
            profileID: profileID,
            model: model.isEmpty ? "未标注" : model,
            inputTokens: max(0, inputTokens),
            outputTokens: max(0, outputTokens),
            cost: max(0, cost)
        )
        records.append(rec)
        if records.count > maxRecords {
            records.removeFirst(records.count - maxRecords)
        }
        save()
    }

    func reset() {
        records = []
        save()
    }

    /// 最近 days 天的逐日序列；缺失的日期补 0，保证 X 轴连续。
    func dailySeries(days: Int) -> [DailyUsagePoint] {
        let n = max(1, min(90, days))
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        var points: [DailyUsagePoint] = []
        for offset in (0..<n).reversed() {
            guard let date = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            points.append(DailyUsagePoint(dayKey: Self.dayKey(date), label: Self.shortLabel(date)))
        }

        var indexByKey: [String: Int] = [:]
        for (i, p) in points.enumerated() { indexByKey[p.dayKey] = i }

        for r in records {
            guard let i = indexByKey[r.dayKey] else { continue }
            points[i].inputTokens += r.inputTokens
            points[i].outputTokens += r.outputTokens
            points[i].cost += r.cost
            points[i].requests += 1
        }
        return points
    }

    /// 最近 days 天按模型聚合，按 token 降序。
    func modelBreakdown(days: Int) -> [ModelUsageSlice] {
        let n = max(1, min(90, days))
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let boundaryDate = cal.date(byAdding: .day, value: -(n - 1), to: today) else { return [] }
        let boundary = Self.dayKey(boundaryDate)

        var map: [String: ModelUsageSlice] = [:]
        for r in records where r.dayKey >= boundary {
            var slice = map[r.model] ?? ModelUsageSlice(model: r.model)
            slice.tokens += r.inputTokens + r.outputTokens
            slice.cost += r.cost
            map[r.model] = slice
        }
        return map.values.sorted { $0.tokens > $1.tokens }
    }

    private func save() {
        let store = UsageStore(records: records)
        guard let data = try? JSONEncoder().encode(store) else { return }
        defaults.set(data, forKey: storeKey)
    }

    // MARK: 日期工具（不用 DateFormatter，避免 Swift 6 下 non-Sendable 静态常量告警）

    static func estimateTokens(_ chars: Int) -> Int { max(0, chars + 3) / 4 }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func shortLabel(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return String(format: "%02d/%02d", c.month ?? 0, c.day ?? 0)
    }
}
