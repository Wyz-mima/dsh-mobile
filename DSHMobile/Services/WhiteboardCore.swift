import Foundation
import CoreGraphics

// MARK: - 便签配色

/// 便签背景色。以字符串原始值参与 Codable，避免 Color 直接入档。
enum WhiteboardColor: String, Codable, CaseIterable, Identifiable {
    case yellow
    case pink
    case blue
    case green
    case purple
    case gray

    var id: String { return rawValue }

    /// 中文名称，用于编辑器 Picker。
    var displayName: String {
        switch self {
        case .yellow: return "柠檬黄"
        case .pink: return "樱花粉"
        case .blue: return "天空蓝"
        case .green: return "薄荷绿"
        case .purple: return "薰衣草紫"
        case .gray: return "雾灰"
        }
    }

    /// 对应的十六进制色值，供视图层转换为 SwiftUI Color。
    var hex: String {
        switch self {
        case .yellow: return "#FFE58A"
        case .pink: return "#FFC2D1"
        case .blue: return "#BBD8FF"
        case .green: return "#BFEBCF"
        case .purple: return "#DCCBFF"
        case .gray: return "#DCE2EA"
        }
    }
}

// MARK: - 数据模型

/// 单张便签。坐标为画布逻辑坐标（以 Double 存储以保证 Codable 稳定）。
struct WhiteboardNote: Identifiable, Codable, Equatable {
    var id: UUID
    /// 便签正文，允许换行。
    var text: String
    /// 逻辑横坐标。
    var x: Double
    /// 逻辑纵坐标。
    var y: Double
    /// 背景配色。
    var color: WhiteboardColor
    /// 便签宽度（逻辑点）。
    var width: Double
    /// 便签高度（逻辑点）。
    var height: Double
    /// 创建时间，用于自动排版的稳定排序。
    var createdAt: Date

    init(id: UUID = UUID(),
         text: String = "",
         x: Double = 0,
         y: Double = 0,
         color: WhiteboardColor = .yellow,
         width: Double = 172,
         height: Double = 124,
         createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.x = x
        self.y = y
        self.color = color
        self.width = width
        self.height = height
        self.createdAt = createdAt
    }

    /// 逻辑中心点，供连接线计算端点。
    var center: CGPoint {
        return CGPoint(x: x + width / 2.0, y: y + height / 2.0)
    }
}

/// 两个便签之间的有向连接。只存 ID，位置变化时连线自动跟随。
struct WhiteboardConnection: Identifiable, Codable, Equatable {
    var id: UUID
    var fromID: UUID
    var toID: UUID

    init(id: UUID = UUID(), fromID: UUID, toID: UUID) {
        self.id = id
        self.fromID = fromID
        self.toID = toID
    }
}

/// 写入 UserDefaults 的完整白板档案。
struct WhiteboardStore: Codable {
    var schemaVersion: Int
    var notes: [WhiteboardNote]
    var connections: [WhiteboardConnection]

    init(schemaVersion: Int = 1,
         notes: [WhiteboardNote] = [],
         connections: [WhiteboardConnection] = []) {
        self.schemaVersion = schemaVersion
        self.notes = notes
        self.connections = connections
    }
}

// MARK: - 状态管理

/// 无限白板核心：负责便签增删改、移动、连线、网格自动排版、本地持久化与 JSON 导出。
/// 保守实现，不引入复杂泛型，所有写操作立即落盘。
class InfiniteWhiteboardCore: ObservableObject {
    /// 当前白板数据（只读对外）。
    @Published private(set) var store: WhiteboardStore = WhiteboardStore()

