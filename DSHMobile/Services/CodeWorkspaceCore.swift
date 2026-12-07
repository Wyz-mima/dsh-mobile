import Foundation
import SwiftUI
// Compression 为系统自带框架（iOS 标准 SDK，项目内 ZipService 亦在使用），仅用于 ZIP 的 deflate 解压。
import Compression

// MARK: - 代码工作区：纯数据层（自包含，不依赖 SyntaxHighlighter 等工程内文件）

// MARK: 语言识别

/// 支持的源码语言。case 无关联值，自动具备 Hashable / Codable 所需能力。
enum CWLanguage: String, CaseIterable, Identifiable {
    case swift, python, javascript, typescript, java, c, cpp, csharp, go, rust
    case php, ruby, kotlin, html, css, json, yaml, markdown, shell, sql, other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .swift: return "Swift"
        case .python: return "Python"
        case .javascript: return "JavaScript"
        case .typescript: return "TypeScript"
        case .java: return "Java"
        case .c: return "C"
        case .cpp: return "C++"
        case .csharp: return "C#"
        case .go: return "Go"
        case .rust: return "Rust"
        case .php: return "PHP"
        case .ruby: return "Ruby"
        case .kotlin: return "Kotlin"
        case .html: return "HTML"
        case .css: return "CSS"
        case .json: return "JSON"
        case .yaml: return "YAML"
        case .markdown: return "Markdown"
        case .shell: return "Shell"
        case .sql: return "SQL"
        case .other: return "其他"
        }
    }

    /// 图表与树节点统一配色，避免依赖工程主题服务。
    var color: Color {
        switch self {
        case .swift: return .orange
        case .python: return .indigo
        case .javascript: return .yellow
        case .typescript: return .blue
        case .java: return .red
        case .c, .cpp: return .teal
        case .csharp: return .purple
        case .go: return .cyan
        case .rust: return .brown
        case .php: return .pink
        case .ruby: return .red
        case .kotlin: return .mint
        case .html: return .orange
        case .css: return .blue
        case .json: return .green
        case .yaml: return .gray
        case .markdown: return .secondary
        case .shell: return .green
        case .sql: return .purple
        case .other: return .gray
        }
    }

    /// 简易高亮使用的关键字集合。
    var keywords: Set<String> {
        switch self {
        case .swift:
            return ["func", "let", "var", "class", "struct", "enum", "protocol", "extension",
                    "if", "else", "for", "while", "return", "import", "private", "public",
                    "internal", "fileprivate", "static", "final", "override", "guard", "switch",
                    "case", "default", "break", "continue", "throws", "try", "catch", "defer",
                    "in", "init", "deinit", "self", "super", "nil", "true", "false", "where",
                    "as", "is", "some", "any", "async", "await"]
        case .python:
            return ["def", "class", "if", "elif", "else", "for", "while", "return", "import",
                    "from", "as", "with", "try", "except", "finally", "raise", "pass", "break",
                    "continue", "lambda", "yield", "global", "nonlocal", "assert", "del", "in",
                    "is", "not", "and", "or", "True", "False", "None", "async", "await"]
        case .javascript, .typescript:
            return ["function", "const", "let", "var", "if", "else", "for", "while", "return",
                    "import", "export", "from", "class", "extends", "new", "this", "try",
                    "catch", "finally", "throw", "async", "await", "typeof", "instanceof",
                    "switch", "case", "default", "break", "continue", "interface", "type",
                    "enum", "public", "private", "static", "readonly", "implements"]
        case .java, .kotlin, .csharp, .c, .cpp, .go, .rust, .php, .ruby, .sql:
            return ["if", "else", "for", "while", "return", "class", "struct", "interface",
                    "public", "private", "protected", "static", "final", "void", "int", "let",
                    "var", "func", "function", "def", "import", "package", "new", "try",
                    "catch", "throw", "switch", "case", "default", "break", "continue", "true",
                    "false", "null", "nil", "const", "auto", "fn", "impl", "match", "SELECT",
                    "FROM", "WHERE", "INSERT", "UPDATE", "DELETE"]
        default:
            return ["if", "else", "for", "while", "return", "class", "function", "import",
                    "true", "false", "null"]
        }
    }

    /// 依据扩展名推断语言。
    static func detect(path: String) -> CWLanguage {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "swift": return .swift
        case "py", "pyw": return .python
        case "js", "jsx", "mjs", "cjs": return .javascript
        case "ts", "tsx": return .typescript
        case "java": return .java
        case "c", "h": return .c
        case "cpp", "cc", "cxx", "hpp", "hh": return .cpp
        case "cs": return .csharp
        case "go": return .go
        case "rs": return .rust
        case "php": return .php
        case "rb": return .ruby
        case "kt", "kts": return .kotlin
        case "html", "htm": return .html
        case "css", "scss": return .css
        case "json": return .json
        case "yaml", "yml": return .yaml
        case "md", "markdown": return .markdown
        case "sh", "bash", "zsh": return .shell
        case "sql": return .sql
        default: return .other
        }
    }
}

