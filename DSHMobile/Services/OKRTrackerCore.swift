import Foundation
import SwiftUI

// MARK: - 季度工具

/// 季度标识与日期换算工具，季度键统一使用 "yyyy-Qn" 形式（如 2026-Q1）。
enum OKRTrackerQuarter {
    /// 全年的四个季度序号。
    static let allQuarters = [1, 2, 3, 4]

    /// 当前年份。
    static func currentYear() -> Int {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.component(.year, from: Date())
    }

    /// 生成季度键。
    static func key(year: Int, quarter: Int) -> String {
        return String(format: "%04d-Q%d", year, quarter)
    }

    /// 当前日期所在季度键。
    static func currentKey() -> String {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        let year = calendar.component(.year, from: now)
        let month = calendar.component(.month, from: now)
        return key(year: year, quarter: (month - 1) / 3 + 1)
    }

    /// 解析季度键为 (年份, 季度)，非法键返回 nil。
    static func parse(_ key: String) -> (Int, Int)? {
        let parts = key.split(separator: "-")
        guard parts.count == 2 else { return nil }
        guard let year = Int(parts[0]) else { return nil }
        let qText = parts[1].replacingOccurrences(of: "Q", with: "")
        guard let quarter = Int(qText), quarter >= 1, quarter <= 4 else { return nil }
        return (year, quarter)
    }

    /// 季度中文显示名。
    static func displayName(for key: String) -> String {
        guard let (year, quarter) = parse(key) else { return key }
        return "\(year) 年 Q\(quarter)"
    }

    /// 季度起始日期。
    static func startDate(year: Int, quarter: Int) -> Date? {
        guard quarter >= 1, quarter <= 4 else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents()
        components.year = year
        components.month = (quarter - 1) * 3 + 1
        components.day = 1
        return calendar.date(from: components)
    }

    /// 季度截止日期（下季度起始前一秒）。
    static func endDate(year: Int, quarter: Int) -> Date? {
        guard let start = startDate(year: year, quarter: quarter) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        var components = DateComponents()
        components.month = 3
        guard let next = calendar.date(byAdding: components, to: start) else { return nil }
        return next.addingTimeInterval(-1)
    }
}

// MARK: - 状态

/// 目标状态，由进度与季度时间进度自动推导，无需手工维护。
enum OKRTrackerStatus: Int, Codable, CaseIterable {
    case notStarted = 0
    case inProgress = 1
    case achieved = 2
    case atRisk = 3

    /// 中文状态名。
    var displayName: String {
        switch self {
        case .notStarted: return "未开始"
        case .inProgress: return "进行中"
        case .achieved: return "达成"
        case .atRisk: return "风险"
        }
    }

    /// 状态对应的十六进制颜色，避免 Color 参与编解码。
    var colorHex: String {
        switch self {
        case .notStarted: return "#8E9AAF"
        case .inProgress: return "#4F7CFF"
        case .achieved: return "#2ED47A"
        case .atRisk: return "#FF9F43"
        }
    }
}

// MARK: - 数据模型

/// 一次数值更新的历史条目，构成 KR 的更新事件轴。
struct OKRTrackerHistoryEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var fromValue: Double
    var toValue: Double
    var note: String

    init(fromValue: Double,
         toValue: Double,
         note: String = "",
         id: UUID = UUID(),
         date: Date = Date()) {
        self.id = id
        self.date = date
        self.fromValue = fromValue
        self.toValue = toValue
        self.note = note
    }
}

