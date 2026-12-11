//
//  AppIconStudioCore.swift
//  AppIconStudio
//
//  纯代码绘制 App 图标核心层：配置模型 / 预设 / UIGraphicsImageRenderer 渲染器 / 存储。
//  仅依赖 SwiftUI + UIKit + Foundation + CoreGraphics，iOS 17+（Xcode 16.4 / iOS 18.5 SDK）。
//
import Foundation
import SwiftUI
import UIKit
import CoreGraphics

// MARK: - 颜色模型（RGBA 分量，避免全局 extension Color.init(hex:)）
struct AppIconColor: Codable, Hashable {
    var red: Double, green: Double, blue: Double, alpha: Double
    init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = min(max(red, 0), 1); self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1); self.alpha = min(max(alpha, 0), 1)
    }
    init(_ color: Color) {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(red: Double(r), green: Double(g), blue: Double(b), alpha: Double(a))
    }
    var uiColor: UIColor { UIColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha)) }
    var swiftUIColor: Color { Color(red: red, green: green, blue: blue, opacity: alpha) }
    var cgColor: CGColor { uiColor.cgColor }
    func withAlpha(_ value: Double) -> AppIconColor { AppIconColor(red: red, green: green, blue: blue, alpha: value) }
}

// MARK: - 枚举
enum AppIconBackgroundStyle: String, Codable, CaseIterable, Identifiable {
    case solid, linearGradient, radialGradient, grid, noise
    var id: String { rawValue }
    var label: String { Self.map[self]! }
    static let map: [AppIconBackgroundStyle: String] = [.solid: "纯色", .linearGradient: "线性渐变",
        .radialGradient: "径向渐变", .grid: "网格纹理", .noise: "噪点"]
}

enum AppIconGradientDirection: String, Codable, CaseIterable, Identifiable {
    case toRight, toLeft, toBottom, toTop, diagonalDown, diagonalUp
    var id: String { rawValue }
    var label: String { Self.map[self]! }
    static let map: [AppIconGradientDirection: String] = [.toRight: "向右", .toLeft: "向左",
        .toBottom: "向下", .toTop: "向上", .diagonalDown: "左上→右下", .diagonalUp: "左下→右上"]
    /// UIKit 坐标（原点左上）下的渐变起止点。
    func endpoints(in rect: CGRect) -> (CGPoint, CGPoint) {
        let l = rect.minX, r = rect.maxX, t = rect.minY, b = rect.maxY
        let cx = rect.midX, cy = rect.midY
        switch self {
        case .toRight: return (CGPoint(x: l, y: cy), CGPoint(x: r, y: cy))
        case .toLeft: return (CGPoint(x: r, y: cy), CGPoint(x: l, y: cy))
        case .toBottom: return (CGPoint(x: cx, y: t), CGPoint(x: cx, y: b))
        case .toTop: return (CGPoint(x: cx, y: b), CGPoint(x: cx, y: t))
        case .diagonalDown: return (CGPoint(x: l, y: t), CGPoint(x: r, y: b))
        case .diagonalUp: return (CGPoint(x: l, y: b), CGPoint(x: r, y: t))
        }
    }
}

enum AppIconFontWeight: String, Codable, CaseIterable, Identifiable {
    case regular, medium, semibold, bold, heavy
    var id: String { rawValue }
    var label: String { Self.map[self]! }
    var uiWeight: UIFont.Weight { Self.weights[self]! }
    static let map: [AppIconFontWeight: String] = [.regular: "常规", .medium: "中等",
        .semibold: "半粗", .bold: "粗体", .heavy: "特粗"]
    static let weights: [AppIconFontWeight: UIFont.Weight] = [.regular: .regular, .medium: .medium,
        .semibold: .semibold, .bold: .bold, .heavy: .heavy]
}

// MARK: - 配置模型
struct AppIconSymbolConfig: Codable, Hashable {
    var name = "sparkles"
    var sizeRatio = 0.30             // 相对画布较短边
    var centerYRatio = 0.42
    var color = AppIconColor(red: 1, green: 1, blue: 1)
    var opacity = 1.0
    var enabled = true
}

struct AppIconTextConfig: Codable, Hashable {
    var text = ""
    var sizeRatio = 0.08
    var centerYRatio = 0.76
    var weight: AppIconFontWeight = .bold
    var color = AppIconColor(red: 1, green: 1, blue: 1)
    var opacity = 1.0
    var enabled = true
}

