import Foundation
import SwiftUI

// MARK: - 骰子面数类型

/// 骰子面数类型：从四面体到二十面体
enum DLDiceType: String, Codable, CaseIterable, Identifiable {
    case d4 = "d4"
    case d6 = "d6"
    case d8 = "d8"
    case d10 = "d10"
    case d12 = "d12"
    case d20 = "d20"

    var id: String { rawValue }

    /// 面数
    var faceCount: Int {
        switch self {
        case .d4: return 4
        case .d6: return 6
        case .d8: return 8
        case .d10: return 10
        case .d12: return 12
        case .d20: return 20
        }
    }

    /// 中文形状名称
    var shapeName: String {
        switch self {
        case .d4: return "四面体"
        case .d6: return "立方体"
        case .d8: return "八面体"
        case .d10: return "十面体"
        case .d12: return "十二面体"
        case .d20: return "二十面体"
        }
    }

    /// 理论期望点数 (1 + N) / 2
    var expectedValue: Double {
        Double(1 + faceCount) / 2.0
    }
}

// MARK: - 投掷历史记录

/// 一次投掷的历史记录
struct DLRollRecord: Codable, Identifiable {
    var id: UUID = UUID()
    /// 每颗骰子的点数
    var values: [Int]
    /// 本次总点数
    var total: Int
    /// 骰子面类型的原始值
    var typeRaw: String
    /// 投掷时间
    var createdAt: Date = Date()

    /// 面数（读取旧数据时容错回退到 d6）
    var faceCount: Int {
        DLDiceType(rawValue: typeRaw)?.faceCount ?? 6
    }

    /// 点数算式文案
    var valuesText: String {
        values.map { String($0) }.joined(separator: " + ")
    }

    /// 时间文案
    var timeText: String {
        DLRollRecord.timeFormatter.string(from: createdAt)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()
}

// MARK: - 核心状态管理

/// 骰子物理模拟器核心：配置、翻滚动画状态、历史、统计与本地持久化
final class DiceLabCore: ObservableObject {
    // 骰子数量（1-5）
    @Published var diceCount: Int = 2
    // 骰子面数类型
    @Published var diceType: DLDiceType = .d6
    // 当前展示的点数（翻滚过程中为随机跳动的数字，0 表示尚未投掷）
    @Published var displayValues: [Int] = [0, 0]
    // 是否正在翻滚
    @Published var isRolling: Bool = false
    // 翻滚缩放系数，由 Timer 配合 withAnimation 驱动
    @Published var rollScale: CGFloat = 1.0
    // 翻滚旋转角度，用于 3D 翻转效果
    @Published var spinAngle: Double = 0
    // 最近一次投掷的总点数
    @Published var lastTotal: Int = 0
    // 历史记录（最新在前）
    @Published var history: [DLRollRecord] = []

    // 本地持久化键
    private let kDiceCount = "DL_diceCount_v1"
    private let kDiceType = "DL_diceType_v1"
    private let kHistory = "DL_history_v1"
    private let kLastTotal = "DL_lastTotal_v1"

    // 本次翻滚最终停在的点数（投掷开始时生成，动画结束时落定）
    private var pendingFinal: [Int] = []
    // 翻滚定时器
    private var timer: Timer?

    init() {
        loadFromDisk()
        displayValues = Array(repeating: 0, count: diceCount)
    }

