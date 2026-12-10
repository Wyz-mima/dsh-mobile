import Foundation
import Combine

// MARK: - 数据模型（全部带 DecisionMatrix 前缀，避免全局命名冲突）

/// 决策准则：名称 + 权重（0...100）+ 备注。权重越大，该准则对最终排序影响越大。
struct DecisionMatrixCriterion: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var weight: Double
    var note: String

    init(id: UUID = UUID(), name: String, weight: Double, note: String = "") {
        self.id = id
        self.name = name
        self.weight = min(100, max(0, weight))
        self.note = note
    }

    var weightText: String { String(format: "%.0f", weight) }
}

/// 单个准则得分。用数组而非 [UUID: Double] 字典，保证 JSON 编解码稳定可靠。
struct DecisionMatrixScore: Codable, Identifiable, Hashable {
    let criterionID: UUID
    var value: Double

    var id: UUID { criterionID }

    init(criterionID: UUID, value: Double) {
        self.criterionID = criterionID
        self.value = min(10, max(0, value))
    }
}

/// 决策方案：名称 + 各准则得分 + 备注。
struct DecisionMatrixOption: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var scores: [DecisionMatrixScore]
    var note: String

    init(id: UUID = UUID(), name: String, scores: [DecisionMatrixScore] = [], note: String = "") {
        self.id = id
        self.name = name
        self.scores = scores
        self.note = note
    }

    /// 读取某准则得分；缺失时按 0 处理，避免可选链污染视图层。
    func scoreValue(for criterionID: UUID) -> Double {
        scores.first(where: { $0.criterionID == criterionID })?.value ?? 0
    }

    mutating func setScore(_ value: Double, for criterionID: UUID) {
        let clamped = min(10, max(0, value))
        if let index = scores.firstIndex(where: { $0.criterionID == criterionID }) {
            scores[index].value = clamped
        } else {
            scores.append(DecisionMatrixScore(criterionID: criterionID, value: clamped))
        }
    }
}

/// 排序结果条目（加权总分 = Σ 归一化权重 × 准则得分）。
struct DecisionMatrixResult: Codable, Identifiable, Hashable {
    let id: UUID
    let optionName: String
    let weightedScore: Double
    let normalizedScore: Double
    var rank: Int

    var percent: Int { Int((min(1, max(0, normalizedScore)) * 100).rounded()) }
    var scoreText: String { String(format: "%.2f", weightedScore) }
}

/// 敏感性分析条目：某准则在方案间的得分跨度 × 该准则权重份额。
/// swing 越高，说明该准则越可能左右最终排序。
struct DecisionMatrixSensitivity: Codable, Identifiable, Hashable {
    let id: UUID
    let criterionID: UUID
    let criterionName: String
    let swing: Double
    let highScore: Double
    let lowScore: Double
    let weightShare: Double

    var swingPercent: Int { Int((min(1, max(0, swing)) * 100).rounded()) }
    var weightPercent: Int { Int((min(1, max(0, weightShare)) * 100).rounded()) }
    var rangeText: String { String(format: "%.1f – %.1f", lowScore, highScore) }

    var impactLabel: String {
        if swing >= 0.25 { return "关键" }
        if swing >= 0.12 { return "中等" }
        return "较低"
    }
}

/// 保存的决策历史快照：准则、方案、得分、排序结果与结论笔记一并归档。
struct DecisionMatrixRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let date: Date
    var title: String
    var criteria: [DecisionMatrixCriterion]
    var options: [DecisionMatrixOption]
    var results: [DecisionMatrixResult]
    var conclusion: String
    var isFavorite: Bool

    var winnerName: String { results.first?.optionName ?? "—" }
}

// MARK: - 逻辑核心

/// 加权决策矩阵核心：管理准则/方案/得分，计算加权总分与排序，做敏感性提示，
/// 并通过 UserDefaults 做纯本地持久化。
final class DecisionMatrixCore: ObservableObject {
    static let shared = DecisionMatrixCore()

    // MARK: @Published 状态

