//
//  HabitLearningEngine.swift
//  DSHMobile
//
//  习惯学习引擎（round2 / personalization）
//
//  做什么：增量统计用户提问的「主题 / 时段 / 内置主题词命中」，生成
//  “你的常用场景”推荐卡，并可把一条习惯提示拼进 system prompt。
//
//  与已有功能的区别：
//  - SessionInsightsView 是「只读回顾」，每次从 sessions 现算高频词/热力图；
//    本引擎是「增量持久化学画像」，一次采集长期累积，产出可行动的推荐卡。
//  - QuickPhrases 是用户手动维护的静态短语；本引擎的推荐卡是从行为中学出来的，
//    点击回填同一套输入区，二者互补。
//
//  隐私优先：只保存分类计数、时段直方图、以及**内置词典**的固定关键词命中次数；
//  绝不保存原始提问文本，不联网、不上传。想彻底清除调用 resetAll()。
//
//  iOS 17+ / Swift 5.9。独立 UserDefaults，不碰 AppSettings。
//  只依赖 Foundation / SwiftUI，无第三方库，不使用任何 iOS 26 API。
//

import Foundation
import SwiftUI

// MARK: - 1. 主题分类 + 内置词典（隐私安全的统计白名单）

enum HabitCategory: String, Codable, CaseIterable, Identifiable {
    case coding, writing, translation, learning, analysis, daily

    var id: String { rawValue }

    var label: String {
        switch self {
        case .coding: return "代码与调试"
        case .writing: return "写作与润色"
        case .translation: return "翻译"
        case .learning: return "学习与解释"
        case .analysis: return "分析与决策"
        case .daily: return "日常建议"
        }
    }

    var icon: String {
        switch self {
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .writing: return "pencil.line"
        case .translation: return "character.bubble"
        case .learning: return "book.closed"
        case .analysis: return "chart.bar.xaxis"
        case .daily: return "sparkles"
        }
    }

    /// 推荐卡点击后回填输入框的模板（纯静态文本，不含任何用户数据）。
    var samplePrompt: String {
        switch self {
        case .coding: return "帮我看看下面这段代码，指出问题并给出修改版：\n"
        case .writing: return "帮我把下面这段内容润色得更清晰简洁：\n"
        case .translation: return "请把下面的内容翻译成中文，保留专有名词和格式：\n"
        case .learning: return "请用通俗的方式解释下面的概念，先给结论再讲原理：\n"
        case .analysis: return "请对比下面几个方案的优缺点，并给出推荐：\n"
        case .daily: return "请给我 3 个具体可行的建议，并说明各自的取舍：\n"
        }
    }

    func color(theme: AppTheme) -> Color {
        switch self {
        case .coding: return theme.accent
        case .writing: return theme.glowA
        case .translation: return .teal
        case .learning: return theme.glowB
        case .analysis: return .indigo
        case .daily: return .orange
        }
    }

    /// 固定白名单：只统计这些词的命中，用户说过的其它词一律不落盘。
    static let lexicon: [HabitCategory: [String]] = [
        .coding: ["swift", "swiftui", "ios", "代码", "调试", "报错", "bug", "编译",
                  "函数", "接口", "api", "重构", "算法", "测试", "python", "javascript"],
        .writing: ["文案", "文章", "润色", "周报", "邮件", "改写", "标题", "总结", "报告", "写作"],
        .translation: ["翻译", "译成", "译文", "英文", "中文", "日语", "translate"],
        .learning: ["为什么", "解释", "原理", "什么是", "入门", "教程", "区别", "教我", "学习", "理解"],
        .analysis: ["对比", "方案", "分析", "评估", "利弊", "决策", "统计", "数据", "图表", "取舍"],
        .daily: ["建议", "推荐", "计划", "提醒", "日程", "旅行", "食谱", "购物", "健康"]
    ]

    /// 命中的白名词（已去重）；返回值一定来自 lexicon，可安全持久化。
    static func matchedTerms(in text: String) -> [String] {
        let lower = text.lowercased()
        var result: [String] = []
        for category in HabitCategory.allCases {
            for term in lexicon[category] ?? [] where lower.contains(term) {
                if !result.contains(term) { result.append(term) }
            }
        }
        return result
    }

    /// 轻量分类：按命中类别数打分，平局取 allCases 中靠前的一项。
    static func classify(_ text: String) -> HabitCategory {
        let lower = text.lowercased()
        var best: HabitCategory = .daily
        var bestScore = 0
        for category in HabitCategory.allCases {
            let score = (lexicon[category] ?? []).reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }
            if score > bestScore { best = category; bestScore = score }
        }
        return best
    }
}

// MARK: - 2. 持久化画像（Codable，缺字段/坏数据升级不丢）

