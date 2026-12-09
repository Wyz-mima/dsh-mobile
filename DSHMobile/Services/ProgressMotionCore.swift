import Foundation
import SwiftUI
import UIKit

// MARK: - 颜色工具

/// 自包含的十六进制颜色工具，避免依赖工程内已有的自定义类型。
/// 前缀 pm_ 用于与工程内其他模块的扩展区分。
extension Color {
    /// 由 "#RRGGBB" 字符串构造颜色。
    init(pm_hex: String) {
        let cleaned = pm_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }

    /// 将颜色导出为 "#RRGGBB" 字符串，便于 Codable 与 JSON 导出。
    var pm_hexString: String {
        let uiColor = UIColor(self)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return String(format: "#%02X%02X%02X",
                      Int(red * 255.0),
                      Int(green * 255.0),
                      Int(blue * 255.0))
    }
}

// MARK: - 枚举模型

/// 进度指示器的四种形态。使用字符串原始值存储，保证 JSON 可读且稳定。
enum ProgressMotionStyle: String, Codable, CaseIterable, Identifiable {
    case ring = "ring"
    case linear = "linear"
    case wave = "wave"
    case dots = "dots"

    var id: String { return rawValue }

    /// 中文显示名。
    var displayName: String {
        switch self {
        case .ring: return "环形"
        case .linear: return "线性"
        case .wave: return "波浪"
        case .dots: return "点阵"
        }
    }

    /// 工具栏图标。
    var symbolName: String {
        switch self {
        case .ring: return "circle.circle"
        case .linear: return "minus.plus"
        case .wave: return "waveform.path"
        case .dots: return "grid"
        }
    }
}

/// 动画缓动曲线。只保留系统稳定 API，不依赖 iOS 26。
enum ProgressMotionEasing: String, Codable, CaseIterable, Identifiable {
    case easeInOut = "easeInOut"
    case spring = "spring"

    var id: String { return rawValue }

    /// 中文显示名。
    var displayName: String {
        switch self {
        case .easeInOut: return "缓入缓出"
        case .spring: return "弹簧"
        }
    }
}

// MARK: - 配置模型

/// 单个进度件的完整配置。颜色以十六进制字符串保存，避免 Color 参与编解码。
struct ProgressMotionConfig: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    /// 进度百分比，取值 0...100。
    var progress: Double = 65
    /// 可视化形态。
    var style: ProgressMotionStyle = .ring
    /// 渐变起始色。
    var startColorHex: String = "#4F7CFF"
    /// 渐变结束色。
    var endColorHex: String = "#9B59FF"
    /// 线宽（环形/线性使用），单位 pt。
    var lineWidth: Double = 14
    /// 半径（环形/波浪/点阵的参考尺寸），单位 pt。
    var radius: Double = 70
    /// 动画时长，单位秒。
    var duration: Double = 0.9
    /// 动画缓动曲线。
    var easing: ProgressMotionEasing = .easeInOut
    /// 是否显示底轨。
    var showTrack: Bool = true

    init(id: UUID = UUID(),
         progress: Double = 65,
         style: ProgressMotionStyle = .ring,
         startColorHex: String = "#4F7CFF",
         endColorHex: String = "#9B59FF",
         lineWidth: Double = 14,
         radius: Double = 70,
         duration: Double = 0.9,
         easing: ProgressMotionEasing = .easeInOut,
         showTrack: Bool = true) {
        self.id = id
        self.progress = progress
        self.style = style
        self.startColorHex = startColorHex
        self.endColorHex = endColorHex
        self.lineWidth = lineWidth
        self.radius = radius
        self.duration = duration
        self.easing = easing
        self.showTrack = showTrack
    }

    /// 0...1 的进度比例，供 Shape 的 animatableData 使用。
    var progressFraction: CGFloat {
        return CGFloat(max(0, min(100, progress)) / 100.0)
    }

    /// 安全线宽，避免 0 宽度导致描边不可见。
    var safeLineWidth: CGFloat {
        return CGFloat(max(2, min(40, lineWidth)))
    }

    /// 安全半径。
    var safeRadius: CGFloat {
        return CGFloat(max(36, min(140, radius)))
    }

    /// 安全动画时长，避免 0 时长导致动画丢失。
    var safeDuration: Double {
        return max(0.15, min(3.0, duration))
    }

    /// 起始色。
    var startColor: Color {
        return Color(pm_hex: startColorHex)
    }

    /// 结束色。
    var endColor: Color {
        return Color(pm_hex: endColorHex)
    }
}

// MARK: - 预设场景

/// 可一键套用的预设场景。
struct ProgressMotionPreset: Identifiable {
    let id: String
    let name: String
    let summary: String
    let symbolName: String
    let config: ProgressMotionConfig