struct AppIconConfig: Codable, Hashable {
    var backgroundStyle: AppIconBackgroundStyle = .linearGradient
    var baseColor = AppIconColor(red: 0.11, green: 0.22, blue: 0.45)
    var accentColor = AppIconColor(red: 0.30, green: 0.85, blue: 0.75)
    var gradientDirection: AppIconGradientDirection = .diagonalDown
    var gridSpacing = 72.0
    var noiseIntensity = 0.18
    var symbol = AppIconSymbolConfig()
    var title = AppIconTextConfig(text: "AppIcon Studio", sizeRatio: 0.085,
                                  centerYRatio: 0.76, weight: .bold)
    var subtitle = AppIconTextConfig(text: "Designed in Swift", sizeRatio: 0.036,
                                     centerYRatio: 0.86, weight: .medium)
    var showBorder = true, showGlow = true, showDots = true, showLines = false
    var cornerRadiusRatio = 0.22
}

// MARK: - 预设色板 / 尺寸 / 命名预设
struct AppIconPalette: Identifiable, Hashable {
    let id: String, name: String
    let base: AppIconColor, accent: AppIconColor
    static let all: [AppIconPalette] = [
        AppIconPalette(id: "aurora", name: "极光", base: AppIconColor(red: 0.11, green: 0.22, blue: 0.45), accent: AppIconColor(red: 0.30, green: 0.85, blue: 0.75)),
        AppIconPalette(id: "sunset", name: "落日", base: AppIconColor(red: 0.95, green: 0.35, blue: 0.28), accent: AppIconColor(red: 1.00, green: 0.78, blue: 0.32)),
        AppIconPalette(id: "forest", name: "森林", base: AppIconColor(red: 0.06, green: 0.28, blue: 0.22), accent: AppIconColor(red: 0.55, green: 0.88, blue: 0.52)),
        AppIconPalette(id: "grape", name: "葡萄", base: AppIconColor(red: 0.24, green: 0.10, blue: 0.42), accent: AppIconColor(red: 0.78, green: 0.55, blue: 0.98)),
        AppIconPalette(id: "ocean", name: "深海", base: AppIconColor(red: 0.04, green: 0.24, blue: 0.48), accent: AppIconColor(red: 0.30, green: 0.68, blue: 1.00)),
        AppIconPalette(id: "candy", name: "糖果", base: AppIconColor(red: 0.98, green: 0.42, blue: 0.66), accent: AppIconColor(red: 1.00, green: 0.86, blue: 0.42))
    ]
}

struct AppIconSizePreset: Identifiable, Hashable {
    let id: String, name: String
    let size: CGSize
    static let all: [AppIconSizePreset] = [
        AppIconSizePreset(id: "app", name: "App 图标", size: CGSize(width: 1024, height: 1024)),
        AppIconSizePreset(id: "square", name: "社交方图", size: CGSize(width: 1080, height: 1080)),
        AppIconSizePreset(id: "story", name: "故事竖图", size: CGSize(width: 1080, height: 1920)),
        AppIconSizePreset(id: "cover", name: "封面横图", size: CGSize(width: 1920, height: 1080))
    ]
}

struct AppIconPreset: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var config: AppIconConfig
    init(id: UUID = UUID(), name: String, config: AppIconConfig) {
        self.id = id; self.name = name; self.config = config
    }
}

// MARK: - 渲染器
/// 确定性伪随机，保证预览与导出噪点一致。
private struct AppIconSeededRandom {
    var seed: UInt64
    mutating func next() -> Double {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(seed >> 11) / 9_007_199_254_740_992.0
    }
}

