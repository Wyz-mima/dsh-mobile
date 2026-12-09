import Foundation
import SwiftUI
import Combine
import UIKit

// MARK: - 预设模板

/// 预设样式模板枚举：标题、正文、代码、引用，以及用户自定义。
enum TypeLabPreset: String, CaseIterable, Identifiable, Equatable {
    case title
    case body
    case code
    case quote
    case custom

    var id: String { rawValue }

    /// 中文显示名。
    var label: String {
        switch self {
        case .title: return "标题"
        case .body: return "正文"
        case .code: return "代码"
        case .quote: return "引用"
        case .custom: return "自定义"
        }
    }
}

// MARK: - 字重映射选项

/// 字重选项：label 用于界面显示，tokens 用于在系统字体名中匹配对应后缀，isBold 用于兜底描边特征。
struct TypeLabWeightOption: Identifiable {
    let label: String
    let tokens: [String]
    let isBold: Bool

    var id: String { label }
}

/// 预设配色组合。
struct TypeLabColorPair: Identifiable {
    let name: String
    let text: String
    let background: String

    var id: String { name }
}

// MARK: - 样式模型

/// 一套完整的排版样式，可编码为 JSON 并持久化。
struct TypeLabStyle: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var previewText: String
    var fontFamily: String
    var fontWeightIndex: Int
    var italic: Bool
    var fontSize: Double
    var lineSpacing: Double
    var letterSpacing: Double
    var textHex: String
    var backgroundHex: String
    var preset: String

    init(
        id: UUID = UUID(),
        name: String = "自定义样式",
        previewText: String = "字体排版，让每一行都恰到好处。",
        fontFamily: String = "Helvetica",
        fontWeightIndex: Int = 4,
        italic: Bool = false,
        fontSize: Double = 17,
        lineSpacing: Double = 5,
        letterSpacing: Double = 0,
        textHex: String = "#1C1C1E",
        backgroundHex: String = "#FFFFFF",
        preset: String = "custom"
    ) {
        self.id = id
        self.name = name
        self.previewText = previewText
        self.fontFamily = fontFamily
        self.fontWeightIndex = fontWeightIndex
        self.italic = italic
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.letterSpacing = letterSpacing
        self.textHex = textHex
        self.backgroundHex = backgroundHex
        self.preset = preset
    }
}

// MARK: - 十六进制颜色工具

/// 通过十六进制字符串构造 UIColor，兼容三位与六位写法。
private extension UIColor {
    convenience init(typeLabHex: String) {
        var raw = typeLabHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("#") { raw.removeFirst() }
        if raw.count == 3 {
            var expanded = ""
            for character in raw {
                expanded.append(character)
                expanded.append(character)
            }
            raw = expanded
        }
        var value: UInt64 = 0
        let scanner = Scanner(string: raw)
        _ = scanner.scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue, alpha: 1.0)
    }
}

// MARK: - 导出载荷

/// 导出 JSON 的顶层结构。
private struct TypeLabExportPayload: Codable {
    var format: String
    var exportedAt: String
    var style: TypeLabStyle
}

// MARK: - 核心状态管理

/// 字体排版实验室核心类：字体枚举、字重映射、预设、收藏持久化与 JSON 导出。
final class TypeLabCore: ObservableObject {
    /// 当前正在编辑的样式，变更自动持久化。
    @Published var currentStyle: TypeLabStyle {
        didSet { persistCurrentStyle() }
    }

    /// 收藏的自定义样式，变更自动持久化。
    @Published var favorites: [TypeLabStyle] {
        didSet { persistFavorites() }
    }

    /// 当前选中的预设模板。
    @Published var selectedPreset: TypeLabPreset = .custom

    /// 系统字体族列表（已排序）。
    let families: [String]

    private let favoritesKey = "TypeLab.favorites.v1"
    private let currentKey = "TypeLab.current.v1"
    private var fontNameCache: [String: [String]] = [:]

    /// 字重到字体名后缀的映射表。
    static let weightOptions: [TypeLabWeightOption] = [
        TypeLabWeightOption(label: "极细", tokens: ["ultralight", "thin"], isBold: false),
        TypeLabWeightOption(label: "细体", tokens: ["thin", "light"], isBold: false),
        TypeLabWeightOption(label: "轻量", tokens: ["light"], isBold: false),
        TypeLabWeightOption(label: "常规", tokens: ["regular"], isBold: false),
        TypeLabWeightOption(label: "中等", tokens: ["medium"], isBold: false),
        TypeLabWeightOption(label: "半粗", tokens: ["semibold"], isBold: true),
        TypeLabWeightOption(label: "粗体", tokens: ["bold"], isBold: true),
        TypeLabWeightOption(label: "特粗", tokens: ["heavy", "extrabold"], isBold: true),
        TypeLabWeightOption(label: "极粗", tokens: ["black", "ultra"], isBold: true)
    ]

