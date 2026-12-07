import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 主题调色板（纯数据，Codable，可存 JSON / UserDefaults）
// 用 hex 字符串存颜色：Color / UIColor 都不 Codable，字符串最稳。
struct ThemePalette: Codable, Hashable {
    var background: [String]   // 背景渐变三色，始终补足为 3 个
    var glowA: String          // 光晕 A
    var glowB: String          // 光晕 B
    var accent: String         // 强调色（按钮 / chip 选中态）

    private static let fallbackBackground = ["0b1020", "141a35", "0b1020"]

    static let `default` = ThemePalette(
        background: ["0b1020", "141a35", "0b1020"],
        glowA: "007AFF", glowB: "AF52DE", accent: "007AFF"
    )

    init(background: [String], glowA: String, glowB: String, accent: String) {
        var b = background
        if b.isEmpty { b = Self.fallbackBackground }
        while b.count < 3 { b.append(b.last ?? "0b1020") }
        self.background = Array(b.prefix(3))
        self.glowA = glowA.isEmpty ? "007AFF" : glowA
        self.glowB = glowB.isEmpty ? "AF52DE" : glowB
        self.accent = accent.isEmpty ? "007AFF" : accent
    }

    enum CodingKeys: String, CodingKey { case background, glowA, glowB, accent }

