import SwiftUI

struct GesturePatternLabView: View {
    @StateObject private var core = GesturePatternLabCore()
    @State private var livePoint: CGPoint?
    @State private var isDrawing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    modePicker
                    patternCanvas
                    feedbackBanner
                    strengthPanel
                    settingsPanel
                    statsPanel
                }
                .padding(16)
            }
            .navigationTitle("九宫格手势实验室")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(.systemGroupedBackground))
        }
    }

    // MARK: 模式切换
    private var modePicker: some View {
        Picker("模式", selection: Binding(
            get: { core.mode },
            set: { core.switchMode($0) }
        )) {
            ForEach(GesturePatternLabMode.allCases) { mode in
                Text(mode.label).tag(mode)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: 九宫格画布（Canvas 画线/圆，文字用 Text 叠加）
    private var patternCanvas: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        LinearGradient(
                            colors: [Color.indigo.opacity(0.20), Color.purple.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Canvas { context, canvasSize in
                    // 网格底点
                    for i in 0..<9 {
                        let p = core.nodePoint(i, size: canvasSize)
                        let r = core.nodeHitRadius(size: canvasSize) * 0.30
                        context.fill(
                            Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                            with: .color(Color.secondary.opacity(0.16))
                        )
                    }

                    // 已选节点连线
                    let points = core.pathIndices.map { core.nodePoint($0, size: canvasSize) }
                    if points.count >= 2 {
                        var line = Path()
                        line.move(to: points[0])
                        for p in points.dropFirst() { line.addLine(to: p) }
                        let gradient = Gradient(colors: [Color.blue, Color.purple, Color.pink])
                        context.stroke(
                            line,
                            with: .linearGradient(
                                gradient,
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: 1, y: 1)
                            ),
                            lineWidth: 7
                        )
                        context.stroke(line, with: .color(Color.white.opacity(0.45)), lineWidth: 2)
                    }

                    // 拖拽中的实时预览线
                    if let live = livePoint, let last = points.last {
                        var preview = Path()
                        preview.move(to: last)
                        preview.addLine(to: live)
                        context.stroke(
                            preview,
                            with: .color(Color.accentColor.opacity(0.55)),
                            lineWidth: 3
                        )
                    }

                    // 节点：未选中为描边圆，选中为实心圆 + 光晕
                    for i in 0..<9 {
                        let p = core.nodePoint(i, size: canvasSize)
                        let visited = core.pathIndices.contains(i)
                        let radius = core.nodeHitRadius(size: canvasSize) * (visited ? 0.62 : 0.42)
                        let rect = CGRect(
                            x: p.x - radius, y: p.y - radius,
                            width: radius * 2, height: radius * 2
                        )
                        if visited {
                            let glow = CGRect(
                                x: p.x - radius * 1.8, y: p.y - radius * 1.8,
                                width: radius * 3.6, height: radius * 3.6
                            )
                            context.fill(
                                Path(ellipseIn: glow),
                                with: .color(Color.accentColor.opacity(0.20))
                            )
                            context.fill(Path(ellipseIn: rect), with: .color(Color.accentColor))
                        } else {
                            context.stroke(
                                Path(ellipseIn: rect),
                                with: .color(Color.secondary.opacity(0.55)),
                                lineWidth: 2
                            )
                        }
                    }
                }

                // 节点编号：SwiftUI Text 叠加（Canvas 内不绘制文字）
                ForEach(0..<9, id: \.self) { i in
                    let p = core.nodePoint(i, size: size)
                    Text("\(i + 1)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(
                            core.pathIndices.contains(i) ? Color.white : Color.secondary
                        )
                        .position(p)
                        .opacity(core.showNumbers ? 1 : 0)
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
            .gesture(dragGesture(size: size))
        }
        .frame(height: 330)
    }

    // MARK: 拖拽手势
    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isDrawing {
                    isDrawing = true
                    core.clearPath()
                }
                let point = value.location
                livePoint = point
                if let index = core.hitTest(point: point, size: size) {
                    core.addNode(index)
                }
            }
            .onEnded { _ in
                isDrawing = false
                livePoint = nil
                core.commitPattern()
            }
    }

    // MARK: 反馈横幅
    private var feedbackBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: core.feedback.iconName)
                .font(.title3)
            Text(core.feedbackMessage)
                .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding(12)
        .foregroundStyle(core.feedback.color)
        .background(core.feedback.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: 强度可视化
    private var strengthPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("手势强度")
                    .font(.headline)
                Spacer()
                Text(core.strengthLevel.label + " · \(core.strengthScore)/100")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(core.strengthLevel.color)
            }
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.red, Color.orange, Color.yellow, Color.green],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(
                            width: bar.size.width * CGFloat(core.strengthScore) / 100.0,
                            height: 10
                        )
                }
            }
            .frame(height: 10)
            Text("节点 \(core.pathIndices.count) · 至少 \(core.minLength) 个；经过中心、转弯越多越强")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 规则设置
    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("规则设置")
                .font(.headline)
            Stepper(value: Binding(
                get: { core.minLength },
                set: { core.minLength = $0; core.saveSettings() }
            ), in: 3...9) {
                Text("最少节点数 \(core.minLength)")
                    .font(.subheadline)
            }
            Stepper(value: Binding(
                get: { core.maxAttempts },
                set: { core.maxAttempts = $0; core.saveSettings() }
            ), in: 3...10) {
                Text("最大尝试次数 \(core.maxAttempts)")
                    .font(.subheadline)
            }
            Toggle("显示节点编号", isOn: Binding(
                get: { core.showNumbers },
                set: { core.showNumbers = $0; core.saveSettings() }
            ))
            .font(.subheadline)
            HStack(spacing: 8) {
                Button("清除重画") {
                    core.clearPath()
                    livePoint = nil
                    isDrawing = false
                }
                Button("解除锁定") { core.resetLockout() }
                Button("清除手势", role: .destructive) { core.clearStoredPattern() }
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 本地记录
    private var statsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本地记录")
                    .font(.headline)
                Spacer()
                Button("重置统计") { core.resetStats() }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
            HStack(spacing: 12) {
                statCell("总验证", core.stats.totalAttempts, Color.blue)
                statCell("成功", core.stats.successCount, Color.green)
                statCell("失败", core.stats.failureCount, Color.orange)
            }
            HStack {
                Text(core.hasStoredPattern ? "已存手势指纹" : "尚未保存手势")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let preview = core.digestPreview {
                    Text(preview)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func statCell(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}