/// 关键结果（Key Result）：以起始值到目标值的线性比例计算进度。
struct OKRTrackerKR: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var startValue: Double
    var currentValue: Double
    var targetValue: Double
    var unit: String
    var history: [OKRTrackerHistoryEntry]

    init(title: String,
         startValue: Double = 0,
         currentValue: Double? = nil,
         targetValue: Double = 100,
         unit: String = "",
         history: [OKRTrackerHistoryEntry] = [],
         id: UUID = UUID()) {
        self.id = id
        self.title = title
        self.startValue = startValue
        self.currentValue = currentValue ?? startValue
        self.targetValue = targetValue
        self.unit = unit
        self.history = history
    }

    /// 进度百分比（0–1），自动计算；同时兼容"上升型"与"下降型"指标。
    var progress: Double {
        let span = targetValue - startValue
        if abs(span) < 0.0000001 {
            return isAchieved ? 1 : 0
        }
        let raw = (currentValue - startValue) / span
        return min(max(raw, 0), 1)
    }

    /// 是否已经达成目标（下降型指标以小于等于目标值为达成）。
    var isAchieved: Bool {
        let span = targetValue - startValue
        if abs(span) < 0.0000001 { return true }
        if span > 0 { return currentValue >= targetValue }
        return currentValue <= targetValue
    }

    /// 一次数值变化对应的步长，用于快速 + / − 按钮，取区间的十分之一。
    var quickStep: Double {
        let span = abs(targetValue - startValue)
        if span <= 0 { return 1 }
        let step = span / 10.0
        return step.isFinite && step > 0 ? step : 1
    }
}

/// 目标（Objective）：整体进度为其全部关键结果进度的算术平均。
struct OKRTrackerObjective: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var detail: String
    var keyResults: [OKRTrackerKR]

    init(title: String,
         detail: String = "",
         keyResults: [OKRTrackerKR] = [],
         id: UUID = UUID()) {
        self.id = id
        self.title = title
        self.detail = detail
        self.keyResults = keyResults
    }

    /// 目标整体进度（0–1），没有关键结果时视为 0。
    var progress: Double {
        guard !keyResults.isEmpty else { return 0 }
        let sum = keyResults.reduce(0.0) { $0 + $1.progress }
        return min(max(sum / Double(keyResults.count), 0), 1)
    }
}

/// 写入 UserDefaults 的完整数据：季度键 → 目标数组。
struct OKRTrackerStore: Codable {
    var quarters: [String: [OKRTrackerObjective]] = [:]
}

// MARK: - 状态管理

/// OKR 目标追踪器核心：按季度管理目标与关键结果、计算进度与状态、
/// 记录数值更新历史、复制季度目标、导出 Markdown 报告并本地持久化。
class OKRTrackerCore: ObservableObject {
    /// 当前查看的季度键，如 2026-Q1。
    @Published var selectedQuarterKey: String
    /// 全部季度数据（只读对外）。
    @Published private(set) var store: OKRTrackerStore = OKRTrackerStore()

    private let storageKey = "OKRTracker.Store.v1"

