import Foundation
import SwiftUI

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型；使用 ff_ 前缀防止命名冲突。
extension Color {
    init(ff_hex: String) {
        let cleaned = ff_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 页签

/// 主界面的四个页签。
enum FocusForestTab: String, CaseIterable, Identifiable {
    case timer = "timer"
    case forest = "forest"
    case badges = "badges"
    case stats = "stats"

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .timer: return "专注"
        case .forest: return "森林"
        case .badges: return "成就"
        case .stats: return "图鉴"
        }
    }
}

// MARK: - 进度环

/// 纯形状绘制的进度环，Canvas 内不绘制任何文字。
struct FocusForestRing: View {
    let progress: Double

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
            let radius = max(min(size.width, size.height) / 2.0 - 10.0, 1.0)
            var track = Path()
            track.addArc(center: center,
                         radius: radius,
                         startAngle: .degrees(0),
                         endAngle: .degrees(360),
                         clockwise: false)
            context.stroke(track, with: .color(Color.gray.opacity(0.22)), lineWidth: 10)
            let value = min(max(progress, 0.0), 1.0)
            if value > 0 {
                var arc = Path()
                arc.addArc(center: center,
                           radius: radius,
                           startAngle: .degrees(-90),
                           endAngle: .degrees(-90 + 360 * value),
                           clockwise: false)
                context.stroke(arc, with: .color(Color(ff_hex: "#2E8B57")), lineWidth: 10)
            }
        }
    }
}

// MARK: - 柱状图

/// 近 7 天专注时长柱状图。Canvas 仅绘制圆角柱形，横轴文字由外部 Text 叠加。
struct FocusForestBarChart: View {
    let points: [FocusForestDayPoint]
    private let spacing: CGFloat = 8