    @Published var title: String = "未命名决策"
    @Published var conclusion: String = ""
    @Published var criteria: [DecisionMatrixCriterion] = []
    @Published var options: [DecisionMatrixOption] = []
    @Published var ranking: [DecisionMatrixResult] = []
    @Published var sensitivity: [DecisionMatrixSensitivity] = []
    @Published var records: [DecisionMatrixRecord] = []
    @Published var topGap: Double = 0
    @Published var statusMessage: String = "定义准则与方案，开始加权决策"

    // MARK: 本地存储

    private let defaults = UserDefaults.standard
    private enum StorageKey {
        static let criteria = "DecisionMatrix_criteria_v1"
        static let options = "DecisionMatrix_options_v1"
        static let records = "DecisionMatrix_records_v1"
        static let title = "DecisionMatrix_title_v1"
        static let conclusion = "DecisionMatrix_conclusion_v1"
    }
    private let maxRecords = 60

    private init() {
        load()
    }

    // MARK: 派生属性

    var totalWeight: Double { criteria.reduce(0) { $0 + $1.weight } }

    var weightText: String { String(format: "%.0f", totalWeight) }

    var isDataReady: Bool { !criteria.isEmpty && !options.isEmpty && totalWeight > 0 }

    /// 头名与第二名差距小于 0.5 分（满分 10），提示结果接近。
    var closeRace: Bool { ranking.count >= 2 && topGap < 0.5 }

    var winner: DecisionMatrixResult? { ranking.first }

    var favoriteRecords: [DecisionMatrixRecord] { records.filter { $0.isFavorite } }

    // MARK: 持久化

    private func load() {
        if let data = defaults.data(forKey: StorageKey.criteria),
           let decoded = try? JSONDecoder().decode([DecisionMatrixCriterion].self, from: data) {
            criteria = decoded
        }
        if let data = defaults.data(forKey: StorageKey.options),
           let decoded = try? JSONDecoder().decode([DecisionMatrixOption].self, from: data) {
            options = decoded
        }
        if let data = defaults.data(forKey: StorageKey.records),
           let decoded = try? JSONDecoder().decode([DecisionMatrixRecord].self, from: data) {
            records = decoded
        }
        if let savedTitle = defaults.string(forKey: StorageKey.title) { title = savedTitle }
        if let savedConclusion = defaults.string(forKey: StorageKey.conclusion) { conclusion = savedConclusion }

        if defaults.data(forKey: StorageKey.criteria) == nil && defaults.data(forKey: StorageKey.options) == nil {
            loadSample()
        } else {
            recompute()
        }
    }

    /// 持久化当前编辑中的矩阵（准则、方案、标题、结论）。
    private func persistCurrent() {
        guard let criterionData = try? JSONEncoder().encode(criteria),
              let optionData = try? JSONEncoder().encode(options) else { return }
        defaults.set(criterionData, forKey: StorageKey.criteria)
        defaults.set(optionData, forKey: StorageKey.options)
        defaults.set(title, forKey: StorageKey.title)
        defaults.set(conclusion, forKey: StorageKey.conclusion)
    }

