import SwiftUI
import UIKit
/// 饼图扇区展示模型（前缀私有，避免顶层冲突）
private struct ChartStudioLabSlice: Identifiable {
    let id: Int
    let datum: ChartStudioLabDatum
    let start: Double
    let end: Double
    let mid: Double
    let fraction: Double
}
/// 查询结果图表生成器：CSV → 柱状/折线/面积/饼图，纯本地零网络
struct ChartStudioLabView: View {
    @StateObject private var core = ChartStudioLabCore()
    @State private var showExportSheet = false
    @State private var exportedImage: UIImage?
    @State private var showSaveAlert = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    inputCard
                    controlCard
                    chartCard
                    if let message = core.parseError { errorBanner(message) }
                }
                .padding(16)
            }
            .navigationTitle("图表工作室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { core.save(); showSaveAlert = true } label: {
                        Label("保存", systemImage: "square.and.arrow.down")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { exportChart() } label: {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }.disabled(core.isEmpty)
                }
            }
            .alert("已保存到本地", isPresented: $showSaveAlert) { Button("好", role: .cancel) {} }
            .sheet(isPresented: $showExportSheet) { exportSheet }
            .onChange(of: core.csvText) { _, _ in core.parseCurrentText() }
            .onChange(of: core.chartTitle) { _, _ in core.save() }
            .onChange(of: core.chartType) { _, _ in core.save() }
            .onChange(of: core.palette) { _, _ in core.save() }
            .onChange(of: core.showValues) { _, _ in core.save() }
        }
    }
    // MARK: - 数据输入
    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("数据源", systemImage: "tablecells").font(.headline)
                Spacer()
                Text("每行：标签,数值").font(.caption).foregroundStyle(.secondary)
            }
            TextEditor(text: $core.csvText)
                .font(.system(.body, design: .monospaced))
                .frame(height: 120).padding(8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground)))
            HStack {
                Button { core.loadSample() } label: { Label("示例数据", systemImage: "sparkles") }
                    .buttonStyle(.bordered)
                Button(role: .destructive) { core.clearAll() } label: { Label("清空", systemImage: "trash") }
                    .buttonStyle(.bordered)
                Spacer()
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.systemBackground)))
    }
    // MARK: - 图表控制
    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("图表标题", text: $core.chartTitle).textFieldStyle(.roundedBorder)
            Picker("图表类型", selection: $core.chartType) {
                ForEach(ChartStudioLabChartType.allCases) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented)
            HStack {
                Menu {
                    ForEach(ChartStudioLabPalette.allCases) { p in
                        Button { core.palette = p } label: {
                            Label(p.title, systemImage: core.palette == p ? "checkmark" : "paintpalette")
                        }
                    }
                } label: {
                    Label("配色：\(core.palette.title)", systemImage: "paintpalette").font(.subheadline)
                }
                Spacer()
                Toggle("数值标注", isOn: $core.showValues).labelsHidden()
                Text("标注").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.systemBackground)))
    }
    // MARK: - 图表卡片（同时作为 ImageRenderer 导出目标）
    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(core.chartTitle.isEmpty ? "未命名图表" : core.chartTitle).font(.headline)
            chartCanvas.frame(height: 280)
            HStack {
                Text("共 \(core.data.count) 项 · 合计 \(String(format: "%.1f", core.totalValue))")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            legendRow
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.systemBackground)))
    }
    @ViewBuilder
    private var chartCanvas: some View {
        if core.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "chart.bar").font(.largeTitle).foregroundStyle(.tertiary)
                Text("暂无数据，请在上方输入或载入示例").font(.subheadline).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch core.chartType {
            case .bar, .line, .area: cartesianChart
            case .pie: pieChart
            }
        }
    }
    // MARK: - 柱状/折线/面积共用布局
    private var cartesianChart: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let top: CGFloat = 14
            let bottom: CGFloat = 36
            let plotH = height - top - bottom
            let maxV = core.maxValue
            let count = core.data.count
            let slot = width / CGFloat(max(count, 1))
            let points: [CGPoint] = core.data.enumerated().map { index, datum in
                let x = count == 1 ? width / 2 : CGFloat(index) * slot + slot / 2
                let ratio = maxV > 0 ? datum.value / maxV : 0
                return CGPoint(x: x, y: top + plotH - CGFloat(ratio) * plotH)
            }
            let valueYs: [CGFloat] = core.chartType == .bar
                ? core.data.map { top + plotH - CGFloat(maxV > 0 ? $0.value / maxV : 0) * plotH - 9 }
                : points.map { $0.y - 14 }
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    drawGridLines(&context, width: size.width, top: top, plotH: plotH)
                    switch core.chartType {
                    case .bar: drawBars(&context, top: top, plotH: plotH, slot: slot, maxV: maxV)
                    case .line: drawLine(&context, points: points, top: top, plotH: plotH, fillArea: false)
                    case .area: drawLine(&context, points: points, top: top, plotH: plotH, fillArea: true)
                    case .pie: break
                    }
                }
                bottomLabels(xs: points.map(\.x), slot: slot, y: height - bottom / 2)
                if core.showValues { valueLabels(xs: points.map(\.x), ys: valueYs) }
            }
        }
    }
    // MARK: - Canvas 绘制辅助（只画图形，绝不画文字）
    private func drawGridLines(_ context: inout GraphicsContext, width: CGFloat, top: CGFloat, plotH: CGFloat) {
        for g in 0...4 {
            let y = top + plotH * CGFloat(g) / 4
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y))
            line.addLine(to: CGPoint(x: width, y: y))
            context.stroke(line, with: .color(Color.gray.opacity(0.25)), lineWidth: 1)
        }
    }
    private func drawBars(_ context: inout GraphicsContext, top: CGFloat, plotH: CGFloat, slot: CGFloat, maxV: Double) {
        let barW = slot * 0.6
        for (i, datum) in core.data.enumerated() {
            let ratio = maxV > 0 ? datum.value / maxV : 0
            let barH = CGFloat(ratio) * plotH
            let rect = CGRect(x: CGFloat(i) * slot + (slot - barW) / 2, y: top + plotH - barH, width: barW, height: max(barH, 1))
            let color = core.palette.color(at: i)
            context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .linearGradient(
                Gradient(colors: [color, color.opacity(0.5)]), startPoint: CGPoint(x: 0.5, y: 0), endPoint: CGPoint(x: 0.5, y: 1)))
        }
    }
    private func drawLine(_ context: inout GraphicsContext, points: [CGPoint], top: CGFloat, plotH: CGFloat, fillArea: Bool) {
        guard points.count > 1 else { return }
        let base = core.palette.color(at: 0)
        if fillArea {
            var area = Path()
            area.move(to: CGPoint(x: points[0].x, y: top + plotH))
            for p in points { area.addLine(to: p) }
            area.addLine(to: CGPoint(x: points[points.count - 1].x, y: top + plotH))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(
                Gradient(colors: [base.opacity(0.55), base.opacity(0.05)]), startPoint: CGPoint(x: 0.5, y: 0), endPoint: CGPoint(x: 0.5, y: 1)))
        }
        var path = Path()
        path.move(to: points[0])
        for p in points.dropFirst() { path.addLine(to: p) }
        if fillArea {
            context.stroke(path, with: .color(base), lineWidth: 2.5)
        } else {
            context.stroke(path, with: .linearGradient(
                Gradient(colors: core.palette.colors), startPoint: CGPoint(x: 0, y: 0.5), endPoint: CGPoint(x: 1, y: 0.5)), lineWidth: 3)
            for (i, point) in points.enumerated() {
                let circle = CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)
                context.fill(Path(ellipseIn: circle), with: .color(core.palette.color(at: i)))
                context.stroke(Path(ellipseIn: circle.insetBy(dx: -2, dy: -2)), with: .color(Color(.systemBackground)), lineWidth: 1.5)
            }
        }
    }
    @ViewBuilder
    private func bottomLabels(xs: [CGFloat], slot: CGFloat, y: CGFloat) -> some View {
        ForEach(Array(core.data.enumerated()), id: \.offset) { index, datum in
            Text(datum.label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .frame(width: slot).position(x: xs[index], y: y)
        }
    }
    @ViewBuilder
    private func valueLabels(xs: [CGFloat], ys: [CGFloat]) -> some View {
        ForEach(Array(core.data.enumerated()), id: \.offset) { index, datum in
            Text(String(format: "%.0f", datum.value)).font(.caption2.bold())
                .foregroundStyle(core.palette.color(at: index))
                .position(x: xs[index], y: ys[index])
        }
    }
    // MARK: - 饼图（扇区 Canvas 绘制，百分比文字用 Text 叠加）
    /// 在普通计算属性里构建切片数组，避免在 @ViewBuilder 中使用 for 控制流
    private var pieSlices: [ChartStudioLabSlice] {
        let total = core.pieTotal
        guard total > 0 else { return [] }
        var result: [ChartStudioLabSlice] = []
        var angle: Double = -90
        for (index, datum) in core.data.enumerated() {
            let value = max(datum.value, 0)
            let sweep = value / total * 360
            result.append(ChartStudioLabSlice(id: index, datum: datum, start: angle,
                                              end: angle + sweep, mid: angle + sweep / 2, fraction: value / total))
            angle += sweep
        }
        return result
    }
    private var pieChart: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = min(geo.size.width, geo.size.height) / 2 - 16
            let total = core.pieTotal
            let slices = pieSlices
            ZStack {
                Canvas { context, _ in
                    guard total > 0 else { return }
                    for slice in slices {
                        var path = Path()
                        path.move(to: center)
                        path.addArc(center: center, radius: radius, startAngle: .degrees(slice.start),
                                    endAngle: .degrees(slice.end), clockwise: true)
                        path.closeSubpath()
                        context.fill(path, with: .color(core.palette.color(at: slice.id)))
                    }
                }
                if core.showValues && total > 0 {
                    ForEach(slices) { slice in
                        let radians = slice.mid * .pi / 180
                        let lr = radius * 0.62
                        Text(String(format: "%.0f%%", slice.fraction * 100))
                            .font(.caption2.bold()).foregroundStyle(.white).shadow(radius: 1)
                            .position(x: center.x + lr * CGFloat(cos(radians)), y: center.y + lr * CGFloat(sin(radians)))
                    }
                }
            }
        }
    }
    private var legendRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(core.data.enumerated()), id: \.offset) { index, datum in
                    HStack(spacing: 5) {
                        Circle().fill(core.palette.color(at: index)).frame(width: 9, height: 9)
                        Text(datum.label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.caption)
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.12)))
    }
    // MARK: - 导出为图片（ImageRenderer，iOS 17 稳定 API）
    private func exportChart() {
        let renderer = ImageRenderer(content: chartCard)
        renderer.scale = 3
        #if canImport(UIKit)
        guard let image = renderer.uiImage else { return }
        exportedImage = image
        showExportSheet = true
        #endif
    }
    private var exportSheet: some View {
        NavigationStack {
            VStack {
                if let image = exportedImage {
                    Image(uiImage: image).resizable().scaledToFit().padding()
                } else {
                    Text("图片生成失败").foregroundStyle(.secondary)
                }
                Text("长按图片可保存到相册").font(.caption).foregroundStyle(.secondary).padding(.bottom, 12)
            }
            .navigationTitle("导出预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { showExportSheet = false } }
            }
        }
    }
}
