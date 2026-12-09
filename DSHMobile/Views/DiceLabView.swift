import Foundation
import SwiftUI

/// 骰子物理模拟器界面：3D 风格骰子展示、翻滚动画、配置、统计与历史
struct DiceLabView: View {
    @StateObject private var core = DiceLabCore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    diceStage
                    controlsSection
                    totalSection
                    distributionSection
                    historySection
                    fairnessSection
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("骰子物理模拟器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") {
                        core.clearHistory()
                    }
                    .disabled(core.history.isEmpty)
                }
            }
            .onDisappear {
                core.cancelRolling()
            }
        }
    }

    // MARK: - 骰子展示区

    private var diceStage: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.08, green: 0.31, blue: 0.25),
                                Color(red: 0.03, green: 0.15, blue: 0.13)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: .black.opacity(0.22), radius: 12, x: 0, y: 8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )

                VStack(spacing: 16) {
                    Text(core.isRolling ? "骰子翻滚中…" : "点击下方按钮投掷")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.75))

                    diceGrid
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 210)

            rollButton
        }
    }

    /// 骰子网格：随数量自适应排布
    private var diceGrid: some View {
        HStack(spacing: 10) {
            ForEach(0..<core.diceCount, id: \.self) { index in
                dieCard(index: index)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// 单颗骰子的 3D 风格卡片
    private func dieCard(index: Int) -> some View {
        let value = index < core.displayValues.count ? core.displayValues[index] : 0
        return ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(
                    LinearGradient(
                        colors: [.white, Color(.systemGray5)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.7), lineWidth: 1.5)
            Text(value == 0 ? "?" : "\(value)")
                .font(.system(size: dieFontSize, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.primary)
        }
        .frame(width: dieSideLength, height: dieSideLength)
        .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 5)
        .scaleEffect(core.rollScale)
        .rotation3DEffect(
            .degrees(core.isRolling ? core.spinAngle : 0),
            axis: (x: 1, y: 1, z: 0)
        )
        .animation(nil, value: core.spinAngle)
    }

    /// 骰子卡片边长
    private var dieSideLength: CGFloat {
        switch core.diceCount {
        case 1, 2: return 82
        case 3: return 70
        case 4: return 62
        default: return 54
        }
    }

    /// 骰子点数字号
    private var dieFontSize: CGFloat {
        switch core.diceCount {
        case 1, 2: return 40
        case 3: return 36
        case 4: return 32
        default: return 28
        }
    }

    /// 投掷按钮
    private var rollButton: some View {
        Button {
            core.roll()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: core.isRolling ? "dice" : "dice.fill")
                Text(core.isRolling ? "正在翻滚…" : "投掷 \(core.diceCount) 颗 d\(core.diceType.faceCount)")
                    .fontWeight(.semibold)
            }
            .font(.headline)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                LinearGradient(
                    colors: [Color.orange, Color.orange.opacity(0.72)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .cornerRadius(16)
            .shadow(color: .orange.opacity(0.35), radius: 10, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .disabled(core.isRolling)
        .opacity(core.isRolling ? 0.7 : 1)
    }

    // MARK: - 配置区

    private var controlsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("投掷设置", systemImage: "slider.horizontal.3")

            VStack(alignment: .leading, spacing: 8) {
                Text("骰子数量：\(core.diceCount) 颗")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Picker(
                    "骰子数量",
                    selection: Binding(
                        get: { core.diceCount },
                        set: { core.setDiceCount($0) }
                    )
                ) {
                    ForEach(1...5, id: \.self) { number in
                        Text("\(number)").tag(number)
                    }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("骰子面数")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible()), count: 3),
                    spacing: 8
                ) {
                    ForEach(DLDiceType.allCases) { type in
                        faceTypeButton(type)
                    }
                }
            }
        }
        .padding(16)
        .background(cardBackground)
        .disabled(core.isRolling)
    }

    private func faceTypeButton(_ type: DLDiceType) -> some View {
        let selected = core.diceType == type
        return Button {
            core.setDiceType(type)
        } label: {
            VStack(spacing: 2) {
                Text(type.rawValue)
                    .font(.headline)
                    .monospacedDigit()
                Text(type.shapeName)
                    .font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.18) : Color(.systemBackground))
            )
            .foregroundColor(selected ? .accentColor : .primary)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 总点数统计

    private var totalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("点数统计", systemImage: "sum")

            HStack(alignment: .firstTextBaseline) {
                Text("本次总点数")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
                Text(core.isRolling ? "…" : "\(core.lastTotal)")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.orange)
            }

            Divider()

            HStack(spacing: 0) {
                statCell(title: "投掷次数", value: "\(core.totalRollCount)")
                statCell(title: "累计点数", value: "\(core.currentTotalPoints)")
                statCell(title: "平均每骰", value: String(format: "%.2f", core.averagePerDie))
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private func statCell(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 点数分布（自绘柱状图）

    private var distributionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("点数分布（d\(core.diceType.faceCount)）", systemImage: "chart.bar.fill")

            if core.totalRollCount == 0 {
                Text("尚无投掷数据，投掷后这里会显示各点数出现的次数。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 130, alignment: .center)
            } else {
                GeometryReader { geometry in
                    let distribution = core.distribution
                    let maxCount = distribution.values.max() ?? 1
                    let availableHeight = max(0, geometry.size.height - 26)

                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(1...core.diceType.faceCount, id: \.self) { face in
                            let count = distribution[face] ?? 0
                            VStack(spacing: 2) {
                                Text(count > 0 ? "\(count)" : "")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .frame(height: 14)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.accentColor, Color.accentColor.opacity(0.45)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(
                                        height: maxCount > 0
                                            ? CGFloat(count) / CGFloat(maxCount) * availableHeight
                                            : 0
                                    )
                                    .frame(maxWidth: .infinity)
                                Text("\(face)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .frame(height: 160)
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: - 历史记录

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("投掷历史", systemImage: "clock.arrow.circlepath")

            if core.history.isEmpty {
                Text("还没有投掷记录。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .center)
            } else {
                ForEach(Array(core.history.prefix(12))) { record in
                    historyRow(record)
                }
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    private func historyRow(_ record: DLRollRecord) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.accentColor.opacity(0.12))
                Text("d\(record.faceCount)")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.accentColor)
            }
            .frame(width: 40, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(record.valuesText)
                    .font(.subheadline)
                    .monospacedDigit()
                    .lineLimit(1)
                Text(record.timeText)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            Spacer()

            Text("=\(record.total)")
                .font(.headline)
                .monospacedDigit()
                .foregroundColor(.orange)
        }
        .padding(.vertical, 6)
    }

    // MARK: - 公平性说明

    private var fairnessSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("公平性说明", systemImage: "scales")
            Text("每种骰子的各个面在几何上完全对称，理论上每个面出现的概率相同，均为 1/\(core.diceType.faceCount)。本模拟器使用系统安全随机源独立抽取每一颗骰子，每次投掷互不干扰；因此随着投掷次数增加，实际分布会逐步趋近均匀分布。")
                .font(.subheadline)
                .foregroundColor(.secondary)

            if core.totalRollCount > 0 {
                HStack(spacing: 18) {
                    Label(
                        "理论均值 \(String(format: "%.1f", core.expectedValue))",
                        systemImage: "equal"
                    )
                    Label(
                        "实测均值 \(String(format: "%.2f", core.averagePerDie))",
                        systemImage: "chart.bar"
                    )
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .background(cardBackground)
    }

    // MARK: - 通用组件

    private func sectionTitle(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundColor(.accentColor)
            Text(title)
                .font(.headline)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 18)
            .fill(Color(.secondarySystemBackground))
    }
}