    private func persistRecords() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: StorageKey.records)
    }

    // MARK: 标题与结论

    func setTitle(_ value: String) {
        title = value
        persistCurrent()
    }

    func setConclusion(_ value: String) {
        conclusion = value
        persistCurrent()
    }

    // MARK: 准则增删改

    func addCriterion(name: String, weight: Double) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "准则名称不能为空"
            return
        }
        let criterion = DecisionMatrixCriterion(name: trimmed, weight: weight)
        criteria.append(criterion)
        for index in options.indices {
            options[index].scores.append(DecisionMatrixScore(criterionID: criterion.id, value: 5))
        }
        statusMessage = "已添加准则「\(trimmed)」"
        recompute()
    }

    func renameCriterion(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "准则名称不能为空"
            return
        }
        guard let index = criteria.firstIndex(where: { $0.id == id }) else { return }
        criteria[index].name = trimmed
        statusMessage = "准则已重命名为「\(trimmed)」"
        recompute()
    }

    func setCriterionWeight(id: UUID, weight: Double) {
        guard let index = criteria.firstIndex(where: { $0.id == id }) else { return }
        criteria[index].weight = min(100, max(0, weight))
        recompute()
    }

    func removeCriterion(id: UUID) {
        guard let removed = criteria.first(where: { $0.id == id }) else { return }
        criteria.removeAll { $0.id == id }
        for index in options.indices {
            options[index].scores.removeAll { $0.criterionID == id }
        }
        statusMessage = "已删除准则「\(removed.name)」"
        recompute()
    }

    // MARK: 方案增删改

    func addOption(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "方案名称不能为空"
            return
        }
        let scores = criteria.map { DecisionMatrixScore(criterionID: $0.id, value: 5) }
        options.append(DecisionMatrixOption(name: trimmed, scores: scores))
        statusMessage = "已添加方案「\(trimmed)」"
        recompute()
    }

    func renameOption(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "方案名称不能为空"
            return
        }
        guard let index = options.firstIndex(where: { $0.id == id }) else { return }
        options[index].name = trimmed
        statusMessage = "方案已重命名为「\(trimmed)」"
        recompute()
    }

    func removeOption(id: UUID) {
        guard let removed = options.first(where: { $0.id == id }) else { return }
        options.removeAll { $0.id == id }
        statusMessage = "已删除方案「\(removed.name)」"
        recompute()
    }

    func setOptionNote(id: UUID, note: String) {
        guard let index = options.firstIndex(where: { $0.id == id }) else { return }
        options[index].note = note
        persistCurrent()
    }

    // MARK: 打分

    func score(optionID: UUID, criterionID: UUID) -> Double {
        guard let option = options.first(where: { $0.id == optionID }) else { return 0 }
        return option.scoreValue(for: criterionID)
    }

    func setScore(optionID: UUID, criterionID: UUID, value: Double) {
        guard let index = options.firstIndex(where: { $0.id == optionID }) else { return }
        options[index].setScore(value, for: criterionID)
        recompute()
    }

    /// 一键把所有得分重置为中性值 5。
    func resetAllScores() {
        for index in options.indices {
            for criterion in criteria {
                options[index].setScore(5, for: criterion.id)
            }
        }
        statusMessage = "已将所有得分重置为 5.0"
        recompute()
    }

    // MARK: 核心计算

    /// 重算加权总分、排序、头名差距与敏感性，并落盘当前矩阵。
    func recompute() {
        guard totalWeight > 0 else {
            ranking = []
            sensitivity = []
            topGap = 0
            persistCurrent()
            return
        }

        let sum = totalWeight
        var results: [DecisionMatrixResult] = []
        for option in options {
            var weighted = 0.0
            for criterion in criteria {
                let normalizedWeight = criterion.weight / sum
                weighted += normalizedWeight * option.scoreValue(for: criterion.id)
            }
            let normalized = min(1, max(0, weighted / 10))
            results.append(DecisionMatrixResult(
                id: option.id,
                optionName: option.name,
                weightedScore: weighted,
                normalizedScore: normalized,
                rank: 0
            ))
        }

        results.sort { lhs, rhs in
            if lhs.weightedScore == rhs.weightedScore { return lhs.optionName < rhs.optionName }
            return lhs.weightedScore > rhs.weightedScore
        }
        for index in results.indices { results[index].rank = index + 1 }

        ranking = results
        if results.count >= 2 {
            topGap = results[0].weightedScore - results[1].weightedScore
        } else {
            topGap = results.first?.weightedScore ?? 0
        }
        sensitivity = computeSensitivity()
        persistCurrent()
    }

    /// 敏感性：准则得分跨度 / 10 × 权重份额。跨度大且权重高的准则最可能改变排序。
    private func computeSensitivity() -> [DecisionMatrixSensitivity] {
        guard !criteria.isEmpty, !options.isEmpty, totalWeight > 0 else { return [] }
        let sum = totalWeight
        var items: [DecisionMatrixSensitivity] = []
        for criterion in criteria {
            let values = options.map { $0.scoreValue(for: criterion.id) }
            let high = values.max() ?? 0
            let low = values.min() ?? 0
            let share = criterion.weight / sum
            let swing = min(1, max(0, ((high - low) / 10) * share))
            items.append(DecisionMatrixSensitivity(
                id: criterion.id,
                criterionID: criterion.id,
                criterionName: criterion.name,
                swing: swing,
                highScore: high,
                lowScore: low,
                weightShare: share
            ))
        }
        return items.sorted { lhs, rhs in
            if lhs.swing == rhs.swing { return lhs.weightShare > rhs.weightShare }
            return lhs.swing > rhs.swing
        }
    }

    // MARK: 历史记录

    func saveDecision() {
        guard isDataReady else {
            statusMessage = "至少需要一个准则和一个方案，且权重之和大于 0"
            return
        }
        recompute()
        let record = DecisionMatrixRecord(
            id: UUID(),
            date: Date(),
            title: title,
            criteria: criteria,
            options: options,
            results: ranking,
            conclusion: conclusion,
            isFavorite: false
        )
        records.insert(record, at: 0)
        if records.count > maxRecords { records = Array(records.prefix(maxRecords)) }
        persistRecords()
        statusMessage = "已保存决策「\(title)」到历史"
    }

    func loadRecord(_ record: DecisionMatrixRecord) {
        title = record.title
        conclusion = record.conclusion
        criteria = record.criteria
        options = record.options
        recompute()
        statusMessage = "已载入「\(record.title)」，可继续编辑"
    }

    func deleteRecord(id: UUID) {
        records.removeAll { $0.id == id }
        persistRecords()
        statusMessage = "已删除该条决策历史"
    }

    func toggleFavorite(id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].isFavorite.toggle()
        persistRecords()
        statusMessage = records[index].isFavorite ? "已加入收藏" : "已取消收藏"
    }

    func updateRecordConclusion(id: UUID, note: String) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].conclusion = note
        persistRecords()
    }

    func clearAllRecords() {
        records = []
        persistRecords()
        statusMessage = "已清空全部决策历史"
    }

    // MARK: 当前矩阵与示例

    /// 清空当前编辑区（不影响历史记录）。
    func clearCurrent() {
        title = "未命名决策"
        conclusion = ""
        criteria = []
        options = []
        ranking = []
        sensitivity = []
        topGap = 0
        persistCurrent()
        statusMessage = "已清空当前矩阵，可重新开始"
    }

    /// 载入内置示例：选购新手机（5 准则 × 3 方案）。
    func loadSample() {
        title = "选购新手机"
        conclusion = "看重长期体验可选 Pixel，预算敏感则小米更划算；iPhone 表现均衡。"
        let price = DecisionMatrixCriterion(name: "价格", weight: 30, note: "价格越低得分越高")
        let camera = DecisionMatrixCriterion(name: "影像", weight: 25, note: "拍照与视频综合")
        let battery = DecisionMatrixCriterion(name: "续航", weight: 20, note: "日常使用时长")
        let ecosystem = DecisionMatrixCriterion(name: "生态", weight: 15, note: "设备协同体验")
        let design = DecisionMatrixCriterion(name: "外观", weight: 10, note: "手感与做工")
        criteria = [price, camera, battery, ecosystem, design]

        let iphone = DecisionMatrixOption(name: "iPhone", scores: [
            DecisionMatrixScore(criterionID: price.id, value: 5),
            DecisionMatrixScore(criterionID: camera.id, value: 9),
            DecisionMatrixScore(criterionID: battery.id, value: 6),
            DecisionMatrixScore(criterionID: ecosystem.id, value: 9),
            DecisionMatrixScore(criterionID: design.id, value: 8)
        ], note: "生态与影像突出")
        let pixel = DecisionMatrixOption(name: "Pixel", scores: [
            DecisionMatrixScore(criterionID: price.id, value: 7),
            DecisionMatrixScore(criterionID: camera.id, value: 9),
            DecisionMatrixScore(criterionID: battery.id, value: 7),
            DecisionMatrixScore(criterionID: ecosystem.id, value: 6),
            DecisionMatrixScore(criterionID: design.id, value: 7)
        ], note: "影像与系统体验佳")
        let xiaomi = DecisionMatrixOption(name: "小米", scores: [
            DecisionMatrixScore(criterionID: price.id, value: 9),
            DecisionMatrixScore(criterionID: camera.id, value: 7),
            DecisionMatrixScore(criterionID: battery.id, value: 9),
            DecisionMatrixScore(criterionID: ecosystem.id, value: 6),
            DecisionMatrixScore(criterionID: design.id, value: 7)
        ], note: "性价比高")
        options = [iphone, pixel, xiaomi]

        recompute()
        statusMessage = "已载入示例：选购新手机"
    }
}
