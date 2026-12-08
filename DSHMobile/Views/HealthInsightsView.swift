//
//  HealthInsightsView.swift
//  DSHMobile
//
//  HealthKit 健康数据洞察（round4 / health_insights）。
//  独立 .sheet 呈现：NavigationStack + 完成按钮；近 7 天步数 / 心率 / 睡眠。
//  仅 SwiftUI / Foundation / HealthKit / Charts；iOS 17+，Swift 5.9，无 iOS 26 API。
//

import SwiftUI
import HealthKit
import Charts

enum HealthInsMetric: String, CaseIterable, Identifiable, Hashable {
    case steps = "步数", heartRate = "心率", sleep = "睡眠"
    var id: String { rawValue }
    var title: String { rawValue }
    var unitLabel: String {
        switch self {
        case .steps: return "步"
        case .heartRate: return "次/分"
        case .sleep: return "小时"
        }
    }
    func points(from s: HealthInsSummary) -> [HealthInsDayPoint] {
        switch self {
        case .steps: return s.steps
        case .heartRate: return s.heartRate
        case .sleep: return s.sleepHours
        }
    }
    func color(accent: Color) -> Color {
        switch self {
        case .steps: return accent
        case .heartRate: return .pink
        case .sleep: return .purple
        }
    }
}

private enum HealthInsPhase: Equatable {
    case idle, loading, ready, denied, unavailable
    case failed(String)
}

