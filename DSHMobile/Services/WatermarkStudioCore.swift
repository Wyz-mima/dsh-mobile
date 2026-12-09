import Foundation
import SwiftUI
import UIKit

// MARK: - 水印类型（文字 / 图片，可同时开启实现叠加）
enum WatermarkKind: String, Codable, Equatable, CaseIterable, Identifiable {
    case text
    case image

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .text: return "文字水印"
        case .image: return "图片水印"
        }
    }
}

// MARK: - 九宫格位置
enum WatermarkPosition: String, Codable, Equatable, CaseIterable, Identifiable {
    case topLeft, topCenter, topRight
    case middleLeft, middleCenter, middleRight
    case bottomLeft, bottomCenter, bottomRight

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .topLeft: return "左上"
        case .topCenter: return "上中"
        case .topRight: return "右上"
        case .middleLeft: return "左中"
        case .middleCenter: return "正中"
        case .middleRight: return "右中"
        case .bottomLeft: return "左下"
        case .bottomCenter: return "下中"
        case .bottomRight: return "右下"
        }
    }

    // 0=左 1=中 2=右
    var column: Int {
        switch self {
        case .topLeft, .middleLeft, .bottomLeft: return 0
        case .topCenter, .middleCenter, .bottomCenter: return 1
        case .topRight, .middleRight, .bottomRight: return 2
        }
    }

    // 0=上 1=中 2=下
    var row: Int {
        switch self {
        case .topLeft, .topCenter, .topRight: return 0
        case .middleLeft, .middleCenter, .middleRight: return 1
        case .bottomLeft, .bottomCenter, .bottomRight: return 2
        }
    }
}

// MARK: - 可持久化的颜色（SwiftUI Color 不支持 Codable，故存分量）
struct WatermarkColor: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    static let white = WatermarkColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let black = WatermarkColor(red: 0, green: 0, blue: 0, alpha: 1)
    static let red = WatermarkColor(red: 1, green: 0.2, blue: 0.2, alpha: 1)

    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue, opacity: alpha)
    }

    var uiColor: UIColor {
        UIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
}

// MARK: - 水印配置（全部字段可 Codable，便于模板持久化）
struct WatermarkConfiguration: Codable, Equatable {
    var isTextEnabled: Bool
    var isImageEnabled: Bool
    var text: String
    var fontSize: Double
    var textColor: WatermarkColor
    var opacity: Double
    var position: WatermarkPosition
    var rotation: Double
    var imageScale: Double
    var isTiled: Bool
    var tileSpacing: Double

    static let `default` = WatermarkConfiguration(
        isTextEnabled: true,
        isImageEnabled: false,
        text: "DSHMobile",
        fontSize: 36,
        textColor: .white,
        opacity: 0.7,
        position: .bottomRight,
        rotation: 0,
        imageScale: 0.18,
        isTiled: false,
        tileSpacing: 40
    )
}

// MARK: - 水印模板
struct WatermarkTemplate: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var config: WatermarkConfiguration
    var createdAt: Date

    init(id: UUID = UUID(), name: String, config: WatermarkConfiguration, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.config = config
        self.createdAt = createdAt
    }
}

// MARK: - 核心：配置管理、渲染、导出与模板持久化
final class WatermarkStudioCore: ObservableObject {

    @Published var configuration: WatermarkConfiguration = .default
    @Published var templates: [WatermarkTemplate] = []
    @Published var sourceImages: [UIImage] = []
    @Published var watermarkImage: UIImage?
    @Published var previewImage: UIImage?
    @Published var statusMessage: String?

    private let templatesKey = "WatermarkStudio.templates.v1"

    init() {
        loadTemplates()
    }

    // MARK: 图片设置
    func setSourceImages(_ images: [UIImage]) {
        sourceImages = images.filter { $0.size.width > 0 && $0.size.height > 0 }
        renderPreview()
    }

    func setWatermarkImage(_ image: UIImage?) {
        watermarkImage = image
        renderPreview()
    }

    // MARK: 渲染（由 UI 主线程调用）
    func renderPreview() {
        guard let first = sourceImages.first else {
            previewImage = nil
            return
        }
        previewImage = renderWatermarkedImage(first)
    }

    private func renderWatermarkedImage(_ base: UIImage) -> UIImage? {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = base.scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: base.size, format: format)
        let cfg = configuration

