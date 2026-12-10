import Foundation
import SwiftUI

// MARK: - 颜色工具（全局唯一函数名，带 memoryAlbum 前缀，避免与其他模块冲突）

/// 将十六进制字符串转换为 Color，支持 3/6/8 位写法。
/// 函数名带模块前缀，不使用 init(hex:) 之类的通用名，避免全局命名空间冲突。
func memoryAlbumColor(fromHex hex: String) -> Color {
    let raw = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var value: UInt64 = 0
    Scanner(string: raw).scanHexInt64(&value)

    switch raw.count {
    case 3:
        let r = Double((value >> 8) & 0xF) / 15.0
        let g = Double((value >> 4) & 0xF) / 15.0
        let b = Double(value & 0xF) / 15.0
        return Color(red: r, green: g, blue: b)
    case 6:
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    case 8:
        let r = Double((value >> 24) & 0xFF) / 255.0
        let g = Double((value >> 16) & 0xFF) / 255.0
        let b = Double((value >> 8) & 0xFF) / 255.0
        let a = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b, opacity: a)
    default:
        return Color.gray
    }
}

// MARK: - 数据模型（全部带 MemoryAlbum 前缀）

/// 回忆心情标签
enum MemoryAlbumMood: String, Codable, CaseIterable, Identifiable {
    case joyful
    case calm
    case excited
    case nostalgic
    case grateful
    case reflective
    case bittersweet
    case peaceful

    var id: String { rawValue }

    var label: String {
        switch self {
        case .joyful: return "欣喜"
        case .calm: return "平静"
        case .excited: return "兴奋"
        case .nostalgic: return "怀念"
        case .grateful: return "感恩"
        case .reflective: return "沉思"
        case .bittersweet: return "酸甜"
        case .peaceful: return "安宁"
        }
    }

    var symbol: String {
        switch self {
        case .joyful: return "sun.max.fill"
        case .calm: return "cloud.sun.fill"
        case .excited: return "bolt.fill"
        case .nostalgic: return "clock.arrow.circlepath"
        case .grateful: return "heart.fill"
        case .reflective: return "moon.stars.fill"
        case .bittersweet: return "drop.triangle.fill"
        case .peaceful: return "leaf.fill"
        }
    }

    var hex: String {
        switch self {
        case .joyful: return "#F5A623"
        case .calm: return "#4A90D9"
        case .excited: return "#EF5B5B"
        case .nostalgic: return "#9B72CF"
        case .grateful: return "#E8708B"
        case .reflective: return "#546E9E"
        case .bittersweet: return "#C9854B"
        case .peaceful: return "#57A773"
        }
    }
}

/// 回忆里的一条文字记录 / 照片描述
struct MemoryAlbumEntry: Codable, Identifiable, Hashable {
    var id: String
    var text: String
    var isPhotoDescription: Bool
    var createdAt: Date

    init(id: String = UUID().uuidString,
         text: String,
         isPhotoDescription: Bool = false,
         createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.isPhotoDescription = isPhotoDescription
        self.createdAt = createdAt
    }
}

/// 一本回忆相册
struct MemoryAlbum: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var date: Date
    var location: String
    var mood: String
    var coverHex: String
    var entries: [MemoryAlbumEntry]
    var isFavorite: Bool
    var createdAt: Date

    init(id: String = UUID().uuidString,
         title: String,
         date: Date,
         location: String,
         mood: String,
         coverHex: String,
         entries: [MemoryAlbumEntry] = [],
         isFavorite: Bool = false,
         createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.date = date
        self.location = location
        self.mood = mood
        self.coverHex = coverHex
        self.entries = entries
        self.isFavorite = isFavorite
        self.createdAt = createdAt
    }
}

/// 时间轴排序方式
enum MemoryAlbumSortMode: String, Codable, CaseIterable, Identifiable {
    case dateDescending = "最新优先"
    case dateAscending = "最早优先"
    case title = "按标题"
    case created = "最近创建"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .dateDescending: return "arrow.down.circle"
        case .dateAscending: return "arrow.up.circle"
        case .title: return "textformat.abc"
        case .created: return "clock.badge.checkmark"
        }
    }
}

// MARK: - 核心逻辑层

final class MemoryAlbumCore: ObservableObject {
    static let shared = MemoryAlbumCore()

    private let defaultsKey = "memoryalbum.albums.v1"

    @Published var albums: [MemoryAlbum] = []
    @Published var searchText: String = ""
    @Published var moodFilter: MemoryAlbumMood? = nil
    @Published var showFavoritesOnly: Bool = false
    @Published var sortMode: MemoryAlbumSortMode = .dateDescending