    // 老数据升级 / 外部坏 JSON：缺字段、类型不对都给默认值，不崩、不丢
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let b = (try? c.decode([String].self, forKey: .background)) ?? Self.fallbackBackground
        let a = (try? c.decode(String.self, forKey: .glowA)) ?? "007AFF"
        let b2 = (try? c.decode(String.self, forKey: .glowB)) ?? "AF52DE"
        let ac = (try? c.decode(String.self, forKey: .accent)) ?? "007AFF"
        self.init(background: b, glowA: a, glowB: b2, accent: ac)
    }

    // MARK: 取色（自带实现，不依赖 ContentView 里的 Color(hex:)）
    var backgroundColors: [Color] { background.map { Self.color(hex: $0) } }
    var glowAColor: Color { Self.color(hex: glowA) }
    var glowBColor: Color { Self.color(hex: glowB) }
    var accentColor: Color { Self.color(hex: accent) }

    func color(at index: Int) -> Color {
        guard background.indices.contains(index) else { return .black }
        return Self.color(hex: background[index])
    }

    /// 支持 3 / 6 / 8 位 hex，带不带 # 都行
    static func color(hex: String) -> Color {
        let raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var v: UInt64 = 0
        Scanner(string: raw).scanHexInt64(&v)
        let r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat
        switch raw.count {
        case 3:
            r = CGFloat((v >> 8) & 0xF) / 15
            g = CGFloat((v >> 4) & 0xF) / 15
            b = CGFloat(v & 0xF) / 15
            a = 1
        case 6:
            r = CGFloat((v >> 16) & 0xFF) / 255
            g = CGFloat((v >> 8) & 0xFF) / 255
            b = CGFloat(v & 0xFF) / 255
            a = 1
        case 8:
            r = CGFloat((v >> 24) & 0xFF) / 255
            g = CGFloat((v >> 16) & 0xFF) / 255
            b = CGFloat((v >> 8) & 0xFF) / 255
            a = CGFloat(v & 0xFF) / 255
        default:
            r = 0; g = 0; b = 0; a = 1
        }
        return Color(uiColor: UIColor(red: r, green: g, blue: b, alpha: a))
    }

    /// ColorPicker 选出的颜色转回 hex（忽略 alpha，渐变用不透明色）
    static func hexString(of color: Color) -> String {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "FFFFFF" }
        return String(format: "%02x%02x%02x", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

// MARK: - 把内置 AppTheme 转成同一套调色板（供无缝接入）
extension AppTheme {
    var palette: ThemePalette {
        switch self {
        case .midnight:
            return ThemePalette(background: ["0b1020", "141a35", "0b1020"], glowA: "007AFF", glowB: "AF52DE", accent: "007AFF")
        case .aurora:
            return ThemePalette(background: ["1a0b2e", "2d1b4e", "1a0b2e"], glowA: "AF52DE", glowB: "FF2D55", accent: "AF52DE")
        case .forest:
            return ThemePalette(background: ["0a1a12", "123024", "0a1a12"], glowA: "34C759", glowB: "30B0C7", accent: "34C759")
        case .sunset:
            return ThemePalette(background: ["2a1206", "4a2410", "2a1206"], glowA: "FF9500", glowB: "FF3B30", accent: "FF9500")
        case .mono:
            return ThemePalette(background: ["0a0a0a", "1a1a1a", "0a0a0a"], glowA: "8E8E93", glowB: "636366", accent: "FFFFFF")
        }
    }
}

// MARK: - 自定义主题模型
struct CustomTheme: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var palette: ThemePalette
    var createdAt: Date

    init(id: UUID = UUID(), name: String = "我的主题", palette: ThemePalette = .default, createdAt: Date = Date()) {
        self.id = id; self.name = name; self.palette = palette; self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey { case id, name, palette, createdAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "我的主题"
        palette = (try? c.decode(ThemePalette.self, forKey: .palette)) ?? .default
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }
}

// MARK: - 存储层：完全独立，不碰 AppSettings，不动原工程文件
@MainActor
final class CustomThemeStore: ObservableObject {
    static let shared = CustomThemeStore()

    @Published var themes: [CustomTheme] = []
    @Published var activeID: UUID? = nil              // nil = 继续用设置里选的内置 AppTheme
    @Published var chatBackgroundImageData: Data? = nil // 可选：聊天背景图（压缩后 jpeg）

    private let themesKey = "dsh_custom_themes"
    private let activeKey = "dsh_custom_theme_active"
    private let backgroundKey = "dsh_chat_background"

    private init() {
        let ud = UserDefaults.standard
        if let data = ud.data(forKey: themesKey),
           let arr = try? JSONDecoder().decode([CustomTheme].self, from: data) {
            themes = arr
        }
        if let s = ud.string(forKey: activeKey) { activeID = UUID(uuidString: s) }
        chatBackgroundImageData = ud.data(forKey: backgroundKey)
    }

    private func save() {
        let ud = UserDefaults.standard
        ud.set(try? JSONEncoder().encode(themes), forKey: themesKey)
        ud.set(activeID?.uuidString, forKey: activeKey)
    }

    var activeTheme: CustomTheme? { themes.first { $0.id == activeID } }

    /// 主接入点：有启用自定义主题就用它，否则回落到内置主题
    func resolvedPalette(fallback: AppTheme) -> ThemePalette {
        activeTheme?.palette ?? fallback.palette
    }

    func upsert(_ theme: CustomTheme) {
        if let i = themes.firstIndex(where: { $0.id == theme.id }) { themes[i] = theme }
        else { themes.append(theme) }
        save()
    }

    func delete(_ id: UUID) {
        themes.removeAll { $0.id == id }
        if activeID == id { activeID = nil }
        save()
    }

    func setActive(_ id: UUID?) { activeID = id; save() }

    func resetAll() {
        themes = []; activeID = nil; chatBackgroundImageData = nil
        let ud = UserDefaults.standard
        ud.removeObject(forKey: themesKey); ud.removeObject(forKey: activeKey)
        ud.removeObject(forKey: backgroundKey)
    }

    // MARK: 聊天背景图（可选增强）
    func setChatBackground(_ data: Data?) {
        chatBackgroundImageData = data
        UserDefaults.standard.set(data, forKey: backgroundKey)
    }

    /// 读文件并压缩到 maxKB 以内，避免大图塞爆 UserDefaults
    static func compressedBackground(from url: URL, maxKB: Int = 500) -> Data? {
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        var quality: CGFloat = 0.8
        var data = image.jpegData(compressionQuality: quality) ?? Data()
        while data.count > maxKB * 1024 && quality > 0.1 {
            quality -= 0.1
            data = image.jpegData(compressionQuality: quality) ?? Data()
        }
        return data.count <= maxKB * 1024 ? data : nil
    }

    // MARK: 主题 JSON 导入 / 导出
    func exportJSON() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(themes)
    }

    @discardableResult
    func importJSON(_ data: Data) throws -> Int {
        let incoming = try JSONDecoder().decode([CustomTheme].self, from: data)
        guard !incoming.isEmpty else { throw ThemeImportError.empty }
        var merged: [UUID: CustomTheme] = [:]
        for t in themes { merged[t.id] = t }
        for t in incoming { merged[t.id] = t }   // 同 id 覆盖，实现"更新"
        themes = merged.values.sorted { $0.createdAt < $1.createdAt }
        save()
        return incoming.count
    }

    enum ThemeImportError: LocalizedError {
        case empty
        var errorDescription: String? {
            switch self { case .empty: return "主题文件里没有可导入的主题" }
        }
    }
}

// MARK: - 导出用的文件封装
struct ThemeExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data = Data()) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - 主题编辑器 View
@MainActor
struct CustomThemeEditorView: View {
    @ObservedObject private var store = CustomThemeStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CustomTheme?
    @State private var showImporter = false
    @State private var showExporter = false
    @State private var exportData = Data()
    @State private var showBackgroundImporter = false
    @State private var message = ""

