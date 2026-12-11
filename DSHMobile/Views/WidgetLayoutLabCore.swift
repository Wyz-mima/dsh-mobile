import Foundation
import CoreGraphics
import SwiftUI

// MARK: - 小组件尺寸（小 / 中 / 大，对应 WidgetKit 常见占位比例）
enum WidgetLayoutLabSize: String, CaseIterable, Identifiable, Codable {
    case small, medium, large
    var id: String { rawValue }
    var label: String {
        switch self { case .small: return "小"; case .medium: return "中"; case .large: return "大" }
    }
    var columns: Int {
        switch self { case .small: return 2; case .medium: return 4; case .large: return 4 }
    }
    var rows: Int {
        switch self { case .small: return 2; case .medium: return 2; case .large: return 4 }
    }
    var slotCount: Int { columns * rows }
    /// 预览宽高比（width / height）
    var aspect: CGFloat {
        switch self { case .small: return 1.0; case .medium: return 2.0; case .large: return 1.0 }
    }
    var deviceSizeLabel: String {
        switch self {
        case .small: return "158 × 158 pt"
        case .medium: return "338 × 158 pt"
        case .large: return "338 × 354 pt"
        }
    }
}

// MARK: - 数据部件类型（占位内容，纯本地演示）
enum WidgetLayoutLabPartKind: String, CaseIterable, Identifiable, Codable {
    case clock, weather, todo, battery
    var id: String { rawValue }
    var title: String {
        switch self { case .clock: return "时钟"; case .weather: return "天气"; case .todo: return "待办"; case .battery: return "电量" }
    }
    /// 全部使用 iOS 13+ 稳定 SF Symbol 名称
    var symbolName: String {
        switch self {
        case .clock: return "clock.fill"
        case .weather: return "cloud.sun.fill"
        case .todo: return "checkmark.circle.fill"
        case .battery: return "battery.100"
        }
    }
    var sampleValue: String {
        switch self { case .clock: return "09:41"; case .weather: return "晴 24°"; case .todo: return "3 项待办"; case .battery: return "82%" }
    }
}

// MARK: - 主题色（字符串 rawValue 持久化，避免自定义 Color.init(hex:)）
enum WidgetLayoutLabAccent: String, CaseIterable, Identifiable {
    case blue, purple, green, orange
    var id: String { rawValue }
    var color: Color {
        switch self { case .blue: return .blue; case .purple: return .purple; case .green: return .green; case .orange: return .orange }
    }
}

// MARK: - 单个部件：id + 类型 + 所在槽位 + 用户标题
struct WidgetLayoutLabPart: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: WidgetLayoutLabPartKind
    var slot: Int
    var caption: String
}

// MARK: - 可持久化 / 可导出的完整配置
struct WidgetLayoutLabConfiguration: Codable {
    var title: String
    var size: WidgetLayoutLabSize
    var accentToken: String
    var parts: [WidgetLayoutLabPart]
    var updatedAt: TimeInterval
}

// MARK: - 核心逻辑
final class WidgetLayoutLabCore: ObservableObject {
    @Published var configuration: WidgetLayoutLabConfiguration
    @Published var selectedPartID: UUID?
    @Published var accentToken: String
    @Published var statusMessage: String
    @Published var exportJSON: String

    private let defaults = UserDefaults.standard
    private let storageKey = "WidgetLayoutLab.configuration.v1"

    init() {
        // 先用局部值计算，再一次性赋值，避免在 self 上做嵌套修改
        let restored = WidgetLayoutLabCore.loadConfiguration(defaults: UserDefaults.standard, key: "WidgetLayoutLab.configuration.v1")
        let token = restored.accentToken
        self.configuration = restored
        self.accentToken = token
        self.selectedPartID = nil
        self.exportJSON = ""
        self.statusMessage = "选择尺寸，点击空位或下方按钮添加部件；拖动卡片可重新排布。"
    }

