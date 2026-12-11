import Foundation
import UIKit
import CoreGraphics
import CoreImage

// MARK: - Style enums

enum ArtQRCorrectionLevel: String, CaseIterable, Identifiable, Codable {
    case L, M, Q, H

    var id: String { rawValue }
    var label: String { "纠错 \(rawValue)" }
    var hint: String {
        switch self {
        case .L: return "低密度 · 约 7% 可恢复"
        case .M: return "中密度 · 约 15% 可恢复"
        case .Q: return "较高密度 · 约 25% 可恢复"
        case .H: return "高密度 · 约 30% 可恢复，适合中心 Logo"
        }
    }
}

enum ArtQRDotShape: String, CaseIterable, Identifiable, Codable {
    case square, circle, rounded

    var id: String { rawValue }
    var label: String {
        switch self {
        case .square: return "方形"
        case .circle: return "圆点"
        case .rounded: return "圆角"
        }
    }
}

// MARK: - Matrix (sampled from CIQRCodeGenerator)

struct ArtQRMatrix {
    let size: Int
    let modules: [[Bool]]   // row-major, [y][x], true = dark

    subscript(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < size, y < size,
              y < modules.count, x < modules[y].count else { return false }
        return modules[y][x]
    }

    static func make(from text: String, correction: ArtQRCorrectionLevel) -> ArtQRMatrix? {
        guard !text.isEmpty, let data = text.data(using: .utf8) else { return nil }
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue(correction.rawValue, forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(output, from: output.extent) else { return nil }
        return sample(cgImage: cgImage)
    }

    private static func sample(cgImage: CGImage) -> ArtQRMatrix? {
        let w = cgImage.width, h = cgImage.height
        guard w > 0, h > 0 else { return nil }
        let bpp = 4
        let bpr = w * bpp
        guard let ctx = CGContext(data: nil, width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: bpr,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let raw = ctx.data else { return nil }
        let ptr = raw.assumingMemoryBound(to: UInt8.self)
        var grid: [[Bool]] = []
        grid.reserveCapacity(h)
        for y in 0..<h {
            let memoryRow = h - 1 - y   // bitmap context row 0 is the visual bottom
            var row: [Bool] = []
            row.reserveCapacity(w)
            for x in 0..<w {
                let o = memoryRow * bpr + x * bpp
                let alpha = Double(ptr[o + 3]) / 255.0
                let rgb = (Double(ptr[o]) + Double(ptr[o + 1]) + Double(ptr[o + 2])) / 765.0
                // Some CI builds emit white-on-transparent; treat transparent as light.
                let brightness = alpha > 0.5 ? rgb : 1.0
                row.append(brightness < 0.5)   // dark module
            }
            grid.append(row)
        }
        return ArtQRMatrix(size: w, modules: grid)
    }
}

// MARK: - Color helpers (free functions, no global Color extension)

func artqrUIColor(hex: String) -> UIColor {
    var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return .black }
    return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255,
                   green: CGFloat((v >> 8) & 0xFF) / 255,
                   blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

func artqrHexString(_ color: UIColor) -> String {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
}

private func artqrBlend(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
    var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
    var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
    a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
    b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
    let k = min(max(t, 0), 1)
    return UIColor(red: r1 + (r2 - r1) * k, green: g1 + (g2 - g1) * k,
                   blue: b1 + (b2 - b1) * k, alpha: 1)
}

func artqrModuleColor(x: Int, y: Int, matrix: ArtQRMatrix, style: ArtQRStyle) -> UIColor {
    let base = artqrUIColor(hex: style.foregroundHex)
    guard style.gradientEnabled else { return base }
    let other = artqrUIColor(hex: style.gradientHex)
    let n = CGFloat(max(matrix.size, 1))
    return artqrBlend(base, other, (CGFloat(x) / n + CGFloat(y) / n) / 2)
}

// MARK: - Style & preset models

struct ArtQRStyle: Codable, Hashable {
    var foregroundHex: String = "#151515"
    var backgroundHex: String = "#FFFFFF"
    var dotShape: ArtQRDotShape = .rounded
    var dotSpacing: Double = 0.12
    var correctionLevel: ArtQRCorrectionLevel = .H
    var quietZone: Int = 4
    var gradientEnabled: Bool = false
    var gradientHex: String = "#2E7BFF"
    var logoEnabled: Bool = false
    var logoUseSymbol: Bool = true
    var logoSymbol: String = "star.fill"
    var logoText: String = "LOGO"
}

struct ArtQRPreset: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var style: ArtQRStyle
    var isBuiltIn: Bool
}

// MARK: - Renderer (Core Graphics, WYSIWYG with preview)

enum ArtQRRenderer {
    @MainActor
    static func render(matrix: ArtQRMatrix, style: ArtQRStyle, pixelSize: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let canvas = CGSize(width: pixelSize, height: pixelSize)
        return UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            let cg = context.cgContext
            artqrUIColor(hex: style.backgroundHex).setFill()
            cg.fill(CGRect(origin: .zero, size: canvas))

            let total = matrix.size + style.quietZone * 2
            let cell = pixelSize / CGFloat(total)
            let gap = cell * CGFloat(min(max(style.dotSpacing, 0), 0.9)) / 2
            let side = cell - gap * 2
            let logoCount = 7
            let center = matrix.size / 2
            let half = logoCount / 2
            let skipLogo = style.logoEnabled

            for y in 0..<matrix.size {
                for x in 0..<matrix.size {
                    guard matrix[x, y] else { continue }
                    if skipLogo && abs(x - center) <= half && abs(y - center) <= half { continue }
                    let rect = CGRect(x: CGFloat(x + style.quietZone) * cell + gap,
                                      y: CGFloat(y + style.quietZone) * cell + gap,
                                      width: side, height: side)
                    let path: CGPath
                    switch style.dotShape {
                    case .square:  path = CGPath(rect: rect, transform: nil)
                    case .circle:  path = CGPath(ellipseIn: rect, transform: nil)
                    case .rounded: path = CGPath(roundedRect: rect, cornerWidth: side * 0.28,
                                                cornerHeight: side * 0.28, transform: nil)
                    }
                    cg.setFillColor(artqrModuleColor(x: x, y: y, matrix: matrix, style: style).cgColor)
                    cg.addPath(path)
                    cg.fillPath()
                }
            }

            if skipLogo {
                let start = style.quietZone + center - half
                let plate = CGRect(x: CGFloat(start) * cell, y: CGFloat(start) * cell,
                                   width: CGFloat(logoCount) * cell,
                                   height: CGFloat(logoCount) * cell)
                    .insetBy(dx: -cell * 0.1, dy: -cell * 0.1)
                let platePath = CGPath(roundedRect: plate, cornerWidth: cell * 0.9,
                                       cornerHeight: cell * 0.9, transform: nil)
                cg.setFillColor(UIColor.white.cgColor)
                cg.addPath(platePath)
                cg.fillPath()

                let inner = plate.insetBy(dx: cell * 0.5, dy: cell * 0.5)
                let tint = artqrUIColor(hex: style.foregroundHex)
                if style.logoUseSymbol,
                   let symbol = UIImage(systemName: style.logoSymbol)?
                    .withTintColor(tint, renderingMode: .alwaysOriginal) {
                    symbol.draw(in: inner)
                } else {
                    let paragraph = NSMutableParagraphStyle()
                    paragraph.alignment = .center
                    let attributes: [NSAttributedString.Key: Any] = [
                        .font: UIFont.boldSystemFont(ofSize: max(inner.height * 0.42, 8)),
                        .foregroundColor: tint, .paragraphStyle: paragraph
                    ]
                    (style.logoText as NSString).draw(in: inner, withAttributes: attributes)
                }
            }
        }
    }
}

