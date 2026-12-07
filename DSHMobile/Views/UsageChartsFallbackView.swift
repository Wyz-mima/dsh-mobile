//
//  UsageChartsFallbackView.swift
//  DSHMobile
//
//  纯 SwiftUI 兜底：不 import Charts，用 Path / GeometryReader 自绘柱、折线、扇区。
//  与 UsageChartsView 共用同一份数据（UsageHistoryService 聚合结果）。
//  若云编译环境缺少 Charts module 或需兼容 iOS 16 以下，接入本文件替代 UsageChartsView。
//

import SwiftUI

@MainActor
struct UsageChartsFallbackView: View {
    @Environment(\.appTheme) private var theme
    @StateObject private var history = UsageHistoryService.shared
    @State private var days: Int = 7

    private var daily: [DailyUsagePoint] { history.dailySeries(days: days) }
    private var slices: [ModelUsageSlice] { history.modelBreakdown(days: days) }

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

            Section("Token 趋势") {
                UsageLineChartFallback(
                    series: [
                        (theme.accent, daily.map { UsageDatum(label: $0.label, value: Double($0.inputTokens)) }),
                        (theme.glowB, daily.map { UsageDatum(label: $0.label, value: Double($0.outputTokens)) })
                    ]
                )
                .frame(height: 200)
            }

            Section("费用趋势") {
                UsageBarChartFallback(
                    data: daily.map { UsageDatum(label: $0.label, value: $0.cost) },
                    color: theme.accent
                )
                .frame(height: 160)
            }

            Section("按模型分布") {
                if slices.isEmpty {
                    Text("暂无用量数据。").font(.caption).foregroundStyle(.secondary)
                } else {
                    UsagePieChartFallback(
                        slices: slices,
                        palette: UsageChartPalette.colors(for: theme)
                    )
                    .frame(height: 200)
                }
            }
        }
        .navigationTitle("用量图表（兼容版）")
    }
}

// MARK: - 柱状（Path 自绘）

@MainActor
struct UsageBarChartFallback: View {
    let data: [UsageDatum]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let maxValue = max(data.map(\.value).max() ?? 0, 0.0001)
            let slot = geo.size.width / CGFloat(max(data.count, 1))
            let barWidth = max(2, slot - 2)
            Path { path in
                for (i, d) in data.enumerated() {
                    let h = geo.size.height * CGFloat(min(max(d.value / maxValue, 0), 1))
                    let x = CGFloat(i) * slot + 1
                    path.addRect(CGRect(x: x, y: geo.size.height - h, width: barWidth, height: h))
                }
            }
            .fill(color.opacity(0.85))
        }
    }
}

// MARK: - 折线（Path 自绘）

@MainActor
struct UsageLineChartFallback: View {
    let series: [(Color, [UsageDatum])]

    var body: some View {
        GeometryReader { geo in
            let all = series.flatMap { $0.1 }
            let maxValue = max(all.map(\.value).max() ?? 0, 0.0001)
            ZStack {
                ForEach(0..<series.count, id: \.self) { si in
                    Path { path in
                        let points = series[si].1
                        guard !points.isEmpty else { return }
                        let step = geo.size.width / CGFloat(max(points.count - 1, 1))
                        for (i, d) in points.enumerated() {
                            let x = CGFloat(i) * step
                            let y = geo.size.height - geo.size.height * CGFloat(min(max(d.value / maxValue, 0), 1))
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(series[si].0, lineWidth: 2)
                }
            }
        }
    }
}

// MARK: - 扇区（Path 自绘）

@MainActor
struct UsagePieChartFallback: View {
    private struct PieArc: Identifiable {
        let id = UUID()
        var start: Double
        var end: Double
        var slice: ModelUsageSlice
        var colorIndex: Int
    }

    let slices: [ModelUsageSlice]
    let palette: [Color]

    private var arcs: [PieArc] {
        let total = max(slices.reduce(0) { $0 + $1.tokens }, 1)
        var start = -90.0
        var result: [PieArc] = []
        for (index, slice) in slices.enumerated() {
            let span = 360.0 * Double(slice.tokens) / Double(total)
            result.append(PieArc(start: start, end: start + span, slice: slice, colorIndex: index))
            start += span
        }
        return result
    }

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = max(1, min(geo.size.width, geo.size.height) / 2 - 4)
            ZStack {
                ForEach(arcs) { arc in
                    Path { path in
                        path.addArc(center: center, radius: radius,
                                    startAngle: .degrees(arc.start),
                                    endAngle: .degrees(arc.end),
                                    clockwise: false)
                        path.addLine(to: center)
                        path.closeSubpath()
                    }
                    .fill(palette[arc.colorIndex % max(palette.count, 1)].opacity(0.9))
                }
            }
        }
    }
}
