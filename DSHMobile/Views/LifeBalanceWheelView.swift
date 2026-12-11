import Foundation
import SwiftUI

struct LifeBalanceWheelView: View {
    @StateObject private var core = LifeBalanceWheelCore()
    @State private var snapshotName: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    metricsPanel
                    wheelPanel
                    presetPanel
                    scoresPanel
                    diagnosisPanel
                    advicePanel
                    snapshotsPanel
                }
                .padding(16)
            }
            .navigationTitle("人生平衡轮盘")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(.systemGroupedBackground))
        }
    }

    // MARK: 指标卡
    private var metricsPanel: some View {
        HStack(spacing: 10) {
            LifeBalanceWheelMetricCard(title: "均衡度", value: core.balanceScore, tone: .blue)
            LifeBalanceWheelMetricCard(title: "达成度", value: core.fulfillmentScore, tone: .green)
            LifeBalanceWheelMetricCard(title: "平均落差", value: Int(core.averageGap.rounded()), tone: core.averageGap > 0 ? Color.orange : Color.purple)
        }
    }
    // MARK: 雷达轮盘：Canvas 只画图形，文字标签用 Text 叠加
    private var wheelPanel: some View {
        GeometryReader { geo in
            let size = geo.size
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = Self.wheelRadius(for: size)
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(LinearGradient(
                        colors: [Color.blue.opacity(0.08), Color.purple.opacity(0.05)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))

                Canvas { context, canvasSize in
                    let c = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                    let r = Self.wheelRadius(for: canvasSize)
                    for ring in 1...4 {
                        let path = Self.polygonPath(Self.vertices(center: c, radius: r, level: ring * 2))
                        context.stroke(path, with: .color(Color.secondary.opacity(0.22)), lineWidth: 1)
                    }
                    for index in 0..<LifeBalanceWheelDimension.count {
                        var spoke = Path()
                        spoke.move(to: c)
                        spoke.addLine(to: Self.point(center: c, radius: r, level: 10, index: index))
                        context.stroke(spoke, with: .color(Color.secondary.opacity(0.16)), lineWidth: 1)
                    }
                    let goalPath = Self.polygonPath(Self.vertices(center: c, radius: r, values: core.target))
                    context.fill(goalPath, with: .color(Color.orange.opacity(0.12)))
                    context.stroke(goalPath, with: .color(Color.orange.opacity(0.75)), lineWidth: 2)
                    let nowPath = Self.polygonPath(Self.vertices(center: c, radius: r, values: core.current))
                    let fill = Gradient(colors: [Color.blue.opacity(0.45), Color.purple.opacity(0.28)])
                    context.fill(nowPath, with: .linearGradient(
                        fill, startPoint: c, endPoint: CGPoint(x: c.x, y: c.y - r)))
                    context.stroke(nowPath, with: .color(Color.blue), lineWidth: 2.5)
                    for point in Self.vertices(center: c, radius: r, values: core.current) {
                        let rect = CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)
                        context.fill(Path(ellipseIn: rect), with: .color(Color.indigo))
                    }
                }

                ForEach(LifeBalanceWheelDimension.allCases) { dimension in
                    let index = LifeBalanceWheelDimension.allCases.firstIndex(of: dimension) ?? 0
                    let p = Self.labelPoint(center: center, radius: radius, index: index)
                    VStack(spacing: 1) {
                        Image(systemName: dimension.symbol).font(.caption2)
                        Text(dimension.rawValue).font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.primary)
                    .position(x: p.x, y: p.y)
                }

                ForEach(LifeBalanceWheelDimension.allCases) { dimension in
                    let index = LifeBalanceWheelDimension.allCases.firstIndex(of: dimension) ?? 0
                    let p = Self.point(center: center, radius: radius,
                                       level: core.current[index], index: index)
                    Button { core.bumpCurrent(at: index) } label: {
                        Circle().fill(Color.indigo).frame(width: 16, height: 16)
                            .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("增加\(dimension.rawValue)当前评分")
                    .position(x: p.x, y: p.y)
                }
            }
        }
        .frame(height: 330)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.secondary.opacity(0.15), lineWidth: 1))
    }

    // MARK: 预设
    private var presetPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("状态预设").font(.headline)
            HStack(spacing: 8) {
                ForEach(LifeBalanceWheelPreset.allCases) { preset in
                    Button { core.applyPreset(preset) } label: {
                        Label(preset.rawValue, systemImage: preset.symbol)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(core.activePreset == preset
                                        ? Color.blue.opacity(0.18) : Color.secondary.opacity(0.10),
                                        in: Capsule())
                            .foregroundStyle(core.activePreset == preset ? Color.blue : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 八维评分
    private var scoresPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("维度评分（1–10）").font(.headline)
            ForEach(LifeBalanceWheelDimension.allCases) { dimension in
                let index = LifeBalanceWheelDimension.allCases.firstIndex(of: dimension) ?? 0
                LifeBalanceWheelScoreRow(
                    dimension: dimension, currentValue: core.current[index],
                    targetValue: core.target[index],
                    onCurrent: { core.updateCurrent(at: index, value: $0) },
                    onTarget: { core.updateTarget(at: index, value: $0) })
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 失衡诊断
    private var diagnosisPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("失衡诊断").font(.headline)
            ForEach(core.insights) { insight in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: Self.severityStyle(insight.severity).symbol)
                        .foregroundStyle(Self.severityStyle(insight.severity).color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(insight.title).font(.subheadline.weight(.semibold))
                        Text(insight.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Self.severityStyle(insight.severity).color.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: AI 建议
    private var advicePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本周改进建议").font(.headline)
                Spacer()
                Button { Task { await core.requestAdvice() } } label: {
                    Label(core.isRequestingAdvice ? "生成中" : "AI 建议", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.isRequestingAdvice)
            }
            if let error = core.adviceError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption2).foregroundStyle(.orange)
            }
            Text(core.advice.isEmpty ? "点击下方「AI 建议」获取基于当前评分的一周行动方案。" : core.advice)
                .font(.subheadline)
                .foregroundStyle(core.advice.isEmpty ? Color.secondary : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 快照
    private var snapshotsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("轮盘快照").font(.headline)
            HStack(spacing: 8) {
                TextField("快照名称", text: $snapshotName).textFieldStyle(.roundedBorder)
                Button { core.saveSnapshot(name: snapshotName); snapshotName = "" } label: {
                    Label("保存", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
            }
            if core.snapshots.isEmpty {
                Text("保存后可随时载入历史轮盘对比变化。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(core.snapshots) { snapshot in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snapshot.name).font(.subheadline.weight(.medium))
                            Text("已保存评分方案").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("载入") { core.restore(snapshot: snapshot) }
                        Button("删除") { core.removeSnapshot(id: snapshot.id) }
                    }
                    .buttonStyle(.borderless).font(.caption)
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
    // MARK: 几何与样式辅助
    private static func wheelRadius(for size: CGSize) -> CGFloat {
        return max(20, min(size.width, size.height) / 2 - 52)
    }
    private static func point(center: CGPoint, radius: CGFloat, level: Int, index: Int) -> CGPoint {
        let angle = -Double.pi / 2 + Double(index) * (2 * Double.pi / Double(LifeBalanceWheelDimension.count))
        let r = radius * CGFloat(level) / 10
        return CGPoint(x: center.x + r * CGFloat(cos(angle)),
                       y: center.y + r * CGFloat(sin(angle)))
    }
    private static func vertices(center: CGPoint, radius: CGFloat, level: Int) -> [CGPoint] {
        return (0..<LifeBalanceWheelDimension.count).map {
            point(center: center, radius: radius, level: level, index: $0)
        }
    }

    private static func vertices(center: CGPoint, radius: CGFloat, values: [Int]) -> [CGPoint] {
        return (0..<LifeBalanceWheelDimension.count).map {
            point(center: center, radius: radius,
                  level: $0 < values.count ? values[$0] : 0, index: $0)
        }
    }

    private static func polygonPath(_ points: [CGPoint]) -> Path {
        var path = Path()
        for (index, point) in points.enumerated() {
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private static func labelPoint(center: CGPoint, radius: CGFloat, index: Int) -> CGPoint {
        let angle = -Double.pi / 2 + Double(index) * (2 * Double.pi / Double(LifeBalanceWheelDimension.count))
        let r = radius + 26
        return CGPoint(x: center.x + r * CGFloat(cos(angle)),
                       y: center.y + r * CGFloat(sin(angle)))
    }

    private static func severityStyle(_ severity: LifeBalanceWheelSeverity) -> (symbol: String, color: Color) {
        switch severity {
        case .good: return ("checkmark.circle.fill", .green)
        case .warn: return ("exclamationmark.circle.fill", .orange)
        case .danger: return ("xmark.octagon.fill", .red)
        }
    }
}

// MARK: - 指标卡（属性声明顺序即构造参数顺序）
struct LifeBalanceWheelMetricCard: View {
    let title: String
    let value: Int
    let tone: Color
    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(String(value)).font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(tone)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 单维度双滑块行
struct LifeBalanceWheelScoreRow: View {
    let dimension: LifeBalanceWheelDimension
    let currentValue: Int
    let targetValue: Int
    let onCurrent: (Int) -> Void
    let onTarget: (Int) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: dimension.symbol).foregroundStyle(.blue).frame(width: 18)
                Text(dimension.rawValue).font(.subheadline.weight(.medium))
                Spacer()
                Text(String(format: "当前 %d / 目标 %d", currentValue, targetValue))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text("现").font(.caption2).foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(currentValue) },
                                      set: { onCurrent(Int($0.rounded())) }), in: 1...10, step: 1)
                    .tint(.blue)
                Text("目").font(.caption2).foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(targetValue) },
                                      set: { onTarget(Int($0.rounded())) }), in: 1...10, step: 1)
                    .tint(.orange)
            }
        }
    }
}