/// 用 UIGraphicsImageRenderer 在目标像素尺寸上绘制图标。
@MainActor
enum AppIconRenderer {
    static func render(config: AppIconConfig, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            let rect = CGRect(origin: .zero, size: size)
            let cg = context.cgContext
            drawBackground(config, rect: rect, cg: cg)
            if config.showGlow { drawGlow(config, rect: rect, cg: cg) }
            drawDecorations(config, rect: rect, cg: cg)
            drawSymbol(config, rect: rect)
            drawTexts(config, rect: rect)
        }
    }; private static func gradient(from colors: [AppIconColor]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                   colors: colors.map { $0.cgColor } as CFArray, locations: nil)
    }; private static func drawBackground(_ config: AppIconConfig, rect: CGRect, cg: CGContext) {
        switch config.backgroundStyle {
        case .solid:
            config.baseColor.uiColor.setFill(); UIRectFill(rect)
        case .linearGradient:
            if let g = gradient(from: [config.baseColor, config.accentColor]) {
                let (start, end) = config.gradientDirection.endpoints(in: rect)
                cg.drawLinearGradient(g, start: start, end: end, options: [])
            }
        case .radialGradient:
            if let g = gradient(from: [config.baseColor, config.accentColor]) {
                let center = CGPoint(x: rect.midX, y: rect.midY)
                cg.drawRadialGradient(g, startCenter: center, startRadius: 0,
                                      endCenter: center, endRadius: max(rect.width, rect.height) * 0.75, options: [])
            }
        case .grid:
            config.baseColor.uiColor.setFill(); UIRectFill(rect)
            drawGrid(config, rect: rect, cg: cg)
        case .noise:
            config.baseColor.uiColor.setFill(); UIRectFill(rect)
            drawNoise(config, rect: rect, cg: cg)
        }
    }; private static func drawGrid(_ config: AppIconConfig, rect: CGRect, cg: CGContext) {
        let spacing = max(8, CGFloat(config.gridSpacing))
        cg.setStrokeColor(config.accentColor.withAlpha(0.35).uiColor.cgColor); cg.setLineWidth(1)
        for x in stride(from: CGFloat(0), through: rect.width, by: spacing) {
            cg.move(to: CGPoint(x: x, y: 0)); cg.addLine(to: CGPoint(x: x, y: rect.height))
        }
        for y in stride(from: CGFloat(0), through: rect.height, by: spacing) {
            cg.move(to: CGPoint(x: 0, y: y)); cg.addLine(to: CGPoint(x: rect.width, y: y))
        }
        cg.strokePath()
    }; private static func drawNoise(_ config: AppIconConfig, rect: CGRect, cg: CGContext) {
        var rng = AppIconSeededRandom(seed: 20_240_617)
        let count = Int(rect.width * rect.height / 900.0 * CGFloat(max(0, config.noiseIntensity)) * 3)
        cg.setFillColor(config.accentColor.withAlpha(0.55).uiColor.cgColor)
        for _ in 0..<max(0, count) {
            let x = CGFloat(rng.next()) * rect.width, y = CGFloat(rng.next()) * rect.height
            let side = CGFloat(1 + rng.next() * 2)
            cg.fill(CGRect(x: x, y: y, width: side, height: side))
        }
    }; private static func drawGlow(_ config: AppIconConfig, rect: CGRect, cg: CGContext) {
        let base = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.height * CGFloat(config.symbol.centerYRatio))
        guard let g = gradient(from: [config.accentColor, config.accentColor.withAlpha(0)]) else { return }
        cg.drawRadialGradient(g, startCenter: center, startRadius: 0,
                              endCenter: center, endRadius: base * 0.44, options: [])
    }; private static func drawDecorations(_ config: AppIconConfig, rect: CGRect, cg: CGContext) {
        let base = min(rect.width, rect.height)
        if config.showBorder {
            let r = rect.insetBy(dx: base * 0.05, dy: base * 0.05)
            let path = UIBezierPath(roundedRect: r, cornerRadius: r.width * CGFloat(config.cornerRadiusRatio))
            config.accentColor.withAlpha(0.9).uiColor.setStroke()
            path.lineWidth = max(1, base * 0.006); path.stroke()
        }
        if config.showDots {
            let d = base * 0.012
            let x1 = rect.minX + base * 0.12, x2 = rect.maxX - base * 0.12
            let y1 = rect.minY + base * 0.12, y2 = rect.maxY - base * 0.12
            cg.setFillColor(config.accentColor.uiColor.cgColor)
            for p in [CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y1), CGPoint(x: x1, y: y2), CGPoint(x: x2, y: y2)] {
                cg.fillEllipse(in: CGRect(x: p.x - d, y: p.y - d, width: d * 2, height: d * 2))
            }
        }
        if config.showLines {
            cg.setStrokeColor(config.accentColor.withAlpha(0.25).uiColor.cgColor)
            cg.setLineWidth(max(1, base * 0.003))
            for i in 1...6 {
                let o = base * CGFloat(i) / 7
                cg.move(to: CGPoint(x: rect.minX + o, y: rect.minY))
                cg.addLine(to: CGPoint(x: rect.minX, y: rect.minY + o))
            }
            cg.strokePath()
        }
    }; private static func drawSymbol(_ config: AppIconConfig, rect: CGRect) {
        let symbol = config.symbol
        guard symbol.enabled else { return }
        let base = min(rect.width, rect.height)
        let imageConfiguration = UIImage.SymbolConfiguration(pointSize: CGFloat(symbol.sizeRatio) * base, weight: .regular)
        guard let original = UIImage(systemName: symbol.name, withConfiguration: imageConfiguration) else { return }
        let tinted = original.withTintColor(symbol.color.withAlpha(symbol.opacity).uiColor, renderingMode: .alwaysOriginal)
        let w = tinted.size.width, h = tinted.size.height
        let cx = rect.midX, cy = rect.height * CGFloat(symbol.centerYRatio)
        tinted.draw(in: CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h))
    }; private static func drawTexts(_ config: AppIconConfig, rect: CGRect) {
        let base = min(rect.width, rect.height)
        drawCenteredText(config.title, base: base, in: rect)
        drawCenteredText(config.subtitle, base: base, in: rect)
    }; private static func drawCenteredText(_ textConfig: AppIconTextConfig, base: CGFloat, in rect: CGRect) {
        guard textConfig.enabled, !textConfig.text.isEmpty else { return }
        let font = UIFont.systemFont(ofSize: CGFloat(textConfig.sizeRatio) * base, weight: textConfig.weight.uiWeight)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
        let attributed = NSAttributedString(string: textConfig.text, attributes: [
            .font: font,
            .foregroundColor: textConfig.color.withAlpha(textConfig.opacity).uiColor,
            .paragraphStyle: paragraph
        ])
        let lineHeight = font.lineHeight * 1.3
        let centerY = rect.height * CGFloat(textConfig.centerYRatio)
        attributed.draw(in: CGRect(x: rect.minX, y: centerY - lineHeight / 2, width: rect.width, height: lineHeight))
    }
}

