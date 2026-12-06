import Foundation
import PDFKit
import NaturalLanguage

// MARK: - 数据模型

struct KnowledgeChunk: Codable, Identifiable, Hashable {
    let id: UUID
    var index: Int          // 在所属文档中的顺序
    var offset: Int         // 在原文中的字符偏移
    var text: String
}

struct KnowledgeDocument: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var kind: String        // pdf / txt / md / text
    var chunks: [KnowledgeChunk]
    var addedAt: Date
    var isEnabled: Bool     // 单篇文档是否参与检索
}

struct KnowledgeHit: Identifiable {
    var id: UUID { chunk.id }
    let chunk: KnowledgeChunk
    let document: KnowledgeDocument
    let score: Double
}

enum KnowledgeError: LocalizedError {
    case unsupportedFormat(String)
    case emptyContent
    case readFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "不支持的格式：\(ext.isEmpty ? "未知" : ext.uppercased())（仅支持 PDF / TXT / MD）"
        case .emptyContent:
            return "未提取到文字：可能是扫描版 PDF（无文本层）或空文件"
        case .readFailed(let detail):
            return "读取失败：\(detail)"
        }
    }
}

// MARK: - 分词（中文用 NLTokenizer，不按空格硬切）

private enum KBTokenizer {
    static let stopwords: Set<String> = [
        "的", "了", "和", "是", "在", "也", "与", "及", "我", "你", "他", "这", "那", "有", "就", "都", "而",
        "the", "a", "an", "of", "to", "and", "is", "in", "for", "on", "with"
    ]

    static func tokens(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(.simplifiedChinese)
        var out: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let token = String(text[range]).lowercased()
            if token.count >= 2, !stopwords.contains(token) {
                out.append(token)
            }
            return true
        }
        return out
    }
}

// MARK: - 切分：500 字一块，重叠 80 字，优先在句子边界断

private enum KBChunker {
    static let targetSize = 500
    static let overlap = 80

    static func split(_ text: String) -> [(text: String, offset: Int)] {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }

        let chars = Array(cleaned)
        guard chars.count > targetSize else { return [(cleaned, 0)] }

        var result: [(String, Int)] = []
        var start = 0
        while start < chars.count {
            let end = min(start + targetSize, chars.count)
            var slice = Array(chars[start..<end])
            if end < chars.count {
                let minCut = targetSize / 2
                var cut = slice.count
                if let boundary = stride(from: slice.count - 1, to: minCut - 1, by: -1)
                    .first(where: { isBoundary(slice[$0]) }) {
                    cut = boundary + 1
                }
                slice = Array(slice[0..<cut])
            }
            let piece = String(slice).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { result.append((piece, start)) }
            if end >= chars.count { break }
            start = max(start + 1, start + slice.count - overlap)
        }
        return result
    }

    private static func isBoundary(_ ch: Character) -> Bool {
        ch == "\n" || ch == "。" || ch == "！" || ch == "？" || ch == "；" ||
        ch == "." || ch == "!" || ch == "?" || ch == ";"
    }
}

// MARK: - BM25 倒排索引（内存派生，文档变化时重建，不落盘）

private struct KBPosting: Codable {
    var chunkID: UUID
    var tf: Int
}

private struct BM25Index {
    private let k1 = 1.5
    private let b = 0.75

    private var docLens: [UUID: Int] = [:]
    private var postings: [String: [KBPosting]] = [:]
    private var avgdl: Double = 0

    mutating func rebuild(from documents: [KnowledgeDocument]) {
        docLens.removeAll()
        postings.removeAll()
        var total = 0
        for doc in documents where doc.isEnabled {
            for chunk in doc.chunks {
                let toks = KBTokenizer.tokens(chunk.text)
                docLens[chunk.id] = toks.count
                total += toks.count
                let freq = Dictionary(grouping: toks, by: { $0 }).mapValues { $0.count }
                for (term, count) in freq {
                    postings[term, default: []].append(KBPosting(chunkID: chunk.id, tf: count))
                }
            }
        }
        avgdl = docLens.isEmpty ? 0 : Double(total) / Double(docLens.count)
    }

    func search(_ query: String, topK: Int) -> [(uuid: UUID, score: Double)] {
        let terms = Set(KBTokenizer.tokens(query))
        let n = docLens.count
        guard n > 0, avgdl > 0, !terms.isEmpty else { return [] }

        var scores: [UUID: Double] = [:]
        for term in terms {
            guard let postingList = postings[term] else { continue }
            let df = postingList.count
            let nD: Double = Double(n)
            let dfD: Double = Double(df)
            let idfArg: Double = 1.0 + (nD - dfD + 0.5) / (dfD + 0.5)
            let idf: Double = log(idfArg)
            for posting in postingList {
                let dl: Double = Double(docLens[posting.chunkID] ?? 0)
                let tf: Double = Double(posting.tf)
                let norm: Double = 1.0 - b + b * dl / avgdl
                let denom: Double = tf + k1 * norm
                let contribution: Double = idf * tf * (k1 + 1.0) / denom
                let current: Double = scores[posting.chunkID] ?? 0.0
                scores[posting.chunkID] = current + contribution
            }
        }
        return scores.sorted { $0.value > $1.value }
            .prefix(topK)
            .map { (uuid: $0.key, score: $0.value) }
    }
}

