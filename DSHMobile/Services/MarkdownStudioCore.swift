import Foundation

// MARK: - Markdown 写作台核心
//
// 模块前缀统一为 MarkdownStudio，避免与工程内已有的「文本批注工作台 / 双链笔记 /
// 代码高亮 / 文档摘要工作台」等能力重名。本模块定位是「本地 Markdown 编辑 +
// 实时预览 + 文档大纲跳转」：纯 Foundation 解析 Markdown 为轻量结构化块，
// 预览层用分段 Text 逐块渲染，不使用 AttributedString，规避 SDK 能力缺失。
//
// 类不标 @MainActor，便于视图以 @StateObject ... = MarkdownStudioCore.shared 引用。
// 自动保存用 DispatchQueue.main.asyncAfter + 代次令牌实现防抖，不依赖 Timer RunLoop 配置。

// MARK: - 排序方式

enum MarkdownStudioSortMode: String, Codable, CaseIterable, Identifiable, Hashable {
    case updated
    case created
    case title
    case favorite
    case words

    var id: String { return rawValue }

    /// 中文展示名。
    var label: String {
        switch self {
        case .updated: return "最近编辑"
        case .created: return "创建时间"
        case .title: return "标题"
        case .favorite: return "收藏优先"
        case .words: return "字数"
        }
    }

    /// 系统图标名。
    var symbol: String {
        switch self {
        case .updated: return "clock"
        case .created: return "calendar"
        case .title: return "textformat"
        case .favorite: return "star"
        case .words: return "number"
        }
    }
}

// MARK: - 新建模板

enum MarkdownStudioTemplate: String, CaseIterable, Identifiable, Hashable {
    case blank
    case article
    case meeting
    case checklist
    case welcome

    var id: String { return rawValue }

    /// 中文展示名。
    var label: String {
        switch self {
        case .blank: return "空白文档"
        case .article: return "文章骨架"
        case .meeting: return "会议记录"
        case .checklist: return "待办清单"
        case .welcome: return "示例文档"
        }
    }

    /// 模板说明。
    var detail: String {
        switch self {
        case .blank: return "从零开始自由书写"
        case .article: return "标题 + 章节 + 引用"
        case .meeting: return "时间 / 参会人 / 议题"
        case .checklist: return "可直接勾选的任务列表"
        case .welcome: return "展示全部受支持的语法"
        }
    }

    /// 模板正文。
    var sampleContent: String {
        switch self {
        case .blank:
            return ""
        case .article:
            return "# 在这里写标题\n\n## 摘要\n\n用一两句话说清楚这篇文章要讲什么。\n\n## 正文\n\n开始写作吧，支持 **粗体**、*斜体* 与 `行内代码`。\n\n> 引用一段值得强调的话。\n"
        case .meeting:
            return "# 会议记录\n\n**时间**：\n**参会人**：\n\n## 议题一\n\n- 要点 A\n- 要点 B\n\n## 待跟进\n\n1. 负责人\n2. 截止时间\n"
        case .checklist:
            return "# 待办清单\n\n- [ ] 第一件事\n- [ ] 第二件事\n- [x] 已完成的事\n"
        case .welcome:
            return "# Markdown 写作台\n\n这是一个本地 Markdown 编辑器，输入即实时预览。\n\n## 支持的语法\n\n**粗体**、*斜体*、~~删除线~~、`行内代码`、[链接](https://example.com)。\n\n> 引用块用大于号开头。\n\n- 无序列表项一\n- 无序列表项二\n  - 子项\n\n1. 有序列表一\n2. 有序列表二\n\n```swift\nlet greeting = \"Hello, Markdown\"\nprint(greeting)\n```\n\n| 列一 | 列二 |\n| --- | --- |\n| 内容 A | 内容 B |\n\n---\n\n试试右上角的「大纲」按钮，点击标题即可跳转。\n"
        }
    }
}

// MARK: - 文档模型

