import Foundation
import SwiftUI
import CoreGraphics
// MARK: - 统计指标（勋章条件的取值来源）
enum AchievementVaultMetric: String, CaseIterable, Codable, Hashable {
    case totalMessages
    case consecutiveActiveDays
    case featuresUsed
    case themesTried
    case exportsCount
    case savedPresets
    case checkInStreak
}
// MARK: - 可注入的统计数据源
protocol AchievementVaultUsageStatsProvider {
    func value(for metric: AchievementVaultMetric) -> Int
    func set(value: Int, for metric: AchievementVaultMetric)
}

extension AchievementVaultUsageStatsProvider {
    /// 只读型自定义数据源可不实现写入，演示模式对其无效
    func set(value: Int, for metric: AchievementVaultMetric) {}
}

/// 默认实现：UserDefaults 模拟计数，按 metric 分键存储
final class AchievementVaultUserDefaultsProvider: AchievementVaultUsageStatsProvider {
    private let defaults: UserDefaults
    private let prefix = "AchievementVault.stat."
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    func value(for metric: AchievementVaultMetric) -> Int {
        max(0, defaults.integer(forKey: prefix + metric.rawValue))
    }
    func set(value: Int, for metric: AchievementVaultMetric) {
        defaults.set(max(0, value), forKey: prefix + metric.rawValue)
    }
}
// MARK: - 勋章分类
enum AchievementVaultCategory: String, CaseIterable, Identifiable, Codable {
    case conversation = "对话"
    case exploration = "探索"
    case creation = "创作"
    case persistence = "坚持"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .conversation: return "bubble.left.and.bubble.right.fill"
        case .exploration: return "safari.fill"
        case .creation: return "paintbrush.fill"
        case .persistence: return "flame.fill"
        }
    }

    var colorHex: String {
        switch self {
        case .conversation: return "#4A90E2"
        case .exploration: return "#9B6CEF"
        case .creation: return "#F5A623"
        case .persistence: return "#FF5E5B"
        }
    }
}
// MARK: - 解锁条件（类型 + 阈值）
struct AchievementVaultCondition: Codable, Hashable {
    enum Kind: String, Codable, Hashable {
        case firstConversation
        case totalMessages
        case consecutiveActiveDays
        case featuresUsed
        case themesTried
        case exportsCount
        case savedPresets
        case consecutiveCheckInDays
    }

    var kind: Kind
    var threshold: Int

    var metric: AchievementVaultMetric {
        switch kind {
        case .firstConversation, .totalMessages: return .totalMessages
        case .consecutiveActiveDays: return .consecutiveActiveDays
        case .featuresUsed: return .featuresUsed
        case .themesTried: return .themesTried
        case .exportsCount: return .exportsCount
        case .savedPresets: return .savedPresets
        case .consecutiveCheckInDays: return .checkInStreak
        }
    }

    var summary: String {
        switch kind {
        case .firstConversation: return "开启首次对话"
        case .totalMessages: return "累计发送 \(threshold) 条消息"
        case .consecutiveActiveDays: return "连续活跃 \(threshold) 天"
        case .featuresUsed: return "体验 \(threshold) 个功能"
        case .themesTried: return "尝试 \(threshold) 款主题"
        case .exportsCount: return "导出内容 \(threshold) 次"
        case .savedPresets: return "保存 \(threshold) 个预设"
        case .consecutiveCheckInDays: return "连续打卡 \(threshold) 天"
        }
    }
}
// MARK: - 勋章模型
struct AchievementVaultBadge: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let badgeDescription: String
    let symbolName: String
    let colorHex: String
    let category: AchievementVaultCategory
    let condition: AchievementVaultCondition
}

