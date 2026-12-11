import Foundation
import SwiftUI

// MARK: - 玻璃色调主题
// 颜色一律内联 sRGB 构造，避免定义 init(hex:) 与工程全局符号冲突。
enum GlassMaterialLabTint: String, CaseIterable, Identifiable, Codable {
    case ocean
    case violet
    case ember
    case mint
    case sunset

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ocean:  return "深海蓝"
        case .violet: return "紫罗兰"
        case .ember:  return "暖焰橙"
        case .mint:   return "薄荷绿"
        case .sunset: return "落日粉"
        }
    }

    var lightColor: Color {
        switch self {
        case .ocean:  return Color(.sRGB, red: 0.35, green: 0.65, blue: 0.98, opacity: 1)
        case .violet: return Color(.sRGB, red: 0.62, green: 0.45, blue: 0.98, opacity: 1)
        case .ember:  return Color(.sRGB, red: 1.00, green: 0.62, blue: 0.30, opacity: 1)
        case .mint:   return Color(.sRGB, red: 0.35, green: 0.90, blue: 0.70, opacity: 1)
        case .sunset: return Color(.sRGB, red: 1.00, green: 0.48, blue: 0.62, opacity: 1)
        }
    }

    var deepColor: Color {
        switch self {
        case .ocean:  return Color(.sRGB, red: 0.05, green: 0.18, blue: 0.52, opacity: 1)
        case .violet: return Color(.sRGB, red: 0.28, green: 0.10, blue: 0.55, opacity: 1)
        case .ember:  return Color(.sRGB, red: 0.62, green: 0.16, blue: 0.08, opacity: 1)
        case .mint:   return Color(.sRGB, red: 0.04, green: 0.42, blue: 0.32, opacity: 1)
        case .sunset: return Color(.sRGB, red: 0.58, green: 0.10, blue: 0.30, opacity: 1)
        }
    }

    var accentColor: Color {
        switch self {
        case .ocean:  return .blue
        case .violet: return .purple
        case .ember:  return .orange
        case .mint:   return .green
        case .sunset: return .pink
        }
    }
}

// MARK: - 预设模型
// 属性声明顺序即成员构造参数顺序，所有构造调用必须严格按此顺序传参。
struct GlassMaterialLabPreset: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var thickness: Double
    var refraction: Double
    var saturation: Double
    var opacity: Double
    var borderBrightness: Double
    var cornerRadius: Double
    var tint: GlassMaterialLabTint
}

// MARK: - Core
final class GlassMaterialLabCore: ObservableObject {
    // 实时材质参数
    @Published var thickness: Double
    @Published var refraction: Double
    @Published var saturation: Double
    @Published var opacity: Double
    @Published var borderBrightness: Double
    @Published var cornerRadius: Double
    @Published var selectedTint: GlassMaterialLabTint

    // 预设与开关
    @Published var presets: [GlassMaterialLabPreset]
    @Published var activePresetID: UUID?
    @Published var preferSystemGlass: Bool

    // 参数范围，供 View 的滑块绑定使用
    let thicknessRange: ClosedRange<Double> = 0...40
    let refractionRange: ClosedRange<Double> = 0...1
    let saturationRange: ClosedRange<Double> = 0.5...2
    let opacityRange: ClosedRange<Double> = 0.2...1
    let borderRange: ClosedRange<Double> = 0...1
    let cornerRange: ClosedRange<Double> = 0...44

    private let defaults: UserDefaults
    private static let presetsKey = "GlassMaterialLab.presets.v1"
    private static let paramsKey = "GlassMaterialLab.params.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        // 先取局部快照，再逐个赋给 @Published，避免 init 中 self 捕获顺序问题。
        let snapshot = Self.decodeParameters(from: defaults) ?? GlassMaterialLabCore.neutralSnapshot()
        self.thickness = snapshot.thickness
        self.refraction = snapshot.refraction
        self.saturation = snapshot.saturation
        self.opacity = snapshot.opacity
        self.borderBrightness = snapshot.borderBrightness
        self.cornerRadius = snapshot.cornerRadius
        self.selectedTint = snapshot.tint

