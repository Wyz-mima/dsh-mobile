import Foundation
import SwiftUI
import UIKit
import CoreGraphics
import UniformTypeIdentifiers

// MARK: - 导出文档

/// JSON 导出用的文件文档，配合系统 fileExporter 使用。
struct SpringLabExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { return [UTType.json] }

    /// 文件文本内容。
    var text: String

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let decoded = String(data: data, encoding: .utf8) {
            self.text = decoded
        } else {
            self.text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        return FileWrapper(regularFileWithContents: Data(self.text.utf8))
    }
}

// MARK: - 滑块行

/// 单个参数滑块，显示参数名与当前数值。
struct SpringLabSliderRow: View {
    let title: String
    let range: ClosedRange<Double>
    let step: Double
    let formatter: (Double) -> String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(self.title)
                    .font(.subheadline)
                Spacer(minLength: 0)
                Text(self.formatter(self.value))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: self.$value, in: self.range, step: self.step)
        }
    }
}

// MARK: - 参数卡片

/// 一组弹簧参数的编辑卡片，含四个滑块与派生指标。
struct SpringLabParameterCard: View {
    let slot: SpringLabSlot
    let core: SpringLabCore

    private var parameters: SpringLabParameters {
        return self.core.parameters(for: self.slot)
    }

    private var accent: Color {
        return self.slot == .primary ? Color.blue : Color.orange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(self.slot == .primary ? "参数组 A" : "参数组 B",
                      systemImage: self.slot == .primary ? "circle.fill" : "square.fill")
                    .font(.headline)
                    .foregroundStyle(self.accent)
                Spacer(minLength: 0)
                Text(String(format: "ωn %.1f", self.parameters.naturalFrequency))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            SpringLabSliderRow(title: "质量 mass",
                               range: 0.2...6.0,
                               step: 0.1,
                               formatter: { value in String(format: "%.1f", value) },
                               value: self.binding(for: \.mass))
            SpringLabSliderRow(title: "刚度 stiffness",
                               range: 40.0...600.0,
                               step: 10.0,
                               formatter: { value in String(format: "%.0f", value) },
                               value: self.binding(for: \.stiffness))
            SpringLabSliderRow(title: "阻尼 damping",
                               range: 0.0...80.0,
                               step: 1.0,
                               formatter: { value in String(format: "%.0f", value) },
                               value: self.binding(for: \.damping))
            SpringLabSliderRow(title: "初速度 initialVelocity",
                               range: -12.0...12.0,
                               step: 0.5,
                               formatter: { value in String(format: "%.1f", value) },
                               value: self.binding(for: \.initialVelocity))

            HStack(spacing: 12) {
                Text(String(format: "response %.2f s", self.parameters.swiftResponse))
                Text(String(format: "ζ %.2f", self.parameters.dampingRatio))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(UIColor.secondarySystemBackground)))
    }

    /// 构造某个 Double 属性的双向绑定，修改后立即持久化。
    private func binding(for keyPath: WritableKeyPath<SpringLabParameters, Double>) -> Binding<Double> {
        return Binding(
            get: {
                return self.core.parameters(for: self.slot)[keyPath: keyPath]
            },
            set: { newValue in
                var updated = self.core.parameters(for: self.slot)
                updated[keyPath: keyPath] = newValue
                if self.slot == .primary {
                    self.core.primary = updated
                } else {
                    self.core.secondary = updated
                }
                self.core.save()
            }
        )
    }
}

// MARK: - 实时回弹预览

/// 可拖拽的小球预览：松手后按解析式回弹，参数改变会立即影响动画。
struct SpringPreviewPane: View {
    let slot: SpringLabSlot
    let core: SpringLabCore
    let playToken: Int

    @State private var dragTranslation: CGFloat = 0
    @State private var releaseDate: Date? = nil
    @State private var releaseAmplitude: CGFloat = 0

    private var parameters: SpringLabParameters {
        return self.core.parameters(for: self.slot)
    }