    private let storageKey = "InfiniteWhiteboard.Store.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(WhiteboardStore.self, from: data) {
            self.store = decoded
        }
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 查询

    /// 按 ID 查找便签。
    func note(with id: UUID) -> WhiteboardNote? {
        return store.notes.first { $0.id == id }
    }

    /// 便签总数。
    func noteCount() -> Int {
        return store.notes.count
    }

    /// 连接总数。
    func connectionCount() -> Int {
        return store.connections.count
    }

    /// 某便签的连线数量（含发出与接收）。
    func connectionCount(for id: UUID) -> Int {
        return store.connections.filter { $0.fromID == id || $0.toID == id }.count
    }

    /// 命中测试：返回包含逻辑坐标点的便签（后添加的优先，便于选中上层卡片）。
    func note(at point: CGPoint) -> WhiteboardNote? {
        for note in store.notes.reversed() {
            let minX = note.x
            let maxX = note.x + note.width
            let minY = note.y
            let maxY = note.y + note.height
            if point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY {
                return note
            }
        }
        return nil
    }

    // MARK: 便签增删改

    /// 新增便签并返回其 ID；调用方可据此立即打开编辑器。
    @discardableResult
    func addNote(text: String = "",
                 x: Double,
                 y: Double,
                 color: WhiteboardColor = .yellow) -> UUID {
        let note = WhiteboardNote(text: text, x: x, y: y, color: color)
        store.notes.append(note)
        save()
        return note.id
    }

    /// 更新便签正文与配色。
    func updateNote(id: UUID, text: String, color: WhiteboardColor) {
        guard let index = store.notes.firstIndex(where: { $0.id == id }) else { return }
        store.notes[index].text = text
        store.notes[index].color = color
        save()
    }

    /// 移动便签到新的逻辑坐标。
    func moveNote(id: UUID, to point: CGPoint) {
        guard let index = store.notes.firstIndex(where: { $0.id == id }) else { return }
        store.notes[index].x = Double(point.x)
        store.notes[index].y = Double(point.y)
        save()
    }

    /// 删除便签，并级联删除与之相连的全部连线。
    func deleteNote(id: UUID) {
        store.notes.removeAll { $0.id == id }
        store.connections.removeAll { $0.fromID == id || $0.toID == id }
        save()
    }

    // MARK: 连线

    /// 建立从 from 到 to 的有向连接；忽略自连、失效 ID 与重复连接。
    @discardableResult
    func addConnection(from: UUID, to: UUID) -> Bool {
        guard from != to else { return false }
        guard store.notes.contains(where: { $0.id == from }),
              store.notes.contains(where: { $0.id == to }) else { return false }
        let duplicated = store.connections.contains { conn in
            return (conn.fromID == from && conn.toID == to) ||
                   (conn.fromID == to && conn.toID == from)
        }
        if duplicated { return false }
        store.connections.append(WhiteboardConnection(fromID: from, toID: to))
        save()
        return true
    }

    /// 删除指定连接。
    func deleteConnection(id: UUID) {
        store.connections.removeAll { $0.id == id }
        save()
    }

    // MARK: 排版

    /// 网格自动排版：按创建时间排序后均匀排入近似方阵的网格。
    func autoLayout() {
        let ordered = store.notes.sorted { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return lhs.createdAt < rhs.createdAt
        }
        guard !ordered.isEmpty else { return }

        let columns = max(1, Int(ceil(sqrt(Double(ordered.count)))))
        let cellWidth: Double = 210
        let cellHeight: Double = 160
        let originX: Double = 80
        let originY: Double = 80

        for (index, item) in ordered.enumerated() {
            let column = index % columns
            let row = index / columns
            let targetX = originX + Double(column) * cellWidth
            let targetY = originY + Double(row) * cellHeight
            if let storeIndex = store.notes.firstIndex(where: { $0.id == item.id }) {
                store.notes[storeIndex].x = targetX
                store.notes[storeIndex].y = targetY
            }
        }
        save()
    }

    /// 清空白板上的全部便签与连线。
    func clearAll() {
        store.notes.removeAll()
        store.connections.removeAll()
        save()
    }

    // MARK: 导出

    /// 导出白板为格式化 JSON 字符串；编码失败时返回空对象，避免抛异常导致 UI 崩溃。
    func exportJSONString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(store) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}

/// 兼容短名：便于按 WhiteboardCore 引用同一核心类。
typealias WhiteboardCore = InfiniteWhiteboardCore