    private static func makeDefaultConfiguration() -> WidgetLayoutLabConfiguration {
        let parts = [
            WidgetLayoutLabPart(id: UUID(), kind: .clock, slot: 0, caption: "时钟"),
            WidgetLayoutLabPart(id: UUID(), kind: .weather, slot: 1, caption: "天气"),
            WidgetLayoutLabPart(id: UUID(), kind: .todo, slot: 2, caption: "待办"),
            WidgetLayoutLabPart(id: UUID(), kind: .battery, slot: 3, caption: "电量")
        ]
        return WidgetLayoutLabConfiguration(
            title: "我的桌面", size: .small,
            accentToken: WidgetLayoutLabAccent.blue.rawValue,
            parts: parts, updatedAt: Date().timeIntervalSince1970
        )
    }

    /// 读取/解码失败或槽位越界时静默回退或修复，界面不会空白
    private static func loadConfiguration(defaults: UserDefaults, key: String) -> WidgetLayoutLabConfiguration {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(WidgetLayoutLabConfiguration.self, from: data) else {
            return makeDefaultConfiguration()
        }
        var config = decoded
        let capacity = config.size.slotCount
        var seen = Set<Int>()
        var fixed: [WidgetLayoutLabPart] = []
        for part in config.parts where part.slot >= 0 && part.slot < capacity && !seen.contains(part.slot) {
            seen.insert(part.slot)
            fixed.append(part)
        }
        config.parts = fixed
        if WidgetLayoutLabAccent(rawValue: config.accentToken) == nil {
            config.accentToken = WidgetLayoutLabAccent.blue.rawValue
        }
        if config.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { config.title = "我的桌面" }
        return config
    }

    func persist() {
        var config = configuration
        config.accentToken = accentToken
        config.updatedAt = Date().timeIntervalSince1970
        configuration = config
        if let data = try? JSONEncoder().encode(config) { defaults.set(data, forKey: storageKey) }
    }

    func reset() {
        let fresh = WidgetLayoutLabCore.makeDefaultConfiguration()
        let token = fresh.accentToken
        configuration = fresh
        accentToken = token
        selectedPartID = nil
        persist()
        statusMessage = "已恢复默认布局：小尺寸 + 4 个示例部件。"
    }

    /// 切换尺寸；容量变小时裁剪越界部件
    func setSize(_ newSize: WidgetLayoutLabSize) {
        var config = configuration
        config.size = newSize
        let capacity = newSize.slotCount
        var seen = Set<Int>()
        var kept: [WidgetLayoutLabPart] = []
        for part in config.parts where part.slot >= 0 && part.slot < capacity && !seen.contains(part.slot) {
            seen.insert(part.slot)
            kept.append(part)
        }
        config.parts = kept
        configuration = config
        if let id = selectedPartID, !kept.contains(where: { $0.id == id }) { selectedPartID = nil }
        persist()
        statusMessage = "已切换到「\(newSize.label)」尺寸：\(newSize.columns) × \(newSize.rows) 网格，最多 \(capacity) 个部件。"
    }

    func part(atSlot slot: Int) -> WidgetLayoutLabPart? {
        configuration.parts.first { $0.slot == slot }
    }

    var selectedPart: WidgetLayoutLabPart? {
        guard let id = selectedPartID else { return nil }
        return configuration.parts.first { $0.id == id }
    }

    /// 指定槽位优先，被占用或越界时自动找第一个空位
    func addPart(kind: WidgetLayoutLabPartKind, atSlot: Int? = nil) {
        var config = configuration
        let capacity = config.size.slotCount
        let occupied = Set(config.parts.map { $0.slot })
        var target = atSlot ?? -1
        if target < 0 || target >= capacity || occupied.contains(target) {
            target = (0..<capacity).first { !occupied.contains($0) } ?? -1
        }
        guard target >= 0 else {
            statusMessage = "当前 \(capacity) 个格子已放满，请先删除部件或切换到更大尺寸。"
            return
        }
        let part = WidgetLayoutLabPart(id: UUID(), kind: kind, slot: target, caption: kind.title)
        config.parts.append(part)
        configuration = config
        selectedPartID = part.id
        persist()
        statusMessage = "已添加「\(kind.title)」到位置 \(target + 1)。"
    }