// MARK: - Photo save delegate (graceful failure handling)

final class ArtQRPhotoSaver: NSObject {
    var onResult: ((Bool, String) -> Void)?

    func save(image: UIImage) {
        UIImageWriteToSavedPhotosAlbum(image, self,
                                       #selector(image(_:didFinishSavingWithError:contextInfo:)),
                                       nil)
    }

    @objc func image(_ image: UIImage,
                     didFinishSavingWithError error: NSError?,
                     contextInfo: UnsafeRawPointer?) {
        if let error {
            onResult?(false, "保存失败：\(error.localizedDescription)")
        } else {
            onResult?(true, "已保存到相册")
        }
    }
}

// MARK: - Store

@MainActor
final class ArtQRStore: ObservableObject {
    @Published var inputText: String = "https://example.com/artqr"
    @Published var style: ArtQRStyle = ArtQRStyle()
    @Published var presets: [ArtQRPreset] = []
    @Published var matrix: ArtQRMatrix? = nil
    @Published var message: String = ""

    private static let presetsKey = "ArtQR.customPresets.v1"

    init() {
        presets = ArtQRStore.builtInPresets + ArtQRStore.loadCustomPresets()
        regenerate()
    }

    func regenerate() {
        matrix = ArtQRMatrix.make(from: inputText, correction: style.correctionLevel)
    }