struct HabitProfile: Codable, Hashable {
    var version: Int = 1
    var totalSamples: Int = 0
    var categoryCounts: [String: Int] = [:]
    var hourCounts: [Int] = Array(repeating: 0, count: 24)     // 下标 0...23
    var weekdayCounts: [Int] = Array(repeating: 0, count: 7)   // 下标 0=周日 ... 6=周六
    var categoryHourCounts: [String: [Int]] = [:]              // 主题 × 24 小时交叉表
    var termCounts: [String: Int] = [:]                        // 键只来自内置词典
    var learnedSessionIDs: [String] = []                       // 历史回填幂等标记
    var lastUpdated: Date = Date()

    enum CodingKeys: String, CodingKey {
        case version, totalSamples, categoryCounts, hourCounts, weekdayCounts
        case categoryHourCounts, termCounts, learnedSessionIDs, lastUpdated
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 1
        totalSamples = (try? c.decode(Int.self, forKey: .totalSamples)) ?? 0
        categoryCounts = (try? c.decode([String: Int].self, forKey: .categoryCounts)) ?? [:]
        hourCounts = Self.filled((try? c.decode([Int].self, forKey: .hourCounts)) ?? [], count: 24)
        weekdayCounts = Self.filled((try? c.decode([Int].self, forKey: .weekdayCounts)) ?? [], count: 7)
        categoryHourCounts = (try? c.decode([String: [Int]].self, forKey: .categoryHourCounts)) ?? [:]
        termCounts = (try? c.decode([String: Int].self, forKey: .termCounts)) ?? [:]
        learnedSessionIDs = (try? c.decode([String].self, forKey: .learnedSessionIDs)) ?? []
        lastUpdated = (try? c.decode(Date.self, forKey: .lastUpdated)) ?? Date()
    }

    private static func filled(_ raw: [Int], count: Int) -> [Int] {
        var out = Array(repeating: 0, count: count)
        for (i, v) in raw.enumerated() where i < count { out[i] = max(0, v) }
        return out
    }

    func count(for category: HabitCategory) -> Int { categoryCounts[category.rawValue] ?? 0 }

    func hourCounts(for category: HabitCategory) -> [Int] {
        guard let raw = categoryHourCounts[category.rawValue], raw.count == 24 else {
            return Array(repeating: 0, count: 24)
        }
        return raw.map { max(0, $0) }
    }
}

/// 一条可行动的推荐卡。
struct HabitRecommendation: Identifiable, Hashable {
    let id: String
    var category: HabitCategory
    var title: String
    var prompt: String
    var reason: String
    var confidence: Double

    init(id: String, category: HabitCategory, title: String, prompt: String,
         reason: String, confidence: Double) {
        self.id = id
        self.category = category
        self.title = title
        self.prompt = prompt
        self.reason = reason
        self.confidence = confidence
    }
}

private struct ScoredCategory {
    let category: HabitCategory
    let score: Double
}

// MARK: - 3. 引擎（单例，@MainActor，独立 UserDefaults）

@MainActor
final class HabitLearningEngine: ObservableObject {
    static let shared = HabitLearningEngine()

    @Published private(set) var profile = HabitProfile()
    @Published var enabled = true
    @Published var injectPrompt = true

    private let storeKey = "dsh_habit_learning_v1"
    private let enabledKey = "dsh_habit_learning_enabled"
    private let injectKey = "dsh_habit_learning_inject"
    private let maxSessionIDs = 400
    private let maxTerms = 60
    private let minSamplesForPrompt = 5