    func removeSelectedPart() {
        guard let id = selectedPartID else {
            statusMessage = "请先点选一个部件再删除。"
            return
        }
        removePart(id: id)
    }

    func removePart(id: UUID) {
        var config = configuration
        guard let index = config.parts.firstIndex(where: { $0.id == id }) else { return }
        let removed = config.parts.remove(at: index)
        configuration = config
        if selectedPartID == id { selectedPartID = nil }
        persist()
        statusMessage = "已移除「\(removed.caption)」。"
    }

    /// 移动部件到目标槽位；目标已有部件时交换
    func movePart(id: UUID, toSlot target: Int) {
        var config = configuration
        let capacity = config.size.slotCount
        guard target >= 0, target < capacity,
              let sourceIndex = config.parts.firstIndex(where: { $0.id == id }) else { return }
        let sourceSlot = config.parts[sourceIndex].slot
        if sourceSlot == target { return }
        if let destIndex = config.parts.firstIndex(where: { $0.slot == target }), destIndex != sourceIndex {
            config.parts[sourceIndex].slot = target
            config.parts[destIndex].slot = sourceSlot
        } else {
            config.parts[sourceIndex].slot = target
        }
        let movedName = config.parts[sourceIndex].caption
        configuration = config
        persist()
        statusMessage = "已将「\(movedName)」移动到位置 \(target + 1)。"
    }

    /// 按拖拽位移（CGSize）移动到相邻格，超过阈值才生效
    func movePartByDrag(part: WidgetLayoutLabPart, translation: CGSize) {
        let cols = configuration.size.columns
        let rows = configuration.size.rows
        let threshold: CGFloat = 22
        var col = part.slot % cols
        var row = part.slot / cols
        if abs(translation.width) > abs(translation.height) {
            if translation.width > threshold { col += 1 }
            else if translation.width < -threshold { col -= 1 }
        } else {
            if translation.height > threshold { row += 1 }
            else if translation.height < -threshold { row -= 1 }
        }
        col = max(0, min(cols - 1, col))
        row = max(0, min(rows - 1, row))
        movePart(id: part.id, toSlot: row * cols + col)
    }

    func selectPart(id: UUID) {
        selectedPartID = (selectedPartID == id) ? nil : id
    }

    func renameSelected(to text: String) {
        guard let id = selectedPartID else { return }
        var config = configuration
        if let index = config.parts.firstIndex(where: { $0.id == id }) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = config.parts[index].kind.title
            config.parts[index].caption = trimmed.isEmpty ? fallback : String(trimmed.prefix(12))
            configuration = config
            persist()
        }
    }

    func setTitle(_ text: String) {
        var config = configuration
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        config.title = trimmed.isEmpty ? "我的桌面" : String(trimmed.prefix(24))
        configuration = config
        persist()
    }

    func setAccent(_ token: String) {
        accentToken = token
        var config = configuration
        config.accentToken = token
        configuration = config
        persist()
        statusMessage = "主题色已更新。"
    }

    /// 系统语义色，无自定义 Color.init(hex:)
    func accentColor() -> Color {
        WidgetLayoutLabAccent(rawValue: accentToken)?.color ?? .blue
    }

    func color(for kind: WidgetLayoutLabPartKind) -> Color {
        switch kind { case .clock: return .blue; case .weather: return .orange; case .todo: return .green; case .battery: return .purple }
    }

    /// 导出可读 JSON（纯展示，不触发分享权限）
    func regenerateExportJSON() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(configuration),
           let text = String(data: data, encoding: .utf8) {
            exportJSON = text
        } else {
            exportJSON = "{ \"error\": \"配置编码失败\" }"
        }
    }
}
