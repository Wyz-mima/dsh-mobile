//
//  BudgetRingView.swift
//  DSHMobile
//
//  预算环形仪表盘：
//  - 外环「今日费用 / 日上限」：进度弧按模型费用堆叠（多环堆叠的核心表现）
//  - 中环「本会话费用 / 会话上限」：单色
//  - 内环「今日请求 / 近 7 日均值」：以 UsageHistoryService 的历史均值作参考基线
//  纯 SwiftUI Shape + trim 动画；不 import Charts，不使用任何 iOS 26 API。
//  Swift 5.9 / iOS 17+。新增文件，未修改工程原文件。
//

import SwiftUI

@MainActor
struct BudgetRingDashboardView: View {
    @Environment(\.appTheme) private var theme

    @ObservedObject private var budget = BudgetService.shared
    @ObservedObject private var history = UsageHistoryService.shared

    /// 只展示一个 profile 的预算桶；默认值即 BudgetService 的虚拟桶。
    /// 自定义 init 只有单个参数，按声明顺序传入即可。
    let profileID: UUID

    /// 外环模型占比的统计窗口（天）。切换窗口会触发环形重绘与重新填充动画。
    @State private var windowDays: Int = 1

    /// 揭示比例 0...1，由 onAppear / 窗口切换驱动。
    @State private var reveal: CGFloat = 0

    init(profileID: UUID = BudgetService.defaultProfileID) {
        self.profileID = profileID
    }

    // MARK: - 数据聚合

    private var dailyUsage: BudgetUsage { budget.daily[profileID] ?? BudgetUsage() }
    private var sessionUsage: BudgetUsage { budget.session[profileID] ?? BudgetUsage() }
    private var rule: BudgetRule { budget.rule(for: profileID) }

    private var dailyCost: Double { rule.cost(of: dailyUsage) }
    private var sessionCost: Double { rule.cost(of: sessionUsage) }

    /// 模型段的权重：有单价时用费用，否则退化为 token，保证零配置也有堆叠效果。
    private var modelSegments: [BudgetRingSegment] {
        let palette = UsageChartPalette.colors(for: theme)
        return history.modelBreakdown(days: windowDays).enumerated().map { offset, slice in
            let weight = slice.cost > 0 ? slice.cost : Double(slice.tokens)
            return BudgetRingSegment(
                id: slice.id,
                value: weight,
                color: palette[offset % max(palette.count, 1)]
            )
        }
    }

    /// 近 7 日日均请求，作为内环参考基线。
    private var averageRequests: Double {
        let series = history.dailySeries(days: 7)
        guard !series.isEmpty else { return 0 }
        return Double(series.reduce(0) { $0 + $1.requests }) / Double(series.count)
    }

    private var metrics: [BudgetRingMetric] {
        let palette = UsageChartPalette.colors(for: theme)
        let dailyFraction: Double? = rule.dailyCostLimit > 0 ? dailyCost / rule.dailyCostLimit : nil
        let sessionFraction: Double? = rule.sessionCostLimit > 0 ? sessionCost / rule.sessionCostLimit : nil
        let requestFraction: Double? = averageRequests > 0
            ? Double(dailyUsage.requests) / averageRequests : nil

        return [
            BudgetRingMetric(
                id: "daily",
                title: "今日费用",
                valueText: BudgetRingFormat.money(dailyCost),
                limitText: rule.dailyCostLimit > 0
                    ? "/ \(BudgetRingFormat.money(rule.dailyCostLimit))" : "/ 不限",
                fraction: dailyFraction,
                isOverLimit: dailyFraction.map { $0 > 1 } ?? false,
                segments: modelSegments,
                tint: palette[0]
            ),
            BudgetRingMetric(
                id: "session",
                title: "本会话费用",
                valueText: BudgetRingFormat.money(sessionCost),
                limitText: rule.sessionCostLimit > 0
                    ? "/ \(BudgetRingFormat.money(rule.sessionCostLimit))" : "/ 不限",
                fraction: sessionFraction,
                isOverLimit: sessionFraction.map { $0 > 1 } ?? false,
                segments: [],
                tint: palette[1]
            ),
            BudgetRingMetric(
                id: "requests",
                title: "今日请求",
                valueText: "\(dailyUsage.requests)",
                limitText: "/ 7日均 \(String(format: "%.1f", averageRequests))",
                fraction: requestFraction,
                isOverLimit: false,
                segments: [],
                tint: palette[2]
            )
        ]
    }

    // MARK: - 动画