    private var accent: Color {
        return self.slot == .primary ? Color.blue : Color.orange
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(self.slot == .primary ? "A · 实时回弹" : "B · 实时回弹")
                .font(.caption.weight(.semibold))
                .foregroundStyle(self.accent)

            TimelineView(.animation) { timeline in
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(UIColor.tertiarySystemBackground))
                    Rectangle()
                        .fill(Color.gray.opacity(0.35))
                        .frame(height: 1)
                        .padding(.horizontal, 12)
                    Circle()
                        .fill(self.accent)
                        .frame(width: 42, height: 42)
                        .overlay(
                            Circle().stroke(Color.white.opacity(0.7), lineWidth: 2)
                        )
                        .shadow(radius: 3, y: 2)
                        .offset(x: self.offset(at: timeline.date))
                        .gesture(self.dragGesture)
                }
                .frame(height: 84)
            }

            Text("拖动圆点松手，或点“重新播放”")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(UIColor.secondarySystemBackground)))
        .onAppear {
            self.play(amplitude: 92)
        }
        .onChange(of: self.playToken) { _, _ in
            self.play(amplitude: 108)
        }
    }

    /// 当前时刻的横向位移。
    private func offset(at date: Date) -> CGFloat {
        guard let start = self.releaseDate else {
            return self.dragTranslation
        }
        let elapsed = date.timeIntervalSince(start)
        if elapsed < 0 {
            return self.dragTranslation
        }
        let duration = self.core.curveDuration(for: self.parameters)
        if elapsed >= duration {
            return 0
        }
        let x = self.core.displacement(for: self.parameters, at: elapsed)
        return self.releaseAmplitude * CGFloat(x)
    }

    /// 拖拽手势：拖动时直接跟手，松手后进入回弹。
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                self.releaseDate = nil
                self.dragTranslation = self.clamped(value.translation.width)
            }
            .onEnded { value in
                let amplitude = self.clamped(value.translation.width)
                if abs(amplitude) < 2 {
                    self.play(amplitude: 108)
                } else {
                    self.releaseAmplitude = amplitude
                    self.dragTranslation = 0
                    self.releaseDate = Date()
                }
            }
    }

    private func clamped(_ value: CGFloat) -> CGFloat {
        return max(-120.0, min(120.0, value))
    }

    /// 以给定振幅重新开始一次回弹。
    private func play(amplitude: CGFloat) {
        self.dragTranslation = 0
        self.releaseAmplitude = amplitude
        self.releaseDate = Date()
    }
}

// MARK: - 曲线绘制

/// 一条曲线的绘制数据。
struct SpringCurveSeries {
    let curve: SpringCurveResult
    let color: Color
    let name: String
}

/// 位移曲线画布：Canvas 只绘制 path，所有文字通过 overlay 叠加。
struct SpringCurveChart: View {
    let series: [SpringCurveSeries]

    /// 纵向统一缩放范围，保证对比时两组曲线比例一致。
    private var displayMax: CGFloat {
        let peak = self.series.map { $0.curve.maxAbs }.max() ?? 1.0
        return CGFloat(max(1.05, peak * 1.05))
    }

    var body: some View {
        Canvas { context, size in
            let midY = size.height / 2.0
            let scale = max(1.0, (size.height / 2.0 - 10.0) / self.displayMax)

            // 零位基线与 ±2% 稳定带
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: midY))
            baseline.addLine(to: CGPoint(x: size.width, y: midY))
            context.stroke(baseline, with: .color(Color.gray.opacity(0.45)), lineWidth: 1)

            var tolerance = Path()
            let band = 0.02 * scale
            tolerance.move(to: CGPoint(x: 0, y: midY - band))
            tolerance.addLine(to: CGPoint(x: size.width, y: midY - band))
            tolerance.move(to: CGPoint(x: 0, y: midY + band))
            tolerance.addLine(to: CGPoint(x: size.width, y: midY + band))
            context.stroke(tolerance, with: .color(Color.gray.opacity(0.20)), lineWidth: 1)

            // 每条参数组的采样曲线
            for item in self.series {
                var path = Path()
                for (index, point) in item.curve.points.enumerated() {
                    let px = CGFloat(point.x) * size.width
                    let py = midY - CGFloat(point.y) * scale
                    if index == 0 {
                        path.move(to: CGPoint(x: px, y: py))
                    } else {
                        path.addLine(to: CGPoint(x: px, y: py))
                    }
                }
                context.stroke(path, with: .color(item.color), lineWidth: 2)
            }
        }
        .frame(height: 130)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(UIColor.tertiarySystemBackground)))
        .overlay(alignment: .topLeading) {
            Text("位移 x(t)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(EdgeInsets(top: 4, leading: 6, bottom: 0, trailing: 0))
        }
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 8) {
                ForEach(self.series.indices, id: \.self) { index in
                    Text(self.series[index].name + " " + String(format: "%.2fs", self.series[index].curve.duration))
                        .font(.caption2)
                        .foregroundStyle(self.series[index].color)
                }
            }
            .padding(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 6))
        }
    }
}

// MARK: - 主视图

/// 弹簧动效实验室入口，可无参初始化：SpringLabView()。
struct SpringLabView: View {
    @StateObject private var core = SpringLabCore()
    @State private var playToken: Int = 0
    @State private var isExporting: Bool = false
    @State private var exportMessage: String = ""

