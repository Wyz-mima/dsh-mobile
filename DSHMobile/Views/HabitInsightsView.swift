//
//  HabitInsightsView.swift
//  DSHMobile
//
//  习惯学习引擎的展示与管理界面（round2 / personalization）。
//  可直接 .sheet 呈现，不依赖 EnvironmentObject；可选传入历史会话用于一次性回填。
//  所有视图都拆成小组件，避免 SwiftUI 类型检查超时。
//  iOS 17+ / Swift 5.9，无 iOS 26 API，无第三方库。
//

import SwiftUI

@MainActor
struct HabitInsightsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @ObservedObject private var engine = HabitLearningEngine.shared

    let sessions: [ChatSession]
    let onSuggest: ((String) -> Void)?

    init(sessions: [ChatSession] = [], onSuggest: ((String) -> Void)? = nil) {
        self.sessions = sessions
        self.onSuggest = onSuggest
    }

    var body: some View {
        NavigationStack {
            List {
                settingsSection
                summarySection
                if !recommendations.isEmpty {
                    recommendationsSection
                }
                distributionSection
                termsSection
                privacySection
            }
            .navigationTitle("习惯学习")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    // MARK: 分区（每个都刻意做小）

    @ViewBuilder
    private var settingsSection: some View {
        Section {
            Toggle("启用习惯学习", isOn: Binding(
                get: { engine.enabled },
                set: { engine.setEnabled($0) }))
            Toggle("注入习惯提示到系统提示词", isOn: Binding(
                get: { engine.injectPrompt },
                set: { engine.setInjectPrompt($0) }))
            Text("关闭注入后仍会采集和展示推荐卡；提示只在样本数 ≥ 5 时生效。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var summarySection: some View {
        Section {
            HStack(spacing: 8) {
                HabitStatBadge(title: "已学习", value: "\(engine.profile.totalSamples)", color: theme.accent)
                HabitStatBadge(title: "主题词", value: "\(engine.profile.termCounts.count)", color: theme.glowA)
                HabitStatBadge(title: "更新", value: updatedText, color: theme.glowB)
            }
        }
    }

    @ViewBuilder
    private var recommendationsSection: some View {
        Section("你的常用场景") {
            ForEach(recommendations) { item in
                HabitRecommendationCard(item: item) { prompt in
                    onSuggest?(prompt)
                }
            }
        }
    }

    @ViewBuilder
    private var distributionSection: some View {
        Section("提问时段（0–23 点）") {
            HabitHourStrip(counts: engine.profile.hourCounts, theme: theme)
            Text("颜色越深，该时段提问越多。").font(.caption2).foregroundStyle(.secondary)
        }
        Section("主题分布") {
            if engine.profile.totalSamples == 0 {
                Text("发送几条提问后，这里会出现你的主题分布。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(HabitCategory.allCases) { category in
                    HabitCategoryRow(category: category,
                                     count: engine.profile.count(for: category),
                                     total: engine.profile.totalSamples,
                                     theme: theme)
                }
            }
        }
    }

    @ViewBuilder
    private var termsSection: some View {
        Section("主题词命中（仅内置词典）") {
            if termRows.isEmpty {
                Text("还没有采集到主题词。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(termRows) { row in
                    HabitTermLine(row: row)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                engine.forget(term: row.word)
                            } label: {
                                Label("忘记", systemImage: "trash")
                            }
                        }
                }
            }
        }
    }

    @ViewBuilder
    private var privacySection: some View {
        Section("隐私与数据") {
            Text("只保存主题分类、时段分布与内置主题词典的命中次数；不保存原始提问，不联网上传。")
                .font(.caption2).foregroundStyle(.secondary)
            if !sessions.isEmpty {
                Button("从历史会话学习（幂等）") { engine.learn(from: sessions) }
            }
            Button("清空全部习惯数据", role: .destructive) { engine.resetAll() }
        }
    }

    // MARK: 小数据

    private var recommendations: [HabitRecommendation] { engine.recommendations() }

    private var termRows: [HabitTermRow] {
        engine.profile.termCounts
            .sorted { $0.value > $1.value }
            .prefix(8)
            .map { HabitTermRow(id: $0.key, word: $0.key, count: $0.value) }
    }

    private var updatedText: String {
        let parts = Calendar.current.dateComponents([.month, .day], from: engine.profile.lastUpdated)
        return String(format: "%02d/%02d", parts.month ?? 0, parts.day ?? 0)
    }
}

// MARK: - 推荐卡

@MainActor
private struct HabitRecommendationCard: View {
    @Environment(\.appTheme) private var theme
    let item: HabitRecommendation
    let onUse: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: item.category.icon)
                    .foregroundStyle(item.category.color(theme: theme))
                Text(item.title).font(.subheadline).bold().lineLimit(1)
                Spacer()
                Text("\(Int(item.confidence * 100))%")
                    .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)))
                    .foregroundStyle(.secondary)
            }
            Text(item.reason).font(.caption2).foregroundStyle(.secondary)
            Button { onUse(item.prompt) } label: {
                Label("填入输入框", systemImage: "plus.circle").font(.caption)
            }
            .buttonStyle(.bordered)
            .tint(item.category.color(theme: theme))
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 时段直方图（拆成条，避免巨大 body）