/// 一篇 Markdown 文档。id 用 var，便于复制后赋新 id。
struct MarkdownStudioDocument: Codable, Identifiable, Hashable {
    var id: UUID
    var title: String
    var content: String
    var isFavorite: Bool
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(),
         title: String = "未命名文档",
         content: String = "",
         isFavorite: Bool = false,
         createdAt: Date = Date(),
         updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.content = content
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

// MARK: - 行内标记

/// 一个行内片段，预览时用分段 Text 渲染，不拼装 AttributedString。
struct MarkdownStudioInlineToken: Identifiable, Hashable {
    var id: Int
    var type: MarkdownStudioInlineType
}

enum MarkdownStudioInlineType: Hashable {
    case plain(String)
    case bold(String)
    case italic(String)
    case inlineCode(String)
    case link(title: String, url: String)
    case image(alt: String, url: String)
}

// MARK: - 块模型

struct MarkdownStudioListItem: Identifiable, Hashable {
    var id: Int
    var ordered: Bool
    var number: Int
    var depth: Int
    var tokens: [MarkdownStudioInlineToken]
}

enum MarkdownStudioBlockKind: Hashable {
    case heading(level: Int, tokens: [MarkdownStudioInlineToken])
    case paragraph(tokens: [MarkdownStudioInlineToken])
    case quote(tokens: [MarkdownStudioInlineToken])
    case list(items: [MarkdownStudioListItem])
    case code(language: String, code: String)
    case table(headers: [String], rows: [[String]])
    case divider
}

struct MarkdownStudioBlock: Identifiable, Hashable {
    var id: Int
    /// 标题块携带锚点，供大纲跳转与 ScrollViewReader 定位。
    var anchor: String?
    var kind: MarkdownStudioBlockKind
}

// MARK: - 大纲项

struct MarkdownStudioOutlineItem: Identifiable, Hashable {
    var id: String { return anchor }
    var anchor: String
    var title: String
    var level: Int
    var lineNumber: Int
}

// MARK: - 跳转请求

/// 带序列号，保证反复点击同一标题也能触发 onChange。
struct MarkdownStudioJumpRequest: Equatable {
    var anchor: String
    var serial: Int
}

// MARK: - 核心类

final class MarkdownStudioCore: ObservableObject {

    // MARK: 持久化键

    private static let documentsKey = "MDStudio_documents_v1"
    private static let activeIDKey = "MDStudio_activeID_v1"
    private static let sortKey = "MDStudio_sortMode_v1"
    private static let favoritesKey = "MDStudio_favoritesOnly_v1"
    private static let previewKey = "MDStudio_showOutline_v1"

    // MARK: @Published 状态

    @Published private(set) var documents: [MarkdownStudioDocument] = []
    @Published private(set) var activeDocumentID: UUID?

    @Published private(set) var previewBlocks: [MarkdownStudioBlock] = []
    @Published private(set) var outline: [MarkdownStudioOutlineItem] = []
    @Published private(set) var wordCount: Int = 0
    @Published private(set) var characterCount: Int = 0
    @Published private(set) var lineCount: Int = 0
    @Published private(set) var isDirty: Bool = false
    @Published private(set) var lastSavedAt: Date?

    @Published var searchText: String = ""
    @Published var sortMode: MarkdownStudioSortMode = .updated
    @Published var favoritesOnly: Bool = false
    @Published var showOutline: Bool = true
    @Published var jumpRequest: MarkdownStudioJumpRequest?

    // MARK: 单例

    static let shared = MarkdownStudioCore()

    private var autosaveToken: Int = 0
    private var jumpSerial: Int = 0

    private init() {
        let defaults = UserDefaults.standard

        if let data = defaults.data(forKey: Self.documentsKey),
           let decoded = try? JSONDecoder().decode([MarkdownStudioDocument].self, from: data) {
            documents = decoded
        }

        let savedID = defaults.string(forKey: Self.activeIDKey).flatMap { UUID(uuidString: $0) }
        if let savedID, documents.contains(where: { $0.id == savedID }) {
            activeDocumentID = savedID
        } else {
            activeDocumentID = documents.first?.id
        }

        if let raw = defaults.string(forKey: Self.sortKey),
           let mode = MarkdownStudioSortMode(rawValue: raw) {
            sortMode = mode
        }
        favoritesOnly = defaults.bool(forKey: Self.favoritesKey)
        showOutline = defaults.object(forKey: Self.previewKey) as? Bool ?? true

        if documents.isEmpty {
            createDocument(title: "欢迎使用 Markdown 写作台",
                           content: MarkdownStudioTemplate.welcome.sampleContent)
        } else {
            recomputeDerived()
        }
    }

    // MARK: - 文档访问

    /// 当前文档（可选）。
    var activeDocument: MarkdownStudioDocument? {
        guard let id = activeDocumentID else { return nil }
        return documents.first { $0.id == id }
    }

    /// 当前文档标题。
    var activeTitle: String {
        return activeDocument?.title ?? "未选择文档"
    }

