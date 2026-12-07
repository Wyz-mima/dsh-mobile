//  ImageEditView.swift
//  DSHMobile · 本地图片编辑（多模态方向，自包含，仅系统框架）
//
//  目标环境：Swift 5.9 / iOS 17+ / Xcode 16.4 / iPhoneOS18.5 SDK
//  - 不使用任何 iOS 26 专属 API。
//  - 主视图 ImageEditView；编辑器通过 .sheet(item:) 绑定 Identifiable 状态打开，
//    避免 fullScreenCover 绑定 UUID 造成的 SwiftUI 类型检查超时。
//  - 复杂滤镜链拆成小函数；CIFilter 可选返回全部做 nil 兜底。
//  - 本文件不依赖工程内任何自定义类型，可独立拷贝编译。

import Foundation
import SwiftUI
import UIKit
import PhotosUI
import Photos
import CoreImage

// MARK: - 滤镜参数

/// 一组可叠加的 Core Image 调整参数。用户滑块参数会叠加到预设参数之上。
struct ImageEditParameters {
    var brightness: Double = 0     // 亮度 -1 ... 1
    var contrast: Double = 1       // 对比度 0 ... 2
    var saturation: Double = 1     // 饱和度 0 ... 2
    var sepia: Double = 0          // 复古强度 0 ... 1
    var blur: Double = 0           // 模糊半径 0 ... 6
    var vignette: Double = 0       // 暗角强度 0 ... 1
    var redBias: CGFloat = 0       // 色偏：红（-0.1 ... 0.1）
    var greenBias: CGFloat = 0     // 色偏：绿
    var blueBias: CGFloat = 0      // 色偏：蓝
}

// MARK: - 滤镜预设

/// 预设缩略图网格的数据源。String rawValue 天然 Hashable / Identifiable。
enum ImageEditPreset: String, CaseIterable, Identifiable {
    case original = "原图"
    case vivid = "鲜明"
    case mono = "黑白"
    case vintage = "复古"
    case cool = "冷调"
    case warm = "暖调"
    case soft = "柔焦"
    case noir = "暗角黑白"

    var id: String { rawValue }

    /// 构造参数按声明顺序书写，避免 Swift 5.9 参数顺序告警。
    var parameters: ImageEditParameters {
        switch self {
        case .original:
            return ImageEditParameters()
        case .vivid:
            return ImageEditParameters(brightness: 0.05, contrast: 1.25, saturation: 1.35,
                                       sepia: 0, blur: 0, vignette: 0.1,
                                       redBias: 0, greenBias: 0, blueBias: 0)
        case .mono:
            return ImageEditParameters(brightness: 0, contrast: 1.1, saturation: 0,
                                       sepia: 0, blur: 0, vignette: 0,
                                       redBias: 0, greenBias: 0, blueBias: 0)
        case .vintage:
            return ImageEditParameters(brightness: 0.04, contrast: 0.95, saturation: 0.85,
                                       sepia: 0.7, blur: 0, vignette: 0.25,
                                       redBias: 0.02, greenBias: 0, blueBias: -0.02)
        case .cool:
            return ImageEditParameters(brightness: 0.02, contrast: 1.08, saturation: 0.92,
                                       sepia: 0, blur: 0, vignette: 0.05,
                                       redBias: -0.02, greenBias: 0, blueBias: 0.05)
        case .warm:
            return ImageEditParameters(brightness: 0.05, contrast: 1.05, saturation: 1.08,
                                       sepia: 0.12, blur: 0, vignette: 0.05,
                                       redBias: 0.05, greenBias: 0.01, blueBias: -0.03)
        case .soft:
            return ImageEditParameters(brightness: 0.06, contrast: 0.92, saturation: 0.9,
                                       sepia: 0, blur: 1.6, vignette: 0.08,
                                       redBias: 0, greenBias: 0, blueBias: 0)
        case .noir:
            return ImageEditParameters(brightness: -0.03, contrast: 1.5, saturation: 0,
                                       sepia: 0, blur: 0, vignette: 0.45,
                                       redBias: 0, greenBias: 0, blueBias: 0)
        }
    }
}

// MARK: - 编辑模型（全部 UI 更新都发生在主线程）

