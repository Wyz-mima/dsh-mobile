import Foundation
import SwiftUI

struct GlassMaterialLabView: View {
    @StateObject private var core = GlassMaterialLabCore()
    @State private var cardOffset: CGSize = .zero
    @State private var presetName: String = ""
    @State private var showSaveField: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                previewSection
                parameterSection
                tintSection
                presetSection
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("液态玻璃实验室")
    }

    // MARK: 顶部说明与系统玻璃开关
    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("液态玻璃材质实验室").font(.largeTitle.bold())
            Text("调节厚度、折射与饱和度，拖拽卡片观察实时折射高光，并保存你的材质预设。")
                .font(.subheadline).foregroundStyle(.secondary)
            Toggle("优先使用系统液态玻璃（iOS 26+）", isOn: Binding(
                get: { core.preferSystemGlass }, set: { core.setPreferSystemGlass($0) }
            )).font(.caption).padding(.top, 4)
        }
    }

    // MARK: 实时预览区
    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("实时预览", systemImage: "eye").font(.headline)
            GeometryReader { geo in
                ZStack {
                    previewBackground
                    previewCard
                }
                .frame(width: geo.size.width, height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .gesture(
                    DragGesture()
                        .onChanged { value in cardOffset = value.translation }
                        .onEnded { _ in
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.65)) {
                                cardOffset = .zero
                            }
                        }
                )
                .animation(.spring(response: 0.35, dampingFraction: 0.7), value: cardOffset)
            }
            .frame(height: 280)
            Text("拖动卡片观察折射高光随视角变化").font(.caption2).foregroundStyle(.secondary)
        }
    }

    // 预览背景：渐变 + 装饰形状，饱和度随参数变化，透过毛玻璃可见。
    private var previewBackground: some View {
        ZStack {
            LinearGradient(colors: [core.selectedTint.lightColor, core.selectedTint.deepColor],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(core.selectedTint.lightColor.opacity(0.75))
                .frame(width: 180, height: 180).offset(x: -100, y: -70).blur(radius: 8)
            Circle().fill(Color.white.opacity(0.55))
                .frame(width: 120, height: 120).offset(x: 110, y: 85)
            RoundedRectangle(cornerRadius: 24).fill(core.selectedTint.accentColor.opacity(0.5))
                .frame(width: 140, height: 140).rotationEffect(.degrees(25)).offset(x: 85, y: -85)
        }
        .saturation(core.saturation)
    }

    // 悬浮玻璃卡片：随拖拽产生 3D 倾斜与位移，折射强度控制高光与光晕。
    private var previewCard: some View {
        let thicknessText = String(format: "%.0f", core.thickness)
        let refractionText = String(format: "%.0f%%", core.refraction * 100)
        let tiltX = Double(-cardOffset.height / 900)
        let tiltY = Double(cardOffset.width / 600)
        return VStack(spacing: 10) {
            Image(systemName: "droplet.fill").font(.system(size: 34)).foregroundStyle(.white)
            Text(core.selectedTint.displayName).font(.title3.bold()).foregroundStyle(.white)
            Text("厚度 \(thicknessText) · 折射 \(refractionText)").font(.caption).foregroundStyle(.white.opacity(0.9))
        }
        .padding(28)
        .background(glassBacking(cornerRadius: core.cornerRadius))
        .overlay(refractionHighlight)
        .clipShape(RoundedRectangle(cornerRadius: core.cornerRadius))
        .shadow(color: core.selectedTint.deepColor.opacity(0.4), radius: CGFloat(16 + core.refraction * 22), y: 12)
        .scaleEffect(CGFloat(1 + core.refraction * 0.04))
        .rotation3DEffect(.degrees(tiltX * 12), axis: (x: 1, y: 0, z: 0))
        .rotation3DEffect(.degrees(tiltY * 18), axis: (x: 0, y: 1, z: 0))
        .offset(cardOffset)
    }

    // iOS 26 液态玻璃双保护：compiler 守卫 + 运行时可用性守卫，否则降级到毛玻璃。
    @ViewBuilder
    private func glassBacking(cornerRadius: Double) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *), core.preferSystemGlass {
            RoundedRectangle(cornerRadius: cornerRadius).fill(Color.white.opacity(0.12))
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            legacyBacking(cornerRadius: cornerRadius)
        }
        #else
        legacyBacking(cornerRadius: cornerRadius)
        #endif
    }

    // 降级材质：ultraThinMaterial + 厚度模糊 + 渐变边框高光。
    @ViewBuilder
    private func legacyBacking(cornerRadius: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        shape.fill(.ultraThinMaterial)
            .overlay(shape.fill(LinearGradient(
                colors: [Color.white.opacity(0.28 * core.borderBrightness), Color.white.opacity(0.02)],
                startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(shape.stroke(LinearGradient(
                colors: [Color.white.opacity(core.borderBrightness),
                         core.selectedTint.accentColor.opacity(0.5 * core.borderBrightness)],
                startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: CGFloat(1 + core.borderBrightness * 1.5)))
            .blur(radius: CGFloat(core.thickness * 0.15))
    }

    // 折射高光：径向光斑位置随拖拽偏移移动，强度由折射参数控制。
    @ViewBuilder
    private var refractionHighlight: some View {
        let centerX = 0.32 + Double(cardOffset.width / 500)
        let centerY = 0.2 - Double(cardOffset.height / 500)
        RoundedRectangle(cornerRadius: core.cornerRadius)
            .fill(RadialGradient(
                colors: [Color.white.opacity(0.55 * core.refraction), Color.white.opacity(0)],
                center: UnitPoint(x: centerX, y: centerY), startRadius: 8, endRadius: 220))
            .allowsHitTesting(false)
    }

    // MARK: 参数滑块
    private var parameterSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("材质参数", systemImage: "slider.horizontal.3").font(.headline)
            sliderRow(title: "厚度 / 模糊",
                      value: Binding(get: { core.thickness }, set: { core.updateThickness($0) }),
                      range: core.thicknessRange, display: String(format: "%.0f", core.thickness))
            sliderRow(title: "折射强度",
                      value: Binding(get: { core.refraction }, set: { core.updateRefraction($0) }),
                      range: core.refractionRange, display: String(format: "%.0f%%", core.refraction * 100))
            sliderRow(title: "饱和度",
                      value: Binding(get: { core.saturation }, set: { core.updateSaturation($0) }),
                      range: core.saturationRange, display: String(format: "%.2f", core.saturation))
            sliderRow(title: "不透明度",
                      value: Binding(get: { core.opacity }, set: { core.updateOpacity($0) }),
                      range: core.opacityRange, display: String(format: "%.0f%%", core.opacity * 100))
            sliderRow(title: "边框亮度",
                      value: Binding(get: { core.borderBrightness }, set: { core.updateBorderBrightness($0) }),
                      range: core.borderRange, display: String(format: "%.0f%%", core.borderBrightness * 100))
            sliderRow(title: "圆角半径",
                      value: Binding(get: { core.cornerRadius }, set: { core.updateCornerRadius($0) }),
                      range: core.cornerRange, display: String(format: "%.0f", core.cornerRadius))
        }
        .padding().background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, display: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(display).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }

    // MARK: 色调主题
    private var tintSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("色调主题", systemImage: "paintpalette").font(.headline)
            HStack(spacing: 12) {
                ForEach(GlassMaterialLabTint.allCases) { tint in
                    Button { core.selectTint(tint) } label: {
                        VStack(spacing: 6) {
                            Circle()
                                .fill(LinearGradient(colors: [tint.lightColor, tint.deepColor],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(width: 38, height: 38)
                                .overlay(Circle().stroke(
                                    core.selectedTint == tint ? Color.primary : Color.clear, lineWidth: 2))
                            Text(tint.displayName).font(.caption2)
                                .foregroundStyle(core.selectedTint == tint ? Color.primary : Color.secondary)
                        }
                    }.buttonStyle(.plain)
                }
            }.frame(maxWidth: .infinity)
        }
        .padding().background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: 预设管理
    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("我的预设", systemImage: "square.stack.3d.up").font(.headline)
                Spacer()
                Button { withAnimation { showSaveField.toggle() } } label: {
                    Image(systemName: "plus.circle.fill")
                }
            }
            if showSaveField {
                HStack {
                    TextField("预设名称", text: $presetName).textFieldStyle(.roundedBorder)
                    Button("保存") {
                        core.saveCurrentAsPreset(named: presetName)
                        presetName = ""
                        showSaveField = false
                    }.buttonStyle(.borderedProminent)
                    .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if core.presets.isEmpty {
                Text("暂无预设，点击 + 保存当前材质").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(core.presets) { preset in presetRow(preset) }
            }
            Button("恢复默认参数") { withAnimation { core.resetToDefault() } }.font(.caption)
        }
        .padding().background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private func presetRow(_ preset: GlassMaterialLabPreset) -> some View {
        HStack {
            Button { core.applyPreset(preset) } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(LinearGradient(colors: [preset.tint.lightColor, preset.tint.deepColor],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 20, height: 20)
                    Text(preset.name).foregroundStyle(.primary)
                    if core.activePresetID == preset.id {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
            }.buttonStyle(.plain)
            Spacer()
            Button(role: .destructive) { core.deletePreset(id: preset.id) } label: {
                Image(systemName: "trash").font(.caption)
            }.buttonStyle(.plain)
        }.padding(.vertical, 6)
    }
}