    /// 常用文字与背景配色。
    static let colorPairs: [TypeLabColorPair] = [
        TypeLabColorPair(name: "墨白", text: "#1C1C1E", background: "#FFFFFF"),
        TypeLabColorPair(name: "深海", text: "#E5E5EA", background: "#1C1C1E"),
        TypeLabColorPair(name: "森林", text: "#E8F5E9", background: "#2E4A3D"),
        TypeLabColorPair(name: "暖阳", text: "#4A3520", background: "#FFF3D6"),
        TypeLabColorPair(name: "樱粉", text: "#6E3550", background: "#FFF0F5"),
        TypeLabColorPair(name: "代码", text: "#7EE787", background: "#12141A")
    ]

    init() {
        let defaults = UserDefaults.standard
        var loadedCurrent = TypeLabStyle()
        if let data = defaults.data(forKey: currentKey),
           let decoded = try? JSONDecoder().decode(TypeLabStyle.self, from: data) {
            loadedCurrent = decoded
        }
        var loadedFavorites: [TypeLabStyle] = []
        if let data = defaults.data(forKey: favoritesKey),
           let decoded = try? JSONDecoder().decode([TypeLabStyle].self, from: data) {
            loadedFavorites = decoded
        }
        self.currentStyle = loadedCurrent
        self.favorites = loadedFavorites
        self.selectedPreset = TypeLabPreset(rawValue: loadedCurrent.preset) ?? .custom
        self.families = UIFont.familyNames.sorted()
    }

    // MARK: 字体族与字重

    /// 获取指定字体族下的全部可用字体名（带缓存）。
    func fontNames(for family: String) -> [String] {
        if let cached = fontNameCache[family] { return cached }
        let names = UIFont.fontNames(forFamilyName: family)
        fontNameCache[family] = names
        return names
    }

    /// 按关键字寻找一个系统字体族。
    static func family(containing token: String, fallback: String = "Helvetica") -> String {
        let lowerToken = token.lowercased()
        return UIFont.familyNames.first { (family: String) in family.lowercased().contains(lowerToken) } ?? fallback
    }

    /// 根据样式的字体族、字重与斜体设置，解析出实际可用的 PostScript 字体名。
    func resolvedFontName(for style: TypeLabStyle) -> String {
        let names = fontNames(for: style.fontFamily)
        return TypeLabCore.resolveFontName(
            family: style.fontFamily,
            weightIndex: style.fontWeightIndex,
            italic: style.italic,
            availableNames: names
        )
    }

    /// 字重映射核心逻辑：优先匹配「字重 + 斜体」，其次「字重」，再退化为常规字体。
    static func resolveFontName(
        family: String,
        weightIndex: Int,
        italic: Bool,
        availableNames: [String]
    ) -> String {
        guard !availableNames.isEmpty else { return family }
        let normalized = availableNames.map { (name: String) -> (raw: String, key: String) in
            (raw: name, key: normalize(name))
        }
        let index = min(max(weightIndex, 0), weightOptions.count - 1)
        let weightTokens = weightOptions[index].tokens.map { (token: String) in normalize(token) }
        let italicTokens = ["italic", "oblique"]

        func containsToken(in key: String, among tokens: [String]) -> Bool {
            for token in tokens where !token.isEmpty {
                if key.contains(token) { return true }
            }
            return false
        }

        if italic {
            if let match = normalized.first(where: { (item: (raw: String, key: String)) in
                containsToken(in: item.key, among: weightTokens) && containsToken(in: item.key, among: italicTokens)
            }) {
                return match.raw
            }
        }
        if let match = normalized.first(where: { (item: (raw: String, key: String)) in
            containsToken(in: item.key, among: weightTokens)
                && (italic || !containsToken(in: item.key, among: italicTokens))
        }) {
            return match.raw
        }
        if italic {
            if let match = normalized.first(where: { (item: (raw: String, key: String)) in
                containsToken(in: item.key, among: italicTokens)
            }) {
                return match.raw
            }
        }
        if let match = normalized.first(where: { (item: (raw: String, key: String)) in
            item.key.contains("regular")
        }) {
            return match.raw
        }
        return availableNames[0]
    }

    /// 归一化字体名：仅保留字母与数字，便于后缀匹配。
    private static func normalize(_ text: String) -> String {
        var result = ""
        for character in text.lowercased() {
            if character.isLetter || character.isNumber { result.append(character) }
        }
        return result
    }

    /// 构造 UIFont；当字体名不可用时用 UIFontDescriptor 的特征位兜底。
    func uiFont(for style: TypeLabStyle) -> UIFont {
        let size = CGFloat(style.fontSize)
        let name = resolvedFontName(for: style)
        if let font = UIFont(name: name, size: size) { return font }
        var descriptor = UIFontDescriptor(name: style.fontFamily, size: size)
        var traits: UIFontDescriptor.SymbolicTraits = []
        let index = min(max(style.fontWeightIndex, 0), TypeLabCore.weightOptions.count - 1)
        if TypeLabCore.weightOptions[index].isBold { traits.insert(.traitBold) }
        if style.italic { traits.insert(.traitItalic) }
        if let adjusted = descriptor.withSymbolicTraits(traits) { descriptor = adjusted }
        return UIFont(descriptor: descriptor, size: size)
    }

    // MARK: 颜色

