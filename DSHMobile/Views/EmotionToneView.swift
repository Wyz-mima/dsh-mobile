import SwiftUI
import Foundation
import UIKit

/// 情绪色彩分析器界面：输入文字 → 本地启发式分析 → 情绪色彩卡片 / 强度条 / 历史趋势。
/// 纯 SwiftUI + Foundation，无第三方依赖，无需构造参数。
struct EmotionToneView: View {
    @StateObject private var core = EmotionToneCore.shared

    @State private var inputText = ""
    @State private var showClearConfirm = false

    private let categories = EmotionToneCategory.allCases

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    inputSection
                    onlineSection
                    resultSection
                    statsSection
                    distributionSection
                    trendSection
                    historySection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("情绪色彩分析器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(core.records.isEmpty)
                }
            }
            .alert("清空全部历史？", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearAllRecords()
                }
            } message: {
                Text("历史仅保存情绪类别与强度，不含原始文字。清空后不可恢复。")
            }
        }
    }

    // MARK: - 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("文字输入", systemImage: "text.bubble")
                .font(.headline)

            TextEditor(text: $inputText)
                .font(.body)
                .frame(minHeight: 110)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                )
                .overlay(alignment: .topLeading) {
                    if inputText.isEmpty {
                        Text("写下此刻的想法、日记或一句话…")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 13)
                            .padding(.top, 15)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.accentColor.opacity(0.25), lineWidth: 1)
                )

            HStack(spacing: 10) {
                Text("\(inputText.count) 字")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button("示例·喜") { inputText = "今天终于通过了考试，真的超级开心！朋友们都说我很棒！" }
                    .font(.caption)
                Button("示例·怒") { inputText = "太生气了，这件事简直糟透了，我非常讨厌这种被欺骗的感觉！" }
                    .font(.caption)
                Button("示例·哀") { inputText = "一个人走在雨里，心里很难过，好想念以前的日子。" }
                    .font(.caption)
            }

            HStack(spacing: 12) {
                Button {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        _ = core.analyze(inputText)
                    }
                } label: {
                    Label("本地分析", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    Task {
                        await core.refineWithAI(inputText)
                    }
                } label: {
                    Label("AI 深化", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || core.isAnalyzing)
            }

            if core.isAnalyzing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在匿名深化…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(core.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityLabel("分析状态")
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - 隐私/网络开关

    private var onlineSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fingers.spread")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Toggle(isOn: Binding(
                    get: { core.onlineEnabled },
                    set: { core.setOnlineEnabled($0) }
                )) {
                    Text("匿名 AI 深化")
                        .font(.subheadline)
                }
                Text("仅发送文字做情绪判断；失败自动降级本地。历史不保存原文。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
        )
    }

    // MARK: - 结果卡片

    private var resultSection: some View {
        Group {
            if let result = core.currentResult {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: result.category.symbolName)
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 54, height: 54)
                            .background(Circle().fill(Color.white.opacity(0.22)))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.category.displayName)
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                            Text("置信度 \(result.confidencePercent)% · 来源：\(result.source == "ai" ? "本地+AI" : "本地规则")")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.85))
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(result.intensityPercent)")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text("强度 %")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("情绪强度")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.28))
                                Capsule()
                                    .fill(Color.white)
                                    .frame(
                                        width: geometry.size.width * CGFloat(min(1, max(0, result.intensity))),
                                        height: 10
                                    )
                            }
                        }
                        .frame(height: 10)
                        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: result.intensity)
                    }

                    if !result.matchedKeywords.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(result.matchedKeywords, id: \.self) { keyword in
                                    Text(keyword)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(Color.white.opacity(0.2)))
                                }
                            }
                        }
                    }

                    Text(result.summary)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.95))

                    Divider().background(Color.white.opacity(0.3))

                    HStack(spacing: 10) {
                        colorSwatch(title: "主色", hex: result.category.primaryHex)
                        colorSwatch(title: "辅色", hex: result.category.secondaryHex)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("分析字数")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.8))
                            Text("\(result.textLength) 字")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(18)
                .background(toneGradient(result.category))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: toneColor(result.category).opacity(0.3), radius: 12, y: 6)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                    Text("还没有分析结果")
                        .font(.headline)
                    Text("输入一段文字并点击「本地分析」，即可生成你的情绪色彩卡片。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(28)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                )
            }
        }
    }

    private func colorSwatch(title: String, hex: String) -> some View {
        Button {
            UIPasteboard.general.string = "#" + hex
            core.statusMessage = "已复制色值 #\(hex)"
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color(emotionToneHex: hex))
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text("#\(hex)")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.18)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("复制\(title)色值 #\(hex)")
    }

    // MARK: - 统计卡片

    private var statsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("分析概览", systemImage: "chart.bar.xaxis")
                .font(.headline)

            HStack(spacing: 10) {
                statCard(title: "总记录", value: "\(core.totalCount)", color: .blue)
                statCard(title: "平均强度", value: "\(Int((core.averageIntensity * 100).rounded()))%", color: .orange)
                statCard(
                    title: "主导情绪",
                    value: core.dominantCategory?.displayName ?? "—",
                    color: core.dominantCategory.map { toneColor($0) } ?? .gray
                )
            }
        }
    }

    private func statCard(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - 情绪分布

    private var distributionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("情绪分布", systemImage: "chart.pie")
                .font(.headline)

            let maxCount = max(1, categories.map { core.count(for: $0) }.max() ?? 1)
            VStack(spacing: 8) {
                ForEach(categories) { category in
                    distributionRow(category: category, count: core.count(for: category), maxCount: maxCount)
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
        }
    }

    private func distributionRow(category: EmotionToneCategory, count: Int, maxCount: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: category.symbolName)
                .foregroundStyle(toneColor(category))
                .frame(width: 20)
            Text(category.displayName)
                .font(.subheadline)
                .frame(width: 42, alignment: .leading)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(toneColor(category).opacity(0.15))
                    Capsule()
                        .fill(toneColor(category))
                        .frame(width: geometry.size.width * CGFloat(count) / CGFloat(maxCount))
                }
            }
            .frame(height: 10)
            Text("\(count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)
        }
        .animation(.easeOut(duration: 0.35), value: count)
    }

    // MARK: - 历史趋势

    private var trendSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("强度趋势（最近 12 次）", systemImage: "waveform.path.ecg")
                .font(.headline)

            if core.trendPoints.isEmpty {
                Text("暂无趋势数据，多分析几次即可看到变化。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )
            } else {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(core.trendPoints) { point in
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(toneColor(point.category))
                                .frame(width: 16, height: max(6, CGFloat(point.intensity) * 70))
                            Text(shortDate(point.date))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(height: 112, alignment: .bottom)
                .frame(maxWidth: .infinity)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                )
            }
        }
    }

    // MARK: - 历史记录（筛选 / 收藏 / 删除 / 载入）

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("分析历史", systemImage: "clock")
                    .font(.headline)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        core.favoriteOnly.toggle()
                    }
                } label: {
                    Image(systemName: core.favoriteOnly ? "star.fill" : "star")
                        .foregroundStyle(core.favoriteOnly ? .yellow : .secondary)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("只看收藏")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "全部", category: nil)
                    ForEach(categories) { category in
                        filterChip(title: category.displayName, category: category)
                    }
                }
            }

            if core.filteredRecords.isEmpty {
                Text("没有符合条件的记录。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )
            } else {
                VStack(spacing: 8) {
                    ForEach(core.filteredRecords) { record in
                        historyRow(record)
                    }
                }
            }
        }
    }

    private func filterChip(title: String, category: EmotionToneCategory?) -> some View {
        let isSelected = core.categoryFilter == category
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                core.categoryFilter = category
            }
        } label: {
            HStack(spacing: 5) {
                if let category = category {
                    Circle()
                        .fill(toneColor(category))
                        .frame(width: 8, height: 8)
                }
                Text(title)
                    .font(.caption)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color(uiColor: .secondarySystemGroupedBackground))
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func historyRow(_ record: EmotionToneRecord) -> some View {
        HStack(spacing: 10) {
            But                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        core.toggleFavorite(record)
                    }
                } label: {
                Image(systemName: record.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(record.isFavorite ? .yellow : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(record.isFavorite ? "取消收藏" : "收藏")

            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    core.loadResult(from: record)
                }
            } label: {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(toneGradient(record.result.category))
                        .frame(width: 6, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.result.category.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(detailDate(record.date)) · \(record.result.textLength) 字 · \(record.result.intensityPercent)%")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                core.deleteRecord(record)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.red.opacity(0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除记录")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - 工具

    private func toneColor(_ category: EmotionToneCategory) -> Color {
        Color(emotionToneHex: category.primaryHex)
    }

    private func toneGradient(_ category: EmotionToneCategory) -> LinearGradient {
        LinearGradient(
            colors: [
                Color(emotionToneHex: category.primaryHex),
                Color(emotionToneHex: category.secondaryHex)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d"
        return formatter.string(from: date)
    }

    private func detailDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 十六进制颜色（唯一前缀，避免与其他模块 Color(hex:) 冲突）

private extension Color {
    init(emotionToneHex: String) {
        let sanitized = emotionToneHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: sanitized).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }
}