final class ImageEditModel: ObservableObject {
    @Published var source: UIImage?
    @Published var brightness: Double = 0
    @Published var contrast: Double = 1
    @Published var saturation: Double = 1
    @Published var rotationSteps = 0                       // 0...3，每步 90°
    @Published var cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)  // 归一化裁剪框
    @Published var preset: ImageEditPreset = .original
    @Published var thumbnails: [ImageEditPreset: UIImage] = [:]
    @Published var message = ""
    @Published var saved = false

    private let context = CIContext(options: nil)

    // MARK: 图片装载

    /// 缩放到安全边长，避免超大照片导致 CI 渲染内存峰值过高。
    func setImage(_ image: UIImage) {
        source = downscaled(image, maxSide: 4096)
        reset()
        rebuildThumbnails()
    }

    /// sheet 打开时若尚未装载（例如从外部直接推编辑器），补一次装载。
    func setImageIfNeeded(_ image: UIImage) {
        if source == nil { setImage(image) }
    }

    func reset() {
        brightness = 0
        contrast = 1
        saturation = 1
        rotationSteps = 0
        cropRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        preset = .original
        message = ""
        saved = false
    }

    func rotate(_ delta: Int) {
        rotationSteps = (rotationSteps + delta + 4) % 4
    }

    // MARK: 参数合成

    /// 预设 + 用户滑块叠加，并夹到安全区间。
    private func effectiveParameters() -> ImageEditParameters {
        var p = preset.parameters
        p.brightness = min(max(p.brightness + brightness, -1), 1)
        p.contrast = min(max(p.contrast * contrast, 0), 2)
        p.saturation = min(max(p.saturation * saturation, 0), 2)
        return p
    }

    // MARK: 渲染

    /// withCrop = false 用于裁剪框预览；true 用于对比与最终导出。
    func render(withCrop: Bool) -> UIImage? {
        guard let source, let base = oriented(source) else { return nil }
        let rotatedImage = rotated(base, steps: rotationSteps)
        return process(rotatedImage, p: effectiveParameters(), crop: withCrop ? cropRect : nil)
    }

    /// 对比滑块左侧原图（仅修正方向，不套任何滤镜）。
    var originalRendered: UIImage? {
        guard let source, let base = oriented(source) else { return nil }
        return uiImage(from: base.cropped(to: base.extent))
    }

    /// 主渲染链：每一环都是独立小函数，CIFilter 返回 nil 时回退为输入图。
    private func process(_ input: CIImage, p: ImageEditParameters, crop: CGRect?) -> UIImage? {
        let extent = input.extent                        // 限制滤镜扩张，防止无限 extent
        var out = applyColorControls(input, p: p)
        out = applyTint(out, p: p)
        out = applySepia(out, p: p)
        out = applyBlur(out, p: p)
        out = applyVignette(out, p: p)
        out = out.cropped(to: extent)
        if let crop { out = cropped(out, rect: crop) }
        return uiImage(from: out)
    }

    /// 缩略图：用小图生成一次，不随滑块实时刷新，避免滚动网格时卡顿。
    func rebuildThumbnails() {
        guard let source, let smallBase = oriented(downscaled(source, maxSide: 160)) else { return }
        var result: [ImageEditPreset: UIImage] = [:]
        for item in ImageEditPreset.allCases {
            result[item] = process(smallBase, p: item.parameters, crop: nil)
        }
        thumbnails = result
    }

    // MARK: Core Image 小函数

    private func oriented(_ image: UIImage) -> CIImage? {
        guard let ci = CIImage(image: image) else { return nil }
        return ci.oriented(forExifOrientation: exifOrientation(image.imageOrientation))
    }

    /// UIImage.Orientation 与 EXIF 值并非线性对应，显式映射。
    private func exifOrientation(_ orientation: UIImage.Orientation) -> Int32 {
        switch orientation {
        case .up: return 1
        case .down: return 3
        case .left: return 8
        case .right: return 6
        case .upMirrored: return 2
        case .downMirrored: return 4
        case .leftMirrored: return 5
        case .rightMirrored: return 7
        @unknown default: return 1
        }
    }

    private func rotated(_ image: CIImage, steps: Int) -> CIImage {
        guard steps != 0 else { return image }
        let e = image.extent
        let transform = CGAffineTransform(translationX: e.midX, y: e.midY)
            .rotated(by: CGFloat(steps) * .pi / 2)
            .translatedBy(x: -e.midX, y: -e.midY)
        return image.transformed(by: transform)
    }

    private func cropped(_ image: CIImage, rect: CGRect) -> CIImage {
        let e = image.extent
        let r = CGRect(x: e.origin.x + rect.minX * e.width,
                       y: e.origin.y + rect.minY * e.height,
                       width: rect.width * e.width,
                       height: rect.height * e.height)
        return image.cropped(to: r)
    }

    /// 统一构造 CIFilter：name 拼错 / 滤镜不可用时返回 nil，由调用方回退。
    private func filter(_ name: String, input: CIImage, params: [String: Any]) -> CIImage? {
        guard let f = CIFilter(name: name) else { return nil }
        f.setValue(input, forKey: kCIInputImageKey)
        for (key, value) in params { f.setValue(value, forKey: key) }
        return f.outputImage
    }

    private func applyColorControls(_ image: CIImage, p: ImageEditParameters) -> CIImage {
        filter("CIColorControls", input: image, params: [
            kCIInputBrightnessKey: p.brightness,
            kCIInputContrastKey: p.contrast,
            kCIInputSaturationKey: p.saturation
        ]) ?? image
    }

    private func applyTint(_ image: CIImage, p: ImageEditParameters) -> CIImage {
        guard p.redBias != 0 || p.greenBias != 0 || p.blueBias != 0 else { return image }
        return filter("CIColorMatrix", input: image, params: [
            kCIInputBiasVectorKey: CIVector(x: p.redBias, y: p.greenBias, z: p.blueBias, w: 0)
        ]) ?? image
    }

    private func applySepia(_ image: CIImage, p: ImageEditParameters) -> CIImage {
        guard p.sepia > 0 else { return image }
        return filter("CISepiaTone", input: image, params: [
            kCIInputIntensityKey: p.sepia
        ]) ?? image
    }

    private func applyBlur(_ image: CIImage, p: ImageEditParameters) -> CIImage {
        guard p.blur > 0 else { return image }
        return filter("CIGaussianBlur", input: image, params: [
            kCIInputRadiusKey: p.blur
        ]) ?? image
    }

    private func applyVignette(_ image: CIImage, p: ImageEditParameters) -> CIImage {
        guard p.vignette > 0 else { return image }
        return filter("CIVignette", input: image, params: [
            kCIInputIntensityKey: p.vignette
        ]) ?? image
    }

    private func uiImage(from image: CIImage) -> UIImage? {
        guard let cg = context.createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    private func downscaled(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        guard w > 0, h > 0 else { return image }
        let scale = min(1, maxSide / max(w, h))
        let target = CGSize(width: w * scale, height: h * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    // MARK: 导出

    func saveToAlbum() async {
        guard let image = render(withCrop: true) else {
            message = "导出失败，请重试"
            return
        }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            message = "没有相册权限，请在系统设置中允许「添加到照片」"
            return
        }
        do {
            try await writeToPhotoLibrary(image)
            saved = true
            message = "已保存到相册"
        } catch {
            message = "保存失败：\(error.localizedDescription)"
        }
    }

    private enum SaveError: LocalizedError {
        case failed
        var errorDescription: String? { "系统未返回保存结果" }
    }

    private func writeToPhotoLibrary(_ image: UIImage) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }) { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? SaveError.failed)
                }
            }
        }
    }
}