    func apply(_ preset: ArtQRPreset) {
        style = preset.style
        regenerate()
        message = "已应用样式：\(preset.name)"
    }

    func savePreset(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { message = "请输入预设名称"; return }
        let preset = ArtQRPreset(id: UUID().uuidString, name: name, style: style, isBuiltIn: false)
        var custom = ArtQRStore.loadCustomPresets()
        custom.append(preset)
        ArtQRStore.saveCustomPresets(custom)
        presets = ArtQRStore.builtInPresets + custom
        message = "已保存预设：\(name)"
    }

    func delete(_ preset: ArtQRPreset) {
        guard !preset.isBuiltIn else { return }
        var custom = ArtQRStore.loadCustomPresets()
        custom.removeAll { $0.id == preset.id }
        ArtQRStore.saveCustomPresets(custom)
        presets = ArtQRStore.builtInPresets + custom
        message = "已删除预设"
    }

    func exportPNG(pixelSize: CGFloat = 720) -> Data {
        guard let matrix else { return Data() }
        return ArtQRRenderer.render(matrix: matrix, style: style, pixelSize: pixelSize).pngData() ?? Data()
    }

    static var builtInPresets: [ArtQRPreset] {
        func make(_ id: String, _ name: String, _ style: ArtQRStyle) -> ArtQRPreset {
            ArtQRPreset(id: id, name: name, style: style, isBuiltIn: true)
        }
        var blue = ArtQRStyle()
        blue.foregroundHex = "#1E5EFF"; blue.gradientHex = "#00C6FF"
        blue.gradientEnabled = true; blue.dotShape = .circle
        var orange = ArtQRStyle()
        orange.foregroundHex = "#FF6B35"; orange.backgroundHex = "#FFF7F0"; orange.dotShape = .circle
        var green = ArtQRStyle()
        green.foregroundHex = "#0B3D2E"; green.backgroundHex = "#EAF3EE"; green.dotShape = .rounded
        var purple = ArtQRStyle()
        purple.foregroundHex = "#6C2BD9"; purple.gradientHex = "#C77DFF"
        purple.gradientEnabled = true; purple.dotShape = .rounded
        return [
            make("builtin.bw", "经典黑白", ArtQRStyle()),
            make("builtin.blue", "蓝海渐变", blue),
            make("builtin.orange", "暖橙", orange),
            make("builtin.green", "墨绿", green),
            make("builtin.purple", "紫罗兰", purple)
        ]
    }

    static func loadCustomPresets() -> [ArtQRPreset] {
        guard let data = UserDefaults.standard.data(forKey: presetsKey),
              let list = try? JSONDecoder().decode([ArtQRPreset].self, from: data) else { return [] }
        return list
    }

    static func saveCustomPresets(_ list: [ArtQRPreset]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: presetsKey)
    }
}