extension AchievementVaultBadge {
    /// 12 枚内置勋章，主题总数固定为 6
    static let themesTotal = 6
    static let catalog: [AchievementVaultBadge] = [
        AchievementVaultBadge(id: "conv.first", name: "初次对话", badgeDescription: "迈出第一步，开启你的第一段对话。", symbolName: "bubble.left.and.bubble.right", colorHex: "#4A90E2", category: .conversation, condition: AchievementVaultCondition(kind: .firstConversation, threshold: 1)),
        AchievementVaultBadge(id: "conv.100", name: "百聊成真", badgeDescription: "累计发送一百条消息，习惯正在成形。", symbolName: "bubble.left.and.bubble.right.fill", colorHex: "#5B8CFF", category: .conversation, condition: AchievementVaultCondition(kind: .totalMessages, threshold: 100)),
        AchievementVaultBadge(id: "conv.500", name: "千言万语", badgeDescription: "五百条消息，记录下无数次思考。", symbolName: "text.bubble.fill", colorHex: "#3A6FE0", category: .conversation, condition: AchievementVaultCondition(kind: .totalMessages, threshold: 500)),
        AchievementVaultBadge(id: "conv.7d", name: "七日之约", badgeDescription: "连续七天保持活跃，节奏已经建立。", symbolName: "calendar.badge.checkmark", colorHex: "#6C5CE7", category: .conversation, condition: AchievementVaultCondition(kind: .consecutiveActiveDays, threshold: 7)),
        AchievementVaultBadge(id: "explore.10", name: "功能探索者", badgeDescription: "体验过十个不同的功能。", symbolName: "square.grid.2x2.fill", colorHex: "#8E6CEF", category: .exploration, condition: AchievementVaultCondition(kind: .featuresUsed, threshold: 10)),
        AchievementVaultBadge(id: "explore.theme", name: "百变主题", badgeDescription: "尝试过全部六款主题风格。", symbolName: "paintpalette.fill", colorHex: "#B06CEF", category: .exploration, condition: AchievementVaultCondition(kind: .themesTried, threshold: themesTotal)),
        AchievementVaultBadge(id: "create.5", name: "分享达人", badgeDescription: "把内容导出分享五次。", symbolName: "square.and.arrow.up", colorHex: "#F5A623", category: .creation, condition: AchievementVaultCondition(kind: .exportsCount, threshold: 5)),
        AchievementVaultBadge(id: "create.10", name: "预设收藏家", badgeDescription: "保存十个属于你的预设。", symbolName: "bookmark.fill", colorHex: "#FF8C42", category: .creation, condition: AchievementVaultCondition(kind: .savedPresets, threshold: 10)),
        AchievementVaultBadge(id: "create.20", name: "传播大使", badgeDescription: "累计导出二十次，让灵感流动。", symbolName: "paperplane.fill", colorHex: "#E67E22", category: .creation, condition: AchievementVaultCondition(kind: .exportsCount, threshold: 20)),
        AchievementVaultBadge(id: "keep.30", name: "三十日坚持", badgeDescription: "连续打卡三十天，自律成为本能。", symbolName: "flame.fill", colorHex: "#FF5E5B", category: .persistence, condition: AchievementVaultCondition(kind: .consecutiveCheckInDays, threshold: 30)),
        AchievementVaultBadge(id: "keep.100", name: "百日筑基", badgeDescription: "连续打卡一百天，量变引发质变。", symbolName: "medal.fill", colorHex: "#E74C3C", category: .persistence, condition: AchievementVaultCondition(kind: .consecutiveCheckInDays, threshold: 100)),
        AchievementVaultBadge(id: "keep.30d", name: "月度恒星", badgeDescription: "连续三十天保持活跃，稳定发光。", symbolName: "star.fill", colorHex: "#FFB347", category: .persistence, condition: AchievementVaultCondition(kind: .consecutiveActiveDays, threshold: 30))
    ]
}
// MARK: - 进度快照
struct AchievementVaultProgress {
    let badge: AchievementVaultBadge
    let current: Int
    let threshold: Int
    let fraction: Double
    let isUnlocked: Bool
    let unlockedAt: Date?
}
// MARK: - 等级
enum AchievementVaultLevel: Int, CaseIterable {
    case bronze = 0
    case silver = 3
    case gold = 6
    case diamond = 10

    var title: String {
        switch self {
        case .bronze: return "青铜"
        case .silver: return "白银"
        case .gold: return "黄金"
        case .diamond: return "钻石"
        }
    }

    var colorHex: String {
        switch self {
        case .bronze: return "#B87333"
        case .silver: return "#AEB6BF"
        case .gold: return "#F1C40F"
        case .diamond: return "#5EE7FF"
        }
    }

    var next: AchievementVaultLevel? {
        let all = AchievementVaultLevel.allCases
        guard let i = all.firstIndex(of: self), i + 1 < all.count else { return nil }
        return all[i + 1]
    }

    static func level(for count: Int) -> AchievementVaultLevel {
        AchievementVaultLevel.allCases.reversed().first { count >= $0.rawValue } ?? .bronze
    }
}

