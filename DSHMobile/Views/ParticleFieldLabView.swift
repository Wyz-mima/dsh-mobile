import SwiftUI

struct ParticleFieldLabView: View {
    @StateObject private var core = ParticleFieldLabCore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    presetBar
                    canvasPanel
                    controlsPanel
                    snapshotsPanel
                }
                .padding(16)
            }
            .navigationTitle("粒子引力画布")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(.systemGroupedBackground))
        }
    }

    // MARK: 样式预设
    private var presetBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("样式预设")
                .font(.headline)
            HStack(spacing: 10) {
                ForEach(ParticleFieldLabPreset.allCases) { preset in
                    Button {
                        core.applyPreset(preset)
                    } label: {
                        Text(preset.label)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                core.activePreset == preset
                                    ? Color.blue.opacity(0.18)
                                    : Color.secondary.opacity(0.10),
                                in: Capsule()
                            )
                            .foregroundStyle(core.activePreset == preset ? Color.blue : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: 引力画布
    private var canvasPanel: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 18)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.indigo.opacity(0.22),
                                Color.purple.opacity(0.14),
                                Color.black.opacity(0.90)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Canvas { context, _ in
                    let palette = core.activePreset.config.palette
                    let paletteCount = max(1, palette.count)
                    let radius = CGFloat(core.particleSize)
                    let trailScale = CGFloat(core.trail) * 11.0 / 60.0
                    for p in core.particles {
                        let rgb = palette[p.tint % paletteCount]
                        let color = Color(red: rgb.r, green: rgb.g, blue: rgb.b)

                        // 拖尾：沿速度反方向的短线（Canvas 只画路径/圆，文字用 Text 叠加）
                        var line = Path()
                        line.move(
                            to: CGPoint(
                                x: p.x - p.vx * trailScale,
                                y: p.y - p.vy * trailScale
                            )
                        )
                        line.addLine(to: CGPoint(x: p.x, y: p.y))
                        context.stroke(
                            line,
                            with: .color(color.opacity(0.30)),
                            lineWidth: max(0.6, radius * 0.7)
                        )

                        let glowRect = CGRect(
                            x: p.x - radius * 2.4, y: p.y - radius * 2.4,
                            width: radius * 4.8, height: radius * 4.8
                        )
                        context.fill(Path(ellipseIn: glowRect), with: .color(color.opacity(0.10)))

                        let dotRect = CGRect(
                            x: p.x - radius, y: p.y - radius,
                            width: radius * 2.0, height: radius * 2.0
                        )
                        context.fill(Path(ellipseIn: dotRect), with: .color(color))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18))

                VStack(alignment: .leading, spacing: 4) {
                    Text("粒子 \(core.particleCount) · \(core.isRunning ? "运行中" : "已暂停")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.92))
                    Text(
                        core.pointerActive
                            ? (core.isAttracting ? "引力场：吸引中" : "斥力场：排斥中")
                            : "按住并拖拽画布施加力场"
                    )
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.72))
                }
                .padding(10)
            }
            .onAppear { core.setBounds(geo.size) }
            .onChange(of: geo.size, perform: { newSize in core.setBounds(newSize) })
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        core.pointer = value.location
                        core.pointerActive = true
                    }
                    .onEnded { _ in
                        core.pointerActive = false
                    }
            )
        }
        .frame(height: 340)
    }

    // MARK: 参数控制
    private var controlsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("参数调节")
                .font(.headline)

            ParticleFieldLabSliderRow(
                title: "粒子数", range: 20...300, step: 1,
                value: Binding(
                    get: { Double(core.particleCount) },
                    set: { core.updateCount(Int($0)) }
                ),
                display: { String(format: "%.0f", $0) }
            )
            ParticleFieldLabSliderRow(
                title: "速度", range: 0.1...3.0, step: 0.05,
                value: Binding(
                    get: { core.speed },
                    set: { core.speed = $0; core.saveSettings() }
                ),
                display: { String(format: "%.2f", $0) }
            )
            ParticleFieldLabSliderRow(
                title: "重力", range: 0.0...1.5, step: 0.05,
                value: Binding(
                    get: { core.gravity },
                    set: { core.gravity = $0; core.saveSettings() }
                ),
                display: { String(format: "%.2f", $0) }
            )
            ParticleFieldLabSliderRow(
                title: "拖尾", range: 0.0...1.5, step: 0.05,
                value: Binding(
                    get: { core.trail },
                    set: { core.trail = $0; core.saveSettings() }
                ),
                display: { String(format: "%.2f", $0) }
            )
            ParticleFieldLabSliderRow(
                title: "粒子大小", range: 1.0...6.0, step: 0.1,
                value: Binding(
                    get: { core.particleSize },
                    set: { core.particleSize = $0; core.saveSettings() }
                ),
                display: { String(format: "%.1f", $0) }
            )
            ParticleFieldLabSliderRow(
                title: "力场强度", range: 0.0...2.0, step: 0.05,
                value: Binding(
                    get: { core.pointerForce },
                    set: { core.pointerForce = $0; core.saveSettings() }
                ),
                display: { String(format: "%.2f", $0) }
            )

            HStack(spacing: 8) {
                Button {
                    core.isRunning.toggle()
                } label: {
                    Label(
                        core.isRunning ? "暂停" : "播放",
                        systemImage: core.isRunning ? "pause.circle" : "play.circle"
                    )
                }
                Button {
                    core.isAttracting.toggle()
                } label: {
                    Label(
                        core.isAttracting ? "引力" : "斥力",
                        systemImage: core.isAttracting ? "arrow.down.circle" : "arrow.up.circle"
                    )
                }
                Button {
                    core.saveSnapshot()
                } label: {
                    Label("存快照", systemImage: "square.and.arrow.down")
                }
                Button {
                    core.resetAll()
                } label: {
                    Label("重置", systemImage: "arrow.counterclockwise")
                }
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 快照列表
    private var snapshotsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("参数快照")
                    .font(.headline)
                Spacer()
                Text("\(core.snapshots.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if core.snapshots.isEmpty {
                Text("调好参数后点「存快照」保存当前配置，可随时载入。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.snapshots) { snapshot in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snapshot.name)
                                .font(.subheadline.weight(.medium))
                            Text(
                                (ParticleFieldLabPreset(rawValue: snapshot.presetRaw)?.label ?? "未知")
                                    + " · " + String(snapshot.particleCount) + " 粒子"
                            )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("载入") { core.restore(snapshot: snapshot) }
                        Button("删除") { core.removeSnapshot(id: snapshot.id) }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .padding(10)
                    .background(
                        Color.secondary.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 12)
                    )
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - 通用滑块行（命名带模块前缀）
struct ParticleFieldLabSliderRow: View {
    let title: String
    let range: ClosedRange<Double>
    let step: Double
    @Binding var value: Double
    let display: (Double) -> String

    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(display(value))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}
