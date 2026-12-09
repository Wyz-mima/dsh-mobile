import Foundation
import SwiftUI

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化，避免依赖工程内自定义类型。
extension Color {
    init(aw_hex: String) {
        let cleaned = aw_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

// MARK: - 高亮颜色

/// 批注高亮颜色：以整数原始值持久化，颜色以十六进制字符串保存，避免 Color 参与编解码。
enum AnnotationWorkbenchColor: Int, Codable, CaseIterable, Identifiable, Hashable {
    case yellow = 0
    case green = 1
    case blue = 2
    case pink = 3

    var id: Int { return rawValue }

    /// 中文颜色名。
    var displayName: String {
        switch self {
        case .yellow: return "黄色"
        case .green: return "绿色"
        case .blue: return "蓝色"
        case .pink: return "粉色"
        }
    }

    /// 高亮填充色。
    var hex: String {
        switch self {
        case .yellow: return "#FFD60A"
        case .green: return "#30D158"
        case .blue: return "#0A84FF"
        case .pink: return "#FF375F"
        }
    }
}

// MARK: - 数据模型

/// 单条文本批注。location / length 使用 UTF-16 偏移，与 UITextView 的 NSRange 对齐。
struct AnnotationWorkbenchAnnotation: Identifiable, Codable, Equatable {
    var id: UUID
    /// 选中的原文片段（冗余保存，便于列表展示与导出）。
    var excerpt: String
    /// 批注文字。
    var note: String
    /// 标签。
    var tag: String
    /// 高亮颜色。
    var color: AnnotationWorkbenchColor
    /// 在原文本中的 UTF-16 起始偏移。
    var location: Int
    /// 选中片段的 UTF-16 长度。
    var length: Int
    /// 创建时间。
    var createdAt: Date

    init(id: UUID = UUID(),
         excerpt: String = "",
         note: String = "",
         tag: String = "",
         color: AnnotationWorkbenchColor = .yellow,
         location: Int = 0,
         length: Int = 0,
         createdAt: Date = Date()) {
        self.id = id
        self.excerpt = excerpt
        self.note = note
        self.tag = tag
        self.color = color
        self.location = location
        self.length = length
        self.createdAt = createdAt
    }

    /// 位置文案。
    var positionText: String {
        return "位置 \(location) · 长度 \(length)"
    }
}

/// 关键词命中统计。
struct AnnotationWorkbenchKeywordHit: Identifiable, Hashable {
    var id: String { return keyword }
    let keyword: String
    let count: Int
}

/// 按段落拆分后的展示单元，attributed 为已拼接好的高亮富文本。
struct AnnotationWorkbenchParagraph: Identifiable {
    let id: Int
    let text: String
    let attributed: AttributedString
}

/// 写入 UserDefaults 的完整数据。
struct AnnotationWorkbenchStore: Codable {
    var document: String = ""
    var keywords: [String] = []
    var annotations: [AnnotationWorkbenchAnnotation] = []

    init(document: String = "",
         keywords: [String] = [],
         annotations: [AnnotationWorkbenchAnnotation] = []) {
        self.document = document
        self.keywords = keywords
        self.annotations = annotations
    }
}

/// Markdown 导出结果；使用结构体规避 Result<_, String> 的非法写法。
struct AnnotationWorkbenchExport {
    let markdown: String
    let annotationCount: Int
}

/// 一段待拼接的高亮标记。
private struct AnnotationWorkbenchMark {
    let range: Range<String.Index>
    let hex: String
    let priority: Int
}

// MARK: - 状态管理

/// 文本批注工作台核心：文本与选区管理、关键词统计、AttributedString 拼接高亮、批注增删改筛、导出与本地持久化。
class AnnotationWorkbenchCore: ObservableObject {
    /// 用户粘贴或输入的原文。
    @Published var document: String = ""
    /// 关键词输入（逗号 / 分号 / 空格 / 换行分隔）。
    @Published var keywordsInput: String = ""
    /// 当前选区（UTF-16 偏移），由 UITextView 回传或跳转时写入。
    @Published var selectedRange: NSRange = NSRange(location: 0, length: 0)
    /// 全部批注（只读对外）。
    @Published private(set) var annotations: [AnnotationWorkbenchAnnotation] = []
    /// 颜色筛选；nil 表示全部。
    @Published var filterColor: AnnotationWorkbenchColor? = nil

    private let storageKey = "AnnotationWorkbench.Store.v1"
    /// 关键词高亮底色（不受批注颜色影响时的默认色）。
    private let keywordHex = "#FFE9A8"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(AnnotationWorkbenchStore.self, from: data) {
            self.document = decoded.document
            self.keywordsInput = decoded.keywords.joined(separator: ",")
            self.annotations = decoded.annotations
        }
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        let store = AnnotationWorkbenchStore(document: document,
                                             keywords: parsedKeywords(),
                                             annotations: annotations)
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// 清空文本、关键词与全部批注。
    func clearAll() {
        document = ""
        keywordsInput = ""
        annotations.removeAll()
        selectedRange = NSRange(location: 0, length: 0)
        filterColor = nil
        save()
    }

    // MARK: 关键词

    /// 把输入串拆成去重的关键词列表。
    func parsedKeywords() -> [String] {
        let normalized = keywordsInput.replacingOccurrences(of: "，", with: ",")
        let separators = CharacterSet(charactersIn: ",;；\n\r ")
        var seen = Set<String>()
        var result: [String] = []
        for piece in normalized.components(separatedBy: separators) {
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    /// 关键词出现次数统计。
    func keywordHits() -> [AnnotationWorkbenchKeywordHit] {
        let keywords = parsedKeywords()
        var result: [AnnotationWorkbenchKeywordHit] = []
        for keyword in keywords {
            let count = ranges(of: keyword, in: document).count
            result.append(AnnotationWorkbenchKeywordHit(keyword: keyword, count: count))
        }
        return result
    }

    /// 在文本中查找关键词的所有出现位置（不区分大小写）。
    private func ranges(of keyword: String, in text: String) -> [Range<String.Index>] {
        guard !keyword.isEmpty else { return [] }
        var result: [Range<String.Index>] = []
        var cursor = text.startIndex
        while cursor < text.endIndex {
            guard let found = text.range(of: keyword,
                                         options: [.caseInsensitive],
                                         range: cursor..<text.endIndex) else { break }
            result.append(found)
            cursor = found.upperBound
        }
        return result
    }

    // MARK: 范围换算

    /// 将 UTF-16 偏移范围转换为 String 的 Character 索引范围。
    private func stringRange(utf16Location: Int, utf16Length: Int, in text: String) -> Range<String.Index>? {
        guard utf16Location >= 0, utf16Length > 0 else { return nil }
        let utf16 = text.utf16
        guard let start16 = utf16.index(utf16.startIndex, offsetBy: utf16Location, limitedBy: utf16.endIndex),
              let end16 = utf16.index(start16, offsetBy: utf16Length, limitedBy: utf16.endIndex),
              let start = String.Index(start16, within: text),
              let end = String.Index(end16, within: text) else { return nil }
        return start..<end
    }

    /// 把整篇文档中的 UTF-16 范围裁剪为某段落内的本地 Character 索引范围。
    private func localRange(globalStart: Int,
                            globalLength: Int,
                            piece: String,
                            pieceGlobalStart: Int) -> Range<String.Index>? {
        guard globalLength > 0 else { return nil }
        let pieceEnd = pieceGlobalStart + piece.utf16.count
        let clippedStart = max(globalStart, pieceGlobalStart)
        let clippedEnd = min(globalStart + globalLength, pieceEnd)
        guard clippedStart < clippedEnd else { return nil }
        let localStart = clippedStart - pieceGlobalStart
        let localEnd = clippedEnd - pieceGlobalStart
        let utf16 = piece.utf16
        guard let start16 = utf16.index(utf16.startIndex, offsetBy: localStart, limitedBy: utf16.endIndex),
              let end16 = utf16.index(start16, offsetBy: localEnd - localStart, limitedBy: utf16.endIndex),
              let start = String.Index(start16, within: piece),
              let end = String.Index(end16, within: piece) else { return nil }
        return start..<end
    }

    /// 判断两个范围是否重叠。
    private func overlaps(_ a: Range<String.Index>, _ b: Range<String.Index>) -> Bool {
        return a.lowerBound < b.upperBound && b.lowerBound < a.upperBound
    }

    // MARK: AttributedString 拼接

    /// 将无属性片段与若干高亮片段按顺序 append，得到带底色的 AttributedString。
    private func concatenate(piece: String, marks: [AnnotationWorkbenchMark]) -> AttributedString {
        var result = AttributedString()
        var cursor = piece.startIndex
        for mark in marks {
            guard mark.range.lowerBound >= cursor,
                  mark.range.upperBound <= piece.endIndex,
                  mark.range.lowerBound < mark.range.upperBound else { continue }
            if mark.range.lowerBound > cursor {
                result.append(AttributedString(String(piece[cursor..<mark.range.lowerBound])))
            }
            var segment = AttributedString(String(piece[mark.range]))
            segment.swiftUI.backgroundColor = Color(aw_hex: mark.hex)
            result.append(segment)
            cursor = mark.range.upperBound
        }
        if cursor < piece.endIndex {
            result.append(AttributedString(String(piece[cursor...])))
        }
        return result
    }

    /// 为单个段落构建高亮富文本：关键词先标记，批注优先级更高会覆盖关键词。
    private func buildAttributed(piece: String,
                                 globalStart: Int,
                                 keywordRanges: [(start: Int, length: Int)]) -> AttributedString {
        var marks: [AnnotationWorkbenchMark] = []
        for item in keywordRanges {
            if let range = localRange(globalStart: item.start,
                                      globalLength: item.length,
                                      piece: piece,
                                      pieceGlobalStart: globalStart) {
                marks.append(AnnotationWorkbenchMark(range: range, hex: keywordHex, priority: 0))
            }
        }
        for annotation in annotations {
            if let range = localRange(globalStart: annotation.location,
                                      globalLength: annotation.length,
                                      piece: piece,
                                      pieceGlobalStart: globalStart) {
                marks.append(AnnotationWorkbenchMark(range: range,
                                                     hex: annotation.color.hex,
                                                     priority: 1))
            }
        }
        let high = marks.filter { $0.priority == 1 }
        let low = marks.filter { mark in
            return mark.priority == 0 && !high.contains { other in
                return self.overlaps(mark.range, other.range)
            }
        }
        let ordered = (low + high).sorted { $0.range.lowerBound < $1.range.lowerBound }
        return concatenate(piece: piece, marks: ordered)
    }

    /// 按换行拆分段落，并为每段生成带关键词 / 批注高亮的 AttributedString。
    func paragraphs() -> [AnnotationWorkbenchParagraph] {
        let pieces = document.components(separatedBy: "\n")
        var keywordRanges: [(start: Int, length: Int)] = []
        for keyword in parsedKeywords() {
            for hit in ranges(of: keyword, in: document) {
                let start = document[..<hit.lowerBound].utf16.count
                let length = document[hit].utf16.count
                keywordRanges.append((start: start, length: length))
            }
        }
        var result: [AnnotationWorkbenchParagraph] = []
        var offset = 0
        for (index, piece) in pieces.enumerated() {
            let attributed = buildAttributed(piece: piece,
                                             globalStart: offset,
                                             keywordRanges: keywordRanges)
            result.append(AnnotationWorkbenchParagraph(id: index, text: piece, attributed: attributed))
            offset += piece.utf16.count + 1
        }
        return result
    }

    // MARK: 选区与批注

    /// 当前选区在原文中的片段。
    func selectionExcerpt() -> String {
        guard let range = stringRange(utf16Location: selectedRange.location,
                                      utf16Length: selectedRange.length,
                                      in: document) else { return "" }
        return String(document[range])
    }

    /// 由当前选区新增批注。
    func addAnnotation(note: String, tag: String, color: AnnotationWorkbenchColor) {
        let location = selectedRange.location
        let length = selectedRange.length
        guard let range = stringRange(utf16Location: location, utf16Length: length, in: document) else { return }
        let excerpt = String(document[range])
        guard !excerpt.isEmpty else { return }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        let annotation = AnnotationWorkbenchAnnotation(excerpt: excerpt,
                                                       note: cleanNote,
                                                       tag: cleanTag,
                                                       color: color,
                                                       location: location,
                                                       length: length)
        annotations.append(annotation)
        save()
    }

    /// 编辑已有批注的文字 / 标签 / 颜色，保持原文片段与位置不变。
    func updateAnnotation(id: UUID,
                          note: String,
                          tag: String,
                          color: AnnotationWorkbenchColor) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[index].note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        annotations[index].tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        annotations[index].color = color
        save()
    }

    /// 删除指定批注。
    func deleteAnnotation(id: UUID) {
        annotations.removeAll { $0.id == id }
        save()
    }

    /// 按当前颜色筛选后的批注列表。
    func filteredAnnotations() -> [AnnotationWorkbenchAnnotation] {
        guard let color = filterColor else { return annotations }
        return annotations.filter { $0.color == color }
    }

    /// 全部批注中出现过的标签（去重后排序）。
    func allTags() -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for annotation in annotations where !annotation.tag.isEmpty {
            if seen.insert(annotation.tag).inserted {
                result.append(annotation.tag)
            }
        }
        return result.sorted()
    }

    /// 跳转：把选区设为该批注对应的原文范围。
    func jump(to annotation: AnnotationWorkbenchAnnotation) {
        selectedRange = NSRange(location: annotation.location, length: annotation.length)
    }

    // MARK: 导出

    /// 导出带批注与关键词统计的 Markdown 文本。
    func exportMarkdown() -> AnnotationWorkbenchExport {
        var lines: [String] = []
        lines.append("# 文本批注工作台导出")
        lines.append("")
        lines.append("## 原文")
        lines.append("")
        lines.append(document)
        lines.append("")
        lines.append("## 批注（\(annotations.count) 条）")
        lines.append("")
        for (index, annotation) in annotations.enumerated() {
            let trimmedNote = annotation.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let noteText = trimmedNote.isEmpty ? "（无批注文字）" : trimmedNote
            let tagText = annotation.tag.isEmpty ? "无" : annotation.tag
            let excerptText = annotation.excerpt.replacingOccurrences(of: "\n", with: " ")
            lines.append("\(index + 1). **[ \(annotation.color.displayName) ]** \(noteText)")
            lines.append("   - 标签：\(tagText)")
            lines.append("   - 原文片段：\(excerptText)")
            lines.append("   - 位置：\(annotation.location)，长度：\(annotation.length)")
            lines.append("")
        }
        let hits = keywordHits()
        if !hits.isEmpty {
            lines.append("## 关键词统计")
            lines.append("")
            for hit in hits {
                lines.append("- \(hit.keyword)：出现 \(hit.count) 次")
            }
            lines.append("")
        }
        let markdown = lines.joined(separator: "\n")
        return AnnotationWorkbenchExport(markdown: markdown, annotationCount: annotations.count)
    }
}