        let stored = Self.decodePresets(from: defaults)
        self.presets = stored.isEmpty ? GlassMaterialLabCore.builtInPresets() : stored
        self.activePresetID = nil
        self.preferSystemGlass = true
    }

    // MARK: 参数更新
    func updateThickness(_ value: Double) {
        thickness = clamp(value, in: thicknessRange); markCustomized()
    }

    func updateRefraction(_ value: Double) {
        refraction = clamp(value, in: refractionRange); markCustomized()
    }

    func updateSaturation(_ value: Double) {
        saturation = clamp(value, in: saturationRange); markCustomized()
    }

    func updateOpacity(_ value: Double) {
        opacity = clamp(value, in: opacityRange); markCustomized()
    }

    func updateBorderBrightness(_ value: Double) {
        borderBrightness = clamp(value, in: borderRange); markCustomized()
    }

    func updateCornerRadius(_ value: Double) {
        cornerRadius = clamp(value, in: cornerRange); markCustomized()
    }

    func selectTint(_ tint: GlassMaterialLabTint) {
        selectedTint = tint
        markCustomized()
    }

    func setPreferSystemGlass(_ enabled: Bool) {
        preferSystemGlass = enabled
    }

    // MARK: 预设操作
    func applyPreset(_ preset: GlassMaterialLabPreset) {
        thickness = clamp(preset.thickness, in: thicknessRange)
        refraction = clamp(preset.refraction, in: refractionRange)
        saturation = clamp(preset.saturation, in: saturationRange)
        opacity = clamp(preset.opacity, in: opacityRange)
        borderBrightness = clamp(preset.borderBrightness, in: borderRange)
        cornerRadius = clamp(preset.cornerRadius, in: cornerRange)
        selectedTint = preset.tint
        activePresetID = preset.id
        persistParameters()
    }

    @discardableResult
    func saveCurrentAsPreset(named rawName: String) -> GlassMaterialLabPreset? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let newPreset = GlassMaterialLabPreset(
            id: UUID(),
            name: name,
            thickness: thickness,
            refraction: refraction,
            saturation: saturation,
            opacity: opacity,
            borderBrightness: borderBrightness,
            cornerRadius: cornerRadius,
            tint: selectedTint
        )
        presets.append(newPreset)
        persistPresets()
        activePresetID = newPreset.id
        return newPreset
    }

    func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }
        if activePresetID == id { activePresetID = nil }
        persistPresets()
    }

    func resetToDefault() {
        let snapshot = GlassMaterialLabCore.neutralSnapshot()
        thickness = snapshot.thickness
        refraction = snapshot.refraction
        saturation = snapshot.saturation
        opacity = snapshot.opacity
        borderBrightness = snapshot.borderBrightness
        cornerRadius = snapshot.cornerRadius
        selectedTint = snapshot.tint
        activePresetID = nil
        persistParameters()
    }

    // MARK: 内部工具
    private func markCustomized() {
        activePresetID = nil
        persistParameters()
    }

    private func clamp(_ value: Double, in range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private func persistParameters() {
        let snapshot = GlassMaterialLabPreset(
            id: UUID(),
            name: "current",
            thickness: thickness,
            refraction: refraction,
            saturation: saturation,
            opacity: opacity,
            borderBrightness: borderBrightness,
            cornerRadius: cornerRadius,
            tint: selectedTint
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.paramsKey)
        }
    }

    private func persistPresets() {
        if let data = try? JSONEncoder().encode(presets) {
            defaults.set(data, forKey: Self.presetsKey)
        }
    }

    private static func decodeParameters(from defaults: UserDefaults) -> GlassMaterialLabPreset? {
        guard let data = defaults.data(forKey: paramsKey) else { return nil }
        return try? JSONDecoder().decode(GlassMaterialLabPreset.self, from: data)
    }

    private static func decodePresets(from defaults: UserDefaults) -> [GlassMaterialLabPreset] {
        guard let data = defaults.data(forKey: presetsKey),
              let items = try? JSONDecoder().decode([GlassMaterialLabPreset].self, from: data) else {
            return []
        }
        return items
    }

    private static func neutralSnapshot() -> GlassMaterialLabPreset {
        GlassMaterialLabPreset(
            id: UUID(),
            name: "默认",
            thickness: 18,
            refraction: 0.5,
            saturation: 1.2,
            opacity: 0.85,
            borderBrightness: 0.6,
            cornerRadius: 28,
            tint: .ocean
        )
    }

    private static func builtInPresets() -> [GlassMaterialLabPreset] {
        let crisp = GlassMaterialLabPreset(
            id: UUID(), name: "清透", thickness: 8, refraction: 0.25,
            saturation: 1.1, opacity: 0.7, borderBrightness: 0.8,
            cornerRadius: 24, tint: .mint
        )
        let frosted = GlassMaterialLabPreset(
            id: UUID(), name: "磨砂", thickness: 32, refraction: 0.35,
            saturation: 0.9, opacity: 0.95, borderBrightness: 0.35,
            cornerRadius: 36, tint: .ocean
        )
        let neon = GlassMaterialLabPreset(
            id: UUID(), name: "霓虹", thickness: 16, refraction: 0.9,
            saturation: 1.8, opacity: 0.8, borderBrightness: 1.0,
            cornerRadius: 28, tint: .violet
        )
        return [crisp, frosted, neon]
    }
}