    var body: some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                let count = points.count
                guard count > 0 else { return }
                let maxValue = max(points.map { $0.minutes }.max() ?? 1, 1)
                let barWidth = max((size.width - spacing * CGFloat(count - 1)) / CGFloat(count), 1)
                for (index, point) in points.enumerated() {
                    let ratio = CGFloat(point.minutes) / CGFloat(maxValue)
                    let barHeight = max(0, ratio * (size.height - 2))
                    let x = CGFloat(index) * (barWidth + spacing)
                    let y = size.height - barHeight
                    let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
                    let path = Path(roundedRect: rect, cornerRadius: 4)
                    let fill: Color = point.minutes > 0
                        ? Color(ff_hex: "#2E8B57")
                        : Color.gray.opacity(0.22)
                    context.fill(path, with: .color(fill))
                }
            }
            HStack(spacing: spacing) {
                ForEach(points) { point in
                    Text(point.label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - 主视图

/// 番茄森林入口，可无参初始化：FocusForestView()。
struct FocusForestView: View {
    @StateObject private var core = FocusForestCore()
    @State private var tab: FocusForestTab = .timer
    @State private var confirmingAbandon = false
    @State private var confirmingReset = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("页签", selection: $tab) {
                    ForEach(FocusForestTab.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                content
            }
            .navigationTitle("番茄森林")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        confirmingReset = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
            .alert("放弃本轮专注？", isPresented: $confirmingAbandon) {
                Button("继续专注", role: .cancel) {}
                Button("放弃并留下枯木", role: .destructive) {
                    core.abandon()
                }
            } message: {
                Text("本轮不会计入有效专注时长，森林里会多出一截枯木 🪵。")
            }
            .alert("清空森林", isPresented: $confirmingReset) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.resetAll()
                }
            } message: {
                Text("将删除所有树木与已解锁徽章，此操作不可撤销。")
            }
        }
    }

    // MARK: 内容分发

    @ViewBuilder
    private var content: some View {
        if tab == .timer {
            timerPane
        } else if tab == .forest {
            forestPane
        } else if tab == .badges {
            badgesPane
        } else {
            statsPane
        }
    }

    // MARK: 专注计时页

    private var timerPane: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    FocusForestRing(progress: core.progressFraction)
                        .frame(width: 220, height: 220)
                    VStack(spacing: 4) {
                        Text(core.timeText)
                            .font(.system(size: 46, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(core.isRunning ? (core.isPaused ? "已暂停" : "专注中") : "准备开始")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("单轮时长")
                        .font(.subheadline.weight(.medium))
                    Picker("单轮时长", selection: Binding(
                        get: { return core.store.durationMinutes },
                        set: { core.setDurationMinutes($0) }
                    )) {
                        ForEach(core.durationOptions, id: \.self) { minutes in
                            Text("\(minutes) 分钟").tag(minutes)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(core.isRunning)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)

                HStack(spacing: 14) {
                    if !core.isRunning {
                        Button {
                            core.start()
                        } label: {
                            Label("开始专注", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    } else if core.isPaused {
                        Button {
                            core.resume()
                        } label: {
                            Label("继续", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button {
                            core.pause()
                        } label: {
                            Label("暂停", systemImage: "pause.fill")
                        }
                        .buttonStyle(.bordered)
                    }

                    Button(role: .destructive) {
                        confirmingAbandon = true
                    } label: {
                        Label("放弃", systemImage: "xmark.circle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!core.isRunning)
                }

                Text("完整完成一轮即可种下一棵树；放弃则留下一截枯木 🪵。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            .padding(.vertical, 20)
        }
    }

    // MARK: 森林页

    private var forestPane: some View {
        let summary = core.stats()
        let groups = core.forestGroups()
        return ScrollView {
            LazyVStack(spacing: 16) {
                summaryCard(summary)
                if groups.isEmpty {
                    emptyForest
                } else {
                    ForEach(groups) { group in
                        daySection(group)
                    }
                }
            }
            .padding()
        }
    }

    /// 森林概览卡片。
    private func summaryCard(_ summary: FocusForestStats) -> some View {
        HStack(spacing: 0) {
            metricColumn(title: "累计专注", value: durationText(summary.totalFocusMinutes))
            Divider().frame(height: 36)
            metricColumn(title: "树木数量", value: "\(summary.treeCount) 棵")
            Divider().frame(height: 36)
            metricColumn(title: "连续天数", value: "\(summary.streakDays) 天")
        }
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(ff_hex: "#2E8B57").opacity(0.10))
        )
    }

    /// 概览中的单列指标。
    private func metricColumn(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// 某一天的树木网格。
    private func daySection(_ group: FocusForestDayGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(group.title)
                    .font(.headline)
                Spacer()
                Text("\(group.trees.count) 棵 · \(durationText(group.totalMinutes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                ForEach(group.trees) { tree in
                    treeCell(tree)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 单棵树卡片。
    private func treeCell(_ tree: FocusForestTree) -> some View {
        VStack(spacing: 2) {
            Text(tree.emoji)
                .font(.system(size: 32))
            Text(tree.isCompleted ? tree.subtitle : "已放弃")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 70)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(tree.isCompleted
                      ? Color(ff_hex: "#2E8B57").opacity(0.12)
                      : Color.gray.opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(tree.isCompleted
                        ? Color(ff_hex: "#2E8B57").opacity(0.30)
                        : Color.gray.opacity(0.30),
                        lineWidth: 1)
        )
    }

    /// 空森林占位。
    private var emptyForest: some View {
        VStack(spacing: 10) {
            Image(systemName: "leaf")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("森林还是空的")
                .font(.headline)
            Text("到「专注」页完成一轮计时，种下第一棵树")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    // MARK: 成就页

    private var badgesPane: some View {
        let summary = core.stats()
        let unlocked = core.unlockedBadgeSet()
        return List {
            Section {
                ForEach(FocusForestBadge.allCases) { badge in
                    badgeRow(badge, stats: summary, unlocked: unlocked)
                }
            } header: {
                Text("成就徽章")
            } footer: {
                Text("达成条件后自动解锁，解锁进度保存在本机。")
            }
        }
    }

    /// 单个徽章行。
    private func badgeRow(_ badge: FocusForestBadge,
                          stats: FocusForestStats,
                          unlocked: Set<String>) -> some View {
        let isUnlocked = unlocked.contains(badge.rawValue)
        return HStack(spacing: 12) {
            Image(systemName: badge.symbol)
                .font(.title2)
                .foregroundStyle(isUnlocked ? Color.yellow : Color.gray)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(badge.name)
                    .font(.subheadline.weight(.semibold))
                Text(badge.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: badge.progress(stats))
                    .tint(isUnlocked ? Color.green : Color.gray)
            }
            Spacer(minLength: 0)
            if isUnlocked {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: 图鉴与统计页

    private var statsPane: some View {
        let counts = core.speciesCounts()
        let points = core.weeklyPoints()
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("树种图鉴")
                        .font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 10)], spacing: 10) {
                        ForEach(FocusForestSpecies.allCases) { species in
                            speciesCard(species, count: counts[species.rawValue] ?? 0)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("近 7 天专注时长")
                        .font(.headline)
                    FocusForestBarChart(points: points)
                        .frame(height: 160)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    /// 图鉴中的树种卡片。
    private func speciesCard(_ species: FocusForestSpecies, count: Int) -> some View {
        VStack(spacing: 4) {
            Text(count > 0 ? species.emoji : "❓")
                .font(.system(size: 30))
                .opacity(count > 0 ? 1.0 : 0.45)
            Text(species.displayName)
                .font(.caption2)
            Text("\(count) 棵")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 84)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(ff_hex: species.colorHex).opacity(count > 0 ? 0.14 : 0.05))
        )
    }

    // MARK: 工具

    /// 把分钟数格式化为简短时长文案。
    private func durationText(_ minutes: Int) -> String {
        if minutes < 60 {
            return "\(minutes) 分"
        }
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }
}