@MainActor
private struct HabitHourStrip: View {
    let counts: [Int]
    let theme: AppTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<24, id: \.self) { hour in
                    HabitHourBar(count: counts[hour], peak: peak, theme: theme)
                }
            }
            .frame(height: 44)
            HabitHourAxis(theme: theme)
        }
    }

    private var peak: Int { max(1, counts.max() ?? 1) }
}

@MainActor
private struct HabitHourBar: View {
    let count: Int
    let peak: Int
    let theme: AppTheme

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(theme.accent.opacity(count == 0 ? 0.12 : 0.3 + 0.7 * Double(ratio)))
            .frame(height: max(3, 44 * ratio))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var ratio: CGFloat { CGFloat(count) / CGFloat(max(1, peak)) }
}

@MainActor
private struct HabitHourAxis: View {
    let theme: AppTheme

    var body: some View {
        HStack {
            Text("00"); Spacer(); Text("06"); Spacer()
            Text("12"); Spacer(); Text("18"); Spacer(); Text("23")
        }
        .font(.caption2)
        .foregroundStyle(theme.accent.opacity(0.7))
    }
}

// MARK: - 主题分布条 / 主题词行 / 统计块

@MainActor
private struct HabitCategoryRow: View {
    let category: HabitCategory
    let count: Int
    let total: Int
    let theme: AppTheme

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: category.icon)
                .frame(width: 22)
                .foregroundStyle(category.color(theme: theme))
            Text(category.label).font(.caption).frame(width: 80, alignment: .leading)
            GeometryReader { geo in
                Capsule().fill(theme.accent.opacity(0.18))
                    .overlay(alignment: .leading) {
                        Capsule().fill(category.color(theme: theme))
                            .frame(width: geo.size.width * ratio)
                    }
            }
            .frame(height: 8)
            Text("\(count)")
                .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)))
                .foregroundStyle(.secondary)
                .frame(width: 32, alignment: .trailing)
        }
    }

    private var ratio: CGFloat {
        guard total > 0 else { return 0 }
        return CGFloat(count) / CGFloat(total)
    }
}

private struct HabitTermRow: Identifiable {
    let id: String
    let word: String
    let count: Int
}

@MainActor
private struct HabitTermLine: View {
    let row: HabitTermRow

    var body: some View {
        HStack(spacing: 8) {
            Text(row.word).font(.caption)
            Spacer()
            Text("\(row.count)")
                .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)))
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private struct HabitStatBadge: View {
    let title: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value)
                .font(Font(UIFont.monospacedSystemFont(ofSize: 15, weight: .semibold)))
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - 输入区快捷条（与 QuickPhraseBar 并列，点击只回填不发送）

@MainActor
struct HabitSuggestionBar: View {
    @ObservedObject private var engine = HabitLearningEngine.shared
    let onTap: (String) -> Void

    var body: some View {
        if engine.enabled && !items.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        HabitSuggestionChip(item: item, onTap: onTap)
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 34)
        }
    }

    private var items: [HabitRecommendation] {
        Array(engine.recommendations().prefix(3))
    }
}

@MainActor
private struct HabitSuggestionChip: View {
    @Environment(\.appTheme) private var theme
    let item: HabitRecommendation
    let onTap: (String) -> Void

    var body: some View {
        Button { onTap(item.prompt) } label: {
            HStack(spacing: 4) {
                Image(systemName: item.category.icon).font(.caption2)
                Text(item.title).font(.caption).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(item.category.color(theme: theme).opacity(0.35)))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }
}
