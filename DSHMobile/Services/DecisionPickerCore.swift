import Foundation
import SwiftUI

// MARK: - 抽取模式

/// 抽取模式：单个抽取 / 不重复序列
enum DPDrawMode: String, Codable {
    case single = "单个抽取"
    case unique = "不重复序列"
}

// MARK: - 历史记录模型

/// 一条抽签历史记录
struct DPHistoryRecord: Codable, Identifiable {
    var id: UUID = UUID()
    /// 类型：抽签 / 硬币 / 骰子
    var kind: String
    /// 结果文案
    var result: String
    /// 补充说明
    var detail: String
    /// 发生时间
    var createdAt: Date = Date()
}

// MARK: - 核心状态管理

/// 抽签与决策助手核心：候选名单、公平抽取、硬币骰子、历史与本地持久化
final class DecisionPickerCore: ObservableObject {
    // 候选名单
    @Published var candidates: [String] = []
    // 不重复抽取模式的剩余池
    @Published var remainingPool: [String] = []
    // 抽取模式
    @Published var drawMode: DPDrawMode = .single
    // 历史记录（最新在前）
    @Published var history: [DPHistoryRecord] = []
    // 最近一次抽签结果
    @Published var lastResult: String = ""
    // 中奖候选在名单中的下标，供转盘高亮使用
    @Published var wheelHighlightIndex: Int? = nil
    // 硬币结果：正面 / 反面
    @Published var coinResult: String = ""
    // 骰子点数 1-6
    @Published var diceResult: Int = 0

    // 本地持久化键（UserDefaults）
    private let kCandidates = "DP_candidates_v1"
    private let kRemaining = "DP_remaining_v1"
    private let kMode = "DP_mode_v1"
    private let kHistory = "DP_history_v1"

    init() {
        loadFromDisk()
    }

    // MARK: 名单管理

    /// 添加单个候选，自动去空白并去重
    func addCandidate(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard !candidates.contains(name) else { return }
        candidates.append(name)
        resetRemainingPool()
        saveToDisk()
    }

    /// 批量导入：按换行、中英文逗号、顿号、分号切分
    func importBatch(_ text: String) {
        let separators = CharacterSet(charactersIn: "\n,，、;；")
        let pieces = text.components(separatedBy: separators)
        var added = 0
        for piece in pieces {
            let name = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            guard !candidates.contains(name) else { continue }
            candidates.append(name)
            added += 1
        }
        if added > 0 {
            resetRemainingPool()
            saveToDisk()
        }
    }

    /// 按位置删除候选
    func removeCandidates(at offsets: IndexSet) {
        candidates.remove(atOffsets: offsets)
        resetRemainingPool()
        saveToDisk()
    }

    /// 删除指定候选名
    func removeCandidate(named name: String) {
        guard let index = candidates.firstIndex(of: name) else { return }
        candidates.remove(at: index)
        resetRemainingPool()
        saveToDisk()
    }

    /// 清空名单
    func clearCandidates() {
        candidates.removeAll()
        remainingPool.removeAll()
        lastResult = ""
        wheelHighlightIndex = nil
        saveToDisk()
    }

    // MARK: 抽取

    /// 切换抽取模式，切换时重置不重复池
    func updateDrawMode(_ mode: DPDrawMode) {
        guard drawMode != mode else { return }
        drawMode = mode
        remainingPool = candidates
        saveToDisk()
    }

    /// 重置不重复抽取池
    func resetRemainingPool() {
        remainingPool = candidates
        saveToDisk()
    }

    /// 执行一次抽签，返回中奖候选；名单为空返回 nil
    @discardableResult
    func draw() -> String? {
        guard !candidates.isEmpty else { return nil }
        // 公平随机：使用系统安全随机源
        var rng = SystemRandomNumberGenerator()

        let picked: String
        let detail: String
        if drawMode == .unique {
            if remainingPool.isEmpty { remainingPool = candidates }
            let index = Int.random(in: 0..<remainingPool.count, using: &rng)
            picked = remainingPool.remove(at: index)
            detail = "不重复序列 · 本轮剩余 \(remainingPool.count) 位"
        } else {
            let index = Int.random(in: 0..<candidates.count, using: &rng)
            picked = candidates[index]
            detail = "单个抽取 · 共 \(candidates.count) 位"
        }

        lastResult = picked
        wheelHighlightIndex = candidates.firstIndex(of: picked)
        record(kind: "抽签", result: picked, detail: detail)
        saveToDisk()
        return picked
    }

    /// 抛硬币
    func flipCoin() {
        var rng = SystemRandomNumberGenerator()
        coinResult = Bool.random(using: &rng) ? "正面" : "反面"
        record(kind: "硬币", result: coinResult, detail: "抛硬币")
        saveToDisk()
    }

    /// 掷骰子（1-6）
    func rollDice() {
        var rng = SystemRandomNumberGenerator()
        diceResult = Int.random(in: 1...6, using: &rng)
        record(kind: "骰子", result: "\(diceResult) 点", detail: "掷骰子")
        saveToDisk()
    }

    // MARK: 历史

    /// 清空历史
    func clearHistory() {
        history.removeAll()
        saveToDisk()
    }

    /// 按位置删除历史
    func removeHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveToDisk()
    }

    /// 写入一条历史，最多保留 100 条
    private func record(kind: String, result: String, detail: String) {
        let item = DPHistoryRecord(kind: kind, result: result, detail: detail)
        history.insert(item, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
    }

    // MARK: 本地持久化

    private func loadFromDisk() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: kCandidates),
           let list = try? JSONDecoder().decode([String].self, from: data) {
            candidates = list
        }
        if let data = defaults.data(forKey: kRemaining),
           let pool = try? JSONDecoder().decode([String].self, from: data) {
            remainingPool = pool
        } else {
            remainingPool = candidates
        }
        if let raw = defaults.string(forKey: kMode),
           let mode = DPDrawMode(rawValue: raw) {
            drawMode = mode
        }
        if let data = defaults.data(forKey: kHistory),
           let list = try? JSONDecoder().decode([DPHistoryRecord].self, from: data) {
            history = list
        }
    }

    private func saveToDisk() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(candidates) { defaults.set(data, forKey: kCandidates) }
        if let data = try? JSONEncoder().encode(remainingPool) { defaults.set(data, forKey: kRemaining) }
        defaults.set(drawMode.rawValue, forKey: kMode)
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: kHistory) }
    }
}