    /// 按搜索 / 收藏 / 排序筛选后的文档列表。
    var sortedDocuments: [MarkdownStudioDocument] {
        var result = favoritesOnly ? documents.filter { $0.isFavorite } : documents
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)

        if !query.isEmpty {
            result = result.filter { doc in
                doc.title.localizedCaseInsensitiveContains(query)
                    || doc.content.localizedCaseInsensitiveContains(query)
            }
        }

        switch sortMode {
        case .updated:
            return result.sorted { $0.updatedAt > $1.updatedAt }
        case .created:
            return result.sorted { $0.createdAt > $1.createdAt }
        case .title:
            return result.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .favorite:
            return result.sorted { a, b in
                if a.isFavorite != b.isFavorite { return a.isFavorite }
                return a.updatedAt > b.updatedAt
            }
        case .words:
            return result.sorted { Self.countWords($0.content) > Self.countWords($1.content) }
        }
    }

    /// 预计阅读分钟数。
    var readingMinutes: Int {
        return max(1, Int(ceil(Double(wordCount) / 300.0)))
    }

    // MARK: - 文档增删改

    /// 新建文档并立即设为当前文档。
    func createDocument(title: String, content: String) {
        let now = Date()
        let doc = MarkdownStudioDocument(title: title.isEmpty ? "未命名文档" : title,
                                         content: content,
                                         createdAt: now,
                                         updatedAt: now)
        documents.insert(doc, at: 0)
        activeDocumentID = doc.id
        recomputeDerived()
        persistAll()
        isDirty = false
    }

    /// 切换到指定文档。
    func setActive(id: UUID) {
        guard documents.contains(where: { $0.id == id }) else { return }
        saveNow()
        activeDocumentID = id
        recomputeDerived()
        persistAll()
    }

    /// 复制当前文档（新 id），标题加「副本」。
    func duplicateActiveDocument() {
        guard var source = activeDocument else { return }
        source.id = UUID()
        source.title = source.title + " 副本"
        source.createdAt = Date()
        source.updatedAt = Date()
        source.isFavorite = false
        documents.insert(source, at: 0)
        activeDocumentID = source.id
        recomputeDerived()
        persistAll()
        isDirty = false
    }