// MARK: - .sheet(item:) 使用的编辑器状态
// 用 Identifiable struct 承载状态，而不是绑定 UUID；避免复杂视图的类型检查爆炸。

struct ImageEditEditorState: Identifiable {
    let id = UUID()
    let image: UIImage
}

// MARK: - 主视图：选择照片 + 入口

struct ImageEditView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ImageEditModel()
    // 用 itemIdentifier 字符串数组判断变化，规避 PhotosPickerItem 的 Equatable 差异
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var editor: ImageEditEditorState?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    previewCard
                    actionRow
                    tipText
                }
                .padding()
            }
            .navigationTitle("图片编辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .sheet(item: $editor) { state in
            ImageEditWorkspaceView(model: model, image: state.image)
        }
        .onChange(of: pickerItems.map(\.itemIdentifier)) { _, _ in
            loadPickedImage()
        }
    }

    // MARK: 子视图

    @ViewBuilder
    private var previewCard: some View {
        VStack(spacing: 10) {
            if let image = model.source {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                placeholder
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var placeholder: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("选择一张照片后即可裁剪、旋转、调色与加滤镜")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(height: 200)
    }

    private var actionRow: some View {
        VStack(spacing: 10) {
            PhotosPicker(selection: $pickerItems, maxSelectionCount: 1, matching: .images) {
                Label("从相册选择照片", systemImage: "photo.on.rectangle.angled")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                if let image = model.source {
                    editor = ImageEditEditorState(image: image)
                }
            } label: {
                Label("进入编辑器", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(model.source == nil)
        }
    }

    private var tipText: some View {
        Text("编辑全程在本机完成，不上传任何图片；保存需要写入相册权限。")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    // MARK: 行为

    private func loadPickedImage() {
        Task { @MainActor in
            let items = pickerItems
            pickerItems = []                      // 立即清空，保证再次选同一张也能触发
            guard let item = items.first else { return }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { return }
            model.setImage(image)
        }
    }
}

// MARK: - 编辑器工作区（由 .sheet(item:) 推出）

struct ImageEditWorkspaceView: View {
    @ObservedObject var model: ImageEditModel
    let image: UIImage

    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0                   // 0=调整，1=对比
    @State private var comparePosition: CGFloat = 0.5

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    modePicker
                    stage
                    compareControl
                    controls
                    presetsSection
                    exportSection
                }
                .padding()
            }
            .navigationTitle("编辑照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .onAppear { model.setImageIfNeeded(image) }
    }

    private var modePicker: some View {
        Picker("模式", selection: $mode) {
            Text("调整").tag(0)
            Text("对比").tag(1)
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var stage: some View {
        if mode == 0 {
            editStage
        } else {
            compareStage
        }
    }

    @ViewBuilder
    private var compareControl: some View {
        if mode == 1 {
            Slider(value: $comparePosition, in: 0...1)
                .padding(.horizontal, 4)
        }
    }

    /// 编辑态：显示未裁剪的处理结果，上面叠可拖拽裁剪框。
    private var editStage: some View {
        ZStack {
            if let img = model.render(withCrop: false) {
                GeometryReader { geo in
                    let size = fitSize(img.size, in: geo.size)
                    ZStack {
                        Image(uiImage: img)
                            .resizable()
                            .frame(width: size.width, height: size.height)
                        ImageEditCropOverlay(rect: $model.cropRect)
                            .frame(width: size.width, height: size.height)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            } else {
                ProgressView()
            }
        }
        .frame(height: 320)
        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    /// 对比态：左原图、右结果，拖动分隔线查看。
    private var compareStage: some View {
        ZStack {
            if let before = model.originalRendered, let after = model.render(withCrop: true) {
                ImageEditCompareView(before: before, after: after, progress: $comparePosition)
            } else {
                ProgressView()
            }
        }
        .frame(height: 320)
        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("基础调整").font(.headline)
            sliderRow("亮度", value: $model.brightness, range: -1...1)
            sliderRow("对比度", value: $model.contrast, range: 0...2)
            sliderRow("饱和度", value: $model.saturation, range: 0...2)
            rotateRow
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("滤镜预设").font(.headline)
            ImageEditThumbnailGrid(model: model)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var rotateRow: some View {
        HStack(spacing: 8) {
            Text("旋转").frame(width: 52, alignment: .leading)
            Button { model.rotate(-1) } label: { Label("左转", systemImage: "rotate.left") }
            Button { model.rotate(1) } label: { Label("右转", systemImage: "rotate.right") }
            Spacer()
            Button("重置") { model.reset() }
        }
        .font(.subheadline)
        .buttonStyle(.bordered)
    }

    private var exportSection: some View {
        VStack(spacing: 8) {
            Button {
                Task { await model.saveToAlbum() }
            } label: {
                Label(model.saved ? "已保存到相册" : "导出并保存到相册",
                      systemImage: model.saved ? "checkmark.circle.fill" : "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            if !model.message.isEmpty {
                Text(model.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 52, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: "%+.2f", value.wrappedValue))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 44)
        }
    }

    /// 按容器等比缩放图片尺寸，保证裁剪框与实际显示区域对齐。
    private func fitSize(_ imageSize: CGSize, in container: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0,
              container.width > 0, container.height > 0 else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }
}

// MARK: - 预设缩略图网格

struct ImageEditThumbnailGrid: View {
    @ObservedObject var model: ImageEditModel
    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(ImageEditPreset.allCases) { preset in
                cell(preset)
            }
        }
    }

    @ViewBuilder
    private func cell(_ preset: ImageEditPreset) -> some View {
        Button { model.preset = preset } label: {
            VStack(spacing: 4) {
                ZStack {
                    if let thumb = model.thumbnails[preset] {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 72, height: 56)
                            .clipped()
                    } else {
                        Rectangle()
                            .fill(Color.gray.opacity(0.2))
                            .frame(width: 72, height: 56)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(model.preset == preset ? Color.accentColor : Color.clear, lineWidth: 2)
                )
                Text(preset.rawValue)
                    .font(.caption2)
                    .foregroundStyle(model.preset == preset ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 编辑前后对比滑块

struct ImageEditCompareView: View {
    let before: UIImage
    let after: UIImage
    @Binding var progress: CGFloat

    var body: some View {
        GeometryReader { geo in
            ZStack {
                layer(before, geo: geo)
                layer(after, geo: geo)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: geo.size.width * progress)
                    }
                separator(geo: geo)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func layer(_ image: UIImage, geo: GeometryProxy) -> some View {
        let scale = min(geo.size.width / max(image.size.width, 1),
                        geo.size.height / max(image.size.height, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return Image(uiImage: image)
            .resizable()
            .frame(width: size.width, height: size.height)
            .frame(width: geo.size.width, height: geo.size.height)
    }

    private func separator(geo: GeometryProxy) -> some View {
        ZStack(alignment: .leading) {
            Color.clear
            Rectangle()
                .fill(.white)
                .frame(width: 2)
                .shadow(radius: 2)
                .offset(x: geo.size.width * progress)
        }
    }
}

// MARK: - 可拖拽裁剪框

struct ImageEditCropOverlay: View {
    @Binding var rect: CGRect
    @State private var dragStart: CGRect?

    private enum Corner: Equatable {
        case topLeft
        case bottomRight
    }

    var body: some View {
        GeometryReader { geo in
            let box = box(in: geo.size)
            ZStack {
                shade(in: geo.size, box: box)
                Rectangle()
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: box.width, height: box.height)
                    .position(x: box.midX, y: box.midY)
                handle(.topLeft, box: box, geo: geo)
                handle(.bottomRight, box: box, geo: geo)
            }
        }
    }

    private func box(in size: CGSize) -> CGRect {
        CGRect(x: rect.minX * size.width,
               y: rect.minY * size.height,
               width: rect.width * size.width,
               height: rect.height * size.height)
    }

    /// 用四块遮罩压暗裁剪框外部，避免复杂 mask 组合。
    @ViewBuilder
    private func shade(in size: CGSize, box: CGRect) -> some View {
        Color.black.opacity(0.45)
            .frame(width: size.width, height: box.minY)
            .position(x: size.width / 2, y: box.minY / 2)
        Color.black.opacity(0.45)
            .frame(width: size.width, height: size.height - box.maxY)
            .position(x: size.width / 2, y: (size.height + box.maxY) / 2)
        Color.black.opacity(0.45)
            .frame(width: box.minX, height: box.height)
            .position(x: box.minX / 2, y: box.midY)
        Color.black.opacity(0.45)
            .frame(width: size.width - box.maxX, height: box.height)
            .position(x: (size.width + box.maxX) / 2, y: box.midY)
    }

    @ViewBuilder
    private func handle(_ corner: Corner, box: CGRect, geo: GeometryProxy) -> some View {
        let point = corner == .topLeft
            ? CGPoint(x: box.minX, y: box.minY)
            : CGPoint(x: box.maxX, y: box.maxY)
        Circle()
            .fill(.white)
            .frame(width: 22, height: 22)
            .position(point)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let base = dragStart ?? rect
                        if dragStart == nil { dragStart = base }
                        let dx = value.translation.width / geo.size.width
                        let dy = value.translation.height / geo.size.height
                        update(corner, base: base, dx: dx, dy: dy)
                    }
                    .onEnded { _ in dragStart = nil }
            )
    }

    private func update(_ corner: Corner, base: CGRect, dx: CGFloat, dy: CGFloat) {
        let minGap: CGFloat = 0.1
        switch corner {
        case .topLeft:
            let x = min(max(base.minX + dx, 0), base.maxX - minGap)
            let y = min(max(base.minY + dy, 0), base.maxY - minGap)
            rect = CGRect(x: x, y: y, width: base.maxX - x, height: base.maxY - y)
        case .bottomRight:
            let x = max(min(base.maxX + dx, 1), base.minX + minGap)
            let y = max(min(base.maxY + dy, 1), base.minY + minGap)
            rect = CGRect(x: base.minX, y: base.minY, width: x - base.minX, height: y - base.minY)
        }
    }
}
