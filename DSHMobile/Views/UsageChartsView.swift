//
//  UsageChartsView.swift
//  DSHMobile
//
//  用量可视化主视图：Swift Charts（系统框架，iOS 16+）。
//  - 折线：输入 / 输出 token 随时间趋势
//  - 柱状：估算费用随时间趋势
//  - 扇区：按模型 token 分布（甜甜圈）
//  主题色取自 @Environment(\.appTheme)，与 AppTheme 联动。
//

import SwiftUI
import Charts

@MainActor
struct UsageChartsView: View {
    @Environment(\.appTheme) private var theme
    @StateObject private var history = UsageHistoryService.shared
    @State private var days: Int = 7

    private var daily: [DailyUsagePoint] { history.dailySeries(days: days) }
    private var slices: [ModelUsageSlice] { history.modelBreakdown(days: days) }
    private var totalTokens: Int { daily.reduce(0) { $0 + $1.totalTokens } }
    private var totalCost: Double { daily.reduce(0) { $0 + $1.cost } }

    private struct ColoredSlice: Identifiable {
        let id: String
        let slice: ModelUsageSlice
        let color: Color
    }

    private var coloredSlices: [ColoredSlice] {
        let palette = UsageChartPalette.colors(for: theme)
        return slices.enumerated().map { offset, slice in
            ColoredSlice(id: slice.id, slice: slice, color: palette[offset % max(palette.count, 1)])
        }
    }

    var body: some View {
        List {
            Section("时间范围") {
                Picker("范围", selection: $days) {
                    Text("7 天").tag(7)
                    Text("14 天").tag(14)
                    Text("30 天").tag(30)
                }
                .pickerStyle(.segmented)
            }

            Section("汇总") {
                LabeledContent("总 token", value: "\(totalTokens)")
                LabeledContent("估算费用", value: String(format: "%.4f", totalCost))
            }

            Section("Token 趋势（输入 / 输出）") {
                Chart {
                    ForEach(daily, id: \.dayKey) { p in
                        LineMark(
                            x: .value("日期", p.label),
                            y: .value("token", p.inputTokens)
                        )
                        .foregroundStyle(theme.accent)
                    }
                    ForEach(daily, id: \.dayKey) { p in
                        LineMark(
                            x: .value("日期", p.label),
                            y: .value("token", p.outputTokens)
                        )
                        .foregroundStyle(theme.glowB)
                    }
                }
                .chartXAxisLabel("日期")
                .chartYAxisLabel("token")
                .frame(height: 220)

                legend
            }

            Section("费用趋势（估算）") {
                Chart {
                    ForEach(daily, id: \.dayKey) { p in
                        BarMark(
                            x: .value("日期", p.label),
                            y: .value("费用", p.cost)
                        )
                        .foregroundStyle(theme.accent.opacity(0.85))
                    }
                }
                .chartXAxisLabel("日期")
                .chartYAxisLabel("费用")
                .frame(height: 180)
            }

            Section("按模型分布") {
                if slices.isEmpty {
                    Text("暂无用量数据。完成一次请求后即可看到图表。")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Chart {
                        ForEach(coloredSlices) { item in
                            SectorMark(
                                angle: .value("token", item.slice.tokens),
                                innerRadius: .ratio(0.52),
                                angularInset: 1
                            )
                            .foregroundStyle(item.color)
                        }
                    }
                    .chartLegend(.hidden)
                    .frame(height: 220)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))], alignment: .leading, spacing: 6) {
                        ForEach(coloredSlices) { item in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(item.color)
                                    .frame(width: 8, height: 8)
                                Text("\(item.slice.model) · \(item.slice.tokens)")
                                    .font(.caption2)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }

            Section {
                Button("清空本地用量历史", role: .destructive) { history.reset() }
            }
        }
        .navigationTitle("用量图表")
    }

    private var legend: some View {
        HStack(spacing: 16) {
            HStack(spacing: 5) {
                Circle().fill(theme.accent).frame(width: 8, height: 8)
                Text("输入 token")
            }
            HStack(spacing: 5) {
                Circle().fill(theme.glowB).frame(width: 8, height: 8)
                Text("输出 token")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}