    /// 删除指定文档；若删除的是当前文档则自动切换到第一篇。
    func deleteDocument(id: UUID) {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return }
        documents.remove(at: index)
        if activeDocumentID == id {
            activeDocumentID = documents.first?.id
        }
        recomputeDerived()
        persistAll()
        isDirty = false
    }

    /// 删除当前文档。
    func deleteActiveDocument() {
        guard let id = activeDocumentID else { return }
        deleteDocument(id: id)
    }

    /// 重命名当前文档。
    func renameActiveDocument(to title: String) {
        guard let id = activeDocumentID,
              let index = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[index].title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "未命名文档"
            : title
        documents[index].updatedAt = Date()
        persistAll()
    }

    /// 切换收藏状态。
    func toggleFavorite(id: UUID) {
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[index].isFavorite.toggle()
        persistAll()
    }

    // MARK: - 编辑与自动保存

    /// 更新当前文档正文，实时重算统计与预览，并安排防抖自动保存。
    func updateContent(_ text: String) {
        guard let id = activeDocumentID,
              let index = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[index].content = text
        documents[index].updatedAt = Date()
        recomputeDerived()
        isDirty = true
        scheduleAutosave()
    }

    /// 立即写盘。
    func saveNow() {
        guard isDirty else { return }
        persistAll()
        lastSavedAt = Date()
        isDirty = false
    }

    private func scheduleAutosave() {
        autosaveToken += 1
        let token = autosaveToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.autosaveToken == token else { return }
            self.saveNow()
        }
    }

    private func persistAll() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(documents) {
            defaults.set(data, forKey: Self.documentsKey)
        }
        if let id = activeDocumentID {
            defaults.set(id.uuidString, forKey: Self.activeIDKey)
        } else {
            defaults.removeObject(forKey: Self.activeIDKey)
        }
        defaults.set(sortMode.rawValue, forKey: Self.sortKey)
        defaults.set(favoritesOnly, forKey: Self.favoritesKey)
        defaults.set(showOutline, forKey: Self.previewKey)
    }

    // MARK: - 大纲跳转

    /// 请求跳转到指定大纲锚点。
    func jump(to item: MarkdownStudioOutlineItem) {
        jumpSerial += 1
        jumpRequest = MarkdownStudioJumpRequest(anchor: item.anchor, serial: jumpSerial)
    }

    /// 消费跳转请求。
    func clearJumpRequest() {
        jumpRequest = nil
    }

    // MARK: - 导出

    /// 导出当前文档为 .md 文本（含 YAML 风格标题头）。
    func exportMarkdownText() -> String {
        guard let doc = activeDocument else { return "" }
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"
        let created = dateFormatter.string(from: doc.createdAt)
        let updated = dateFormatter.string(from: doc.updatedAt)
        let header = "---\ntitle: \(doc.title)\ncreated: \(created)\nupdated: \(updated)\nwords: \(wordCount)\n---\n\n"
        return header + doc.content + "\n"
    }

    /// 导出文件名。
    func exportFileName() -> String {
        let base = activeDocument?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let safe = base.isEmpty ? "Untitled" : base
        return safe + ".md"
    }

    // MARK: - 派生数据

    private func recomputeDerived() {
        guard let content = activeDocument?.content else {
            previewBlocks = []
            outline = []
            wordCount = 0
            characterCount = 0
            lineCount = 0
            return
        }

        characterCount = content.count
        lineCount = content.isEmpty ? 0 : content.split(separator: "\n", omittingEmptySubsequences: false).count
        wordCount = Self.countWords(content)

        let parsed = Self.parse(content)
        previewBlocks = parsed.blocks
        outline = parsed.outline
    }

    /// 统计字数：中日韩字符逐字计数，连续字母/数字算一个词，标点不计。
    static func countWords(_ text: String) -> Int {
        var count = 0
        var insideLatin = false

        for scalar in text.unicodeScalars {
            let value = scalar.value
            let isCJK = (0x4E00...0x9FFF).contains(value)
                || (0x3400...0x4DBF).contains(value)
                || (0x3040...0x30FF).contains(value)
                || (0xAC00...0xD7AF).contains(value)

            if isCJK {
                insideLatin = false
                count += 1
            } else if (value >= 48 && value <= 57)
                        || (value >= 65 && value <= 90)
                        || (value >= 97 && value <= 122) {
                if !insideLatin {
                    count += 1
                    insideLatin = true
                }
            } else {
                insideLatin = false
            }
        }
        return count
    }

    // MARK: - Markdown 解析

    /// 把 Markdown 正文解析为块数组与大纲数组。
    static func parse(_ content: String) -> (blocks: [MarkdownStudioBlock], outline: [MarkdownStudioOutlineItem]) {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
        var blocks: [MarkdownStudioBlock] = []
        var outline: [MarkdownStudioOutlineItem] = []
        var blockID = 0
        var lineIndex = 0

        while lineIndex < lines.count {
            let raw = lines[lineIndex]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)

            // 代码块
            if trimmed.hasPrefix("```") {
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                lineIndex += 1
                var codeLines: [String] = []
                while lineIndex < lines.count {
                    let candidate = lines[lineIndex].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix("```") { break }
                    codeLines.append(lines[lineIndex])
                    lineIndex += 1
                }
                if lineIndex < lines.count { lineIndex += 1 }
                blocks.append(MarkdownStudioBlock(
                    id: blockID,
                    kind: .code(language: language, code: codeLines.joined(separator: "\n"))
                ))
                blockID += 1
                continue
            }

            // 空行
            if trimmed.isEmpty {
                lineIndex += 1
                continue
            }

            // 标题
            if let heading = parseHeading(trimmed) {
                let anchor = "mdstudio-h-\(lineIndex)"
                blocks.append(MarkdownStudioBlock(
                    id: blockID,
                    anchor: anchor,
                    kind: .heading(level: heading.level, tokens: parseInline(heading.text))
                ))
                outline.append(MarkdownStudioOutlineItem(
                    anchor: anchor,
                    title: heading.text.isEmpty ? "（无标题）" : heading.text,
                    level: heading.level,
                    lineNumber: lineIndex
                ))
                blockID += 1
                lineIndex += 1
                continue
            }

            // 分割线
            if isDivider(trimmed) {
                blocks.append(MarkdownStudioBlock(id: blockID, kind: .divider))
                blockID += 1
                lineIndex += 1
                continue
            }

            // 引用块
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while lineIndex < lines.count {
                    let candidate = lines[lineIndex].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var body = String(candidate.dropFirst(1))
                    if body.hasPrefix(" ") { body = String(body.dropFirst(1)) }
                    quoteLines.append(body)
                    lineIndex += 1
                }
                let joined = quoteLines.joined(separator: " ")
                blocks.append(MarkdownStudioBlock(
                    id: blockID,
                    kind: .quote(tokens: parseInline(joined))
                ))
                blockID += 1
                continue
            }

            // 列表
            if listInfo(trimmed) != nil {
                var items: [MarkdownStudioListItem] = []
                var itemID = 0
                while lineIndex < lines.count {
                    let candidate = lines[lineIndex]
                    let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
                    guard let info = listInfo(candidateTrimmed) else { break }
                    items.append(MarkdownStudioListItem(
                        id: itemID,
                        ordered: info.ordered,
                        number: info.number,
                        depth: info.depth,
                        tokens: parseInline(info.text)
                    ))
                    itemID += 1
                    lineIndex += 1
                }
                blocks.append(MarkdownStudioBlock(id: blockID, kind: .list(items: items)))
                blockID += 1
                continue
            }

            // 表格
            if isTable(trimmed, next: lineIndex + 1 < lines.count ? lines[lineIndex + 1] : nil) {
                let headers = tableCells(trimmed)
                lineIndex += 2
                var rows: [[String]] = []
                while lineIndex < lines.count {
                    let candidate = lines[lineIndex].trimmingCharacters(in: .whitespaces)
                    guard candidate.contains("|"), !candidate.isEmpty else { break }
                    if isTableSeparator(candidate) { break }
                    rows.append(tableCells(candidate))
                    lineIndex += 1
                }
                blocks.append(MarkdownStudioBlock(
                    id: blockID,
                    kind: .table(headers: headers, rows: rows)
                ))
                blockID += 1
                continue
            }

            // 段落：连续普通行合并
            var paragraphLines: [String] = []
            while lineIndex < lines.count {
                let candidate = lines[lineIndex].trimmingCharacters(in: .whitespaces)
                if candidate.isEmpty || startsSpecial(candidate) { break }
                paragraphLines.append(candidate)
                lineIndex += 1
            }
            if !paragraphLines.isEmpty {
                let joined = paragraphLines.joined(separator: "\n")
                blocks.append(MarkdownStudioBlock(
                    id: blockID,
                    kind: .paragraph(tokens: parseInline(joined))
                ))
                blockID += 1
            } else {
                lineIndex += 1
            }
        }

        return (blocks, outline)
    }

    /// 判断某行是否是特殊块的开头，用于段落合并时截断。
    private static func startsSpecial(_ line: String) -> Bool {
        if line.isEmpty || parseHeading(line) != nil || isDivider(line) { return true }
        if line.hasPrefix(">") || line.hasPrefix("```") { return true }
        if listInfo(line) != nil { return true }
        return false
    }

    /// 解析标题行，返回级别与标题文字。
    private static func parseHeading(_ line: String) -> (level: Int, text: String)? {
        guard line.hasPrefix("#") else { return nil }
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard hashes >= 1, hashes <= 6 else { return nil }
        let afterHashes = line.index(line.startIndex, offsetBy: hashes)
        guard afterHashes < line.endIndex, line[afterHashes] == " " else { return nil }
        let text = String(line[line.index(after: afterHashes)...]).trimmingCharacters(in: .whitespaces)
        return (hashes, text)
    }

    /// 判断分割线。
    private static func isDivider(_ line: String) -> Bool {
        let compact = line.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first else { return false }
        guard first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    /// 判断表格分隔行，例如 | --- | :---: |
    private static func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("-") else { return false }
        let allowed = CharacterSet(charactersIn: "-|: ")
        return line.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// 判断当前行与下一行是否构成表格。
    private static func isTable(_ line: String, next: String?) -> Bool {
        guard line.contains("|"), let next else { return false }
        return isTableSeparator(next.trimmingCharacters(in: .whitespaces))
    }

    /// 拆分表格单元格。
    private static func tableCells(_ line: String) -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        var parts = trimmed.split(separator: "|", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespaces)
        }
        if parts.first?.isEmpty == true { parts.removeFirst() }
        if parts.last?.isEmpty == true { parts.removeLast() }
        return parts
    }

    /// 解析列表行，返回是否有序、序号、缩进深度与正文。
    private static func listInfo(_ line: String) -> (ordered: Bool, number: Int, depth: Int, text: String)? {
        let leading = line.prefix(while: { $0 == " " || $0 == "\t" })
        let depth = leading.count / 2
        let body = String(line[leading.endIndex...])

        if body.hasPrefix("- ") || body.hasPrefix("* ") || body.hasPrefix("+ ") {
            return (false, 0, depth, String(body.dropFirst(2)))
        }

        let digits = body.prefix(while: { $0.isNumber })
        if !digits.isEmpty {
            let rest = body[digits.endIndex...]
            if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                let number = Int(digits) ?? 1
                return (true, number, depth, String(rest.dropFirst(2)))
            }
        }
        return nil
    }

    // MARK: - 行内解析

    /// 在 text 中从 start 起查找 needle 的首次出现位置。
    private static func findNext(_ needle: String, in text: String, after start: String.Index) -> Range<String.Index>? {
        guard start < text.endIndex else { return nil }
        return text.range(of: needle, options: .literal, range: start..<text.endIndex)
    }

    /// 把一行文字解析为行内片段数组：粗体 / 斜体 / 行内代码 / 链接 / 图片 / 普通文字。
    static func parseInline(_ text: String) -> [MarkdownStudioInlineToken] {
        var tokens: [MarkdownStudioInlineToken] = []
        var plain = ""
        var index = text.startIndex

        func flushPlain() {
            if !plain.isEmpty {
                tokens.append(MarkdownStudioInlineToken(id: tokens.count, type: .plain(plain)))
                plain = ""
            }
        }

        while index < text.endIndex {
            let tail = String(text[index...])

            // 图片 ![alt](url)
            if tail.hasPrefix("![") {
                let searchStart = text.index(index, offsetBy: 2)
                if let closeBracket = findNext("](", in: text, after: searchStart),
                   let closeParen = findNext(")", in: text, after: closeBracket.upperBound) {
                    flushPlain()
                    let alt = String(text[searchStart..<closeBracket.lowerBound])
                    let url = String(text[closeBracket.upperBound..<closeParen.lowerBound])
                    tokens.append(MarkdownStudioInlineToken(
                        id: tokens.count,
                        type: .image(alt: alt, url: url)
                    ))
                    index = closeParen.upperBound
                    continue
                }
            }

            // 链接 [title](url)
            if tail.hasPrefix("[") {
                let searchStart = text.index(after: index)
                if let closeBracket = findNext("](", in: text, after: searchStart),
                   let closeParen = findNext(")", in: text, after: closeBracket.upperBound) {
                    flushPlain()
                    let title = String(text[searchStart..<closeBracket.lowerBound])
                    let url = String(text[closeBracket.upperBound..<closeParen.lowerBound])
                    tokens.append(MarkdownStudioInlineToken(
                        id: tokens.count,
                        type: .link(title: title, url: url)
                    ))
                    index = closeParen.upperBound
                    continue
                }
            }

            // 粗体 **text**
            if tail.hasPrefix("**") {
                let searchStart = text.index(index, offsetBy: 2)
                if let endRange = findNext("**", in: text, after: searchStart) {
                    let inner = String(text[searchStart..<endRange.lowerBound])
                    if !inner.isEmpty {
                        flushPlain()
                        tokens.append(MarkdownStudioInlineToken(id: tokens.count, type: .bold(inner)))
                        index = endRange.upperBound
                        continue
                    }
                }
            }

            // 行内代码 `code`
            if tail.hasPrefix("`") {
                let searchStart = text.index(after: index)
                if let endRange = findNext("`", in: text, after: searchStart) {
                    let inner = String(text[searchStart..<endRange.lowerBound])
                    if !inner.isEmpty {
                        flushPlain()
                        tokens.append(MarkdownStudioInlineToken(id: tokens.count, type: .inlineCode(inner)))
                        index = endRange.upperBound
                        continue
                    }
                }
            }

            // 斜体 *text* 或 _text_
            if tail.hasPrefix("*") || tail.hasPrefix("_") {
                let marker = String(tail.prefix(1))
                let searchStart = text.index(after: index)
                if let endRange = findNext(marker, in: text, after: searchStart) {
                    let inner = String(text[searchStart..<endRange.lowerBound])
                    if !inner.isEmpty {
                        flushPlain()
                        tokens.append(MarkdownStudioInlineToken(id: tokens.count, type: .italic(inner)))
                        index = endRange.upperBound
                        continue
                    }
                }
            }

            plain.append(text[index])
            index = text.index(after: index)
        }

        flushPlain()
        return tokens
    }
}