        return renderer.image { context in
            base.draw(in: CGRect(origin: .zero, size: base.size))
            let canvas = base.size
            if cfg.isTextEnabled {
                drawTextWatermark(cfg, context: context, canvas: canvas)
            }
            if cfg.isImageEnabled, let mark = watermarkImage {
                drawImageWatermark(cfg, mark: mark, context: context, canvas: canvas)
            }
        }
    }

    private func drawTextWatermark(_ cfg: WatermarkConfiguration, context: UIGraphicsImageRendererContext, canvas: CGSize) {
        guard !cfg.text.isEmpty else { return }
        let color = cfg.textColor.uiColor.withAlphaComponent(CGFloat(cfg.opacity))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: CGFloat(cfg.fontSize), weight: .semibold),
            .foregroundColor: color
        ]
        let attributed = NSAttributedString(string: cfg.text, attributes: attributes)
        let textSize = attributed.size()
        guard textSize.width > 0, textSize.height > 0 else { return }

        for origin in origins(contentSize: textSize, canvas: canvas, cfg: cfg) {
            context.cgContext.saveGState()
            applyRotation(context: context, origin: origin, contentSize: textSize, degrees: cfg.rotation)
            attributed.draw(in: CGRect(origin: .zero, size: textSize))
            context.cgContext.restoreGState()
        }
    }

    private func drawImageWatermark(_ cfg: WatermarkConfiguration, mark: UIImage, context: UIGraphicsImageRendererContext, canvas: CGSize) {
        guard mark.size.width > 0, mark.size.height > 0 else { return }
        let width = max(1, canvas.width * CGFloat(cfg.imageScale))
        let height = width * mark.size.height / mark.size.width
        let markSize = CGSize(width: width, height: height)

        for origin in origins(contentSize: markSize, canvas: canvas, cfg: cfg) {
            context.cgContext.saveGState()
            applyRotation(context: context, origin: origin, contentSize: markSize, degrees: cfg.rotation)
            mark.draw(in: CGRect(origin: .zero, size: markSize), blendMode: .normal, alpha: CGFloat(cfg.opacity))
            context.cgContext.restoreGState()
        }
    }

    // 单点九宫格定位 或 平铺模式下的多点集合
    private func origins(contentSize: CGSize, canvas: CGSize, cfg: WatermarkConfiguration) -> [CGPoint] {
        if cfg.isTiled {
            let stepX = max(contentSize.width + CGFloat(cfg.tileSpacing), 1)
            let stepY = max(contentSize.height + CGFloat(cfg.tileSpacing), 1)
            var points: [CGPoint] = []
            var y: CGFloat = 0
            while y < canvas.height {
                var x: CGFloat = 0
                while x < canvas.width {
                    points.append(CGPoint(x: x, y: y))
                    x += stepX
                }
                y += stepY
            }
            return points
        }

        let padding: CGFloat = 16
        let x: CGFloat
        switch cfg.position.column {
        case 0: x = padding
        case 1: x = (canvas.width - contentSize.width) / 2
        default: x = canvas.width - contentSize.width - padding
        }
        let y: CGFloat
        switch cfg.position.row {
        case 0: y = padding
        case 1: y = (canvas.height - contentSize.height) / 2
        default: y = canvas.height - contentSize.height - padding
        }
        return [CGPoint(x: x, y: y)]
    }

    private func applyRotation(context: UIGraphicsImageRendererContext, origin: CGPoint, contentSize: CGSize, degrees: Double) {
        guard degrees != 0 else { return }
        let centerX = origin.x + contentSize.width / 2
        let centerY = origin.y + contentSize.height / 2
        context.cgContext.translateBy(x: centerX, y: centerY)
        context.cgContext.rotate(by: CGFloat(degrees) * CGFloat.pi / 180)
        context.cgContext.translateBy(x: -contentSize.width / 2, y: -contentSize.height / 2)
    }

    // MARK: 导出（批量保存到相册，iOS 14+ 仅写入权限）
    func exportToPhotos() {
        guard !sourceImages.isEmpty else {
            statusMessage = "请先选择需要加水印的照片"
            return
        }
        var successCount = 0
        for image in sourceImages {
            guard let rendered = renderWatermarkedImage(image) else { continue }
            UIImageWriteToSavedPhotosAlbum(rendered, nil, nil, nil)
            successCount += 1
        }
        statusMessage = successCount > 0 ? "已导出 \(successCount) 张到相册" : "导出失败，请重试"
    }

    // MARK: 模板持久化（UserDefaults + JSON）
    func saveTemplate(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "未命名模板" : trimmed
        let template = WatermarkTemplate(name: finalName, config: configuration)
        templates.insert(template, at: 0)
        persistTemplates()
        statusMessage = "模板「\(finalName)」已保存"
    }

    func applyTemplate(_ template: WatermarkTemplate) {
        configuration = template.config
        renderPreview()
        statusMessage = "已应用模板「\(template.name)」"
    }

    func deleteTemplate(_ template: WatermarkTemplate) {
        templates.removeAll { $0.id == template.id }
        persistTemplates()
        statusMessage = "模板「\(template.name)」已删除"
    }

    func resetConfiguration() {
        configuration = .default
        renderPreview()
        statusMessage = "已恢复默认水印设置"
    }

    private func loadTemplates() {
        guard let data = UserDefaults.standard.data(forKey: templatesKey),
              let decoded = try? JSONDecoder().decode([WatermarkTemplate].self, from: data) else {
            templates = []
            return
        }
        templates = decoded
    }

    private func persistTemplates() {
        guard let data = try? JSONEncoder().encode(templates) else { return }
        UserDefaults.standard.set(data, forKey: templatesKey)
    }
}