// MARK: - 文本提取（放到 actor 外，供后台线程调用）

private enum KBExtractor {
    static func extract(from url: URL, ext: String) throws -> String {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        if ext == "pdf" {
            guard let pdf = PDFDocument(url: url) else {
                throw KnowledgeError.readFailed("PDFKit 无法打开该文件")
            }
            var pages: [String] = []
            for i in 0..<pdf.pageCount {
                if let text = pdf.page(at: i)?.string, !text.isEmpty {
                    pages.append(text)
                }
            }
            return pages.joined(separator: "\n")
        }

        do {
            let data = try Data(contentsOf: url)
            if let text = String(data: data, encoding: .utf8) { return text }
            if let text = String(data: data, encoding: .utf16) { return text }
            throw KnowledgeError.readFailed("文件不是 UTF-8 / UTF-16 文本")
        } catch let error as KnowledgeError {
            throw error
        } catch {
            throw KnowledgeError.readFailed(error.localizedDescription)
        }
    }
}

// MARK: - 服务

@MainActor
final class LocalKnowledgeService: ObservableObject {
    static let shared = LocalKnowledgeService()

    @Published private(set) var documents: [KnowledgeDocument] = []

    private static let supportedExtensions: Set<String> = ["pdf", "txt", "md", "markdown"]
    private var index = BM25Index()
    private let storageURL: URL = {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("local_knowledge.json")
    }()

    private init() {
        load()
    }

    // MARK: 增

    @discardableResult
    func addText(_ text: String, name: String = "纯文本", kind: String = "text") -> KnowledgeDocument? {
        let pieces = KBChunker.split(text)
        guard !pieces.isEmpty else { return nil }

        let doc = KnowledgeDocument(
            id: UUID(),
            name: name,
            kind: kind,
            chunks: pieces.enumerated().map { item in
                KnowledgeChunk(id: UUID(), index: item.offset, offset: item.element.offset, text: item.element.text)
            },
            addedAt: Date(),
            isEnabled: true
        )
        documents.append(doc)
        commit()
        return doc
    }

    func importFile(at url: URL) async throws -> KnowledgeDocument? {
        let name = url.lastPathComponent
        let ext = (name as NSString).pathExtension.lowercased()
        guard Self.supportedExtensions.contains(ext) else {
            throw KnowledgeError.unsupportedFormat(ext)
        }

        let text = try await Task.detached(priority: .userInitiated) {
            try KBExtractor.extract(from: url, ext: ext)
        }.value

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KnowledgeError.emptyContent
        }
        return addText(text, name: name, kind: ext == "markdown" ? "md" : ext)
    }

    // MARK: 查

    func list() -> [KnowledgeDocument] { documents }

    func search(_ query: String, topK: Int = 8) -> [KnowledgeHit] {
        let k = max(1, topK)
        let ranked = index.search(query, topK: k * 3)
        guard !ranked.isEmpty else { return [] }

        var lookup: [UUID: (document: KnowledgeDocument, chunk: KnowledgeChunk)] = [:]
        for doc in documents where doc.isEnabled {
            for chunk in doc.chunks {
                lookup[chunk.id] = (doc, chunk)
            }
        }

        var hits: [KnowledgeHit] = []
        var seenText: Set<String> = []
        for item in ranked {
            guard let pair = lookup[item.uuid] else { continue }
            let dedupKey = String(pair.chunk.text.prefix(100))
            guard seenText.insert(dedupKey).inserted else { continue }
            hits.append(KnowledgeHit(chunk: pair.chunk, document: pair.document, score: item.score))
            if hits.count >= k { break }
        }
        return hits
    }

    // MARK: 改 / 删

    func setEnabled(_ id: UUID, _ enabled: Bool) {
        guard let i = documents.firstIndex(where: { $0.id == id }) else { return }
        var updated = documents
        updated[i].isEnabled = enabled
        documents = updated
        commit()
    }

    func delete(_ id: UUID) {
        documents.removeAll { $0.id == id }
        commit()
    }

    func delete(at offsets: IndexSet) {
        let ids = offsets.compactMap { documents.indices.contains($0) ? documents[$0].id : nil }
        guard !ids.isEmpty else { return }
        documents.removeAll { ids.contains($0.id) }
        commit()
    }

    func clear() {
        documents.removeAll()
        commit()
    }

    // MARK: 持久化

    private func commit() {
        index.rebuild(from: documents)
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(documents) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([KnowledgeDocument].self, from: data) else {
            index.rebuild(from: documents)
            return
        }
        documents = decoded
        index.rebuild(from: documents)
    }
}
