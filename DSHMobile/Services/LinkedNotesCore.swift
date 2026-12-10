import Foundation
import Combine

// MARK: - 笔记模型

struct LinkedNote: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var body: String
    var tags: [String]
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(),
         title: String = "",
         body: String = "",
         tags: [String] = [],
         createdAt: Date = Date(),
         updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.body = body
        self.tags = tags
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - 核心存储与双链解析

final class LinkedNotesCore: ObservableObject {
    @Published private(set) var notes: [LinkedNote] = []

    private let defaults: UserDefaults
    private let storageKey = "DSHMobile.LinkedNotes.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    // MARK: 持久化

    private func load() {
        guard let data = defaults.data(forKey: storageKey) else {
            notes = Self.sampleNotes()
            persist()
            return
        }
        do {
            let decoded = try JSONDecoder().decode([LinkedNote].self, from: data)
            notes = decoded
        } catch {
            notes = Self.sampleNotes()
            persist()
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(notes) else { return }
        defaults.set(data, forKey: storageKey)
    }

    // MARK: 增删改查

    func note(titled title: String) -> LinkedNote? {
        notes.first { $0.title == title }
    }

    func note(id: UUID) -> LinkedNote? {
        notes.first { $0.id == id }
    }

    @discardableResult
    func create(title: String = "", body: String = "", tags: [String] = []) -> LinkedNote {
        let note = LinkedNote(title: title, body: body, tags: tags)
        upsert(note)
        return note
    }

    func upsert(_ note: LinkedNote) {
        var copy = note
        copy.title = copy.title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.tags = copy.tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let index = notes.firstIndex(where: { $0.id == copy.id }) {
            // 标题变化时同步修正其他笔记中的 [[旧标题]]，保持双链不断开
            let oldTitle = notes[index].title
            if !oldTitle.isEmpty && oldTitle != copy.title {
                let oldToken = "[[" + oldTitle + "]]"
                let newToken = "[[" + copy.title + "]]"
                for i in notes.indices where notes[i].id != copy.id {
                    notes[i].body = notes[i].body.replacingOccurrences(of: oldToken, with: newToken)
                }
            }
            notes[index] = copy
        } else {
            notes.append(copy)
        }
        persist()
    }

    func delete(id: UUID) {
        notes.removeAll { $0.id == id }
        persist()
    }

    // MARK: 双链解析

    /// 提取正文中所有 [[标题]] 引用，按出现顺序返回，自动去重由调用方决定。
    static func extractLinks(from text: String) -> [String] {
        var result: [String] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            if i + 1 < chars.count && chars[i] == "[" && chars[i + 1] == "[" {
                var j = i + 2
                var matched = false
                while j + 1 < chars.count {
                    if chars[j] == "]" && chars[j + 1] == "]" {
                        let title = String(chars[i + 2 ..< j])
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !title.isEmpty { result.append(title) }
                        i = j + 2
                        matched = true
                        break
                    }
                    j += 1
                }
                if matched { continue }
            }
            i += 1
        }
        return result
    }

    func outgoingLinks(for note: LinkedNote) -> [String] {
        Self.extractLinks(from: note.body)
    }

    /// 反向链接：正文中引用了当前笔记标题的其他笔记。
    func backlinks(for note: LinkedNote) -> [LinkedNote] {
        guard !note.title.isEmpty else { return [] }
        return notes.filter { other in
            other.id != note.id && Self.extractLinks(from: other.body).contains(note.title)
        }
    }

    func isIsolated(_ note: LinkedNote) -> Bool {
        backlinks(for: note).isEmpty && Self.extractLinks(from: note.body).isEmpty
    }

    func isolatedNotes() -> [LinkedNote] {
        notes.filter { isIsolated($0) }
    }

    var totalLinkCount: Int {
        notes.reduce(0) { sum, note in sum + Self.extractLinks(from: note.body).count }
    }

    var allTags: [String] {
        var set = Set<String>()
        for note in notes {
            for tag in note.tags {
                let clean = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { set.insert(clean) }
            }
        }
        return set.sorted()
    }

    // MARK: 检索与排序

    func search(query: String, tag: String?) -> [LinkedNote] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return notes.filter { note in
            if let tag = tag, !tag.isEmpty, !note.tags.contains(tag) { return false }
            guard !q.isEmpty else { return true }
            return note.title.lowercased().contains(q)
                || note.body.lowercased().contains(q)
                || note.tags.joined(separator: " ").lowercased().contains(q)
        }
        .sorted { $0.updatedAt > $1.updatedAt }
    }

    // MARK: 导出

    func exportMarkdown() -> String {
        var lines: [String] = ["# 双链笔记导出", ""]
        let ordered = notes.sorted { $0.updatedAt > $1.updatedAt }
        for note in ordered {
            let title = note.title.isEmpty ? "未命名笔记" : note.title
            lines.append("## \(title)")
            lines.append("")
            if !note.tags.isEmpty {
                lines.append("标签：" + note.tags.map { "#" + $0 }.joined(separator: " "))
                lines.append("")
            }
            lines.append(note.body)
            lines.append("")
            lines.append("---")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: 首次启动示例

    private static func sampleNotes() -> [LinkedNote] {
        let now = Date()
        let guide = LinkedNote(
            title: "双链笔记入门",
            body: "# 双链笔记入门\n\n在正文里写下 [[Markdown 语法]]，就会生成一条内部链接。\n\n- 点击链接跳转到对应笔记\n- 自动统计反向链接\n- 无入链无出链的笔记会归为孤立笔记",
            tags: ["指南", "Markdown"],
            createdAt: now.addingTimeInterval(-7200),
            updatedAt: now.addingTimeInterval(-3600)
        )
        let syntax = LinkedNote(
            title: "Markdown 语法",
            body: "## 常用语法\n\n**加粗文字**、# 标题、- 列表项、```代码块```。\n\n双链写法见 [[双链笔记入门]]，整理思路见 [[知识管理小结]]。",
            tags: ["Markdown"],
            createdAt: now.addingTimeInterval(-7000),
            updatedAt: now.addingTimeInterval(-1800)
        )
        let idea = LinkedNote(
            title: "知识管理小结",
            body: "把碎片想法写成一篇篇笔记，再用 [[双链笔记入门]] 的方法串联起来，慢慢形成自己的知识网络。",
            tags: ["思考"],
            createdAt: now.addingTimeInterval(-5000),
            updatedAt: now.addingTimeInterval(-600)
        )
        return [guide, syntax, idea]
    }
}
