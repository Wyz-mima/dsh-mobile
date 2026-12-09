import Foundation
import SwiftUI
import UIKit

// MARK: - 可动画 Shape

/// 环形进度：以 -120° 为起点绘制完整一圈的 trim 弧线。
/// 与工程内已有的预算环形仪表（局部角度仪表）不同，这里是整圈生长环，起点角度也不同。
struct ProgressRingShape: Shape {
    var progress: CGFloat
    var lineWidth: CGFloat

    var animatableData: CGFloat {
        get { return progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = max(min(rect.width, rect.height) / 2 - lineWidth / 2, 1)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let start = Angle.degrees(-120)
        let fraction = max(0, min(1, progress))
        let end = start + Angle.degrees(360 * fraction)
        var path = Path()
        path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        return path
    }
}

/// 线性进度：从左向右生长的圆角条。
struct ProgressLinearShape: Shape {
    var progress: CGFloat
    var thickness: CGFloat

    var animatableData: CGFloat {
        get { return progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let fraction = max(0, min(1, progress))
        let height = min(max(thickness, 2), rect.height)
        let width = rect.width * fraction
        let box = CGRect(x: rect.minX,
                         y: rect.midY - height / 2,
                         width: width,
                         height: height)
        return Path(roundedRect: box, cornerRadius: height / 2)
    }
}

/// 波浪填充：以正弦曲线作为上边界向上生长。
struct ProgressWaveShape: Shape {
    var progress: CGFloat
    var amplitude: CGFloat