    private func replayAnimation() {
        reveal = 0
        withAnimation(.easeOut(duration: 0.85)) {
            reveal = 1
        }
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("预算完成度").font(.title3.bold())

                BudgetRingChart(metrics: metrics, theme: theme, reveal: reveal)
                    .frame(height: 240)
                    .onAppear { replayAnimation() }
                    .id(windowDays)   // 窗口变化时重建子树，onAppear 再次触发填充动画

                Picker("模型占比窗口", selection: $windowDays) {
                    Text("今日").tag(1)
                    Text("近 7 天").tag(7)
                    Text("近 30 天").tag(30)
                }
                .pickerStyle(.segmented)

                VStack(spacing: 10) {
                    ForEach(metrics) { metric in
                        BudgetRingLegendRow(metric: metric)
                    }
                }

                modelShareList

                Text("token 与费用均为本机估算；「不限」表示未设上限，此时用较淡的整圈展示模型占比。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("预算环形图")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var modelShareList: some View {
        let palette = UsageChartPalette.colors(for: theme)
        let slices = history.modelBreakdown(days: windowDays)
        let total = max(slices.reduce(0.0) { $0 + ($1.cost > 0 ? $1.cost : Double($1.tokens)) }, 1)

        return VStack(alignment: .leading, spacing: 8) {
            Text("模型占比（窗口 \(windowDays) 天）").font(.headline)
            if slices.isEmpty {
                Text("暂无用量数据。完成一次请求后，外环会按模型分段。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(slices.indices, id: \.self) { index in
                    let slice = slices[index]
                    let weight = slice.cost > 0 ? slice.cost : Double(slice.tokens)
                    HStack(spacing: 8) {
                        Circle()
                            .fill(palette[index % max(palette.count, 1)])
                            .frame(width: 8, height: 8)
                        Text(slice.model).font(.caption).lineLimit(1)
                        Spacer()
                        Text(String(format: "%.0f%%", weight / total * 100))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: - 同心多环

/// 只做布局与中心标签，每一圈交给独立的 BudgetRingRow，避免超大 body 类型检查。
private struct BudgetRingChart: View {
    let metrics: [BudgetRingMetric]
    let theme: AppTheme
    let reveal: CGFloat

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let outerRadius = max(20, side / 2 - 6)
            let ringWidth = max(8, side * 0.085)
            let gap = ringWidth + 6

            ZStack {
                ForEach(metrics.indices, id: \.self) { index in
                    let radius = outerRadius - CGFloat(index) * gap
                    let frame = CGRect(
                        x: (geo.size.width - 2 * radius) / 2,
                        y: (geo.size.height - 2 * radius) / 2,
                        width: 2 * radius,
                        height: 2 * radius
                    )
                    BudgetRingRow(
                        metric: metrics[index],
                        frame: frame,
                        lineWidth: ringWidth,
                        reveal: reveal
                    )
                }

                VStack(spacing: 2) {
                    Text(metrics.first?.valueText ?? "—")
                        .font(.system(size: 22, weight: .bold, design: .monospaced))
                        .foregroundStyle(
                            metrics.first?.isOverLimit == true ? Color.red : theme.accent
                        )
                    Text(metrics.first?.title ?? "")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// 单圈：暗色轨道 + 进度弧（可分段堆叠）+ trim 揭示动画。
private struct BudgetRingRow: View {
    let metric: BudgetRingMetric
    let frame: CGRect
    let lineWidth: CGFloat
    let reveal: CGFloat

    /// 无限额时用整圈展示模型占比；有限额时只画到进度处。
    private var displaySlices: [BudgetRingSlice] {
        let fraction = metric.fraction ?? 1
        return BudgetRingGeometry.slices(segments: metric.segments, fraction: fraction)
    }

    private var arcOpacity: Double { metric.fraction == nil ? 0.5 : 0.92 }

    var body: some View {
        ZStack {
            BudgetRingArc(
                startAngle: .degrees(-90),
                endAngle: .degrees(270),
                lineWidth: lineWidth
            )
            .stroke(
                Color.secondary.opacity(0.15),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
            )
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)

            if !displaySlices.isEmpty {
                ForEach(displaySlices) { slice in
                    BudgetRingArc(
                        startAngle: .degrees(slice.start),
                        endAngle: .degrees(slice.end),
                        lineWidth: lineWidth
                    )
                    .trim(from: 0, to: reveal)
                    .stroke(
                        slice.color.opacity(arcOpacity),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
                    )
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                }
            } else if let fraction = metric.fraction {
                singleArc(fraction: fraction, color: metric.tint)
            } else {
                // 无限额且无模型数据：暗色完整环，不给进度语义
                BudgetRingArc(
                    startAngle: .degrees(-90),
                    endAngle: .degrees(270),
                    lineWidth: lineWidth
                )
                .trim(from: 0, to: reveal)
                .stroke(
                    metric.tint.opacity(0.3),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
                )
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
            }
        }
    }

    private func singleArc(fraction: Double, color: Color) -> some View {
        BudgetRingArc(
            startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * min(max(fraction, 0), 1)),
            lineWidth: lineWidth
        )
        .trim(from: 0, to: reveal)
        .stroke(
            color.opacity(0.92),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
        )
        .frame(width: frame.width, height: frame.height)
        .position(x: frame.midX, y: frame.midY)
    }
}

// MARK: - 图例行

private struct BudgetRingLegendRow: View {
    let metric: BudgetRingMetric

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(metric.tint)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(metric.title).font(.subheadline)
                    Spacer()
                    Text(metric.valueText)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(metric.isOverLimit ? Color.red : Color.primary)
                }
                HStack {
                    Text(metric.limitText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(BudgetRingFormat.percent(metric.fraction))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}