@MainActor
struct HealthInsightsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    /// AI 建议注入点：闭包返回文案；传 nil 时展示占位说明。
    let adviceProvider: ((HealthInsSummary) -> String)?
    @State private var phase: HealthInsPhase = .idle
    @State private var summary = HealthInsSummary()
    @State private var selectedMetric: HealthInsMetric = .steps
    @State private var adviceText: String?

    init(adviceProvider: ((HealthInsSummary) -> String)? = nil) {
        self.adviceProvider = adviceProvider
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerSection
                    contentSection
                }.padding(16)
            }
            .background(backgroundGradient.ignoresSafeArea())
            .navigationTitle("健康洞察")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(phase == .loading)
                }
            }
            .task { if phase == .idle { await load() } }
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("近 7 天健康概览", systemImage: "heart.text.square").font(.headline).foregroundStyle(.white)
            Text("数据来自 Apple 健康，仅在本地读取与展示。").font(.caption).foregroundStyle(.white.opacity(0.6))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var contentSection: some View {
        switch phase {
        case .idle, .loading: loadingCard
        case .ready:
            if summary.hasAnyData {
                metricCards
                trendCard
                adviceCard
            } else { emptyCard }
        case .denied:
            guidanceCard("hand.raised.fill", "尚未获得健康数据授权",
                         "请前往 设置 > 隐私与安全性 > 健康，允许本 App 读取步数、心率与睡眠数据，再返回此处点击右上角刷新。")
        case .unavailable:
            guidanceCard("iphone.slash", "此设备无法读取健康数据",
                         "健康数据仅在真机可用；模拟器为空属正常现象，无需担心。")
        case .failed(let message):
            guidanceCard("exclamationmark.triangle", "读取健康数据失败", message, true)
        }
    }

    private var loadingCard: some View {
        HealthInsCard {
            HStack(spacing: 12) {
                ProgressView()
                Text("正在读取健康数据…").font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }.frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private var emptyCard: some View {
        guidanceCard("figure.walk", "暂无健康数据",
                     "真机佩戴 Apple Watch，或授权第三方健康 App 写入数据后，步数、心率与睡眠会自动同步；模拟器为空属正常现象。")
    }

    private func guidanceCard(_ image: String, _ title: String, _ message: String, _ retry: Bool = false) -> some View {
        HealthInsCard {
            VStack(spacing: 10) {
                Image(systemName: image).font(.system(size: 32)).foregroundStyle(theme.accent)
                Text(title).font(.headline).foregroundStyle(.white)
                Text(message).font(.caption).foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if retry {
                    Button("重新读取") { Task { await load() } }
                        .buttonStyle(.borderedProminent).tint(theme.accent)
                }
            }.frame(maxWidth: .infinity, minHeight: 150).padding(.vertical, 6)
        }
    }

    private var metricCards: some View {
        HStack(spacing: 10) {
            metricCard("今日步数", formattedNumber(summary.stepsToday), "步", "figure.walk", theme.accent)
            metricCard("平均心率", formattedNumber(summary.heartRateAverage), "次/分", "heart.fill", .pink)
            metricCard("睡眠时长", String(format: "%.1f", summary.sleepLastNight), "小时", "bed.double.fill", .purple)
        }
    }

    private func metricCard(_ title: String, _ value: String, _ unit: String, _ image: String, _ color: Color) -> some View {
        HealthInsCard {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: image).font(.caption2).foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1).minimumScaleFactor(0.8)
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    Text(value).font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    Text(unit).font(.caption2).foregroundStyle(.white.opacity(0.55))
                }
            }.frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
        }
    }

    private var currentPoints: [HealthInsDayPoint] { selectedMetric.points(from: summary) }
    private var metricColor: Color { selectedMetric.color(accent: theme.accent) }

    private var trendCard: some View {
        HealthInsCard {
            VStack(alignment: .leading, spacing: 10) {
                Picker("指标", selection: $selectedMetric) {
                    ForEach(HealthInsMetric.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                if currentPoints.isEmpty {
                    Text("该指标近 7 天暂无数据").font(.caption).foregroundStyle(.white.opacity(0.55))
                        .frame(maxWidth: .infinity, minHeight: 150)
                } else { trendChart }
            }
        }
    }

    @ViewBuilder
    private var trendChart: some View {
        if selectedMetric == .heartRate {
            Chart {
                ForEach(currentPoints) { p in
                    LineMark(x: .value("日期", p.weekdayLabel), y: .value("数值", p.value))
                        .foregroundStyle(metricColor)
                    PointMark(x: .value("日期", p.weekdayLabel), y: .value("数值", p.value))
                        .foregroundStyle(metricColor)
                }
            }.chartYAxisLabel(selectedMetric.unitLabel).frame(height: 180)
        } else {
            Chart {
                ForEach(currentPoints) { p in
                    BarMark(x: .value("日期", p.weekdayLabel), y: .value("数值", p.value))
                        .foregroundStyle(metricColor.opacity(0.85))
                }
            }.chartYAxisLabel(selectedMetric.unitLabel).frame(height: 180)
        }
    }

    private var adviceCard: some View {
        HealthInsCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("AI 健康建议", systemImage: "sparkles").font(.headline).foregroundStyle(.white)
                if let text = adviceText {
                    Text(text).font(.subheadline).foregroundStyle(.white.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                } else if adviceProvider != nil {
                    Button { adviceText = adviceProvider?(summary) ?? "暂时无法生成建议" } label: {
                        Label("生成个性化建议", systemImage: "wand.and.stars")
                    }.buttonStyle(.borderedProminent).tint(theme.accent)
                } else {
                    Text("接入 AI 服务后，这里会结合近 7 天数据给出个性化建议。")
                        .font(.caption).foregroundStyle(.white.opacity(0.55))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func load() async {
        guard HKHealthStore.isHealthDataAvailable() else { phase = .unavailable; return }
        phase = .loading
        let auth = await HealthInsightsService.shared.requestReadAuthorization()
        switch auth {
        case .failure(let error): phase = .failed(error.localizedDescription)
        case .success(let granted):
            guard granted else { phase = .denied; return }
            let result = await HealthInsightsService.shared.fetchSummary()
            switch result {
            case .success(let value):
                summary = value
                adviceText = nil
                phase = .ready
            case .failure(let error): phase = .failed(error.localizedDescription)
            }
        }
    }

    private func formattedNumber(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? "0"
    }

    private var backgroundGradient: some View {
        LinearGradient(colors: [Color(red: 0.04, green: 0.06, blue: 0.13),
                                Color(red: 0.08, green: 0.09, blue: 0.18), .black],
                       startPoint: .top, endPoint: .bottom)
    }
}

private struct HealthInsCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content.padding(14).background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.12), lineWidth: 1))
        )
    }
}
