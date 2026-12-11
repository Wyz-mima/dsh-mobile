import Foundation
import UIKit
import SwiftUI
// MARK: - 内部工具

private func cblClamp(_ value: Double) -> Double {
    return min(1.0, max(0.0, value))
}

private func cblLinear(_ channel: Double) -> Double {
    return channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
}
// MARK: - 颜色模型

struct ColorBlindLabColor: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var r: Double
    var g: Double
    var b: Double
    static let black = ColorBlindLabColor(r: 0.0, g: 0.0, b: 0.0)
    static let white = ColorBlindLabColor(r: 1.0, g: 1.0, b: 1.0)
    var uiColor: UIColor {
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
    var swiftColor: Color {
        return Color(uiColor: uiColor)
    }
    var hexString: String {
        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
    static func from(hex: String) -> ColorBlindLabColor? {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6 else { return nil }
        var scanned: Int64 = 0
        guard Scanner(string: text).scanHexInt64(&scanned) else { return nil }
        let value = Int(scanned)
        return ColorBlindLabColor(
            r: Double((value >> 16) & 0xFF) / 255.0,
            g: Double((value >> 8) & 0xFF) / 255.0,
            b: Double(value & 0xFF) / 255.0
        )
    }
    var hsv: (h: Double, s: Double, v: Double) {
        let maxV = max(r, g, b)
        let minV = min(r, g, b)
        let delta = maxV - minV
        var h: Double = 0.0
        if delta > 0.0 {
            if maxV == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxV == g {
                h = (b - r) / delta + 2.0
            } else {
                h = (r - g) / delta + 4.0
            }
            h /= 6.0
            if h < 0.0 { h += 1.0 }
        }
        let s = maxV == 0.0 ? 0.0 : delta / maxV
        return (h, s, maxV)
    }
    static func fromHue(_ h: Double, saturation s: Double, brightness v: Double) -> ColorBlindLabColor {
        let hue = ((h.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0) * 6.0
        let index = Int(floor(hue))
        let fraction = hue - Double(index)
        let p = v * (1.0 - s)
        let q = v * (1.0 - fraction * s)
        let t = v * (1.0 - (1.0 - fraction) * s)
        switch index {
        case 0: return ColorBlindLabColor(r: v, g: t, b: p)
        case 1: return ColorBlindLabColor(r: q, g: v, b: p)
        case 2: return ColorBlindLabColor(r: p, g: v, b: t)
        case 3: return ColorBlindLabColor(r: p, g: q, b: v)
        case 4: return ColorBlindLabColor(r: t, g: p, b: v)
        default: return ColorBlindLabColor(r: v, g: p, b: q)
        }
    }
    var hue: Double {
        get { return hsv.h }
        set { applyHSV(h: newValue, s: hsv.s, v: hsv.v) }
    }
    var saturation: Double {
        get { return hsv.s }
        set { applyHSV(h: hsv.h, s: newValue, v: hsv.v) }
    }
    var brightness: Double {
        get { return hsv.v }
        set { applyHSV(h: hsv.h, s: hsv.s, v: newValue) }
    }
    private mutating func applyHSV(h: Double, s: Double, v: Double) {
        let updated = ColorBlindLabColor.fromHue(h, saturation: s, brightness: v)
        self.r = updated.r
        self.g = updated.g
        self.b = updated.b
    }
    // sRGB -> XYZ(D65) -> CIELAB，用于感知距离与明度
    private var lab: (l: Double, a: Double, b: Double) {
        let rl = cblLinear(r)
        let gl = cblLinear(g)
        let bl = cblLinear(b)
        let x = (0.4124564 * rl + 0.3575761 * gl + 0.1804375 * bl) / 0.95047
        let y = 0.2126729 * rl + 0.7151522 * gl + 0.0721750 * bl
        let z = (0.0193339 * rl + 0.1191920 * gl + 0.9503041 * bl) / 1.08883
        func cblF(_ t: Double) -> Double {
            return t > 0.008856 ? pow(t, 1.0 / 3.0) : (7.787 * t + 16.0 / 116.0)
        }
        let fx = cblF(x)
        let fy = cblF(y)
        let fz = cblF(z)
        return (116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz))
    }
    var lightness: Double { return lab.l }
    static func perceptualDistance(_ a: ColorBlindLabColor, _ b: ColorBlindLabColor) -> Double {
        let la = a.lab
        let lb = b.lab
        let dl = la.l - lb.l
        let da = la.a - lb.a
        let db = la.b - lb.b
        return sqrt(dl * dl + da * da + db * db)
    }
    static func blend(_ a: ColorBlindLabColor, _ b: ColorBlindLabColor, amount: Double) -> ColorBlindLabColor {
        let t = cblClamp(amount)
        return ColorBlindLabColor(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t)
    }
}
// MARK: - 色觉模拟矩阵（Machado 近似，severity = 1.0）

enum ColorBlindLabSimulation: String, CaseIterable, Identifiable {
    case protanopia
    case deuteranopia
    case tritanopia
    var id: String { return rawValue }
    var title: String {
        switch self {
        case .protanopia: return "红色盲 Protanopia"
        case .deuteranopia: return "绿色盲 Deuteranopia"
        case .tritanopia: return "蓝色盲 Tritanopia"
        }
    }
    var matrix: [[Double]] {
        switch self {
        case .protanopia:
            return [[0.152286, 1.052583, -0.204868],
                    [0.114503, 0.786281, 0.099216],
                    [-0.003882, -0.048116, 1.051998]]
        case .deuteranopia:
            return [[0.367322, 0.860646, -0.227968],
                    [0.280085, 0.672501, 0.047413],
                    [-0.011820, 0.042940, 0.968881]]
        case .tritanopia:
            return [[1.255528, -0.076749, -0.178779],
                    [-0.078411, 0.930809, 0.147602],
                    [0.004733, 0.691367, 0.303900]]
        }
    }
    func simulate(_ color: ColorBlindLabColor) -> ColorBlindLabColor {
        let m = matrix
        let rr = m[0][0] * color.r + m[0][1] * color.g + m[0][2] * color.b
        let gg = m[1][0] * color.r + m[1][1] * color.g + m[1][2] * color.b
        let bb = m[2][0] * color.r + m[2][1] * color.g + m[2][2] * color.b
        return ColorBlindLabColor(r: cblClamp(rr), g: cblClamp(gg), b: cblClamp(bb))
    }
}
// MARK: - WCAG 对比度

struct ColorBlindLabContrast {
    static func luminance(_ color: ColorBlindLabColor) -> Double {
        return 0.2126 * cblLinear(color.r) + 0.7152 * cblLinear(color.g) + 0.0722 * cblLinear(color.b)
    }
    static func ratio(_ foreground: ColorBlindLabColor, _ background: ColorBlindLabColor) -> Double {
        let a = luminance(foreground)
        let b = luminance(background)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    static func verdict(_ ratio: Double) -> String {
        if ratio >= 7.0 { return "AAA 通过" }
        if ratio >= 4.5 { return "AA 通过" }
        if ratio >= 3.0 { return "仅大字 AA 通过" }
        return "未通过 AA"
    }
    static func advice(_ ratio: Double) -> String {
        return ratio >= 4.5 ? "对比度满足正文无障碍要求（≥4.5:1），可保持当前组合。" : "建议加深前景文字或提亮背景，把明度差拉开到 4.5:1 以上；大号文字至少 3:1。"
    }
}
// MARK: - 区分度诊断与建议

struct ColorBlindLabDiagnosis {
    struct Conflict: Identifiable {
        let id = UUID()
        let firstIndex: Int
        let secondIndex: Int
        let first: ColorBlindLabColor
        let second: ColorBlindLabColor
        let simulatedFirst: ColorBlindLabColor
        let simulatedSecond: ColorBlindLabColor
        let distance: Double
    }
    static let threshold: Double = 12.0
    static func conflicts(in palette: [ColorBlindLabColor], simulation: ColorBlindLabSimulation) -> [Conflict] {
        var found: [Conflict] = []
        guard palette.count >= 2 else { return found }
        for i in 0..<(palette.count - 1) {
            for j in (i + 1)..<palette.count {
                let simulatedFirst = simulation.simulate(palette[i])
                let simulatedSecond = simulation.simulate(palette[j])
                let distance = ColorBlindLabColor.perceptualDistance(simulatedFirst, simulatedSecond)
                if distance < threshold {
                    found.append(Conflict(firstIndex: i,
                                          secondIndex: j,
                                          first: palette[i],
                                          second: palette[j],
                                          simulatedFirst: simulatedFirst,
                                          simulatedSecond: simulatedSecond,
                                          distance: distance))
                }
            }
        }
        return found
    }
    static func suggestion(for color: ColorBlindLabColor, awayFrom other: ColorBlindLabColor) -> ColorBlindLabColor {
        var candidate = color
        let endpoint = other.lightness <= 50.0 ? ColorBlindLabColor.white : ColorBlindLabColor.black
        for _ in 0..<16 {
            let distance = ColorBlindLabColor.perceptualDistance(candidate, other)
            if distance >= threshold { break }
            candidate = ColorBlindLabColor.blend(candidate, endpoint, amount: 0.12)
        }
        return candidate
    }
}
// MARK: - 示例配色与报告

enum ColorBlindLabExample: String, CaseIterable, Identifiable {
    case trafficLight
    case chart
    case brand
    var id: String { return rawValue }
    var title: String {
        switch self {
        case .trafficLight: return "交通灯"
        case .chart: return "图表色"
        case .brand: return "品牌色"
        }
    }
    var palette: [ColorBlindLabColor] {
        switch self {
        case .trafficLight:
            return [ColorBlindLabColor(r: 0.85, g: 0.18, b: 0.15),
                    ColorBlindLabColor(r: 0.98, g: 0.75, b: 0.12),
                    ColorBlindLabColor(r: 0.12, g: 0.70, b: 0.30)]
        case .chart:
            return [ColorBlindLabColor(r: 0.20, g: 0.45, b: 0.85),
                    ColorBlindLabColor(r: 0.85, g: 0.30, b: 0.25),
                    ColorBlindLabColor(r: 0.25, g: 0.70, b: 0.45),
                    ColorBlindLabColor(r: 0.75, g: 0.55, b: 0.20)]
        case .brand:
            return [ColorBlindLabColor(r: 0.10, g: 0.20, b: 0.45),
                    ColorBlindLabColor(r: 0.95, g: 0.45, b: 0.20),
                    ColorBlindLabColor(r: 0.92, g: 0.92, b: 0.90)]
        }
    }
}

struct ColorBlindLabReport {
    static func text(palette: [ColorBlindLabColor],
                     simulation: ColorBlindLabSimulation,
                     foreground: ColorBlindLabColor,
                     background: ColorBlindLabColor,
                     conflicts: [ColorBlindLabDiagnosis.Conflict]) -> String {
        var lines: [String] = ["ColorBlindLab 色觉无障碍检查报告", "========================"]
        lines.append("色板颜色数：\(palette.count)")
        lines.append("当前模拟：\(simulation.title)")
        lines.append("色板：")
        for (index, color) in palette.enumerated() {
            lines.append("  [\(index + 1)] \(color.hexString)")
        }
        let ratio = ColorBlindLabContrast.ratio(foreground, background)
        lines.append("对比度：\(String(format: "%.2f", ratio)):1 — \(ColorBlindLabContrast.verdict(ratio))")
        lines.append("建议：\(ColorBlindLabContrast.advice(ratio))")
        lines.append("区分度冲突（阈值 \(Int(ColorBlindLabDiagnosis.threshold))）：\(conflicts.count) 组")
        for conflict in conflicts {
            let suggestion = ColorBlindLabDiagnosis.suggestion(for: conflict.second, awayFrom: conflict.first)
            lines.append("  色\(conflict.firstIndex + 1) ↔ 色\(conflict.secondIndex + 1) 距离 \(String(format: "%.1f", conflict.distance))，建议色\(conflict.secondIndex + 1) 改为 \(suggestion.hexString)")
        }
        return lines.joined(separator: "\n")
    }
}
// MARK: - 持久化 Store

@MainActor
final class ColorBlindLabStore: ObservableObject {
    @Published var palette: [ColorBlindLabColor] = ColorBlindLabStore.defaultPalette()
    @Published var simulation: ColorBlindLabSimulation = .protanopia
    @Published var foregroundIndex: Int = 0
    @Published var backgroundIndex: Int = 1
    private let storageKey = "ColorBlindLab.palette.v1"
    @MainActor
    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([ColorBlindLabColor].self, from: data),
           !decoded.isEmpty {
            self.palette = decoded
            self.foregroundIndex = 0
            self.backgroundIndex = min(1, decoded.count - 1)
        }
    }
    static func defaultPalette() -> [ColorBlindLabColor] {
        return ColorBlindLabExample.trafficLight.palette
    }
    func persist() {
        if let data = try? JSONEncoder().encode(palette) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
    func apply(example: ColorBlindLabExample) {
        palette = example.palette
        foregroundIndex = 0
        backgroundIndex = min(1, palette.count - 1)
        persist()
    }
    func addColor() {
        palette.append(ColorBlindLabColor(r: 0.5, g: 0.5, b: 0.5))
        persist()
    }
    func removeColor(at index: Int) {
        guard palette.count > 2, palette.indices.contains(index) else { return }
        palette.remove(at: index)
        foregroundIndex = min(foregroundIndex, palette.count - 1)
        backgroundIndex = min(backgroundIndex, palette.count - 1)
        persist()
    }
    func foregroundColor() -> ColorBlindLabColor {
        guard palette.indices.contains(foregroundIndex) else { return ColorBlindLabColor.black }
        return palette[foregroundIndex]
    }
    func backgroundColor() -> ColorBlindLabColor {
        guard palette.indices.contains(backgroundIndex) else { return ColorBlindLabColor.white }
        return palette[backgroundIndex]
    }
}