    deinit {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - 配置

    /// 设置骰子数量，限制在 1...5
    func setDiceCount(_ count: Int) {
        let clamped = max(1, min(5, count))
        guard clamped != diceCount else { return }
        diceCount = clamped
        if !isRolling {
            displayValues = Array(repeating: 0, count: clamped)
        }
        saveToDisk()
    }

    /// 设置骰子面数
    func setDiceType(_ type: DLDiceType) {
        guard type != diceType else { return }
        diceType = type
        if !isRolling {
            displayValues = Array(repeating: 0, count: diceCount)
        }
        saveToDisk()
    }

    // MARK: - 投掷与动画

    /// 开始一次投掷：先生成最终结果，再用 Timer 快速切换数字，最后落定并写入历史
    func roll() {
        guard !isRolling else { return }
        isRolling = true
        pendingFinal = generateValues()
        displayValues = randomDisplay()
        spinAngle = 0

        // 缩放脉动动画，时长短于整体翻滚时长
        withAnimation(.easeInOut(duration: 0.09).repeatCount(5, autoreverses: true)) {
            rollScale = 1.12
        }

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in
            guard let strongSelf = self else { return }
            DispatchQueue.main.async {
                strongSelf.tick()
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) { [weak self] in
            guard let strongSelf = self else { return }
            strongSelf.finishRoll()
        }
    }

    /// 取消翻滚（视图消失时调用），不写入历史
    func cancelRolling() {
        timer?.invalidate()
        timer = nil
        isRolling = false
        rollScale = 1.0
        spinAngle = 0
        pendingFinal = []
        displayValues = Array(repeating: 0, count: diceCount)
    }

    /// 翻滚过程中的一次跳动
    private func tick() {
        guard isRolling else { return }
        displayValues = randomDisplay()
        spinAngle += 90
        if spinAngle > 7200 { spinAngle = 0 }
    }

    /// 动画结束：落定结果、写历史、更新统计
    private func finishRoll() {
        guard isRolling else { return }
        timer?.invalidate()
        timer = nil
        isRolling = false

        let values = pendingFinal
        displayValues = values
        spinAngle = 0
        let total = values.reduce(0, +)
        lastTotal = total

        withAnimation(.spring(response: 0.38, dampingFraction: 0.6)) {
            rollScale = 1.0
        }

        let record = DLRollRecord(values: values, total: total, typeRaw: diceType.rawValue)
        history.insert(record, at: 0)
        if history.count > 100 {
            history = Array(history.prefix(100))
        }
        saveToDisk()
    }

    /// 用系统安全随机源生成最终结果
    private func generateValues() -> [Int] {
        var rng = SystemRandomNumberGenerator()
        return (0..<diceCount).map { _ in
            Int.random(in: 1...diceType.faceCount, using: &rng)
        }
    }

    /// 生成翻滚过程中展示的随机数字
    private func randomDisplay() -> [Int] {
        (0..<diceCount).map { _ in
            Int.random(in: 1...diceType.faceCount)
        }
    }

    // MARK: - 统计（基于当前面数的历史记录）

    /// 当前面数下的所有投掷记录
    var currentRecords: [DLRollRecord] {
        history.filter { $0.typeRaw == diceType.rawValue }
    }

    /// 当前面数下的投掷次数
    var totalRollCount: Int {
        currentRecords.count
    }

    /// 当前面数下的累计总点数
    var currentTotalPoints: Int {
        currentRecords.reduce(0) { $0 + $1.total }
    }

    /// 平均每颗骰子的点数
    var averagePerDie: Double {
        let dice = currentRecords.reduce(0) { $0 + $1.values.count }
        guard dice > 0 else { return 0 }
        return Double(currentTotalPoints) / Double(dice)
    }

    /// 当前面数下的点数分布：点数 -> 出现次数
    var distribution: [Int: Int] {
        var result: [Int: Int] = [:]
        for record in currentRecords {
            for value in record.values {
                result[value, default: 0] += 1
            }
        }
        return result
    }

    /// 当前面数的理论期望点数
    var expectedValue: Double {
        diceType.expectedValue
    }

    // MARK: - 历史管理

    /// 清空全部历史
    func clearHistory() {
        history.removeAll()
        lastTotal = 0
        saveToDisk()
    }

    // MARK: - 本地持久化

    private func loadFromDisk() {
        let defaults = UserDefaults.standard
        let count = defaults.integer(forKey: kDiceCount)
        diceCount = count > 0 ? max(1, min(5, count)) : 2
        if let raw = defaults.string(forKey: kDiceType),
           let type = DLDiceType(rawValue: raw) {
            diceType = type
        }
        lastTotal = defaults.integer(forKey: kLastTotal)
        if let data = defaults.data(forKey: kHistory),
           let list = try? JSONDecoder().decode([DLRollRecord].self, from: data) {
            history = list
        }
    }

    private func saveToDisk() {
        let defaults = UserDefaults.standard
        defaults.set(diceCount, forKey: kDiceCount)
        defaults.set(diceType.rawValue, forKey: kDiceType)
        defaults.set(lastTotal, forKey: kLastTotal)
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: kHistory)
        }
    }
}