// MARK: - 相册保存协调器 / 存储
/// UIImageWriteToSavedPhotosAlbum 回调协调器，优雅处理成功 / 失败。
final class AppIconPhotoSaver: NSObject {
    private var completion: ((Bool, Error?) -> Void)?
    func save(_ image: UIImage, completion: @escaping (Bool, Error?) -> Void) {
        self.completion = completion
        UIImageWriteToSavedPhotosAlbum(image, self,
            #selector(AppIconPhotoSaver.writeFinished(_:didFinishSavingWithError:contextInfo:)), nil)
    }
    @objc private func writeFinished(_ image: UIImage, didFinishSavingWithError error: Error?, contextInfo: UnsafeRawPointer?) {
        let handler = completion; completion = nil
        handler?(error == nil, error)
    }
}

/// 配置与命名预设存储（UserDefaults）。
@MainActor
final class AppIconStudioStore: ObservableObject {
    @Published var config = AppIconConfig()
    @Published var presets: [AppIconPreset] = []
    @Published var selectedSize: AppIconSizePreset = AppIconSizePreset.all[0]
    private let presetsKey = "AppIconStudio.presets.v1"

    init() { loadPresets() }
    func applyPalette(_ palette: AppIconPalette) {
        config.baseColor = palette.base; config.accentColor = palette.accent
    }
    func randomizePalette() {
        guard let palette = AppIconPalette.all.randomElement() else { return }
        applyPalette(palette)
    }
    func renderImage(size: CGSize? = nil) -> UIImage {
        AppIconRenderer.render(config: config, size: size ?? selectedSize.size)
    }
    /// 预览按最长边缩放，避免大尺寸实时渲染开销。
    func previewImage(maxSide: CGFloat = 460) -> UIImage {
        let target = selectedSize.size
        let scale = min(1, maxSide / max(target.width, target.height))
        return AppIconRenderer.render(config: config,
            size: CGSize(width: target.width * scale, height: target.height * scale))
    }
    func loadPresets() {
        guard let data = UserDefaults.standard.data(forKey: presetsKey),
              let decoded = try? JSONDecoder().decode([AppIconPreset].self, from: data) else { return }
        presets = decoded
    }
    func savePreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        presets.append(AppIconPreset(name: trimmed.isEmpty ? "未命名预设" : trimmed, config: config))
        persist()
    }
    func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }; persist()
    }
    func applyPreset(_ preset: AppIconPreset) { config = preset.config }
    private func persist() {
        guard let data = try? JSONEncoder().encode(presets) else { return }
        UserDefaults.standard.set(data, forKey: presetsKey)
    }
}
