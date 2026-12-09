import Foundation
import SwiftUI
import PhotosUI
import UIKit

// 照片水印工坊：可无参初始化 WatermarkStudioView()
struct WatermarkStudioView: View {

    @StateObject private var core = WatermarkStudioCore()
    @State private var selectedSourceItems: [PhotosPickerItem] = []
    @State private var selectedWatermarkItem: PhotosPickerItem?
    @State private var templateName: String = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sourceSection
                    Divider()
                    configSection
                    Divider()
                    previewSection
                    Divider()
                    templateSection
                }
                .padding()
            }
            .navigationTitle("照片水印工坊")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: core.configuration) { _ in
                core.renderPreview()
            }
            .alert("提示", isPresented: Binding(
                get: { core.statusMessage != nil },
                set: { if !$0 { core.statusMessage = nil } }
            )) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(core.statusMessage ?? "")
            }
        }
    }

    // MARK: ① 主图选择（支持多选批量导出）
    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("① 选择主图").font(.headline)
            PhotosPicker(selection: Binding(
                get: { selectedSourceItems },
                set: { newItems in
                    selectedSourceItems = newItems
                    loadSourceImages(from: newItems)
                }
            ), maxSelectionCount: 12, matching: .images) {
                Label("从相册选择照片（可多选）", systemImage: "photo.stack")
            }
            .buttonStyle(.borderedProminent)

            if core.sourceImages.isEmpty {
                Text("尚未选择照片，选择后可实时预览水印效果。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(core.sourceImages.indices, id: \.self) { index in
                            Image(uiImage: core.sourceImages[index])
                                .resizable()
                                .scaledToFill()
                                .frame(width: 64, height: 64)
                                .clipped()
                                .cornerRadius(8)
                        }
                    }
                }
                Text("已选择 \(core.sourceImages.count) 张照片，导出时将批量叠加水印。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: ② 水印配置面板
    private var configSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("② 水印设置").font(.headline)

            Toggle("启用文字水印", isOn: Binding(
                get: { core.configuration.isTextEnabled },
                set: { core.configuration.isTextEnabled = $0 }
            ))

            if core.configuration.isTextEnabled {
                TextField("水印文字内容", text: Binding(
                    get: { core.configuration.text },
                    set: { core.configuration.text = $0 }
                ))
                .textFieldStyle(.roundedBorder)

                labeledSlider(
                    title: "字体大小",
                    value: Binding(
                        get: { core.configuration.fontSize },
                        set: { core.configuration.fontSize = $0 }
                    ),
                    range: 12...120,
                    format: "%.0f"
                )

                HStack {
                    Text("文字颜色").font(.subheadline)
                    Spacer()
                    ColorPicker("文字颜色", selection: Binding(
                        get: {
                            let c = core.configuration.textColor
                            return Color(red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
                        },
                        set: { newColor in
                            applyTextColor(newColor)
                        }
                    ))
                    .labelsHidden()
                }
            }

            Toggle("启用图片水印", isOn: Binding(
                get: { core.configuration.isImageEnabled },
                set: { core.configuration.isImageEnabled = $0 }
            ))

            if core.configuration.isImageEnabled {
                PhotosPicker(selection: Binding(
                    get: { selectedWatermarkItem },
                    set: { newItem in
                        selectedWatermarkItem = newItem
                        loadWatermarkImage(from: newItem)
                    }
                ), matching: .images) {
                    Label("选择一张小图作为水印", systemImage: "photo.on.rectangle.angled")
                }
                .buttonStyle(.bordered)
                if let mark = core.watermarkImage {
                    Image(uiImage: mark)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 60)
                        .cornerRadius(6)
                }
                labeledSlider(
                    title: "水印大小",
                    value: Binding(
                        get: { core.configuration.imageScale },
                        set: { core.configuration.imageScale = $0 }
                    ),
                    range: 0.05...0.8,
                    format: "%.2f"
                )
            }

            labeledSlider(
                title: "透明度",
                value: Binding(
                    get: { core.configuration.opacity },
                    set: { core.configuration.opacity = $0 }
                ),
                range: 0...1,
                format: "%.2f"
            )

            labeledSlider(
                title: "旋转角度",
                value: Binding(
                    get: { core.configuration.rotation },
                    set: { core.configuration.rotation = $0 }
                ),
                range: 0...360,
                format: "%.0f°"
            )

            Toggle("平铺水印模式", isOn: Binding(
                get: { core.configuration.isTiled },
                set: { core.configuration.isTiled = $0 }
            ))

            if core.configuration.isTiled {
                labeledSlider(
                    title: "平铺间距",
                    value: Binding(
                        get: { core.configuration.tileSpacing },
                        set: { core.configuration.tileSpacing = $0 }
                    ),
                    range: 0...200,
                    format: "%.0f"
                )
            } else {
                positionGrid
            }

            Button("恢复默认设置") {
                core.resetConfiguration()
            }
            .buttonStyle(.bordered)
        }
    }

    // 九宫格位置选择
    private var positionGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("水印位置（九宫格）").font(.subheadline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 6) {
                ForEach(WatermarkPosition.allCases) { position in
                    let isSelected = core.configuration.position == position
                    Button {
                        core.configuration.position = position
                    } label: {
                        Text(position.displayName)
                            .font(.caption)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(isSelected ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.08))
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: ③ 实时预览与导出
    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("③ 实时预览与导出").font(.headline)

            Group {
                if let preview = core.previewImage {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .cornerRadius(10)
                } else if let first = core.sourceImages.first {
                    Image(uiImage: first)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .cornerRadius(10)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.secondary.opacity(0.08))
                        VStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary)
                            Text("请先选择照片以查看水印预览")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(height: 200)
                }
            }

            HStack(spacing: 12) {
                Button("刷新预览") {
                    core.renderPreview()
                }
                .buttonStyle(.bordered)

                Button("导出到相册") {
                    core.exportToPhotos()
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.sourceImages.isEmpty)
            }
        }
    }

    // MARK: ④ 模板列表
    private var templateSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("④ 水印模板").font(.headline)

            HStack {
                TextField("模板名称", text: $templateName)
                    .textFieldStyle(.roundedBorder)
                Button("保存") {
                    core.saveTemplate(name: templateName)
                    templateName = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.sourceImages.isEmpty)
            }

            if core.templates.isEmpty {
                Text("暂无模板，配置好水印后点击「保存」即可复用。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(core.templates) { template in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(template.name).font(.subheadline)
                            Text(formattedDate(template.createdAt))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("应用") {
                            core.applyTemplate(template)
                        }
                        .buttonStyle(.bordered)
                        Button("删除") {
                            core.deleteTemplate(template)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    // MARK: 辅助方法
    private func labeledSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }

    private func applyTextColor(_ color: Color) {
        let uiColor = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            core.configuration.textColor = WatermarkColor(
                red: Double(r),
                green: Double(g),
                blue: Double(b),
                alpha: Double(a)
            )
        }
    }

    private func loadSourceImages(from items: [PhotosPickerItem]) {
        guard !items.isEmpty else {
            core.setSourceImages([])
            return
        }
        Task {
            var loaded: [UIImage] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    loaded.append(image)
                }
            }
            await MainActor.run {
                core.setSourceImages(loaded)
            }
        }
    }

    private func loadWatermarkImage(from item: PhotosPickerItem?) {
        guard let item else {
            core.setWatermarkImage(nil)
            return
        }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                await MainActor.run {
                    core.setWatermarkImage(image)
                }
            }
        }
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter.string(from: date)
    }
}