    var body: some View {
        NavigationStack {
            List {
                Section("当前使用") {
                    if let active = store.activeTheme {
                        HStack {
                            ThemeSwatch(theme: active)
                            VStack(alignment: .leading) {
                                Text(active.name)
                                Text("自定义主题已生效").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    } else {
                        Text("当前使用「设置 → 主题」里选的内置主题").font(.caption).foregroundStyle(.secondary)
                    }
                    if store.activeID != nil {
                        Button("恢复使用内置主题") { store.setActive(nil) }
                    }
                }

                Section("我的主题") {
                    if store.themes.isEmpty {
                        Text("还没有自定义主题，点右上角 + 新建。").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(store.themes) { theme in
                        HStack(spacing: 10) {
                            ThemeSwatch(theme: theme)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(theme.name)
                                Text(theme.palette.background.joined(separator: " · "))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.activeID == theme.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { store.setActive(theme.id) }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { store.delete(theme.id) } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }

                Section("导入 / 导出（JSON）") {
                    Button("导出全部主题") {
                        do { exportData = try store.exportJSON(); showExporter = true }
                        catch { message = "导出失败：\(error.localizedDescription)" }
                    }
                    Button("从 JSON 文件导入") { showImporter = true }
                    Text("同 ID 的主题会被更新，其余追加；旧版本缺失字段自动补默认值。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Section("聊天背景图（可选）") {
                    if store.chatBackgroundImageData != nil {
                        Button("移除背景图", role: .destructive) { store.setChatBackground(nil) }
                    } else {
                        Button("从文件选择图片") { showBackgroundImporter = true }
                    }
                    Text("自动压缩到 500KB 以内。需在 ContentView 背景层接入一次（见同名 .md）。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Section {
                    Button("清空全部自定义主题", role: .destructive) { store.resetAll() }
                }
                if !message.isEmpty {
                    Section { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("自定义主题")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { draft = CustomTheme() } label: { Image(systemName: "plus") }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $draft) { theme in
                ThemeEditSheet(theme: theme) { saved in
                    store.upsert(saved)
                    store.setActive(saved.id)
                    message = "已保存并启用「\(saved.name)」"
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        let n = try store.importJSON(data)
                        message = "已导入 \(n) 个主题"
                    } catch { message = "导入失败：\(error.localizedDescription)" }
                case .failure(let err):
                    message = "导入失败：\(err.localizedDescription)"
                }
            }
            .fileExporter(isPresented: $showExporter, document: ThemeExportDocument(data: exportData),
                          contentType: .json, defaultFilename: "DSH主题") { result in
                if case .failure(let err) = result { message = "导出失败：\(err.localizedDescription)" }
            }
            .fileImporter(isPresented: $showBackgroundImporter, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = CustomThemeStore.compressedBackground(from: url) {
                        store.setChatBackground(data); message = "背景图已设置"
                    } else { message = "图片读取或压缩失败" }
                case .failure(let err):
                    message = "选择失败：\(err.localizedDescription)"
                }
            }
        }
    }
}

// MARK: - 单个主题编辑 Sheet
@MainActor
struct ThemeEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var theme: CustomTheme
    let onSave: (CustomTheme) -> Void

    init(theme: CustomTheme, onSave: @escaping (CustomTheme) -> Void) {
        _theme = State(initialValue: theme)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("主题名称") {
                    TextField("例：深海霓虹", text: $theme.name)
                }
                Section("背景渐变（三色）") {
                    ForEach(0..<3, id: \.self) { i in
                        ColorPicker("第 \(i + 1) 色", selection: backgroundBinding(at: i))
                    }
                }
                Section("光晕与强调色") {
                    ColorPicker("光晕 A（左上）", selection: Binding(
                        get: { theme.palette.glowAColor },
                        set: { theme.palette.glowA = ThemePalette.hexString(of: $0) }))
                    ColorPicker("光晕 B（右下）", selection: Binding(
                        get: { theme.palette.glowBColor },
                        set: { theme.palette.glowB = ThemePalette.hexString(of: $0) }))
                    ColorPicker("强调色", selection: Binding(
                        get: { theme.palette.accentColor },
                        set: { theme.palette.accent = ThemePalette.hexString(of: $0) }))
                }
                Section("预览") { preview }
                Section {
                    Button("保存并启用") {
                        let t = theme
                        onSave(t)
                        dismiss()
                    }
                }
            }
            .navigationTitle("编辑主题")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
            }
        }
    }

    private func backgroundBinding(at index: Int) -> Binding<Color> {
        Binding(
            get: { theme.palette.color(at: index) },
            set: { color in
                let hex = ThemePalette.hexString(of: color)
                if index < theme.palette.background.count { theme.palette.background[index] = hex }
                else { theme.palette.background.append(hex) }
            }
        )
    }

    private var preview: some View {
        ZStack {
            LinearGradient(colors: theme.palette.backgroundColors,
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(theme.palette.glowAColor.opacity(0.25)).blur(radius: 40)
                .frame(width: 170, height: 170).offset(x: -70, y: -50)
            Circle().fill(theme.palette.glowBColor.opacity(0.22)).blur(radius: 40)
                .frame(width: 190, height: 190).offset(x: 80, y: 70)
            VStack(spacing: 8) {
                Image(systemName: "sparkles").font(.title).foregroundStyle(theme.palette.accentColor)
                Text("预览效果").foregroundStyle(.white)
                Button("强调色按钮") {}.buttonStyle(.borderedProminent).tint(theme.palette.accentColor)
            }
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 小色块
@MainActor
struct ThemeSwatch: View {
    let theme: CustomTheme
    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(LinearGradient(colors: theme.palette.backgroundColors,
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 34, height: 34)
            .overlay(Circle().fill(theme.palette.accentColor).frame(width: 8, height: 8))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.2)))
    }
}