    /// 十六进制字符串转 SwiftUI Color。
    func color(for hex: String) -> Color {
        Color(uiColor: UIColor(typeLabHex: hex))
    }

    /// SwiftUI Color 转十六进制字符串。
    func hex(for color: Color) -> String {
        let uiColor = UIColor(color)
        guard let components = uiColor.cgColor.components, components.count >= 3 else { return "#000000" }
        let red = Int((components[0] * 255.0).rounded())
        let green = Int((components[1] * 255.0).rounded())
        let blue = Int((components[2] * 255.0).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }

    // MARK: 预设与编辑

    /// 用户手动调整参数后，将预设切换为自定义。
    func markCustom() {
        if selectedPreset != .custom { selectedPreset = .custom }
    }

    /// 应用预设模板，保留当前预览文本。
    func applyPreset(_ preset: TypeLabPreset) {
        if preset == .custom {
            selectedPreset = .custom
            return
        }
        let text = currentStyle.previewText
        let currentID = currentStyle.id
        let newStyle: TypeLabStyle
        switch preset {
        case .title:
            newStyle = TypeLabStyle(
                id: currentID,
                name: "标题样式",
                previewText: text,
                fontFamily: TypeLabCore.family(containing: "Helvetica"),
                fontWeightIndex: 6,
                italic: false,
                fontSize: 30,
                lineSpacing: 8,
                letterSpacing: 0.5,
                textHex: "#1C1C1E",
                backgroundHex: "#F2F2F7",
                preset: preset.rawValue
            )
        case .body:
            newStyle = TypeLabStyle(
                id: currentID,
                name: "正文样式",
                previewText: text,
                fontFamily: "Helvetica",
                fontWeightIndex: 4,
                italic: false,
                fontSize: 17,
                lineSpacing: 6,
                letterSpacing: 0,
                textHex: "#2C2C2E",
                backgroundHex: "#FFFFFF",
                preset: preset.rawValue
            )
        case .code:
            newStyle = TypeLabStyle(
                id: currentID,
                name: "代码样式",
                previewText: text.isEmpty ? "let value = 42" : text,
                fontFamily: TypeLabCore.family(containing: "Mono", fallback: "Menlo"),
                fontWeightIndex: 4,
                italic: false,
                fontSize: 14,
                lineSpacing: 4,
                letterSpacing: 0.2,
                textHex: "#7EE787",
                backgroundHex: "#12141A",
                preset: preset.rawValue
            )
        case .quote:
            newStyle = TypeLabStyle(
                id: currentID,
                name: "引用样式",
                previewText: text,
                fontFamily: "Helvetica",
                fontWeightIndex: 2,
                italic: true,
                fontSize: 18,
                lineSpacing: 8,
                letterSpacing: 0.3,
                textHex: "#6E6E73",
                backgroundHex: "#F5F5F7",
                preset: preset.rawValue
            )
        case .custom:
            newStyle = currentStyle
        }
        currentStyle = newStyle
        selectedPreset = preset
    }

    // MARK: 收藏

    /// 当前样式是否已收藏。
    var isCurrentFavorited: Bool {
        favorites.contains { (item: TypeLabStyle) in item.id == currentStyle.id }
    }

    /// 收藏或取消收藏当前样式。
    func toggleFavorite() {
        if let index = favorites.firstIndex(where: { (item: TypeLabStyle) in item.id == currentStyle.id }) {
            favorites.remove(at: index)
        } else {
            var style = currentStyle
            style.name = "自定义样式 \(favorites.count + 1)"
            favorites.append(style)
        }
    }

    /// 删除指定收藏。
    func removeFavorite(_ style: TypeLabStyle) {
        favorites.removeAll { (item: TypeLabStyle) in item.id == style.id }
    }

    /// 载入某个收藏样式到编辑区。
    func loadFavorite(_ style: TypeLabStyle) {
        currentStyle = style
        selectedPreset = TypeLabPreset(rawValue: style.preset) ?? .custom
    }

    // MARK: 导出与持久化

    /// 生成样式配置 JSON 文本。
    func exportJSON(for style: TypeLabStyle) -> String {
        let payload = TypeLabExportPayload(
            format: "TypeLab样式配置-v1",
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            style: style
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload),
              let json = String(data: data, encoding: .utf8) else {
            return "{\n  \"导出失败\": true\n}"
        }
        return json
    }

    /// 将 JSON 写入 Documents 目录，返回写入后的文件地址。
    func saveJSONToFile(_ json: String, named name: String) -> URL? {
        guard let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        guard let data = json.data(using: .utf8) else { return nil }
        let safeName = name.replacingOccurrences(of: "/", with: "_")
        let fileName = "TypeLab_\(safeName)_\(Int(Date().timeIntervalSince1970)).json"
        let url = directory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    private func persistFavorites() {
        guard let data = try? JSONEncoder().encode(favorites) else { return }
        UserDefaults.standard.set(data, forKey: favoritesKey)
    }

    private func persistCurrentStyle() {
        guard let data = try? JSONEncoder().encode(currentStyle) else { return }
        UserDefaults.standard.set(data, forKey: currentKey)
    }
}
