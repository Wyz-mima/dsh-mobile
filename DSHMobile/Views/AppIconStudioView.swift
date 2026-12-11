//
//  AppIconStudioView.swift
//  AppIconStudio
//
//  样式表单 + 多尺寸实时预览 + 导出（相册 / ShareLink）+ 命名预设管理。
//  仅依赖 SwiftUI + UIKit，iOS 17+（Xcode 16.4 / iOS 18.5 SDK）。
//
import SwiftUI
import UIKit

struct AppIconStudioView: View {
    @StateObject private var store = AppIconStudioStore()
    @State private var photoSaver = AppIconPhotoSaver()
    @State private var presetName = ""
    @State private var shareItem: AppIconShareItem?
    @State private var toast = ""
    @State private var showToast = false
    @State private var showSymbolPicker = false

    /// 可选 SF Symbol 名称池。
    private let symbols = ["sparkles", "star.fill", "heart.fill", "bolt.fill", "moon.stars.fill",
                           "leaf.fill", "flame.fill", "circle.grid.hex.fill", "camera.fill",
                           "waveform.path.ecg", "chevron.left.forwardslash.chevron.right", "app.fill"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    previewSection
                    sizeSection
                    backgroundSection
                    symbolSection
                    textSection
                    decorationSection
                    exportSection
                    presetsSection
                }
                .padding(16)
            }
            .navigationTitle("AppIcon Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.randomizePalette()
                        showMessage("已随机配色")
                    } label: {
                        Image(systemName: "dice")
                    }
                }
            }
            .onAppear { store.loadPresets() }
            .sheet(item: $shareItem) { item in shareSheet(item) }
            .overlay(alignment: .bottom) {
                if showToast { toastView }
            }
        }
    }

    // MARK: - 预览
    private var previewSection: some View {
        VStack(spacing: 10) {
            Image(uiImage: store.previewImage())
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 340)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(.quaternary, lineWidth: 1))
                .shadow(radius: 8)
            Text("实时预览 · \(store.selectedSize.name)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 尺寸
    private var sizeSection: some View {
        SectionCard(title: "尺寸预设") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AppIconSizePreset.all) { preset in
                        Button {
                            store.selectedSize = preset
                        } label: {
                            VStack(spacing: 4) {
                                Text(preset.name).font(.caption.weight(.semibold))
                                Text("\(Int(preset.size.width))×\(Int(preset.size.height))")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(store.selectedSize.id == preset.id
                                        ? Color.accentColor.opacity(0.18)
                                        : Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    // MARK: - 背景
    private var backgroundSection: some View {
        SectionCard(title: "背景样式") {
            Picker("样式", selection: $store.config.backgroundStyle) {
                ForEach(AppIconBackgroundStyle.allCases) { style in
                    Text(style.label).tag(style)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                ColorPicker("主色", selection: baseColorBinding)
                ColorPicker("辅色", selection: accentColorBinding)
            }

            if store.config.backgroundStyle == .linearGradient {
                Picker("方向", selection: $store.config.gradientDirection) {
                    ForEach(AppIconGradientDirection.allCases) { direction in
                        Text(direction.label).tag(direction)
                    }
                }
                .pickerStyle(.menu)
            }
            if store.config.backgroundStyle == .grid {
                Slider(value: $store.config.gridSpacing, in: 16...160, step: 4) {
                    Text("网格间距 \(Int(store.config.gridSpacing))")
                }
            }
            if store.config.backgroundStyle == .noise {
                Slider(value: $store.config.noiseIntensity, in: 0...1) {
                    Text("噪点强度 \(Int(store.config.noiseIntensity * 100))%")
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(AppIconPalette.all) { palette in
                        Button { store.applyPalette(palette) } label: {
                            HStack(spacing: 6) {
                                Circle().fill(palette.base.swiftUIColor).frame(width: 16, height: 16)
                                Circle().fill(palette.accent.swiftUIColor).frame(width: 16, height: 16)
                                Text(palette.name).font(.caption)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.08))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    // MARK: - 符号
    private var symbolSection: some View {
        SectionCard(title: "前景符号") {
            Toggle("显示符号", isOn: $store.config.symbol.enabled)
            Button { showSymbolPicker = true } label: {
                HStack {
                    Image(systemName: store.config.symbol.name)
                    Text("符号：\(store.config.symbol.name)")
                    Spacer()
                    Text("更换").foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showSymbolPicker) { symbolPicker }
            Slider(value: $store.config.symbol.sizeRatio, in: 0.1...0.6) {
                Text("大小 \(Int(store.config.symbol.sizeRatio * 100))%")
            }
            ColorPicker("颜色", selection: symbolColorBinding)
            Slider(value: $store.config.symbol.opacity, in: 0...1) {
                Text("透明度 \(Int(store.config.symbol.opacity * 100))%")
            }
        }
    }

    private var symbolPicker: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64))], spacing: 14) {
                    ForEach(symbols, id: \.self) { name in
                        Button {
                            store.config.symbol.name = name
                            showSymbolPicker = false
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: name).font(.title2)
                                Text(name).font(.caption2).lineLimit(1)
                            }
                            .frame(width: 64, height: 64)
                            .background(Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                    }
                }
                .padding()
            }
            .navigationTitle("选择符号")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showSymbolPicker = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 文字
    private var textSection: some View {
        SectionCard(title: "文字") {
            Toggle("显示标题", isOn: $store.config.title.enabled)
            TextField("标题内容", text: $store.config.title.text)
                .textFieldStyle(.roundedBorder)
            Picker("标题字重", selection: $store.config.title.weight) {
                ForEach(AppIconFontWeight.allCases) { weight in
                    Text(weight.label).tag(weight)
                }
            }
            .pickerStyle(.segmented)
            Slider(value: $store.config.title.sizeRatio, in: 0.03...0.18) {
                Text("标题大小 \(Int(store.config.title.sizeRatio * 100))%")
            }
            ColorPicker("标题颜色", selection: titleColorBinding)

            Divider()
            Toggle("显示副标题", isOn: $store.config.subtitle.enabled)
            TextField("副标题内容", text: $store.config.subtitle.text)
                .textFieldStyle(.roundedBorder)
            Picker("副标题字重", selection: $store.config.subtitle.weight) {
                ForEach(AppIconFontWeight.allCases) { weight in
                    Text(weight.label).tag(weight)
                }
            }
            .pickerStyle(.segmented)
            Slider(value: $store.config.subtitle.sizeRatio, in: 0.02...0.12) {
                Text("副标题大小 \(Int(store.config.subtitle.sizeRatio * 100))%")
            }
            ColorPicker("副标题颜色", selection: subtitleColorBinding)
        }
    }

    // MARK: - 装饰
    private var decorationSection: some View {
        SectionCard(title: "装饰元素") {
            Toggle("圆角矩形边框", isOn: $store.config.showBorder)
            Toggle("中心光晕", isOn: $store.config.showGlow)
            Toggle("几何圆点", isOn: $store.config.showDots)
            Toggle("装饰线条", isOn: $store.config.showLines)
            Slider(value: $store.config.cornerRadiusRatio, in: 0.05...0.45) {
                Text("边框圆角 \(Int(store.config.cornerRadiusRatio * 100))%")
            }
        }
    }

    // MARK: - 导出
    private var exportSection: some View {
        SectionCard(title: "导出") {
            HStack(spacing: 12) {
                Button {
                    saveToPhotos()
                } label: {
                    Label("存相册", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button { makeShareItem() } label: {
                    Label("分享", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            Text("导出尺寸：\(Int(store.selectedSize.size.width))×\(Int(store.selectedSize.size.height)) px（PNG）")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func saveToPhotos() {
        let image = store.renderImage()
        photoSaver.save(image) { success, error in
            let message = success ? "已保存到相册"
                : "保存失败：\(error?.localizedDescription ?? "未知错误")"
            showMessage(message)
        }
    }

    /// 按目标尺寸渲染成 PNG Data，交给 ShareLink 分享。
    private func makeShareItem() {
        guard let data = store.renderImage().pngData() else {
            showMessage("生成图片数据失败")
            return
        }
        shareItem = AppIconShareItem(data: data)
    }

    private func shareSheet(_ item: AppIconShareItem) -> some View {
        NavigationStack {
            VStack(spacing: 18) {
                if let image = UIImage(data: item.data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                ShareLink(item: item.data,
                          preview: SharePreview("AppIcon Studio 图标")) {
                    Label("分享 PNG 数据", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle("分享")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { shareItem = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 预设管理
    private var presetsSection: some View {
        SectionCard(title: "预设管理") {
            HStack {
                TextField("预设名称", text: $presetName)
                    .textFieldStyle(.roundedBorder)
                Button {
                    store.savePreset(name: presetName)
                    presetName = ""
                    showMessage("预设已保存")
                } label: {
                    Text("保存")
                }
                .buttonStyle(.borderedProminent)
            }
            if store.presets.isEmpty {
                Text("暂无预设，保存后可在此快速切换与删除。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(store.presets) { preset in
                        HStack {
                            Button {
                                store.applyPreset(preset)
                                showMessage("已应用：\(preset.name)")
                            } label: {
                                Label(preset.name, systemImage: "square.stack")
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.deletePreset(id: preset.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    // MARK: - 辅助
    private func showMessage(_ text: String) {
        toast = text
        withAnimation { showToast = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { showToast = false }
        }
    }

    private var toastView: some View {
        Text(toast)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var baseColorBinding: Binding<Color> {
        Binding(get: { store.config.baseColor.swiftUIColor },
                set: { store.config.baseColor = AppIconColor($0) })
    }
    private var accentColorBinding: Binding<Color> {
        Binding(get: { store.config.accentColor.swiftUIColor },
                set: { store.config.accentColor = AppIconColor($0) })
    }
    private var symbolColorBinding: Binding<Color> {
        Binding(get: { store.config.symbol.color.swiftUIColor },
                set: { store.config.symbol.color = AppIconColor($0) })
    }
    private var titleColorBinding: Binding<Color> {
        Binding(get: { store.config.title.color.swiftUIColor },
                set: { store.config.title.color = AppIconColor($0) })
    }
    private var subtitleColorBinding: Binding<Color> {
        Binding(get: { store.config.subtitle.color.swiftUIColor },
                set: { store.config.subtitle.color = AppIconColor($0) })
    }
}

/// ShareLink 分享用的临时数据项（Data 直接作为 item）。
struct AppIconShareItem: Identifiable {
    let id = UUID()
    let data: Data
}

/// 通用分组容器。
private struct SectionCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