    /// 内置预设：下载、电量、学习、健身。
    static let presets: [ProgressMotionPreset] = [
        ProgressMotionPreset(
            id: "download",
            name: "下载",
            summary: "蓝色环形，表示传输中的任务",
            symbolName: "arrow.down.circle",
            config: ProgressMotionConfig(progress: 64,
                                         style: .ring,
                                         startColorHex: "#4F7CFF",
                                         endColorHex: "#38C6FF",
                                         lineWidth: 14,
                                         radius: 70,
                                         duration: 0.9,
                                         easing: .easeInOut,
                                         showTrack: true)
        ),
        ProgressMotionPreset(
            id: "battery",
            name: "电量",
            summary: "绿色线性，贴近电量条观感",
            symbolName: "battery.100",
            config: ProgressMotionConfig(progress: 78,
                                         style: .linear,
                                         startColorHex: "#2ED47A",
                                         endColorHex: "#B7E36B",
                                         lineWidth: 18,
                                         radius: 70,
                                         duration: 1.0,
                                         easing: .easeInOut,
                                         showTrack: true)
        ),
        ProgressMotionPreset(
            id: "study",
            name: "学习",
            summary: "紫色波浪，表达渐进积累",
            symbolName: "book.closed",
            config: ProgressMotionConfig(progress: 42,
                                         style: .wave,
                                         startColorHex: "#9B59FF",
                                         endColorHex: "#FF7BC5",
                                         lineWidth: 12,
                                         radius: 76,
                                         duration: 1.2,
                                         easing: .easeInOut,
                                         showTrack: true)
        ),
        ProgressMotionPreset(
            id: "fitness",
            name: "健身",
            summary: "橙色点阵，逐格点亮目标",
            symbolName: "figure.walk",
            config: ProgressMotionConfig(progress: 85,
                                         style: .dots,
                                         startColorHex: "#FF9F43",
                                         endColorHex: "#FF5E5E",
                                         lineWidth: 12,
                                         radius: 76,
                                         duration: 1.1,
                                         easing: .spring,
                                         showTrack: true)
        )
    ]
}

// MARK: - 持久化载体

/// 写入 UserDefaults / 导出 JSON 的完整数据。
struct ProgressMotionStore: Codable {
    var current: ProgressMotionConfig = ProgressMotionConfig()
    var gallery: [ProgressMotionConfig] = []

    init(current: ProgressMotionConfig = ProgressMotionConfig(),
         gallery: [ProgressMotionConfig] = []) {
        self.current = current
        self.gallery = gallery
    }
}

/// 导出错误。String 不符合 Error，因此使用自定义错误类型。
enum ProgressMotionError: Error {
    case encodingFailed
    case invalidJSON
}

// MARK: - 状态管理

/// 进度动画工坊核心：配置管理、预设套用、组合展示、UserDefaults 持久化与 JSON 导出。
class ProgressMotionCore: ObservableObject {
    /// 当前编辑中的配置。
    @Published var config: ProgressMotionConfig = ProgressMotionConfig()
    /// 组合展示区的进度件（只读对外，通过方法修改）。
    @Published private(set) var gallery: [ProgressMotionConfig] = []

    private let storageKey = "ProgressMotion.Store.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(ProgressMotionStore.self, from: data) {
            self.config = decoded.current
            self.gallery = decoded.gallery
        }
    }

    // MARK: 本地持久化

    /// 将当前配置与组合展示区写入 UserDefaults。
    func save() {
        let store = ProgressMotionStore(current: config, gallery: gallery)
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// 恢复默认配置，不影响组合展示区。
    func resetConfig() {
        config = ProgressMotionConfig()
        save()
    }

    // MARK: 预设

    /// 按标识套用预设场景；未找到时不做任何改动。
    func applyPreset(id: String) {
        guard let preset = ProgressMotionPreset.presets.first(where: { $0.id == id }) else { return }
        // 保留 id 生成新实例，避免复用同一个预设对象。
        var fresh = preset.config
        fresh.id = UUID()
        config = fresh
        save()
    }

    // MARK: 组合展示区

    /// 将当前配置加入组合展示区（使用新的标识，避免与已有条目重复）。
    func addCurrentToGallery() {
        var item = config
        item.id = UUID()
        gallery.append(item)
        save()
    }

    /// 移除组合展示区中的指定进度件。
    func removeFromGallery(id: UUID) {
        gallery.removeAll { $0.id == id }
        save()
    }

    /// 清空组合展示区。
    func clearGallery() {
        gallery.removeAll()
        save()
    }

    // MARK: JSON 导出

    /// 将当前配置与组合展示区导出为格式化 JSON 字符串。
    /// - Throws: 编码失败时抛出 ProgressMotionError.encodingFailed。
    func exportJSON() throws -> String {
        let store = ProgressMotionStore(current: config, gallery: gallery)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(store),
              let text = String(data: data, encoding: .utf8) else {
            throw ProgressMotionError.encodingFailed
        }
        return text
    }

    /// 导出 JSON 的便捷版本，失败时返回 nil。
    func exportJSONString() -> String? {
        return try? exportJSON()
    }

    /// 从 JSON 字符串导入配置（纯本地，失败时保留原状）。
    /// - Returns: 是否导入成功。
    func importJSON(_ text: String) -> Bool {
        guard let data = text.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ProgressMotionStore.self, from: data) else {
            return false
        }
        config = decoded.current
        gallery = decoded.gallery
        save()
        return true
    }
}
