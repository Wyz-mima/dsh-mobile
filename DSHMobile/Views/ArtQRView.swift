import SwiftUI
import UIKit

@MainActor
struct ArtQRView: View {
    @StateObject private var store = ArtQRStore()
    @State private var saver = ArtQRPhotoSaver()
    @State private var presetName: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    previewSection
                    inputSection
                    shapeSection
                    colorSection
                    effectSection
                    logoSection
                    presetSection
                    exportSection
                }
                .padding(16)
            }
            .navigationTitle("ArtQR 艺术二维码")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { store.regenerate() }
            .onChange(of: store.inputText) { store.regenerate() }
            .onChange(of: store.style.correctionLevel) { store.regenerate() }
        }
    }

    // MARK: - Preview

    private var previewImage: UIImage? {
        guard let matrix = store.matrix else { return nil }
        return ArtQRRenderer.render(matrix: matrix, style: store.style, pixelSize: 720)
    }

    private var previewSection: some View {
        VStack(spacing: 8) {
            if let image = previewImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                ZStack {
                    Color(uiColor: .secondarySystemBackground)
                    VStack(spacing: 8) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 44))
                            .foregroundStyle(.secondary)
                        Text("输入内容后生成二维码矩阵")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            if let matrix = store.matrix {
                Text("矩阵 \(matrix.size)×\(matrix.size) · 纠错 \(store.style.correctionLevel.rawValue)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Input

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("内容").font(.headline)
            TextField("输入文本或链接", text: $store.inputText)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Text("修改内容会即时刷新矩阵与预览。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Shape & density

    private var shapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("形状与密度").font(.headline)

            Picker("圆点形状", selection: $store.style.dotShape) {
                ForEach(ArtQRDotShape.allCases) { shape in
                    Text(shape.label).tag(shape)
                }
            }
            .pickerStyle(.segmented)

            Picker("纠错级别", selection: $store.style.correctionLevel) {
                ForEach(ArtQRCorrectionLevel.allCases) { level in
                    Text(level.rawValue).tag(level)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("点间距")
                    Spacer()
                    Text(String(format: "%.0f%%", store.style.dotSpacing * 100))
                        .foregroundStyle(.secondary)
                }
                Slider(value: $store.style.dotSpacing, in: 0...0.6, step: 0.01)
            }

            Stepper("留白 \(store.style.quietZone) 格", value: $store.style.quietZone, in: 0...10)
            Text(store.style.correctionLevel.hint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Colors

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("配色").font(.headline)
            ColorPicker("前景色", selection: foregroundBinding)
            ColorPicker("背景色", selection: backgroundBinding)
            ColorPicker("渐变色", selection: gradientBinding)
        }
    }

    private var foregroundBinding: Binding<Color> {
        colorBinding(hex: \.foregroundHex)
    }

    private var backgroundBinding: Binding<Color> {
        colorBinding(hex: \.backgroundHex)
    }

    private var gradientBinding: Binding<Color> {
        colorBinding(hex: \.gradientHex)
    }

    private func colorBinding(hex keyPath: WritableKeyPath<ArtQRStyle, String>) -> Binding<Color> {
        Binding(
            get: { Color(uiColor: artqrUIColor(hex: store.style[keyPath: keyPath])) },
            set: { color in
                let maybeCG = color.cgColor as CGColor?
                let ui: UIColor = maybeCG.map { UIColor(cgColor: $0) } ?? .black
                store.style[keyPath: keyPath] = artqrHexString(ui)
            }
        )
    }

    // MARK: - Gradient effect

    private var effectSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("渐变效果").font(.headline)
            Toggle("启用双色线性渐变", isOn: $store.style.gradientEnabled)
            if store.style.gradientEnabled {
                Text("渐变沿左上到右下方向，按模块位置在前景色与渐变色之间插值。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Center logo

    private var logoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("中心 Logo").font(.headline)
            Toggle("启用中心留空", isOn: $store.style.logoEnabled)
            if store.style.logoEnabled {
                Picker("Logo 类型", selection: $store.style.logoUseSymbol) {
                    Text("SF Symbol").tag(true)
                    Text("文字").tag(false)
                }
                .pickerStyle(.segmented)

                if store.style.logoUseSymbol {
                    TextField("符号名", text: $store.style.logoSymbol)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("示例：star.fill、heart.fill、bolt.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    TextField("Logo 文字", text: $store.style.logoText)
                        .textFieldStyle(.roundedBorder)
                }
                Text("建议将纠错级别设为 H 或 Q，以保证中心遮挡后仍可扫描。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Presets

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("样式预设").font(.headline)
            ForEach(store.presets) { preset in
                HStack(spacing: 8) {
                    Button {
                        store.apply(preset)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(uiColor: artqrUIColor(hex: preset.style.foregroundHex)))
                                .frame(width: 18, height: 18)
                            Text(preset.name)
                            Spacer()
                            if preset.isBuiltIn {
                                Text("内置")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    if !preset.isBuiltIn {
                        Button(role: .destructive) {
                            store.delete(preset)
                        } label: {
                            Image(systemName: "trash").imageScale(.small)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, 2)
            }
            Divider()
            HStack {
                TextField("新预设名称", text: $presetName)
                    .textFieldStyle(.roundedBorder)
                Button("保存当前") {
                    store.savePreset(named: presetName)
                    presetName = ""
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: - Export

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("导出").font(.headline)
            HStack(spacing: 12) {
                ShareLink(item: store.exportPNG(),
                          preview: SharePreview("ArtQR 二维码",
                                                image: Image(systemName: "qrcode"))) {
                    Label("分享 Data", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    savePhoto()
                } label: {
                    Label("存相册", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            if !store.message.isEmpty {
                Text(store.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func savePhoto() {
        guard let image = previewImage else { return }
        let target = store
        saver.onResult = { _, message in
            DispatchQueue.main.async { target.message = message }
        }
        saver.save(image: image)
    }
}
