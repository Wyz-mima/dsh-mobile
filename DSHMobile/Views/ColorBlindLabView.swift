import SwiftUI

@MainActor
struct ColorBlindLabView: View {
    @StateObject private var store: ColorBlindLabStore

    @MainActor
    init() {
        _store = StateObject(wrappedValue: ColorBlindLabStore())
    }

    private var conflicts: [ColorBlindLabDiagnosis.Conflict] {
        return ColorBlindLabDiagnosis.conflicts(in: store.palette, simulation: store.simulation)
    }

    private var reportText: String {
        return ColorBlindLabReport.text(palette: store.palette,
                                        simulation: store.simulation,
                                        foreground: store.foregroundColor(),
                                        background: store.backgroundColor(),
                                        conflicts: conflicts)
    }

    private var reportData: Data {
        return Data(reportText.utf8)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    exampleSection
                    paletteSection
                    simulationSection
                    contrastSection
                    diagnosisSection
                    exportSection
                }
                .padding()
            }
            .navigationTitle("ColorBlindLab")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: 示例配色

    private var exampleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("示例配色").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ColorBlindLabExample.allCases) { example in
                        Button {
                            store.apply(example: example)
                        } label: {
                            HStack(spacing: 4) {
                                ForEach(example.palette) { color in
                                    Circle()
                                        .fill(color.swiftColor)
                                        .frame(width: 14, height: 14)
                                }
                                Text(example.title).font(.caption)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.12))
                            .cornerRadius(12)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: 色板编辑

    private func colorBinding(at index: Int) -> Binding<ColorBlindLabColor> {
        return Binding(
            get: { return store.palette[index] },
            set: { newValue in
                store.palette[index] = newValue
                store.persist()
            }
        )
    }

    private var paletteSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("色板编辑").font(.headline)
                Spacer()
                Button {
                    store.addColor()
                } label: {
                    Label("添加颜色", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }
            ForEach(Array(store.palette.indices), id: \.self) { index in
                ColorBlindLabPaletteRow(
                    color: colorBinding(at: index),
                    index: index,
                    onDelete: { store.removeColor(at: index) }
                )
            }
        }
    }

    // MARK: 色觉模拟对照

    private var simulationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("色觉模拟对照").font(.headline)
            Picker("模拟类型", selection: $store.simulation) {
                ForEach(ColorBlindLabSimulation.allCases) { type in
                    Text(type.title).tag(type)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 6) {
                Text("#").frame(width: 20, alignment: .center).font(.caption2)
                Text("正常").frame(maxWidth: .infinity).font(.caption2)
                ForEach(ColorBlindLabSimulation.allCases) { type in
                    Text(type.title.components(separatedBy: " ").first ?? type.title)
                        .frame(maxWidth: .infinity).font(.caption2)
                }
            }

            ForEach(Array(store.palette.enumerated()), id: \.element.id) { index, color in
                HStack(spacing: 6) {
                    Text("\(index + 1)").frame(width: 20, alignment: .center).font(.caption2)
                    colorBlindLabSwatch(color.swiftColor)
                    ForEach(ColorBlindLabSimulation.allCases) { type in
                        colorBlindLabSwatch(type.simulate(color).swiftColor)
                    }
                }
            }
            Text("矩阵近似模拟，仅供设计检查参考，不作为医学诊断。")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    // MARK: 对比度检查

    private var contrastSection: some View {
        let foreground = store.foregroundColor()
        let background = store.backgroundColor()
        let ratio = ColorBlindLabContrast.ratio(foreground, background)
        return VStack(alignment: .leading, spacing: 10) {
            Text("对比度检查 (WCAG)").font(.headline)
            HStack(spacing: 16) {
                VStack(spacing: 4) {
                    Text("前景").font(.caption).foregroundColor(.secondary)
                    Picker("前景", selection: $store.foregroundIndex) {
                        ForEach(Array(store.palette.indices), id: \.self) { index in
                            Text("色 \(index + 1)").tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                }
                VStack(spacing: 4) {
                    Text("背景").font(.caption).foregroundColor(.secondary)
                    Picker("背景", selection: $store.backgroundIndex) {
                        ForEach(Array(store.palette.indices), id: \.self) { index in
                            Text("色 \(index + 1)").tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            HStack(spacing: 14) {
                Text("Aa")
                    .font(.largeTitle.weight(.bold))
                    .foregroundColor(foreground.swiftColor)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(background.swiftColor)
                    .cornerRadius(10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%.2f : 1", ratio))
                        .font(.title2.weight(.semibold))
                    Text(ColorBlindLabContrast.verdict(ratio))
                        .font(.subheadline)
                        .foregroundColor(ratio >= 4.5 ? .green : .orange)
                }
            }
            Text(ColorBlindLabContrast.advice(ratio))
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: 区分度诊断

    private var diagnosisSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("区分度诊断").font(.headline)
            if conflicts.isEmpty {
                Text("当前模拟下未发现过于接近的颜色对。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else {
                ForEach(conflicts) { conflict in
                    colorBlindLabConflictRow(conflict)
                }
            }
        }
    }

    private func colorBlindLabConflictRow(_ conflict: ColorBlindLabDiagnosis.Conflict) -> some View {
        let suggestion = ColorBlindLabDiagnosis.suggestion(for: conflict.second, awayFrom: conflict.first)
        return VStack(alignment: .leading, spacing: 6) {
            Text("色 \(conflict.firstIndex + 1) ↔ 色 \(conflict.secondIndex + 1) · 距离 \(String(format: "%.1f", conflict.distance))")
                .font(.subheadline.weight(.medium))
            HStack(spacing: 8) {
                colorBlindLabSwatch(conflict.simulatedFirst.swiftColor)
                colorBlindLabSwatch(conflict.simulatedSecond.swiftColor)
                Image(systemName: "arrow.right").foregroundColor(.secondary)
                colorBlindLabSwatch(suggestion.swiftColor)
            }
            Text("建议把色 \(conflict.secondIndex + 1) 调整为 \(suggestion.hexString)，拉开明度差")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
    }

    private func colorBlindLabSwatch(_ color: Color) -> some View {
        return RoundedRectangle(cornerRadius: 6)
            .fill(color)
            .frame(height: 34)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12), lineWidth: 1))
    }

    // MARK: 导出与持久化

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("报告").font(.headline)
            Text("报告含色板、模拟类型、WCAG 对比度判定与冲突建议；色板会自动保存在本机。")
                .font(.caption)
                .foregroundColor(.secondary)
            ShareLink(item: reportData) {
                Label("导出文本报告", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

// MARK: - 单行色板编辑器

struct ColorBlindLabPaletteRow: View {
    @Binding var color: ColorBlindLabColor
    let index: Int
    let onDelete: () -> Void

    @State private var hexText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(color.swiftColor)
                    .frame(width: 36, height: 36)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.15), lineWidth: 1))
                Text("色 \(index + 1)")
                    .font(.subheadline.weight(.medium))
                Spacer()
                TextField("#RRGGBB", text: $hexText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                    .autocapitalization(.allCharacters)
                    .autocorrectionDisabled(true)
                    .onSubmit(commitHex)
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }
            colorBlindLabSlider(title: "H", value: $color.hue)
            colorBlindLabSlider(title: "S", value: $color.saturation)
            colorBlindLabSlider(title: "V", value: $color.brightness)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(12)
        .onAppear { hexText = color.hexString }
        .onChange(of: color.hexString) { _, newValue in
            if hexText != newValue { hexText = newValue }
        }
    }

    private func colorBlindLabSlider(title: String, value: Binding<Double>) -> some View {
        return HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .frame(width: 14, alignment: .leading)
            Slider(value: value, in: 0.0...1.0)
        }
    }

    private func commitHex() {
        if let parsed = ColorBlindLabColor.from(hex: hexText) {
            color.r = parsed.r
            color.g = parsed.g
            color.b = parsed.b
        } else {
            hexText = color.hexString
        }
    }
}