// MARK: - 文件与树节点

/// 工作区中的一个文本文件。id 为相对路径，重复导入自动去重。
struct CWFile: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    let content: String

    var language: CWLanguage { CWLanguage.detect(path: path) }

    /// 换行符在导入时已统一为 \n，这里按行拆分。
    var lines: [String] { content.components(separatedBy: "\n") }

    var lineCount: Int { lines.count }

    var nonEmptyLineCount: Int {
        lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static func == (lhs: CWFile, rhs: CWFile) -> Bool { lhs.id == rhs.id }
}

/// 文件树节点：文件夹带 children，文件带 fileID。
struct CWNode: Identifiable, Hashable {
    let id: String
    let name: String
    let isFolder: Bool
    let fileID: String?
    let children: [CWNode]?
    let fileCount: Int

    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static func == (lhs: CWNode, rhs: CWNode) -> Bool { lhs.id == rhs.id }
}

/// 整份工作区文档：扁平文件表 + 层级树。
struct CWDocument {
    var files: [CWFile] = []
    var rootNodes: [CWNode] = []

    var isEmpty: Bool { files.isEmpty }

    func file(withID id: String) -> CWFile? { files.first { $0.id == id } }

    /// 合并新导入条目并按路径重建整棵树。
    func adding(entries: [(path: String, content: String)]) -> CWDocument {
        var merged = self.files
        var seen = Set(merged.map { $0.id })
        for entry in entries where !seen.contains(entry.path) {
            let file = CWFile(id: entry.path,
                              name: (entry.path as NSString).lastPathComponent,
                              path: entry.path,
                              content: entry.content)
            merged.append(file)
            seen.insert(entry.path)
        }
        return CWDocument.build(files: merged)
    }

    static func build(files: [CWFile]) -> CWDocument {
        var document = CWDocument()
        document.files = files
        document.rootNodes = makeNodes(from: files)
        return document
    }

    // MARK: 私有：树构建

    /// 可变的中间 folder 盒子，最后转成值类型 CWNode。
    private final class FolderBox {
        let name: String
        let path: String
        var folders: [String: FolderBox] = [:]
        var files: [CWFile] = []

        init(name: String, path: String) {
            self.name = name
            self.path = path
        }

        func totalFiles() -> Int {
            files.count + folders.values.reduce(0) { $0 + $1.totalFiles() }
        }
    }

    private static func makeNodes(from files: [CWFile]) -> [CWNode] {
        let root = FolderBox(name: "工作区", path: "")
        for file in files {
            let parts = file.path.components(separatedBy: "/").filter { !$0.isEmpty }
            guard !parts.isEmpty else { continue }
            var cursor = root
            for part in parts.dropLast() {
                if cursor.folders[part] == nil {
                    let childPath = cursor.path.isEmpty ? part : cursor.path + "/" + part
                    cursor.folders[part] = FolderBox(name: part, path: childPath)
                }
                if let next = cursor.folders[part] { cursor = next }
            }
            cursor.files.append(file)
        }
        return nodes(from: root)
    }

    private static func nodes(from box: FolderBox) -> [CWNode] {
        let folderNodes: [CWNode] = box.folders.keys.sorted().compactMap { key in
            guard let child = box.folders[key] else { return nil }
            let children = nodes(from: child)
            return CWNode(id: "dir:" + child.path,
                          name: child.name,
                          isFolder: true,
                          fileID: nil,
                          children: children.isEmpty ? nil : children,
                          fileCount: child.totalFiles())
        }
        let fileNodes: [CWNode] = box.files.sorted { $0.name < $1.name }.map { file in
            CWNode(id: "file:" + file.id,
                   name: file.name,
                   isFolder: false,
                   fileID: file.id,
                   children: nil,
                   fileCount: 0)
        }
        return folderNodes + fileNodes
    }
}

// MARK: - 导入（文档目录文件 / 文件夹 / ZIP）