    /// 可选封面色板（纯色封面，避免 PhotosPicker 权限问题）
    static let coverPalette: [String] = [
        "#F5A623", "#EF5B5B", "#E8708B", "#9B72CF",
        "#4A90D9", "#57A773", "#C9854B", "#546E9E",
        "#2C3E50", "#7F8C8D", "#16A085", "#D35400"
    ]

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    private static let shortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日"
        return f
    }()

    private static let yearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy"
        return f
    }()

    private init() {
        load()
        if UserDefaults.standard.object(forKey: defaultsKey) == nil {
            seed()
        }
    }

    // MARK: 持久化

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([MemoryAlbum].self, from: data) else {
            albums = []
            return
        }
        albums = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(albums) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }

    /// 恢复内置示例数据（用于演示/重置）
    func resetToSamples() {
        seed()
    }

    // MARK: 日期与展示辅助

    static func displayDate(_ date: Date) -> String {
        dateFormatter.string(from: date)
    }

    static func displayShort(_ date: Date) -> String {
        shortFormatter.string(from: date)
    }

    static func displayYear(_ date: Date) -> String {
        yearFormatter.string(from: date)
    }

    func mood(of album: MemoryAlbum) -> MemoryAlbumMood {
        MemoryAlbumMood(rawValue: album.mood) ?? .joyful
    }

    static func blankAlbum() -> MemoryAlbum {
        MemoryAlbum(title: "",
                    date: Date(),
                    location: "",
                    mood: MemoryAlbumMood.joyful.rawValue,
                    coverHex: MemoryAlbumCore.coverPalette[0])
    }

    // MARK: 增删改

    @discardableResult
    func addAlbum(_ album: MemoryAlbum) -> MemoryAlbum {
        var newAlbum = album
        let trimmed = newAlbum.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { newAlbum.title = "未命名回忆" }
        albums.insert(newAlbum, at: 0)
        save()
        return newAlbum
    }

    func updateAlbum(_ album: MemoryAlbum) {
        guard let idx = albums.firstIndex(where: { $0.id == album.id }) else { return }
        var updated = album
        let trimmed = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { updated.title = "未命名回忆" }
        albums[idx] = updated
        save()
    }

    func deleteAlbum(id: String) {
        albums.removeAll { $0.id == id }
        save()
    }

    func duplicateAlbum(id: String) {
        guard let source = albums.first(where: { $0.id == id }) else { return }
        var copy = source
        copy.id = UUID().uuidString
        copy.title = source.title + " · 副本"
        copy.createdAt = Date()
        albums.insert(copy, at: 0)
        save()
    }

    func toggleFavorite(id: String) {
        guard let idx = albums.firstIndex(where: { $0.id == id }) else { return }
        albums[idx].isFavorite.toggle()
        save()
    }

    // MARK: 记录（文字 / 照片描述）增删改

    func addEntry(to albumID: String, text: String, isPhotoDescription: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = albums.firstIndex(where: { $0.id == albumID }) else { return }
        let entry = MemoryAlbumEntry(text: trimmed, isPhotoDescription: isPhotoDescription)
        albums[idx].entries.append(entry)
        save()
    }

    func deleteEntry(albumID: String, entryID: String) {
        guard let idx = albums.firstIndex(where: { $0.id == albumID }) else { return }
        albums[idx].entries.removeAll { $0.id == entryID }
        save()
    }

    func updateEntry(albumID: String, entryID: String, newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = albums.firstIndex(where: { $0.id == albumID }),
              let eIdx = albums[idx].entries.firstIndex(where: { $0.id == entryID }) else { return }
        albums[idx].entries[eIdx].text = trimmed
        save()
    }

    // MARK: 筛选 / 排序 / 时间轴

    var filteredAlbums: [MemoryAlbum] {
        var result = albums
        if showFavoritesOnly {
            result = result.filter { $0.isFavorite }
        }
        if let mood = moodFilter {
            result = result.filter { $0.mood == mood.rawValue }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            result = result.filter { album in
                album.title.localizedCaseInsensitiveContains(query)
                    || album.location.localizedCaseInsensitiveContains(query)
                    || album.entries.contains { $0.text.localizedCaseInsensitiveContains(query) }
            }
        }
        return result
    }

    var timeline: [MemoryAlbum] {
        let source = filteredAlbums
        switch sortMode {
        case .dateDescending:
            return source.sorted { $0.date > $1.date }
        case .dateAscending:
            return source.sorted { $0.date < $1.date }
        case .title:
            return source.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .created:
            return source.sorted { $0.createdAt > $1.createdAt }
        }
    }

    /// 按年份分组，供时间轴 Section 使用（避免 ViewBuilder 里写 for 循环）
    func groupedByYear(_ source: [MemoryAlbum]) -> [(year: Int, albums: [MemoryAlbum])] {
        let groups = Dictionary(grouping: source) {
            Calendar.current.component(.year, from: $0.date)
        }
        return groups.keys.sorted(by: >).map { year in
            (year: year, albums: groups[year] ?? [])
        }
    }

    /// 那年今天：月日与今天相同、且年份早于今年的回忆
    var onThisDay: [MemoryAlbum] {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.dateComponents([.month, .day], from: now)
        let currentYear = calendar.component(.year, from: now)
        return albums.filter { album in
            let parts = calendar.dateComponents([.month, .day, .year], from: album.date)
            return parts.month == today.month
                && parts.day == today.day
                && (parts.year ?? currentYear) < currentYear
        }
        .sorted { $0.date < $1.date }
    }

    // MARK: 统计

    var totalEntries: Int {
        albums.reduce(0) { $0 + $1.entries.count }
    }

    var favoriteCount: Int {
        albums.filter { $0.isFavorite }.count
    }

    var photoDescriptionCount: Int {
        albums.reduce(0) { total, album in
            total + album.entries.filter { $0.isPhotoDescription }.count
        }
    }

    var moodCounts: [(mood: MemoryAlbumMood, count: Int)] {
        MemoryAlbumMood.allCases.map { mood in
            (mood: mood, count: albums.filter { $0.mood == mood.rawValue }.count)
        }
    }

    var yearSpanDescription: String {
        guard let oldest = albums.map({ $0.date }).min(),
              let newest = albums.map({ $0.date }).max() else {
            return "暂无记录"
        }
        let from = MemoryAlbumCore.displayYear(oldest)
        let to = MemoryAlbumCore.displayYear(newest)
        return from == to ? from : "\(from) — \(to)"
    }

    // MARK: 示例数据

    private func dateAt(year: Int, month: Int, day: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        return Calendar.current.date(from: components) ?? Date()
    }

    private func seed() {
        let calendar = Calendar.current
        let now = Date()
        let year = calendar.component(.year, from: now)
        let month = calendar.component(.month, from: now)
        let day = calendar.component(.day, from: now)

        let seaside = MemoryAlbum(
            title: "那年今日 · 海边",
            date: dateAt(year: year - 3, month: month, day: day),
            location: "青岛 · 栈桥",
            mood: MemoryAlbumMood.joyful.rawValue,
            coverHex: "#F5A623",
            entries: [
                MemoryAlbumEntry(text: "海风很轻，浪花一层一层推到脚边。", isPhotoDescription: false),
                MemoryAlbumEntry(text: "照片：夕阳把整片海染成橘红色，远处有归航的船。", isPhotoDescription: true)
            ],
            isFavorite: true
        )

        let mountain = MemoryAlbum(
            title: "山顶的清晨",
            date: dateAt(year: year - 1, month: 10, day: 3),
            location: "黄山 · 光明顶",
            mood: MemoryAlbumMood.peaceful.rawValue,
            coverHex: "#57A773",
            entries: [
                MemoryAlbumEntry(text: "云海就在脚下，安静得能听见自己的呼吸。")
            ],
            isFavorite: false
        )

        let city = MemoryAlbum(
            title: "城市漫游日记",
            date: dateAt(year: year, month: 5, day: 20),
            location: "上海 · 武康路",
            mood: MemoryAlbumMood.nostalgic.rawValue,
            coverHex: "#9B72CF",
            entries: [
                MemoryAlbumEntry(text: "梧桐树影落在老洋房上，像旧电影的截图。", isPhotoDescription: false),
                MemoryAlbumEntry(text: "照片：街角的咖啡馆，玻璃窗里映着行人的影子。", isPhotoDescription: true)
            ],
            isFavorite: false
        )

        let home = MemoryAlbum(
            title: "家里的温暖周末",
            date: dateAt(year: year - 2, month: 12, day: 24),
            location: "家",
            mood: MemoryAlbumMood.grateful.rawValue,
            coverHex: "#E8708B",
            entries: [
                MemoryAlbumEntry(text: "一家人围在一起吃饭，窗外下着小雨。")
            ],
            isFavorite: true
        )

        albums = [city, mountain, seaside, home]
        save()
    }
}