/// 模块内颜色解析，避免全局 extension Color.init(hex:)
func achievementVaultColor(hex: String) -> Color {
    let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    var v: UInt64 = 0
    Scanner(string: raw).scanHexInt64(&v)
    return Color(
        red: Double((v >> 16) & 0xFF) / 255,
        green: Double((v >> 8) & 0xFF) / 255,
        blue: Double(v & 0xFF) / 255
    )
}
// MARK: - 数据仓库
@MainActor
final class AchievementVaultStore: ObservableObject {
    @Published private(set) var badges: [AchievementVaultBadge] = AchievementVaultBadge.catalog
    @Published private(set) var unlockedIDs: Set<String> = []
    @Published private(set) var unlockDates: [String: Date] = [:]
    @Published private(set) var stats: [AchievementVaultMetric: Int] = [:]
    @Published var recentlyUnlocked: AchievementVaultBadge?

    private let provider: AchievementVaultUsageStatsProvider
    private let defaults: UserDefaults
    private let idsKey = "AchievementVault.unlockedIDs"
    private let datesKey = "AchievementVault.unlockDates"

    init(provider: AchievementVaultUsageStatsProvider? = nil, defaults: UserDefaults = .standard) {
        self.provider = provider ?? AchievementVaultUserDefaultsProvider(defaults: defaults)
        self.defaults = defaults
        loadState()
    }

    var unlockedCount: Int { unlockedIDs.count }
    var level: AchievementVaultLevel { AchievementVaultLevel.level(for: unlockedCount) }

    var levelProgress: Double {
        guard let next = level.next else { return 1 }
        let span = next.rawValue - level.rawValue
        return span > 0 ? min(1, max(0, Double(unlockedCount - level.rawValue) / Double(span))) : 1
    }

    func progress(for badge: AchievementVaultBadge) -> AchievementVaultProgress {
        let current = stats[badge.condition.metric] ?? 0
        let threshold = max(1, badge.condition.threshold)
        return AchievementVaultProgress(
            badge: badge,
            current: current,
            threshold: threshold,
            fraction: min(1, max(0, Double(current) / Double(threshold))),
            isUnlocked: unlockedIDs.contains(badge.id),
            unlockedAt: unlockDates[badge.id]
        )
    }

    /// 从数据源重新读数，识别新解锁项并持久化
    func refresh() {
        var snapshot: [AchievementVaultMetric: Int] = [:]
        for metric in AchievementVaultMetric.allCases { snapshot[metric] = provider.value(for: metric) }
        stats = snapshot

        let now = Date()
        var fresh = [AchievementVaultBadge]()
        for badge in badges where !unlockedIDs.contains(badge.id) {
            if (stats[badge.condition.metric] ?? 0) >= badge.condition.threshold { fresh.append(badge) }
        }
        guard !fresh.isEmpty else { return }
        for badge in fresh {
            unlockedIDs.insert(badge.id)
            unlockDates[badge.id] = now
        }
        persistState()
        recentlyUnlocked = fresh.last
    }

    func dismissRecentUnlock() { recentlyUnlocked = nil }

    /// 横幅自动收起
    func scheduleAutoDismiss() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            recentlyUnlocked = nil
        }
    }

    /// 演示模式：一键注入足以解锁大部分勋章的模拟数据
    func runDemoMode() {
        let demo: [AchievementVaultMetric: Int] = [
            .totalMessages: 528, .consecutiveActiveDays: 31, .featuresUsed: 12,
            .themesTried: 6, .exportsCount: 22, .savedPresets: 14, .checkInStreak: 36
        ]
        for (metric, value) in demo { provider.set(value: value, for: metric) }
        refresh()
    }

    func resetAll() {
        for metric in AchievementVaultMetric.allCases { provider.set(value: 0, for: metric) }
        unlockedIDs.removeAll()
        unlockDates.removeAll()
        recentlyUnlocked = nil
        persistState()
        refresh()
    }

    private func loadState() {
        if let arr = defaults.stringArray(forKey: idsKey) { unlockedIDs = Set(arr) }
        if let data = defaults.data(forKey: datesKey),
           let dict = try? PropertyListDecoder().decode([String: Date].self, from: data) {
            unlockDates = dict
        }
    }

    private func persistState() {
        defaults.set(Array(unlockedIDs), forKey: idsKey)
        if let data = try? PropertyListEncoder().encode(unlockDates) {
            defaults.set(data, forKey: datesKey)
        }
    }
}