    init() {
        var loaded = OKRTrackerStore()
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(OKRTrackerStore.self, from: data) {
            loaded = decoded
        }
        self.store = loaded
        self.selectedQuarterKey = OKRTrackerQuarter.currentKey()
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 季度

    /// 全部已知季度键（含当前季度），按年份与季度升序排列。
    func availableQuarterKeys() -> [String] {
        var keys = Set(store.quarters.keys)
        keys.insert(OKRTrackerQuarter.currentKey())
        return keys.sorted { (lhs: String, rhs: String) -> Bool in
            guard let left = OKRTrackerQuarter.parse(lhs), let right = OKRTrackerQuarter.parse(rhs) else {
                return lhs < rhs
            }
            if left.0 != right.0 { return left.0 < right.0 }
            return left.1 < right.1
        }
    }

    /// 确保季度存在（不存在则创建空季度）。
    func ensureQuarter(key: String) {
        guard !key.isEmpty else { return }
        if store.quarters[key] == nil {
            store.quarters[key] = []
            save()
        }
    }

    /// 切换当前季度。
    func selectQuarter(key: String) {
        guard !key.isEmpty else { return }
        ensureQuarter(key: key)
        selectedQuarterKey = key
    }

    /// 按季度序号前后移动当前季度（跨年自动进位）。
    func moveQuarter(by offset: Int) {
        guard let (year, quarter) = OKRTrackerQuarter.parse(selectedQuarterKey) else { return }
        let index = year * 4 + (quarter - 1) + offset
        guard index >= 0 else { return }
        let newYear = index / 4
        let newQuarter = index % 4 + 1
        selectQuarter(key: OKRTrackerQuarter.key(year: newYear, quarter: newQuarter))
    }

    /// 上一个季度的键。
    func previousQuarterKey() -> String {
        guard let (year, quarter) = OKRTrackerQuarter.parse(selectedQuarterKey) else {
            return selectedQuarterKey
        }
        if quarter == 1 {
            return OKRTrackerQuarter.key(year: year - 1, quarter: 4)
        }
        return OKRTrackerQuarter.key(year: year, quarter: quarter - 1)
    }

    // MARK: 查询

    /// 当前季度的全部目标。
    var currentObjectives: [OKRTrackerObjective] {
        return objectives(for: selectedQuarterKey)
    }

    /// 指定季度的全部目标。
    func objectives(for key: String) -> [OKRTrackerObjective] {
        return store.quarters[key] ?? []
    }

    /// 查找指定 KR。
    func keyResult(objectiveID: UUID, krID: UUID) -> OKRTrackerKR? {
        guard let objective = currentObjectives.first(where: { $0.id == objectiveID }) else { return nil }
        return objective.keyResults.first(where: { $0.id == krID })
    }

    /// 季度已过去的时间比例（0–1），用于推导"风险"状态。
    private func quarterElapsedRatio(for key: String) -> Double {
        guard let (year, quarter) = OKRTrackerQuarter.parse(key),
              let start = OKRTrackerQuarter.startDate(year: year, quarter: quarter),
              let end = OKRTrackerQuarter.endDate(year: year, quarter: quarter) else { return 0 }
        let now = Date()
        if now <= start { return 0 }
        if now >= end { return 1 }
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return now.timeIntervalSince(start) / total
    }

    /// 推导目标在当前季度的状态。
    func status(for objective: OKRTrackerObjective) -> OKRTrackerStatus {
        return status(for: objective, quarterKey: selectedQuarterKey)
    }

    /// 推导目标在指定季度的状态：达成 / 未开始 / 明显落后为风险 / 其余为进行中。
    func status(for objective: OKRTrackerObjective, quarterKey: String) -> OKRTrackerStatus {
        let progress = objective.progress
        if progress >= 0.999 { return .achieved }
        if progress <= 0.001 { return .notStarted }
        let expected = quarterElapsedRatio(for: quarterKey)
        if progress + 0.15 < expected { return .atRisk }
        return .inProgress
    }

    // MARK: 目标增删改

    /// 修改当前季度目标数组并持久化。
    private func updateCurrentObjectives(_ change: (inout [OKRTrackerObjective]) -> Void) {
        var list = store.quarters[selectedQuarterKey] ?? []
        change(&list)
        store.quarters[selectedQuarterKey] = list
        save()
    }

    /// 新增目标。
    func addObjective(title: String, detail: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let objective = OKRTrackerObjective(title: cleanTitle, detail: detail)
        updateCurrentObjectives { $0.append(objective) }
    }

    /// 编辑目标标题与说明。
    func updateObjective(id: UUID, title: String, detail: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        updateCurrentObjectives { list in
            if let index = list.firstIndex(where: { $0.id == id }) {
                list[index].title = cleanTitle
                list[index].detail = detail
            }
        }
    }

    /// 删除目标及其下全部关键结果。
    func deleteObjective(id: UUID) {
        updateCurrentObjectives { $0.removeAll { $0.id == id } }
    }

    // MARK: 关键结果增删改

    /// 新增关键结果。
    func addKeyResult(objectiveID: UUID,
                      title: String,
                      startValue: Double,
                      currentValue: Double,
                      targetValue: Double,
                      unit: String,
                      note: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        var kr = OKRTrackerKR(title: cleanTitle,
                              startValue: startValue,
                              currentValue: currentValue,
                              targetValue: targetValue,
                              unit: cleanUnit)
        if abs(currentValue - startValue) > 0.0000001 {
            let entry = OKRTrackerHistoryEntry(fromValue: startValue, toValue: currentValue, note: note)
            kr.history.append(entry)
        }
        updateCurrentObjectives { list in
            if let index = list.firstIndex(where: { $0.id == objectiveID }) {
                list[index].keyResults.append(kr)
            }
        }
    }

    /// 编辑关键结果的定义字段；当前值变化会追加一条历史记录。
    func updateKeyResult(objectiveID: UUID,
                         krID: UUID,
                         title: String,
                         startValue: Double,
                         currentValue: Double,
                         targetValue: Double,
                         unit: String,
                         note: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        updateCurrentObjectives { list in
            guard let oi = list.firstIndex(where: { $0.id == objectiveID }) else { return }
            guard let ki = list[oi].keyResults.firstIndex(where: { $0.id == krID }) else { return }
            let old = list[oi].keyResults[ki]
            list[oi].keyResults[ki].title = cleanTitle
            list[oi].keyResults[ki].startValue = startValue
            list[oi].keyResults[ki].targetValue = targetValue
            list[oi].keyResults[ki].unit = cleanUnit
            if abs(old.currentValue - currentValue) > 0.0000001 {
                let entry = OKRTrackerHistoryEntry(fromValue: old.currentValue,
                                                   toValue: currentValue,
                                                   note: note.isEmpty ? "编辑数值" : note)
                list[oi].keyResults[ki].currentValue = currentValue
                list[oi].keyResults[ki].history.append(entry)
            }
        }
    }

    /// 删除关键结果。
    func deleteKeyResult(objectiveID: UUID, krID: UUID) {
        updateCurrentObjectives { list in
            guard let oi = list.firstIndex(where: { $0.id == objectiveID }) else { return }
            list[oi].keyResults.removeAll { $0.id == krID }
        }
    }

    /// 直接写入当前值并记录历史（数值未变化时不产生历史）。
    func updateKRValue(objectiveID: UUID, krID: UUID, newValue: Double, note: String) {
        updateCurrentObjectives { list in
            guard let oi = list.firstIndex(where: { $0.id == objectiveID }) else { return }
            guard let ki = list[oi].keyResults.firstIndex(where: { $0.id == krID }) else { return }
            let oldValue = list[oi].keyResults[ki].currentValue
            if abs(oldValue - newValue) < 0.0000001 { return }
            let entry = OKRTrackerHistoryEntry(fromValue: oldValue, toValue: newValue, note: note)
            list[oi].keyResults[ki].currentValue = newValue
            list[oi].keyResults[ki].history.append(entry)
        }
    }

    /// 快速按步长增减当前值。
    func adjustKRValue(objectiveID: UUID, krID: UUID, delta: Double) {
        guard let kr = keyResult(objectiveID: objectiveID, krID: krID) else { return }
        let note = delta >= 0 ? "快速增加" : "快速减少"
        updateKRValue(objectiveID: objectiveID, krID: krID, newValue: kr.currentValue + delta, note: note)
    }

    // MARK: 季度复制

    /// 将来源季度的目标复制到目标季度：保留标题与定义，重置当前值与历史。
    /// 目标季度已有内容时会被覆盖。
    @discardableResult
    func copyQuarter(from sourceKey: String, to targetKey: String) -> Bool {
        guard sourceKey != targetKey else { return false }
        guard let source = store.quarters[sourceKey], !source.isEmpty else { return false }
        let copies: [OKRTrackerObjective] = source.map { objective in
            var newObjective = objective
            newObjective.id = UUID()
            newObjective.keyResults = objective.keyResults.map { kr in
                var newKR = kr
                newKR.id = UUID()
                newKR.currentValue = kr.startValue
                newKR.history = []
                return newKR
            }
            return newObjective
        }
        store.quarters[targetKey] = copies
        selectedQuarterKey = targetKey
        save()
        return true
    }

    // MARK: 导出

    /// 数值格式化：整数不带小数，非整数保留两位。
    static func formatNumber(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        if value == value.rounded() { return String(format: "%.0f", value) }
        return String(format: "%.2f", value)
    }

    /// 时间格式化（中文短格式）。
    static func formatDateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// 转义 Markdown 表格单元格中的竖线与换行。
    private func escapeCell(_ text: String) -> String {
        return text.replacingOccurrences(of: "|", with: "\\|")
                   .replacingOccurrences(of: "\n", with: " ")
    }

    /// 生成指定季度的 Markdown 报告文本。
    func exportMarkdown(for key: String) -> String {
        let objectives = objectives(for: key)
        var lines: [String] = []
        lines.append("# OKR 季度报告 · \(OKRTrackerQuarter.displayName(for: key))")
        lines.append("")
        lines.append("> 导出时间：\(OKRTrackerCore.formatDateTime(Date()))")
        lines.append("")
        if objectives.isEmpty {
            lines.append("本季度暂无目标。")
            return lines.joined(separator: "\n")
        }

        let overall = objectives.reduce(0.0) { $0 + $1.progress } / Double(objectives.count)
        let krCount = objectives.reduce(0) { $0 + $1.keyResults.count }
        lines.append("## 概览")
        lines.append("")
        lines.append("- 目标数：\(objectives.count)")
        lines.append("- 关键结果数：\(krCount)")
        lines.append("- 整体进度：\(Int(overall * 100))%")
        lines.append("")

        for (index, objective) in objectives.enumerated() {
            lines.append("## O\(index + 1). \(escapeCell(objective.title))")
            lines.append("")
            lines.append("- 进度：\(Int(objective.progress * 100))%")
            lines.append("- 状态：\(status(for: objective, quarterKey: key).displayName)")
            if !objective.detail.isEmpty {
                lines.append("- 说明：\(escapeCell(objective.detail))")
            }
            lines.append("")
            lines.append("| 关键结果 | 起始 | 当前 | 目标 | 单位 | 进度 |")
            lines.append("| --- | --- | --- | --- | --- | --- |")
            for kr in objective.keyResults {
                let row = "| \(escapeCell(kr.title)) | \(OKRTrackerCore.formatNumber(kr.startValue)) | "
                        + "\(OKRTrackerCore.formatNumber(kr.currentValue)) | "
                        + "\(OKRTrackerCore.formatNumber(kr.targetValue)) | \(escapeCell(kr.unit)) | "
                        + "\(Int(kr.progress * 100))% |"
                lines.append(row)
            }
            lines.append("")

            let entries = objective.keyResults.flatMap { kr in
                return kr.history.map { (krTitle: kr.title, unit: kr.unit, entry: $0) }
            }
            if !entries.isEmpty {
                lines.append("### 数值更新记录")
                lines.append("")
                for item in entries {
                    let note = item.entry.note.isEmpty ? "" : "（\(escapeCell(item.entry.note))）"
                    lines.append("- \(OKRTrackerCore.formatDateTime(item.entry.date)) · "
                        + "\(escapeCell(item.krTitle))：\(OKRTrackerCore.formatNumber(item.entry.fromValue)) → "
                        + "\(OKRTrackerCore.formatNumber(item.entry.toValue)) \(escapeCell(item.unit))\(note)")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 将季度报告写入 App 的 Documents 目录，成功时返回文件路径。
    @discardableResult
    func saveMarkdownToDocuments(key: String) -> String? {
        let text = exportMarkdown(for: key)
        let fileName = "OKR_" + key.replacingOccurrences(of: "-", with: "_") + ".md"
        guard let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let url = directory.appendingPathComponent(fileName)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url.path
        } catch {
            return nil
        }
    }
}
