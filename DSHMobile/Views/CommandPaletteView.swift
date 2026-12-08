import Foundation
import SwiftUI

// MARK: - 全局命令面板（Command Palette）
// 独立模块：仅依赖 SwiftUI / Foundation，不引用工程内任何业务类型。
// 呈现：.sheet(isPresented: $showPalette) { CommandPaletteView(sessions: ...) { cmd in ... } }
// 辅助类型统一 CmdPalette 前缀，避免与主工程已有类型冲突。

/// 命令分组。
enum PaletteGroup: String, CaseIterable, Identifiable, Hashable {
    case feature = "功能入口"
    case session = "会话快速跳转"
    case action = "快捷操作"
    case shortcut = "键盘快捷键"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .feature: return "square.grid.2x2"
        case .session: return "bubble.left.and.bubble.right"
        case .action: return "bolt"
        case .shortcut: return "keyboard"
        }
    }

    var tint: Color {
        switch self {
        case .feature: return .blue
        case .session: return .purple
        case .action: return .orange
        case .shortcut: return .teal
        }
    }
}

/// 前端传入的会话摘要；面板不直接读取业务 Store，保持解耦。
struct CmdPaletteSession: Identifiable, Hashable {
    let id: String
    let title: String
    let updatedAt: String

    init(id: String, title: String, updatedAt: String = "") {
        self.id = id
        self.title = title
        self.updatedAt = updatedAt
    }
}

/// 一条命令。id 是主代理接线的唯一键，常量见 CmdPaletteID。
struct PaletteCommand: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let group: PaletteGroup
    let keywords: [String]
    let shortcut: String

    init(id: String,
         title: String,
         subtitle: String = "",
         symbol: String,
         group: PaletteGroup,
         keywords: [String] = [],
         shortcut: String = "") {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.group = group
        self.keywords = keywords
        self.shortcut = shortcut
    }
}

/// ForEach 需要 Identifiable；元组无法用 KeyPath 取 id，故用显式结构体。
struct CmdPaletteSection: Identifiable {
    let group: PaletteGroup
    let items: [PaletteCommand]
    var id: String { group.id }
}

struct CommandPaletteView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    let sessions: [CmdPaletteSession]
    let onCommand: (PaletteCommand) -> Void

    init(sessions: [CmdPaletteSession] = [],
         onCommand: @escaping (PaletteCommand) -> Void) {
        self.sessions = sessions
        self.onCommand = onCommand
    }

    private var allCommands: [PaletteCommand] {
        CmdPaletteCatalog.commands + sessions.map { CmdPaletteCatalog.sessionCommand($0) }
    }

    private var sections: [CmdPaletteSection] {
        let ranked = CmdPaletteMatcher.rank(allCommands, query: query)
        return PaletteGroup.allCases.compactMap { group in
            let items = ranked.filter { $0.group == group }
            guard !items.isEmpty else { return nil }
            return CmdPaletteSection(group: group, items: items)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if sections.isEmpty {
                    ContentUnavailableView(
                        "没有匹配的命令",
                        systemImage: "magnifyingglass",
                        description: Text("试试功能名、拼音首字母，或输入“会话”“无痕”“清空”等关键词。")
                    )
                }
                ForEach(sections) { section in
                    Section {
                        ForEach(section.items) { command in
                            Button {
                                onCommand(command)
                                dismiss()
                            } label: {
                                commandRow(command)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Image(systemName: section.group.symbol)
                            Text(section.group.rawValue)
                            Spacer()
                            Text("\(section.items.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .foregroundStyle(section.group.tint)
                    }
                }
                Section {
                    hintRow("⌘K", "打开命令面板")
                    hintRow("↑ / ↓", "在结果间移动")
                    hintRow("Return", "执行选中命令")
                    hintRow("Esc", "关闭面板")
                } header: {
                    Text("快捷键")
                }
            }
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "搜索功能、会话或操作…")
            .navigationTitle("命令面板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func hintRow(_ key: String, _ title: String) -> some View {
        HStack {
            Text(key)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func commandRow(_ command: PaletteCommand) -> some View {
        HStack(spacing: 12) {
            Image(systemName: command.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(command.group.tint)
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 3) {
                highlighted(command.title, query: query)
                    .font(.body.weight(.medium))
                if !command.subtitle.isEmpty {
                    highlighted(command.subtitle, query: query)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !command.shortcut.isEmpty {
                Text(command.shortcut)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    /// 命中片段高亮：分段拼接 Text，避免 AttributedString 的可用性风险。
    private func highlighted(_ text: String, query: String) -> Text {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let range = CmdPaletteMatcher.highlightRange(in: text, query: q) else {
            return Text(text)
        }
        let before = String(text[text.startIndex..<range.lowerBound])
        let hit = String(text[range])
        let after = String(text[range.upperBound...])
        var result = Text("")
        if !before.isEmpty { result = result + Text(before) }
        result = result + Text(hit).foregroundColor(.accentColor).bold()
        if !after.isEmpty { result = result + Text(after) }
        return result
    }
}

#if DEBUG
struct CommandPaletteView_Previews: PreviewProvider {
    static var previews: some View {
        CommandPaletteView(
            sessions: [
                CmdPaletteSession(id: "s1", title: "Swift 并发问题排查", updatedAt: "今天 10:24"),
                CmdPaletteSession(id: "s2", title: "MCP 配置整理", updatedAt: "昨天")
            ]
        ) { _ in }
    }
}
#endif