/// 从 UIDocumentPicker 返回的 URL 中读取文本条目，全程本地、不联网。
enum CWImporter {
    /// 单次导入的扫描上限，避免大目录卡死 UI。
    private static let scanLimit = 2000
    /// 单个文本文件最大 2 MB，跳过二进制与超大文件。
    private static let fileSizeLimit = 2_000_000

    static func importURLs(_ urls: [URL]) -> [(path: String, content: String)] {
        var output: [(path: String, content: String)] = []
        for url in urls {
            let secured = url.startAccessingSecurityScopedResource()
            defer {
                if secured { url.stopAccessingSecurityScopedResource() }
            }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                continue
            }
            if isDirectory.boolValue {
                walk(folder: url, base: url, into: &output)
            } else if url.pathExtension.lowercased() == "zip" {
                importZip(url, into: &output)
            } else if let text = readText(url) {
                output.append((url.lastPathComponent, text))
            }
        }
        return output
    }

    private static func walk(folder: URL, base: URL, into output: inout [(path: String, content: String)]) {
        guard output.count < scanLimit else { return }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() else {
            return
        }
        for name in names where !name.hasPrefix(".") {
            guard output.count < scanLimit else { return }
            let child = folder.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: child.path, isDirectory: &isDirectory) else {
                continue
            }
            if isDirectory.boolValue {
                walk(folder: child, base: base, into: &output)
            } else if isTextFile(child), let text = readText(child) {
                output.append((relativePath(of: child, base: base), text))
            }
        }
    }

    private static func relativePath(of url: URL, base: URL) -> String {
        let prefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        if url.path.hasPrefix(prefix) {
            return String(url.path.dropFirst(prefix.count))
        }
        return url.lastPathComponent
    }

    private static func importZip(_ url: URL, into output: inout [(path: String, content: String)]) {
        guard let data = try? Data(contentsOf: url), data.count <= 20_000_000 else { return }
        let archiveName = (url.lastPathComponent as NSString).deletingPathExtension
        for entry in CWZipReader.entries(from: data) {
            guard output.count < scanLimit else { break }
            guard !entry.name.hasSuffix("/"), isTextFileName(entry.name) else { continue }
            guard let text = decodeText(entry.data) else { continue }
            output.append((archiveName + "/" + entry.name, text))
        }
    }

    private static let textExtensions: Set<String> = [
        "swift", "py", "pyw", "js", "jsx", "mjs", "cjs", "ts", "tsx", "java", "c", "h",
        "cpp", "cc", "cxx", "hpp", "cs", "go", "rs", "php", "rb", "kt", "kts", "html",
        "htm", "css", "scss", "json", "yaml", "yml", "md", "markdown", "txt", "sh", "bash",
        "zsh", "sql", "xml", "scala", "dart", "vue", "gradle", "properties", "ini", "toml"
    ]

    private static func isTextFile(_ url: URL) -> Bool {
        isTextFileName(url.lastPathComponent)
    }

    private static func isTextFileName(_ name: String) -> Bool {
        textExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    private static func readText(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), data.count <= fileSizeLimit else { return nil }
        return decodeText(data)
    }

    private static func decodeText(_ data: Data) -> String? {
        let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
        return raw?
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }
}

/// 自包含的极简 ZIP 中央目录读取器：支持 stored(0) 与 deflate(8)。
struct CWZipEntry {
    let name: String
    let data: Data
}

enum CWZipReader {
    static func entries(from data: Data) -> [CWZipEntry] {
        var eocd = -1
        let floor = max(0, data.count - 65557)
        if data.count >= 4 {
            for i in stride(from: data.count - 4, through: floor, by: -1) {
                if u32(data, i) == 0x06054b50 { eocd = i; break }
            }
        }
        guard eocd >= 0, eocd + 20 <= data.count else { return [] }

        let count = Int(u16(data, eocd + 10))
        var cursor = Int(u32(data, eocd + 16))
        var output: [CWZipEntry] = []
        for _ in 0..<count {
            guard cursor >= 0, cursor + 46 <= data.count,
                  u32(data, cursor) == 0x02014b50 else { break }
            let method = Int(u16(data, cursor + 10))
            let compressedSize = Int(u32(data, cursor + 20))
            let uncompressedSize = Int(u32(data, cursor + 24))
            let nameLength = Int(u16(data, cursor + 28))
            let extraLength = Int(u16(data, cursor + 30))
            let commentLength = Int(u16(data, cursor + 32))
            let localOffset = Int(u32(data, cursor + 42))
            guard cursor + 46 + nameLength <= data.count else { break }
            let name = String(data: data.subdata(in: (cursor + 46)..<(cursor + 46 + nameLength)),
                              encoding: .utf8) ?? ""
            cursor += 46 + nameLength + extraLength + commentLength

            guard localOffset >= 0, localOffset + 30 <= data.count,
                  u32(data, localOffset) == 0x04034b50 else { continue }
            let localNameLength = Int(u16(data, localOffset + 26))
            let localExtraLength = Int(u16(data, localOffset + 28))
            let start = localOffset + 30 + localNameLength + localExtraLength
            guard start >= 0, compressedSize >= 0, start + compressedSize <= data.count else {
                continue
            }
            let raw = data.subdata(in: start..<(start + compressedSize))
            let content: Data?
            if method == 0 {
                content = raw
            } else if method == 8 {
                let expected = uncompressedSize > 0 ? uncompressedSize : compressedSize * 4 + 1024
                content = inflate(raw, expected: expected)
            } else {
                content = nil
            }
            if let content = content, !name.isEmpty {
                output.append(CWZipEntry(name: name, data: content))
            }
        }
        return output
    }