    init() {
        // 无参初始化：所有状态均有默认值。
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    self.introCard
                    self.presetsCard
                    SpringLabParameterCard(slot: .primary, core: self.core)
                    if self.core.compareEnabled {
                        SpringLabParameterCard(slot: .secondary, core: self.core)
                    }
                    self.previewSection
                    self.curveSection
                    self.metricsSection
                    self.exportCard
                }
                .padding(16)
            }
            .navigationTitle("弹簧动效实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        self.core.setCompareEnabled(!self.core.compareEnabled)
                        self.playToken &+= 1
                    } label: {
                        Label("对比", systemImage: self.core.compareEnabled ? "square.split.2x1.fill" : "square.split.2x1")
                    }
                    .font(.caption)
                }
            }
            .fileExporter(isPresented: self.$isExporting,
                          document: SpringLabExportDocument(text: self.core.exportJSONString()),
                          contentType: UTType.json,
                          defaultFilename: "SpringLabConfig") { result in
                switch result {
                case .success:
                    self.exportMessage = "JSON 已导出"
                case .failure:
                    self.exportMessage = "导出失败，请重试"
                }
            }
        }
    }

    // MARK: 子视图

    /// 简介与派生物理量。
    private var introCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("弹簧物理参数实验")
                .font(.headline)
            Text("调节质量、刚度、阻尼与初速度，观察圆点回弹和位移曲线。曲线由阻尼谐振子解析式离散采样得到，纯本地计算。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Text(String(format: "ωn %.1f rad/s", self.core.primary.naturalFrequency))
                Text(String(format: "ζ %.2f", self.core.primary.dampingRatio))
                Text(String(format: "response %.2f s", self.core.primary.swiftResponse))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(UIColor.secondarySystemBackground)))
    }

    /// 一键预设。
    private var presetsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("一键预设（套用至参数组 A）")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(SpringLabPreset.allCases) { preset in
                    Button(preset.rawValue) {
                        self.core.apply(preset: preset, to: .primary)
                        self.playToken &+= 1
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                }
            }
            Text(SpringLabPreset.allCases.map { $0.summary }.joined(separator: "；"))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(UIColor.secondarySystemBackground)))
    }

    /// 实时回弹预览区。
    @ViewBuilder
    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("实时回弹预览")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 10) {
                SpringPreviewPane(slot: .primary, core: self.core, playToken: self.playToken)
                if self.core.compareEnabled {
                    SpringPreviewPane(slot: .secondary, core: self.core, playToken: self.playToken)
                }
            }
            Button {
                self.playToken &+= 1
            } label: {
                Label("重新播放", systemImage: "play.circle")
            }
            .font(.caption)
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 位移采样曲线区。
    private var curveSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("位移采样曲线（0 = 平衡位置）")
                .font(.subheadline.weight(.semibold))
            SpringCurveChart(series: self.chartSeries)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 当前参与绘制的曲线序列。
    private var chartSeries: [SpringCurveSeries] {
        var result: [SpringCurveSeries] = [
            SpringCurveSeries(curve: self.core.curve(for: self.core.primary), color: .blue, name: "A")
        ]
        if self.core.compareEnabled {
            result.append(SpringCurveSeries(curve: self.core.curve(for: self.core.secondary),
                                            color: .orange,
                                            name: "B"))
        }
        return result
    }

    /// 过冲 / 稳定时间等指标。
    @ViewBuilder
    private var metricsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("数值指标")
                .font(.subheadline.weight(.semibold))
            self.metricCard(name: "A 组",
                            curve: self.core.curve(for: self.core.primary),
                            color: .blue)
            if self.core.compareEnabled {
                self.metricCard(name: "B 组",
                                curve: self.core.curve(for: self.core.secondary),
                                color: .orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 单个指标卡片。
    private func metricCard(name: String, curve: SpringCurveResult, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(name)
                    .font(.subheadline.weight(.medium))
            }
            HStack(spacing: 14) {
                self.metric(title: "过冲", value: String(format: "%.0f%%", curve.overshoot * 100.0))
                self.metric(title: "稳定时间", value: self.settleText(curve.settlingTime))
                self.metric(title: "峰值", value: String(format: "%.2f", curve.maxAbs))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(UIColor.secondarySystemBackground)))
    }

    /// 单个指标标签。
    private func metric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
    }

    /// 稳定时间文案。
    private func settleText(_ value: Double?) -> String {
        guard let seconds = value else { return "未收敛" }
        return String(format: "%.2f s", seconds)
    }

    /// 持久化与导出。
    private var exportCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("配置与导出")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                Button("导出 JSON") {
                    self.isExporting = true
                }
                Button("复制 JSON") {
                    UIPasteboard.general.string = self.core.exportJSONString()
                    self.exportMessage = "已复制到剪贴板"
                }
                Button("恢复默认") {
                    self.core.resetAll()
                    self.playToken &+= 1
                }
            }
            .font(.caption)
            .buttonStyle(.bordered)
            if !self.exportMessage.isEmpty {
                Text(self.exportMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(UIColor.secondarySystemBackground)))
    }
}