    var animatableData: CGFloat {
        get { return progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let fraction = max(0, min(1, progress))
        let topY = rect.maxY - rect.height * fraction
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: topY))
        let steps = 32
        for index in 0...steps {
            let x = rect.minX + rect.width * CGFloat(index) / CGFloat(steps)
            let phase = CGFloat(index) / CGFloat(steps) * .pi * 4
            let rawY = topY + sin(phase) * amplitude
            let y = max(rect.minY, min(rect.maxY, rawY))
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// 点阵进度：按行列铺设圆点，按进度逐格点亮。
struct ProgressDotsShape: Shape {
    var progress: CGFloat
    var columns: Int
    var rows: Int
    /// true 时绘制全部圆点（底轨），false 时只绘制已点亮的圆点。
    var showAll: Bool

    var animatableData: CGFloat {
        get { return progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let safeColumns = max(1, columns)
        let safeRows = max(1, rows)
        let total = safeColumns * safeRows
        let fraction = max(0, min(1, progress))
        let count = showAll ? total : Int(round(fraction * CGFloat(total)))
        let cellWidth = rect.width / CGFloat(safeColumns)
        let cellHeight = rect.height / CGFloat(safeRows)
        let diameter = min(cellWidth, cellHeight) * 0.62
        var path = Path()
        for index in 0..<count {
            let column = index % safeColumns
            let row = index / safeColumns
            let centerX = rect.minX + cellWidth * (CGFloat(column) + 0.5)
            let centerY = rect.minY + cellHeight * (CGFloat(row) + 0.5)
            let dot = CGRect(x: centerX - diameter / 2,
                             y: centerY - diameter / 2,
                             width: diameter,
                             height: diameter)
            path.addEllipse(in: dot)
        }
        return path
    }
}

// MARK: - 单个进度件

/// 通用进度件：根据配置渲染四种形态之一，并在出现时从 0 生长到目标值。
/// 全部图形由 Shape 绘制，百分比文字由 Text/overlay 叠加，Canvas 内不绘制文字。
struct ProgressMotionPiece: View {
    let config: ProgressMotionConfig
    let compact: Bool

    @State private var started = false

    init(config: ProgressMotionConfig, compact: Bool = false) {
        self.config = config
        self.compact = compact
    }

    /// 动画目标值：首次出现时从 0 开始，之后跟随配置变化。
    private var target: CGFloat {
        return started ? config.progressFraction : 0
    }

    private var gradient: LinearGradient {
        return LinearGradient(colors: [config.startColor, config.endColor],
                              startPoint: .leading,
                              endPoint: .trailing)
    }

    private var animation: Animation {
        switch config.easing {
        case .spring:
            return .spring(response: 0.5, dampingFraction: 0.72)
        case .easeInOut:
            return .easeInOut(duration: config.safeDuration)
        }
    }

    var body: some View {
        ZStack {
            content
        }
        .animation(animation, value: target)
        .onAppear {
            started = true
        }
    }

    @ViewBuilder
    private var content: some View {
        switch config.style {
        case .ring:
            ringBody
        case .linear:
            linearBody
        case .wave:
            waveBody
        case .dots:
            dotsBody
        }
    }

    private var ringBody: some View {
        let size = config.safeRadius * 2
        let width = config.safeLineWidth
        return ZStack {
            if config.showTrack {
                Circle()
                    .stroke(Color.primary.opacity(0.10), lineWidth: width)
            }
            ProgressRingShape(progress: target, lineWidth: width)
                .stroke(gradient, style: StrokeStyle(lineWidth: width, lineCap: .round))
            if !compact {
                percentLabel
            }
        }
        .frame(width: size, height: size)
    }

    private var linearBody: some View {
        let height = max(config.safeLineWidth, 10)
        return VStack(spacing: compact ? 2 : 8) {
            ZStack(alignment: .leading) {
                if config.showTrack {
                    Capsule()
                        .fill(Color.primary.opacity(0.10))
                }
                ProgressLinearShape(progress: target, thickness: height)
                    .fill(gradient)
            }
            .frame(height: height)
            if !compact {
                percentLabel
            }
        }
        .frame(width: compact ? 150 : max(config.safeRadius * 3, 180))
    }

    private var waveBody: some View {
        let width = max(config.safeRadius * 2.2, 150)
        let height = max(config.safeRadius * 2, 120)
        let amplitude = min(max(config.safeLineWidth * 0.55, 4), 12)
        return ZStack {
            ZStack(alignment: .bottom) {
                if config.showTrack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.primary.opacity(0.10))
                }
                ProgressWaveShape(progress: target, amplitude: amplitude)
                    .fill(gradient)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            if !compact {
                percentLabel
                    .padding(.bottom, 8)
            }
        }
        .frame(width: width, height: height)
    }

    private var dotsBody: some View {
        let width = max(config.safeRadius * 2.2, 150)
        let height = max(config.safeRadius * 1.6, 110)
        return ZStack {
            ProgressDotsShape(progress: 1, columns: 8, rows: 5, showAll: true)
                .fill(Color.primary.opacity(0.10))
            ProgressDotsShape(progress: target, columns: 8, rows: 5, showAll: false)
                .fill(gradient)
            if !compact {
                percentLabel
            }
        }
        .frame(width: width, height: height)
    }

    private var percentLabel: some View {
        VStack(spacing: 2) {
            Text("\(Int(config.progress))%")
                .font(.title2.weight(.bold))
                .monospacedDigit()
            Text(config.style.displayName)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 主视图

/// 渐变色板条目。使用结构体而非元组，保证 ForEach 的 Identifiable 约束。
private struct ProgressGradientSwatch: Identifiable {
    let id = UUID()
    let start: String
    let end: String
}

/// 进度动画工坊入口，可无参初始化：ProgressMotionView()。
struct ProgressMotionView: View {
    @StateObject private var core = ProgressMotionCore()
    @State private var showingExport = false
    @State private var showingImport = false
    @State private var importText = ""
    @State private var importMessage = ""

    private let gradientPairs: [ProgressGradientSwatch] = [
        ProgressGradientSwatch(start: "#4F7CFF", end: "#38C6FF"),
        ProgressGradientSwatch(start: "#2ED47A", end: "#B7E36B"),
        ProgressGradientSwatch(start: "#9B59FF", end: "#FF7BC5"),
        ProgressGradientSwatch(start: "#FF9F43", end: "#FF5E5E")
    ]

    /// 显式无参初始化，保证调用方可直接写 ProgressMotionView()。
    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    previewCard
                    presetSection
                    styleSection
                    valueSection
                    appearanceSection
                    motionSection
                    gallerySection
                }
                .padding()
            }
            .navigationTitle("进度动画工坊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showingExport = true
                        } label: {
                            Label("导出 JSON", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            importText = ""
                            importMessage = ""
                            showingImport = true
                        } label: {
                            Label("导入 JSON", systemImage: "square.and.arrow.down")
                        }
                        Button(role: .destructive) {
                            core.resetConfig()
                        } label: {
                            Label("恢复默认配置", systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showingExport) {
                exportSheet
            }
            .sheet(isPresented: $showingImport) {
                importSheet
            }
            .onChange(of: core.config) { _ in
                core.save()
            }
        }
    }

    // MARK: 实时预览

    private var previewCard: some View {
        VStack(spacing: 10) {
            Text("实时预览")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color(.secondarySystemBackground))
                ProgressMotionPiece(config: core.config)
                    .padding(20)
            }
            .frame(minHeight: 230)
            Text("形态：\(core.config.style.displayName) · 缓动：\(core.config.easing.displayName)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
    }

    // MARK: 预设场景库

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("预设场景库")
                .font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ProgressMotionPreset.presets) { preset in
                        Button {
                            core.applyPreset(id: preset.id)
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: preset.symbolName)
                                    .font(.title3)
                                Text(preset.name)
                                    .font(.caption.weight(.semibold))
                                Text(preset.summary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            .frame(width: 130, alignment: .leading)
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(.secondarySystemBackground))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: 形态选择

    private var styleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("形态")
                .font(.headline)
            Picker("形态", selection: Binding(
                get: { return core.config.style },
                set: { core.config.style = $0 }
            )) {
                ForEach(ProgressMotionStyle.allCases) { item in
                    Label(item.displayName, systemImage: item.symbolName)
                        .tag(item)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: 进度值

    private var valueSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("进度值")
                .font(.headline)
            HStack {
                Slider(value: Binding(
                    get: { return core.config.progress },
                    set: { core.config.progress = $0 }
                ), in: 0...100, step: 1)
                Text("\(Int(core.config.progress))%")
                    .monospacedDigit()
                    .frame(width: 50, alignment: .trailing)
            }
            HStack(spacing: 8) {
                Button("0%") { core.config.progress = 0 }
                Button("50%") { core.config.progress = 50 }
                Button("100%") { core.config.progress = 100 }
            }
            .font(.caption)
            .buttonStyle(.bordered)
        }
    }

    // MARK: 颜色与尺寸

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("颜色与尺寸")
                .font(.headline)
            HStack(spacing: 12) {
                ColorPicker("起始色", selection: Binding(
                    get: { return core.config.startColor },
                    set: { core.config.startColorHex = $0.pm_hexString }
                ))
                ColorPicker("结束色", selection: Binding(
                    get: { return core.config.endColor },
                    set: { core.config.endColorHex = $0.pm_hexString }
                ))
            }
            .font(.caption)
            gradientSwatches
            sliderRow(title: "线宽",
                      value: Binding(
                        get: { return core.config.lineWidth },
                        set: { core.config.lineWidth = $0 }
                      ),
                      range: 2...30,
                      step: 1,
                      format: "%.0f pt")
            sliderRow(title: "半径",
                      value: Binding(
                        get: { return core.config.radius },
                        set: { core.config.radius = $0 }
                      ),
                      range: 36...140,
                      step: 1,
                      format: "%.0f pt")
            Toggle("显示底轨", isOn: Binding(
                get: { return core.config.showTrack },
                set: { core.config.showTrack = $0 }
            ))
        }
    }

    private var gradientSwatches: some View {
        HStack(spacing: 8) {
            ForEach(gradientPairs) { swatch in
                Button {
                    core.config.startColorHex = swatch.start
                    core.config.endColorHex = swatch.end
                } label: {
                    LinearGradient(colors: [Color(pm_hex: swatch.start), Color(pm_hex: swatch.end)],
                                   startPoint: .leading,
                                   endPoint: .trailing)
                        .frame(height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 动画参数

    private var motionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("动画")
                .font(.headline)
            Picker("缓动", selection: Binding(
                get: { return core.config.easing },
                set: { core.config.easing = $0 }
            )) {
                ForEach(ProgressMotionEasing.allCases) { item in
                    Text(item.displayName).tag(item)
                }
            }
            .pickerStyle(.segmented)
            sliderRow(title: "时长",
                      value: Binding(
                        get: { return core.config.duration },
                        set: { core.config.duration = $0 }
                      ),
                      range: 0.15...3.0,
                      step: 0.05,
                      format: "%.2f 秒")
        }
    }

    // MARK: 组合展示区

    private var gallerySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("组合展示区")
                    .font(.headline)
                Spacer()
                Button("添加当前") {
                    core.addCurrentToGallery()
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
            if core.gallery.isEmpty {
                Text("还没有保存的进度件，点击“添加当前”开始组合预览。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: 12),
                    GridItem(.flexible(), spacing: 12)
                ], spacing: 12) {
                    ForEach(core.gallery) { item in
                        ZStack(alignment: .topTrailing) {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(Color(.secondarySystemBackground))
                            VStack(spacing: 6) {
                                ProgressMotionPiece(config: item, compact: true)
                                Text(item.style.displayName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            Button {
                                core.removeFromGallery(id: item.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .padding(6)
                        }
                        .frame(minHeight: 170)
                    }
                }
                Button(role: .destructive) {
                    core.clearGallery()
                } label: {
                    Label("清空组合", systemImage: "trash")
                }
                .font(.caption)
            }
        }
    }

    // MARK: 通用滑块

    private func sliderRow(title: String,
                           value: Binding<Double>,
                           range: ClosedRange<Double>,
                           step: Double,
                           format: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }

    // MARK: 导出 / 导入

    private var exportSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("当前配置与组合展示区的 JSON：")
                    .font(.subheadline)
                ScrollView {
                    Text(core.exportJSONString() ?? "{}")
                        .font(.caption2)
                        .monospaced()
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(.secondarySystemBackground))
                )
                HStack {
                    Button("复制 JSON") {
                        if let text = core.exportJSONString() {
                            UIPasteboard.general.string = text
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
            }
            .padding()
            .navigationTitle("导出 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showingExport = false
                    }
                }
            }
        }
    }

    private var importSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("粘贴此前导出的 JSON 以恢复配置：")
                    .font(.subheadline)
                TextEditor(text: $importText)
                    .font(.caption2)
                    .frame(minHeight: 220)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.3))
                    )
                HStack {
                    Button("从剪贴板粘贴") {
                        importText = UIPasteboard.general.string ?? ""
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("导入") {
                        if core.importJSON(importText) {
                            importMessage = "导入成功"
                            showingImport = false
                        } else {
                            importMessage = "JSON 格式无效，请检查后重试"
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if !importMessage.isEmpty {
                    Text(importMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("导入 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        showingImport = false
                    }
                }
            }
        }
    }
}