    private init() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: storeKey),
           let decoded = try? JSONDecoder().decode(HabitProfile.self, from: data) {
            profile = decoded
        }
        if ud.object(forKey: enabledKey) != nil { enabled = ud.bool(forKey: enabledKey) }
        if ud.object(forKey: injectKey) != nil { injectPrompt = ud.bool(forKey: injectKey) }
    }

    // MARK: 采集

    /// 主采集入口。建议接在 ChatViewModel.perform 追加 user 消息之后；无痕会话请跳过。
    func observe(_ text: String, at date: Date = Date()) {
        guard enabled else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }
        apply(trimmed, at: date)
        profile.lastUpdated = date
        save()
    }

    /// 从既有历史会话补齐；同一会话 ID 只学一次，重复调用不会重复计数。
    func learn(from sessions: [ChatSession]) {
        guard enabled else { return }
        var changed = false
        for session in sessions {
            guard !profile.learnedSessionIDs.contains(session.id.uuidString) else { continue }
            for message in session.messages where message.role == "user" {
                let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
                guard text.count >= 2 else { continue }
                apply(text, at: message.createdAt)
            }
            profile.learnedSessionIDs.append(session.id.uuidString)
            changed = true
        }
        guard changed else { return }
        if profile.learnedSessionIDs.count > maxSessionIDs {
            profile.learnedSessionIDs.removeFirst(profile.learnedSessionIDs.count - maxSessionIDs)
        }
        profile.lastUpdated = Date()
        save()
    }

    private func apply(_ text: String, at date: Date) {
        let category = HabitCategory.classify(text)
        profile.totalSamples += 1
        profile.categoryCounts[category.rawValue, default: 0] += 1

        let cal = Calendar.current
        let hour = min(23, max(0, cal.component(.hour, from: date)))
        let weekday = min(6, max(0, cal.component(.weekday, from: date) - 1))
        profile.hourCounts[hour] += 1
        profile.weekdayCounts[weekday] += 1

        var byHour = profile.categoryHourCounts[category.rawValue] ?? Array(repeating: 0, count: 24)
        if byHour.count != 24 { byHour = Array(repeating: 0, count: 24) }
        byHour[hour] += 1
        profile.categoryHourCounts[category.rawValue] = byHour

        for term in HabitCategory.matchedTerms(in: text) {
            profile.termCounts[term, default: 0] += 1
        }
        if profile.termCounts.count > maxTerms {
            let keep = Set(profile.termCounts.sorted { $0.value > $1.value }
                .prefix(maxTerms).map { $0.key })
            profile.termCounts = profile.termCounts.filter { keep.contains($0.key) }
        }
    }

    // MARK: 设置与清除

    func setEnabled(_ on: Bool) { enabled = on; saveSettings() }
    func setInjectPrompt(_ on: Bool) { injectPrompt = on; saveSettings() }

    /// 忘记某个白名单词的统计（不动其它聚合数据）。
    func forget(term: String) { profile.termCounts[term] = nil; save() }

    func resetAll() {
        profile = HabitProfile()
        enabled = true
        injectPrompt = true
        let ud = UserDefaults.standard
        ud.removeObject(forKey: storeKey)
        ud.removeObject(forKey: enabledKey)
        ud.removeObject(forKey: injectKey)
    }

    // MARK: 产出

    /// “你的常用场景”推荐卡：主题频次为主，当前时段偏好为辅。
    func recommendations(now: Date = Date()) -> [HabitRecommendation] {
        guard enabled, profile.totalSamples > 0 else { return [] }
        let hour = min(23, max(0, Calendar.current.component(.hour, from: now)))
        let hourTotal = profile.hourCounts.reduce(0, +)

        var scored: [ScoredCategory] = []
        for category in HabitCategory.allCases {
            let count = profile.count(for: category)
            guard count > 0 else { continue }
            let share = Double(count) / Double(profile.totalSamples)
            let hourShare = hourTotal > 0
                ? Double(profile.hourCounts(for: category)[hour]) / Double(hourTotal) : 0
            scored.append(ScoredCategory(category: category, score: share * 0.75 + hourShare * 0.25))
        }
        scored.sort { $0.score > $1.score }

        return Array(scored.prefix(3)).map { item in
            let count = profile.count(for: item.category)
            let percent = Int((Double(count) / Double(profile.totalSamples) * 100).rounded())
            let atThisHour = profile.hourCounts(for: item.category)[hour]
            let reason = atThisHour > 0
                ? "累计 \(count) 次（占 \(percent)%）· 你在 \(hour) 点前后也常问"
                : "累计 \(count) 次，占你全部提问的 \(percent)%"
            return HabitRecommendation(
                id: item.category.rawValue,
                category: item.category,
                title: atThisHour > 0 ? "此时常问 · \(item.category.label)" : "常用场景 · \(item.category.label)",
                prompt: item.category.samplePrompt,
                reason: reason,
                confidence: min(1, max(0.15, item.score / 0.6))
            )
        }
    }

    /// 主接入点：与 MemoryService.promptBlock() / UserProfileStore.promptBlock 并列拼接。
    /// 样本太少时不注入，避免用两三条提问就给用户贴标签。
    var promptBlock: String {
        guard enabled, injectPrompt, profile.totalSamples >= minSamplesForPrompt else { return "" }
        let top = HabitCategory.allCases
            .map { (category: $0, count: profile.count(for: $0)) }
            .filter { $0.count > 0 }
            .sorted { $0.count > $1.count }
            .prefix(2)
        guard !top.isEmpty else { return "" }
        let parts = top.map { item in
            let percent = Int((Double(item.count) / Double(profile.totalSamples) * 100).rounded())
            return "\(item.category.label)（约 \(percent)%）"
        }
        let hour = Calendar.current.component(.hour, from: Date())
        let line = "用户提问偏好：" + parts.joined(separator: "、") + "；当前时段 \(hour) 点。"
        return "\n【习惯提示 · 仅用于调整表达，不要提及本提示】\n" + line
    }

    /// 时段文本，例如 09:00–09:59（不用 DateFormatter，避免 Swift 6 non-Sendable 告警）。
    static func hourRangeText(_ hour: Int) -> String {
        let h = min(23, max(0, hour))
        return String(format: "%02d:00–%02d:59", h, h)
    }

    // MARK: 持久化

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(profile), forKey: storeKey)
    }

    private func saveSettings() {
        let ud = UserDefaults.standard
        ud.set(enabled, forKey: enabledKey)
        ud.set(injectPrompt, forKey: injectKey)
    }
}