    private static func inflate(_ raw: Data, expected: Int) -> Data? {
        let size = max(expected, 1)
        var output = [UInt8](repeating: 0, count: size)
        let written = output.withUnsafeMutableBytes { outputBuffer -> Int in
            raw.withUnsafeBytes { inputBuffer -> Int in
                guard let source = inputBuffer.baseAddress,
                      let destination = outputBuffer.baseAddress else { return 0 }
                return compression_decode_buffer(destination, outputBuffer.count,
                                                 source, inputBuffer.count,
                                                 nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Data(output[0..<min(written, output.count)])
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}

// MARK: - 自实现简易语法高亮（不依赖 SyntaxHighlighter）

enum CWTokenKind {
    case plain, keyword, string, number, comment, typeName

    var color: Color {
        switch self {
        case .plain: return .primary
        case .keyword: return .purple
        case .string: return .orange
        case .number: return .teal
        case .comment: return .gray
        case .typeName: return .blue
        }
    }
}

struct CWToken {
    let text: String
    let kind: CWTokenKind
}

/// 轻量词法扫描：注释 / 字符串 / 数字 / 关键字 / 类型名。
/// 目标是“能看”，不做完整语法树，避免与工程内高亮组件耦合。
enum CWHighlighter {
    static func tokens(_ text: String, language: CWLanguage) -> [CWToken] {
        let chars = Array(text)
        let keywords = language.keywords
        let hashComment = (language == .python || language == .shell || language == .yaml)
        var result: [CWToken] = []
        var plain = ""

        func flushPlain() {
            if !plain.isEmpty {
                result.append(CWToken(text: plain, kind: .plain))
                plain = ""
            }
        }

        var i = 0
        while i < chars.count {
            let ch = chars[i]

            // // 单行注释
            if ch == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                flushPlain()
                var j = i + 2
                while j < chars.count && chars[j] != "\n" { j += 1 }
                result.append(CWToken(text: String(chars[i..<j]), kind: .comment))
                i = j
                continue
            }

            // # 单行注释（Python / Shell / YAML）
            if ch == "#" && hashComment {
                flushPlain()
                var j = i + 1
                while j < chars.count && chars[j] != "\n" { j += 1 }
                result.append(CWToken(text: String(chars[i..<j]), kind: .comment))
                i = j
                continue
            }

            // /* ... */ 块注释
            if ch == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                flushPlain()
                var j = i + 2
                while j + 1 < chars.count && !(chars[j] == "*" && chars[j + 1] == "/") {
                    j += 1
                }
                j = min(j + 2, chars.count)
                result.append(CWToken(text: String(chars[i..<j]), kind: .comment))
                i = j
                continue
            }

            // 字符串（含转义）
            if ch == "\"" || ch == "'" || ch == "`" {
                flushPlain()
                let quote = ch
                var j = i + 1
                while j < chars.count {
                    if chars[j] == "\\" {
                        j += 2
                        continue
                    }
                    if chars[j] == quote {
                        j += 1
                        break
                    }
                    if chars[j] == "\n" { break }
                    j += 1
                }
                j = min(j, chars.count)
                result.append(CWToken(text: String(chars[i..<j]), kind: .string))
                i = j
                continue
            }

            // 数字（十进制 / 十六进制 / 小数）
            if ch.isNumber {
                flushPlain()
                var j = i + 1
                while j < chars.count && (chars[j].isNumber || chars[j] == "." ||
                                          chars[j] == "x" || chars[j] == "X" ||
                                          chars[j].isLetter) {
                    j += 1
                }
                result.append(CWToken(text: String(chars[i..<j]), kind: .number))
                i = j
                continue
            }

            // 标识符
            if ch.isLetter || ch == "_" || ch == "$" {
                flushPlain()
                var j = i + 1
                while j < chars.count && (chars[j].isLetter || chars[j].isNumber ||
                                          chars[j] == "_" || chars[j] == "$") {
                    j += 1
                }
                let word = String(chars[i..<j])
                if keywords.contains(word) {
                    result.append(CWToken(text: word, kind: .keyword))
                } else if let first = word.first, first.isUppercase {
                    result.append(CWToken(text: word, kind: .typeName))
                } else {
                    plain.append(word)
                }
                i = j
                continue
            }

            plain.append(ch)
            i += 1
        }
        flushPlain()
        return result
    }

    /// 拼成 AttributedString 供 SwiftUI Text 直接显示（iOS 15+）。
    static func attributed(_ text: String, language: CWLanguage) -> AttributedString {
        var output = AttributedString()
        for token in tokens(text, language: language) {
            var piece = AttributedString(token.text)
            piece.foregroundColor = token.kind.color
            output.append(piece)
        }
        return output
    }
}

// MARK: - 代码统计

struct CWLanguageStat: Identifiable {
    let language: CWLanguage
    let fileCount: Int
    let lineCount: Int
    var id: String { language.rawValue }
}

struct CWStats {
    let fileCount: Int
    let lineCount: Int
    let nonEmptyLineCount: Int
    let folderCount: Int
    /// 按行数降序，供柱状图使用。
    let perLanguage: [CWLanguageStat]

    static func compute(_ document: CWDocument) -> CWStats {
        var grouped: [CWLanguage: (files: Int, lines: Int)] = [:]
        var totalLines = 0
        var totalNonEmpty = 0
        for file in document.files {
            let language = file.language
            let current = grouped[language] ?? (0, 0)
            grouped[language] = (current.files + 1, current.lines + file.lineCount)
            totalLines += file.lineCount
            totalNonEmpty += file.nonEmptyLineCount
        }
        let perLanguage = grouped.map {
            CWLanguageStat(language: $0.key, fileCount: $0.value.files, lineCount: $0.value.lines)
        }.sorted { $0.lineCount > $1.lineCount }

        return CWStats(fileCount: document.files.count,
                       lineCount: totalLines,
                       nonEmptyLineCount: totalNonEmpty,
                       folderCount: countFolders(document.rootNodes),
                       perLanguage: perLanguage)
    }

    private static func countFolders(_ nodes: [CWNode]) -> Int {
        nodes.reduce(0) { total, node in
            total + (node.isFolder ? 1 + countFolders(node.children ?? []) : 0)
        }
    }
}

// MARK: - 代码审查清单生成器

enum CWIssueKind: String, CaseIterable {
    case todo, longFunction, duplicateLine

    var title: String {
        switch self {
        case .todo: return "TODO / FIXME 标记"
        case .longFunction: return "超长函数"
        case .duplicateLine: return "重复行"
        }
    }

    var icon: String {
        switch self {
        case .todo: return "exclamationmark.triangle"
        case .longFunction: return "function"
        case .duplicateLine: return "doc.on.doc"
        }
    }

    var color: Color {
        switch self {
        case .todo: return .orange
        case .longFunction: return .purple
        case .duplicateLine: return .blue
        }
    }
}

struct CWIssue: Identifiable {
    let id = UUID()
    let kind: CWIssueKind
    let line: Int
    let detail: String
}

/// 三条本地启发式规则，可作用于任意导入文件。
enum CWReviewer {
    /// 超过该行数视为“超长函数”。
    private static let longFunctionThreshold = 50

    static func review(_ file: CWFile) -> [CWIssue] {
        var issues: [CWIssue] = []
        issues.append(contentsOf: scanMarkers(file))
        issues.append(contentsOf: scanLongFunctions(file))
        issues.append(contentsOf: scanDuplicates(file))
        return issues.sorted { $0.line < $1.line }
    }

    /// 生成可复制的 Markdown 清单。
    static func checklistText(_ file: CWFile, issues: [CWIssue]) -> String {
        var lines: [String] = []
        lines.append("# 代码审查清单")
        lines.append("文件：\(file.path)")
        lines.append("语言：\(file.language.displayName)｜总行数：\(file.lineCount)")
        lines.append("问题总数：\(issues.count)")
        lines.append("")
        for kind in CWIssueKind.allCases {
            let group = issues.filter { $0.kind == kind }
            lines.append("## \(kind.title)（\(group.count)）")
            if group.isEmpty {
                lines.append("- [x] 未发现问题")
            } else {
                for issue in group {
                    lines.append("- [ ] L\(issue.line) \(issue.detail)")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: 规则 1：标记扫描

    private static func scanMarkers(_ file: CWFile) -> [CWIssue] {
        let markers = ["TODO", "FIXME", "XXX", "HACK"]
        var issues: [CWIssue] = []
        for (index, line) in file.lines.enumerated() {
            let upper = line.uppercased()
            if let marker = markers.first(where: { upper.contains($0) }) {
                issues.append(CWIssue(kind: .todo,
                                      line: index + 1,
                                      detail: "发现 \(marker)：\(clip(line.trimmingCharacters(in: .whitespaces)))"))
            }
        }
        return issues
    }

    // MARK: 规则 2：超长函数

    private static func scanLongFunctions(_ file: CWFile) -> [CWIssue] {
        let lines = file.lines
        guard !lines.isEmpty else { return [] }
        var issues: [CWIssue] = []

        if file.language == .python {
            var start: Int? = nil
            var signature = ""
            for i in 0..<lines.count {
                let line = lines[i]
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let isTopLevel = !line.hasPrefix(" ") && !line.hasPrefix("\t")
                let isDefinition = trimmed.hasPrefix("def ") || trimmed.hasPrefix("async def ")
                if isTopLevel && isDefinition {
                    if let s = start, i - s + 1 > longFunctionThreshold {
                        issues.append(longIssue(signature: signature, start: s, length: i - s + 1))
                    }
                    start = i
                    signature = trimmed
                }
            }
            if let s = start, lines.count - s > longFunctionThreshold {
                issues.append(longIssue(signature: signature, start: s, length: lines.count - s))
            }
            return issues
        }

        // 大括号语言：按花括号深度判断函数体范围。
        var depth = 0
        var functionStart: Int? = nil
        var signature = ""
        for i in 0..<lines.count {
            let line = lines[i]
            let openCount = line.filter { $0 == "{" }.count
            let closeCount = line.filter { $0 == "}" }.count
            if depth == 0 && openCount > 0 && isFunctionLine(line) {
                functionStart = i
                signature = line.trimmingCharacters(in: .whitespaces)
            }
            depth += openCount - closeCount
            if depth <= 0 {
                depth = 0
                if let start = functionStart {
                    let length = i - start + 1
                    if length > longFunctionThreshold {
                        issues.append(longIssue(signature: signature, start: start + 1, length: length))
                    }
                    functionStart = nil
                }
            }
        }
        return issues
    }

    private static func longIssue(signature: String, start: Int, length: Int) -> CWIssue {
        CWIssue(kind: .longFunction,
                line: start,
                detail: "函数 \(clip(signature)) 约 \(length) 行，建议控制在 \(longFunctionThreshold) 行内")
    }

    private static func isFunctionLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let keywords = ["func ", "function ", "def ", "fn "]
        if keywords.contains(where: { trimmed.contains($0) }) { return true }
        if trimmed.contains("(") && (trimmed.hasSuffix("{") || trimmed.contains(") {")) {
            return true
        }
        return false
    }

    // MARK: 规则 3：重复行

    private static func scanDuplicates(_ file: CWFile) -> [CWIssue] {
        var buckets: [String: [Int]] = [:]
        for (index, raw) in file.lines.enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 12 else { continue }
            if trimmed.hasPrefix("//") || trimmed.hasPrefix("#") || trimmed.hasPrefix("/*") {
                continue
            }
            var positions = buckets[trimmed] ?? []
            positions.append(index + 1)
            buckets[trimmed] = positions
        }
        let duplicates = buckets.filter { $0.value.count >= 3 }
            .sorted { $0.value[0] < $1.value[0] }
        return duplicates.map { item in
            let spots = item.value.prefix(4).map { String($0) }.joined(separator: ", ")
            return CWIssue(kind: .duplicateLine,
                           line: item.value[0],
                           detail: "同一行内容出现 \(item.value.count) 次（行 \(spots)）：\(clip(item.key))")
        }
    }

    private static func clip(_ text: String, _ limit: Int = 72) -> String {
        text.count > limit ? String(text.prefix(limit)) + "…" : text
    }
}
