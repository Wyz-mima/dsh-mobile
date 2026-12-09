import Foundation
import SwiftUI

// MARK: - 颜色模型

/// 以 0...255 的 RGB 整数作为唯一真值描述一个 sRGB 颜色。
/// 提供 HEX / HSL 互转所需的数据基础；所有计算均为纯数学实现，避免可选解包与 UIKit 依赖。
struct ColorHarmonyColor: Codable, Equatable, Identifiable {
    var r: Int
    var g: Int
    var b: Int

    /// 用于 ForEach 的稳定标识（同色同 id）。
    var id: String {
        return ColorHarmonyMath.hex(self)
    }

    init(r: Int = 0, g: Int = 0, b: Int = 0) {
        self.r = ColorHarmonyMath.clampByte(r)
        self.g = ColorHarmonyMath.clampByte(g)
        self.b = ColorHarmonyMath.clampByte(b)
    }

    /// 转换为 SwiftUI Color（sRGB 色彩空间）。
    var swiftUIColor: Color {
        return Color(.sRGB,
                     red: Double(r) / 255.0,
                     green: Double(g) / 255.0,
                     blue: Double(b) / 255.0,
                     opacity: 1.0)
    }
}

// MARK: - 颜色数学工具

/// 颜色换算、配色规则生成与 WCAG 对比度计算工具集，全部为无状态静态方法。
enum ColorHarmonyMath {

    /// 把整数限制在 0...255。
    static func clampByte(_ value: Int) -> Int {
        return max(0, min(255, value))
    }

    /// 把浮点数限制在 0...1，并过滤 NaN。
    static func clampUnit(_ value: Double) -> Double {
        if value.isNaN { return 0 }
        return max(0.0, min(1.0, value))
    }

    // MARK: HEX

    /// 输出大写十六进制，如 #4A7CFF。
    static func hex(_ color: ColorHarmonyColor) -> String {
        return String(format: "#%02X%02X%02X", color.r, color.g, color.b)
    }

    /// 解析 #RGB 或 #RRGGBB（前缀 # 可有可无），失败返回 nil。
    static func parseHex(_ text: String) -> ColorHarmonyColor? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        if cleaned.count == 3 {
            let chars = Array(cleaned)
            cleaned = chars.map { String(repeating: $0, count: 2) }.joined()
        }
        guard cleaned.count == 6 else { return nil }
        guard cleaned.allSatisfy({ $0.isHexDigit }) else { return nil }
        guard let value = UInt32(cleaned, radix: 16) else { return nil }
        return ColorHarmonyColor(r: Int((value >> 16) & 0xFF),
                                 g: Int((value >> 8) & 0xFF),
                                 b: Int(value & 0xFF))
    }

    // MARK: RGB

    /// 输出 rgb(r, g, b) 文本。
    static func rgbString(_ color: ColorHarmonyColor) -> String {
        return "rgb(\(color.r), \(color.g), \(color.b))"
    }

    /// 解析以逗号或空格分隔的三个整数，如 "74,124,255"，失败返回 nil。
    static func parseRGB(_ text: String) -> ColorHarmonyColor? {
        let parts = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int(String($0)) }
        guard parts.count == 3 else { return nil }
        return ColorHarmonyColor(r: parts[0], g: parts[1], b: parts[2])
    }

    // MARK: HSL

    /// RGB 转 HSL：色相 0...360，饱和度与亮度 0...1。
    static func rgbToHsl(r: Int, g: Int, b: Int) -> (h: Double, s: Double, l: Double) {
        let red = Double(clampByte(r)) / 255.0
        let green = Double(clampByte(g)) / 255.0
        let blue = Double(clampByte(b)) / 255.0
        let maxValue = max(red, green, blue)
        let minValue = min(red, green, blue)
        let delta = maxValue - minValue
        let lightness = (maxValue + minValue) / 2.0

        var hue: Double = 0
        var saturation: Double = 0

        if delta > 0 {
            if lightness > 0.5 {
                saturation = delta / (2.0 - maxValue - minValue)
            } else {
                saturation = delta / (maxValue + minValue)
            }

            if maxValue == red {
                hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxValue == green {
                hue = (blue - red) / delta + 2.0
            } else {
                hue = (red - green) / delta + 4.0
            }

            hue *= 60.0
            if hue < 0 { hue += 360.0 }
        }

        return (h: hue, s: clampUnit(saturation), l: clampUnit(lightness))
    }

    /// HSL 转 RGB；色相会自动取模到 0...360，饱和度与亮度会被限制在 0...1。
    static func hslToRgb(h: Double, s: Double, l: Double) -> ColorHarmonyColor {
        let hue = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let saturation = clampUnit(s)
        let lightness = clampUnit(l)

        let chroma = (1.0 - abs(2.0 * lightness - 1.0)) * saturation
        let secondary = chroma * (1.0 - abs((hue / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let match = lightness - chroma / 2.0

        var redPrime = 0.0
        var greenPrime = 0.0
        var bluePrime = 0.0

        if hue < 60.0 {
            redPrime = chroma
            greenPrime = secondary
        } else if hue < 120.0 {
            redPrime = secondary
            greenPrime = chroma
        } else if hue < 180.0 {
            greenPrime = chroma
            bluePrime = secondary
        } else if hue < 240.0 {
            greenPrime = secondary
            bluePrime = chroma
        } else if hue < 300.0 {
            redPrime = secondary
            bluePrime = chroma
        } else {
            redPrime = chroma
            bluePrime = secondary
        }

        return ColorHarmonyColor(r: Int(((redPrime + match) * 255.0).rounded()),
                                 g: Int(((greenPrime + match) * 255.0).rounded()),
                                 b: Int(((bluePrime + match) * 255.0).rounded()))
    }

    /// 输出 hsl(h, s%, l%) 文本。
    static func hslString(_ color: ColorHarmonyColor) -> String {
        let hsl = rgbToHsl(r: color.r, g: color.g, b: color.b)
        return String(format: "hsl(%.0f, %.0f%%, %.0f%%)", hsl.h, hsl.s * 100.0, hsl.l * 100.0)
    }

    /// 解析 HSL 输入；三个数值中超过 1 的按百分比处理（如 60 表示 60%）。
    static func parseHSL(_ text: String) -> ColorHarmonyColor? {
        let cleaned = text.replacingOccurrences(of: "%", with: "")
        let parts = cleaned.split(whereSeparator: { !$0.isNumber && $0 != "." })
                           .compactMap { Double(String($0)) }
        guard parts.count == 3 else { return nil }
        let hue = parts[0]
        let saturation = parts[1] > 1.0 ? parts[1] / 100.0 : parts[1]
        let lightness = parts[2] > 1.0 ? parts[2] / 100.0 : parts[2]
        return hslToRgb(h: hue, s: saturation, l: lightness)
    }

    // MARK: WCAG 对比度

    /// 计算相对亮度（WCAG 2.1 定义，sRGB 线性化）。
    static func relativeLuminance(_ color: ColorHarmonyColor) -> Double {
        func linear(_ byte: Int) -> Double {
            let channel = Double(clampByte(byte)) / 255.0
            if channel <= 0.03928 {
                return channel / 12.92
            }
            return pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
    }

    /// 计算两色对比度，返回值域为 1...21。
    static func contrastRatio(foreground: ColorHarmonyColor, background: ColorHarmonyColor) -> Double {
        let first = relativeLuminance(foreground)
        let second = relativeLuminance(background)
        let lighter = max(first, second)
        let darker = min(first, second)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// 计算对比度并给出正文 / 大字的 AA / AAA 达标判断。
    static func contrast(foreground: ColorHarmonyColor,
                         background: ColorHarmonyColor) -> ColorHarmonyContrastResult {
        let ratio = contrastRatio(foreground: foreground, background: background)

        let normalGrade: ColorHarmonyContrastGrade
        if ratio >= 7.0 {
            normalGrade = .aaa
        } else if ratio >= 4.5 {
            normalGrade = .aa
        } else {
            normalGrade = .fail
        }

        let largeGrade: ColorHarmonyContrastGrade
        if ratio >= 4.5 {
            largeGrade = .aaa
        } else if ratio >= 3.0 {
            largeGrade = .aa
        } else {
            largeGrade = .fail
        }

        return ColorHarmonyContrastResult(ratio: ratio,
                                          normalGrade: normalGrade,
                                          largeGrade: largeGrade)
    }

    // MARK: 配色规则

    /// 依据规则把一个基色扩展为 5 个色值（含基色）。
    static func schemeColors(for rule: ColorHarmonyRule,
                             base: ColorHarmonyColor) -> [ColorHarmonyColor] {
        let hsl = rgbToHsl(r: base.r, g: base.g, b: base.b)
        let h = hsl.h
        let s = hsl.s
        let l = hsl.l

        var specs: [(Double, Double, Double)] = []

        switch rule {
        case .complementary:
            // 互补色：基色 + 对侧色，并补充两侧明暗变体。
            specs = [
                (h, s, l),
                (h + 180.0, s, l),
                (h + 180.0, s, clampUnit(l + 0.15)),
                (h, s, clampUnit(l - 0.15)),
                (h + 180.0, clampUnit(s * 0.7), clampUnit(l + 0.30))
            ]
        case .analogous:
            // 类似色：色相在基色附近 ±30 度内均匀取样。
            specs = [
                (h - 30.0, s, l),
                (h - 15.0, s, l),
                (h, s, l),
                (h + 15.0, s, l),
                (h + 30.0, s, l)
            ]
        case .triadic:
            // 三角色：色相环上等距 120 度，再补两档明暗。
            specs = [
                (h, s, l),
                (h + 120.0, s, l),
                (h + 240.0, s, l),
                (h + 120.0, s, clampUnit(l + 0.15)),
                (h + 240.0, clampUnit(s * 0.7), clampUnit(l + 0.10))
            ]
        case .splitComplementary:
            // 分裂互补：使用互补色两侧的相邻色，降低对撞感。
            specs = [
                (h, s, l),
                (h + 150.0, s, l),
                (h + 210.0, s, l),
                (h + 180.0, s, clampUnit(l + 0.15)),
                (h + 180.0, clampUnit(s * 0.75), clampUnit(l - 0.15))
            ]
        case .monochromatic:
            // 单色阶：固定色相，只改变饱和度与明度。
            specs = [
                (h, clampUnit(s * 0.5), clampUnit(l + 0.32)),
                (h, clampUnit(s * 0.75), clampUnit(l + 0.16)),
                (h, s, l),
                (h, s, clampUnit(l - 0.16)),
                (h, s, clampUnit(l - 0.32))
            ]
        }

        return specs.map { spec in
            return hslToRgb(h: spec.0, s: spec.1, l: spec.2)
        }
    }
}

// MARK: - 规则与结果类型

/// 五种配色生成规则，rawValue 用于本地持久化。
enum ColorHarmonyRule: String, Codable, CaseIterable, Identifiable, Hashable {
    case complementary = "complementary"
    case analogous = "analogous"
    case triadic = "triadic"
    case splitComplementary = "splitComplementary"
    case monochromatic = "monochromatic"

    var id: String {
        return rawValue
    }

    /// 中文规则名。
    var displayName: String {
        switch self {
        case .complementary: return "互补色"
        case .analogous: return "类似色"
        case .triadic: return "三角色"
        case .splitComplementary: return "分裂互补"
        case .monochromatic: return "单色阶"
        }
    }

    /// 规则说明文案。
    var ruleDescription: String {
        switch self {
        case .complementary: return "基色与色相环对侧 180° 的颜色搭配，对比强烈。"
        case .analogous: return "基色相邻 ±30° 的颜色，过渡自然、层次柔和。"
        case .triadic: return "色相环上等距 120° 的三点配色，均衡且鲜明。"
        case .splitComplementary: return "互补色左右两侧各偏 30°，保留对比又更耐看。"
        case .monochromatic: return "仅改变同一色相的明度与饱和度，统一且克制。"
        }
    }
}

/// WCAG 达标等级。
enum ColorHarmonyContrastGrade: String, Codable, Equatable, Hashable {
    case fail = "不达标"
    case aa = "AA 达标"
    case aaa = "AAA 达标"
}

/// 对比度检测结果。
struct ColorHarmonyContrastResult: Equatable {
    let ratio: Double
    let normalGrade: ColorHarmonyContrastGrade
    let largeGrade: ColorHarmonyContrastGrade

    /// 保留两位小数的比值文案。
    var ratioText: String {
        return String(format: "%.2f : 1", ratio)
    }

    /// 达标情况摘要。
    var summary: String {
        return "正文 \(normalGrade.rawValue) · 大字 \(largeGrade.rawValue)"
    }
}

// MARK: - 持久化模型

/// 一个被收藏的配色方案，颜色以 HEX 字符串保存，避免 Color 参与编解码。
struct ColorHarmonyScheme: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var rule: ColorHarmonyRule
    var baseHex: String
    var colorsHex: [String]
    var createdAt: Date

    init(id: UUID = UUID(),
         name: String = "未命名方案",
         rule: ColorHarmonyRule = .analogous,
         baseHex: String = "#4A7CFF",
         colorsHex: [String] = [],
         createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.rule = rule
        self.baseHex = baseHex
        self.colorsHex = colorsHex
        self.createdAt = createdAt
    }
}

/// 写入 UserDefaults 的完整数据。
struct ColorHarmonyStore: Codable {
    var favorites: [ColorHarmonyScheme] = []
    var lastBaseHex: String = "#4A7CFF"
    var lastRule: ColorHarmonyRule = .analogous
}

/// 导出 JSON 时使用的文档结构，便于其他工具解析。
struct ColorHarmonyExportDocument: Codable {
    let module: String
    let version: Int
    let schemes: [ColorHarmonyScheme]
}

// MARK: - 状态管理

/// 色彩搭配工坊核心：基色选择、规则生成、收藏持久化与导出。
class ColorHarmonyCore: ObservableObject {
    /// 当前基色。
    @Published var baseColor: ColorHarmonyColor
    /// 当前配色规则。
    @Published var selectedRule: ColorHarmonyRule
    /// 本地收藏与最近状态（只读对外）。
    @Published private(set) var store: ColorHarmonyStore

    private let storageKey = "ColorHarmony.Store.v1"

    init() {
        var loaded = ColorHarmonyStore()
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(ColorHarmonyStore.self, from: data) {
            loaded = decoded
        }

        self.store = loaded
        self.selectedRule = loaded.lastRule
        self.baseColor = ColorHarmonyMath.parseHex(loaded.lastBaseHex) ?? ColorHarmonyColor(r: 74, g: 124, b: 255)
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    private func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 生成

    /// 当前规则下生成的 5 个色值。
    var generatedColors: [ColorHarmonyColor] {
        return ColorHarmonyMath.schemeColors(for: selectedRule, base: baseColor)
    }

    /// 设置基色并持久化。
    func setBase(r: Int, g: Int, b: Int) {
        let newColor = ColorHarmonyColor(r: r, g: g, b: b)
        guard newColor != baseColor else { return }
        baseColor = newColor
        store.lastBaseHex = ColorHarmonyMath.hex(newColor)
        save()
    }

    /// 通过 HEX 字符串设置基色；格式非法时忽略。
    func setBaseHex(_ text: String) {
        if let color = ColorHarmonyMath.parseHex(text) {
            setBase(r: color.r, g: color.g, b: color.b)
        }
    }

    /// 切换配色规则并持久化。
    func selectRule(_ rule: ColorHarmonyRule) {
        guard rule != selectedRule else { return }
        selectedRule = rule
        store.lastRule = rule
        save()
    }

    // MARK: 收藏

    /// 收藏当前生成的方案；名称为空时返回 false。
    @discardableResult
    func addFavorite(name: String) -> Bool {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return false }

        let colors = generatedColors
        guard !colors.isEmpty else { return false }

        let scheme = ColorHarmonyScheme(name: cleanName,
                                        rule: selectedRule,
                                        baseHex: ColorHarmonyMath.hex(baseColor),
                                        colorsHex: colors.map { ColorHarmonyMath.hex($0) })
        store.favorites.insert(scheme, at: 0)
        save()
        return true
    }

    /// 删除指定收藏。
    func deleteFavorite(id: UUID) {
        store.favorites.removeAll { $0.id == id }
        save()
    }

    /// 清空全部收藏。
    func clearFavorites() {
        store.favorites.removeAll()
        save()
    }

    // MARK: 导出

    /// 导出收藏方案为带缩进的 JSON 文本。
    func exportJSON() -> String {
        let document = ColorHarmonyExportDocument(module: "ColorHarmony",
                                                  version: 1,
                                                  schemes: store.favorites)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(document) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// 导出收藏方案为 CSS 变量文本，形如 --harmony-1-1: #RRGGBB;。
    func exportCSS() -> String {
        var lines: [String] = [":root {"]
        for (index, scheme) in store.favorites.enumerated() {
            let token = cssToken(for: scheme.name, index: index + 1)
            for (colorIndex, hexText) in scheme.colorsHex.enumerated() {
                lines.append("  --\(token)-\(colorIndex + 1): \(hexText);")
            }
        }
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    /// 由方案名生成仅含 ASCII 字母数字的 CSS 标识前缀。
    private func cssToken(for name: String, index: Int) -> String {
        let ascii = name.lowercased().filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") }
        return ascii.isEmpty ? "harmony\(index)" : "\(ascii)-\(index)"
    }
}
