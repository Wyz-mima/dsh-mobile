import Foundation

// ============================================================================
// KnowledgeBoostCore.swift
// 知识库检索增强：BM25 + 词频哈希向量（余弦）混合检索、RRF 融合、引用溯源、
// 元数据 Codable 存储、纯文本切分增强。
//
// 设计原则：
//  1. 完全自包含：自定义轻量 KBDocument / KBChunk，不引用 LocalKnowledgeService
//     的任何类型，也不修改其持久化文件 local_knowledge.json。
//  2. 只用系统框架 Foundation，向量用纯 Swift [Double]，不引入 Accelerate / SPM。
//  3. Swift 5.9 / iOS 17+；不使用 iOS 26 专属 API。
//  4. 所有复杂表达式拆成带显式类型的中间变量，避免 Swift 类型检查超时。
// ============================================================================

// MARK: - 对外数据模型

/// 轻量文档模型。标签 / 来源 / 时间直接随文档 Codable 落盘。
struct KBDocument: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var source: String
    var tags: [String]
    var addedAt: Date
    var isEnabled: Bool
    var chunks: [KBChunk]

    init(
        id: UUID = UUID(),
        name: String,
        source: String = "手动输入",
        tags: [String] = [],
        addedAt: Date = Date(),
        isEnabled: Bool = true,
        chunks: [KBChunk] = []
    ) {
        self.id = id
        self.name = name
        self.source = source
        self.tags = tags
        self.addedAt = addedAt
        self.isEnabled = isEnabled
        self.chunks = chunks
    }
}

/// 轻量切块模型。index 是段序号，offset 是原文字符偏移，用于引用定位。
struct KBChunk: Codable, Identifiable, Hashable {
    let id: UUID
    var index: Int
    var offset: Int
    var text: String

    init(id: UUID = UUID(), index: Int, offset: Int, text: String) {
        self.id = id
        self.index = index
        self.offset = offset
        self.text = text
    }
}

/// 混合检索结果：同时携带两路原始分数、RRF 融合分与引用编号。
struct KBHit: Identifiable {
    let id: UUID
    let document: KBDocument
    let chunk: KBChunk
    let bm25Score: Double
    let vectorScore: Double
    let fusedScore: Double
    let rank: Int

    var citationMark: String { "[\(rank)]" }
    var location: String { "第 \(chunk.index + 1) 段 · 偏移 \(chunk.offset)" }
}

/// 一条可展开引用：来源文档 + 段落定位 + 原文。
struct KBCitation: Identifiable {
    let id: UUID
    let rank: Int
    let documentID: UUID
    let documentName: String
    let source: String
    let chunkIndex: Int
    let offset: Int
    let text: String

    var mark: String { "[\(rank)]" }
    var location: String { "第 \(chunkIndex + 1) 段 · 偏移 \(offset)" }
}

/// 检索模式开关。
enum KBRankMode: String, CaseIterable, Identifiable, Equatable, Hashable {
    case bm25
    case vector
    case hybrid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bm25: return "关键词"
        case .vector: return "语义"
        case .hybrid: return "混合"
        }
    }
}

/// 纯文本切块策略。
enum KBChunkStrategy: Hashable {
    case paragraph(targetChars: Int)      // 按段落聚合，超长段落再定长切
    case fixed(size: Int, overlap: Int)   // 固定长度 + 重叠，优先句末断句

    var label: String {
        switch self {
        case .paragraph: return "按段落"
        case .fixed: return "定长重叠"
        }
    }

    var description: String {
        switch self {
        case .paragraph(let target):
            return "段落优先聚合，目标 \(target) 字；超长段落自动二次切分"
        case .fixed(let size, let overlap):
            return "每块 \(size) 字，重叠 \(overlap) 字，优先在句末断开"
        }
    }
}

// MARK: - 分词（纯 Swift，无 NaturalLanguage 依赖）

/// 简易分词器：ASCII 字母数字成词并小写；中日韩字符取相邻双字gram。
/// 中文单字区分度低，故只输出双字 gram；停用词在输出前过滤。
private enum KBTokenizer {
    static let stopwords: Set<String> = [
        "的", "了", "和", "是", "在", "也", "与", "及", "我", "你", "他", "这", "那", "有", "就", "都", "而",
        "the", "a", "an", "of", "to", "and", "is", "in", "for", "on", "with"
    ]

    static func tokens(_ text: String) -> [String] {
        let chars: [Character] = Array(text)
        var out: [String] = []
        var latin: String = ""
        var cjk: [Character] = []

        func flushLatin() {
            let token: String = latin.lowercased()
            if token.count >= 2, !stopwords.contains(token) { out.append(token) }
            latin = ""
        }

        func flushCJK() {
            if cjk.count == 2 {
                let token: String = String(cjk)
                if !stopwords.contains(token) { out.append(token) }
            }
            cjk = []
        }

        for ch in chars {
            if isLatinWord(ch) {
                flushCJK()
                latin.append(ch)
            } else if isCJK(ch) {
                flushLatin()
                cjk.append(ch)
                if cjk.count >= 2 {
                    // 保留最后一个字作为下一个 gram 的左上下文，形成滑动双字窗口
                    let token: String = String(cjk)
                    if !stopwords.contains(token) { out.append(token) }
                    cjk.removeFirst()
                }
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()
        return out
    }

    private static func isLatinWord(_ ch: Character) -> Bool {
        guard ch.unicodeScalars.count == 1, let scalar = ch.unicodeScalars.first else { return false }
        let v: UInt32 = scalar.value
        let upper: Bool = v >= 65 && v <= 90
        let lower: Bool = v >= 97 && v <= 122
        let digit: Bool = v >= 48 && v <= 57
        return upper || lower || digit
    }

    private static func isCJK(_ ch: Character) -> Bool {
        guard ch.unicodeScalars.count == 1, let scalar = ch.unicodeScalars.first else { return false }
        let v: UInt32 = scalar.value
        let han: Bool = (v >= 0x4E00 && v <= 0x9FFF) || (v >= 0x3400 && v <= 0x4DBF)
        let kana: Bool = v >= 0x3040 && v <= 0x30FF
        return han || kana
    }
}

// MARK: - 纯文本分块

/// 分块构建器：统一分配段序号，避免调用方手工维护 index。
private struct KBChunkBuilder {
    var chunks: [KBChunk] = []

    mutating func append(_ text: String, offset: Int) {
        let chunk: KBChunk = KBChunk(index: chunks.count, offset: offset, text: text)
        chunks.append(chunk)
    }
}

enum KBImportEnhancer {
    /// 按策略把纯文本切成块，并携带原文字符偏移。
    static func makeChunks(_ text: String, strategy: KBChunkStrategy) -> [KBChunk] {
        let cleaned: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }
        switch strategy {
        case .paragraph(let target):
            return paragraphChunks(cleaned, target: target)
        case .fixed(let size, let overlap):
            let pieces: [(text: String, offset: Int)] = fixedSplit(cleaned, size: size, overlap: overlap)
            var builder: KBChunkBuilder = KBChunkBuilder()
            for piece in pieces {
                builder.append(piece.text, offset: piece.offset)
            }
            return builder.chunks
        }
    }

    /// 一步构造文档；空白文本返回 nil。
    static func makeDocument(
        text: String,
        name: String,
        source: String = "纯文本导入",
        tags: [String] = [],
        strategy: KBChunkStrategy = .paragraph(targetChars: 500)
    ) -> KBDocument? {
        let chunks: [KBChunk] = makeChunks(text, strategy: strategy)
        guard !chunks.isEmpty else { return nil }
        let document: KBDocument = KBDocument(
            id: UUID(),
            name: name,
            source: source,
            tags: tags,
            addedAt: Date(),
            isEnabled: true,
            chunks: chunks
        )
        return document
    }

    // MARK: 段落策略

    private static func paragraphChunks(_ text: String, target: Int) -> [KBChunk] {
        let size: Int = max(120, target)
        let overlap: Int = max(0, size / 6)
        let lines: [(text: String, offset: Int)] = splitLines(text)
        var builder: KBChunkBuilder = KBChunkBuilder()
        var buffer: String = ""
        var bufferOffset: Int = 0

        func flushBuffer() {
            if !buffer.isEmpty {
                builder.append(buffer, offset: bufferOffset)
                buffer = ""
            }
        }

        for line in lines {
            if line.text.count > size {
                flushBuffer()
                let pieces: [(text: String, offset: Int)] = fixedSplit(line.text, size: size, overlap: overlap)
                for piece in pieces {
                    builder.append(piece.text, offset: line.offset + piece.offset)
                }
            } else if buffer.isEmpty {
                buffer = line.text
                bufferOffset = line.offset
            } else if buffer.count + line.text.count + 1 <= size {
                buffer = buffer + "\n" + line.text
            } else {
                flushBuffer()
                buffer = line.text
                bufferOffset = line.offset
            }
        }
        flushBuffer()
        return builder.chunks
    }

    private static func splitLines(_ text: String) -> [(text: String, offset: Int)] {
        let chars: [Character] = Array(text)
        var result: [(text: String, offset: Int)] = []
        var i: Int = 0
        while i < chars.count {
            var j: Int = i
            while j < chars.count, chars[j] != "\n", chars[j] != "\r" {
                j += 1
            }
            let line: String = String(chars[i..<j])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty {
                result.append((text: line, offset: i))
            }
            while j < chars.count, chars[j] == "\n" || chars[j] == "\r" {
                j += 1
            }
            i = j
        }
        return result
    }

    // MARK: 定长重叠策略

    private static func fixedSplit(
        _ text: String,
        size: Int,
        overlap: Int
    ) -> [(text: String, offset: Int)] {
        let window: Int = max(32, size)
        let stepBack: Int = max(0, min(overlap, window / 2))
        let chars: [Character] = Array(text)
        guard chars.count > window else { return [(text: text, offset: 0)] }

        var result: [(text: String, offset: Int)] = []
        var start: Int = 0
        while start < chars.count {
            let end: Int = min(start + window, chars.count)
            var slice: [Character] = Array(chars[start..<end])
            if end < chars.count {
                let minCut: Int = window / 2
                var cut: Int = slice.count
                var k: Int = slice.count - 1
                while k >= minCut {
                    if isSentenceBoundary(slice[k]) {
                        cut = k + 1
                        break
                    }
                    k -= 1
                }
                slice = Array(slice[0..<cut])
            }
            let piece: String = String(slice).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty {
                result.append((text: piece, offset: start))
            }
            if end >= chars.count { break }
            let advance: Int = max(1, slice.count - stepBack)
            start += advance
        }
        return result
    }

    private static func isSentenceBoundary(_ ch: Character) -> Bool {
        ch == "\n" || ch == "。" || ch == "！" || ch == "？" || ch == "；" ||
        ch == "." || ch == "!" || ch == "?" || ch == ";"
    }
}

// MARK: - BM25 字面检索

private struct KBPosting {
    let chunkID: UUID
    let tf: Int

    init(chunkID: UUID, tf: Int) {
        self.chunkID = chunkID
        self.tf = tf
    }
}

private struct KBBm25Index {
    private let k1: Double = 1.5
    private let b: Double = 0.75

    private var docLens: [UUID: Int] = [:]
    private var postings: [String: [KBPosting]] = [:]
    private var avgdl: Double = 0

    mutating func rebuild(from documents: [KBDocument]) {
        docLens.removeAll(keepingCapacity: true)
        postings.removeAll(keepingCapacity: true)
        var totalTokens: Int = 0

        for document in documents where document.isEnabled {
            for chunk in document.chunks {
                let terms: [String] = KBTokenizer.tokens(chunk.text)
                docLens[chunk.id] = terms.count
                totalTokens += terms.count

                var freq: [String: Int] = [:]
                for term in terms {
                    let count: Int = freq[term] ?? 0
                    freq[term] = count + 1
                }
                for (term, count) in freq {
                    let posting: KBPosting = KBPosting(chunkID: chunk.id, tf: count)
                    postings[term, default: []].append(posting)
                }
            }
        }

        if docLens.isEmpty {
            avgdl = 0
        } else {
            let total: Double = Double(totalTokens)
            let n: Double = Double(docLens.count)
            avgdl = total / n
        }
    }

    func ranked(query: String, topK: Int) -> [(uuid: UUID, score: Double)] {
        let terms: Set<String> = Set(KBTokenizer.tokens(query))
        let n: Int = docLens.count
        guard !terms.isEmpty, n > 0, avgdl > 0 else { return [] }

        let nD: Double = Double(n)
        var scores: [UUID: Double] = [:]

        for term in terms {
            guard let list: [KBPosting] = postings[term] else { continue }
            let dfD: Double = Double(list.count)
            let idfArg: Double = 1.0 + (nD - dfD + 0.5) / (dfD + 0.5)
            let idf: Double = log(idfArg)

            for posting in list {
                let dl: Double = Double(docLens[posting.chunkID] ?? 0)
                let tf: Double = Double(posting.tf)
                let norm: Double = 1.0 - b + b * dl / avgdl
                let denom: Double = tf + k1 * norm
                let contribution: Double = idf * tf * (k1 + 1.0) / denom
                let current: Double = scores[posting.chunkID] ?? 0.0
                scores[posting.chunkID] = current + contribution
            }
        }

        let pairs: [(uuid: UUID, score: Double)] = scores.map { entry in
            (uuid: entry.key, score: entry.value)
        }
        let ordered: [(uuid: UUID, score: Double)] = pairs.sorted { a, b in
            a.score > b.score
        }
        return Array(ordered.prefix(max(1, topK)))
    }
}

// MARK: - 词频哈希向量（纯 Swift）

/// Feature hashing：token -> FNV-1a -> 桶下标 + 符号；
/// 词频用 1 + log(tf) 抑制高频词；最后 L2 归一化，点积即余弦。
struct KBHashedVectorEncoder {
    let dimension: Int

    init(dimension: Int = 256) {
        self.dimension = max(32, dimension)
    }

    func encode(_ text: String) -> [Double] {
        let terms: [String] = KBTokenizer.tokens(text)
        var freq: [String: Int] = [:]
        for term in terms {
            let count: Int = freq[term] ?? 0
            freq[term] = count + 1
        }

        var vector: [Double] = [Double](repeating: 0.0, count: dimension)
        let dimU: UInt64 = UInt64(dimension)

        for (term, count) in freq {
            let hash: UInt64 = Self.fnv1a(term)
            let bucket: Int = Int(hash % dimU)
            let sign: Double = ((hash >> 32) & 1) == 0 ? 1.0 : -1.0
            let weight: Double = 1.0 + log(Double(count))
            vector[bucket] = vector[bucket] + sign * weight
        }
        return Self.l2normalize(vector)
    }

    static func l2normalize(_ vector: [Double]) -> [Double] {
        var sum: Double = 0.0
        for value in vector { sum += value * value }
        guard sum > 0 else { return vector }
        let inv: Double = 1.0 / sqrt(sum)
        var out: [Double] = []
        out.reserveCapacity(vector.count)
        for value in vector { out.append(value * inv) }
        return out
    }

    private static func fnv1a(_ text: String) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return hash
    }
}

private struct KBVectorIndex {
    private var vectors: [UUID: [Double]] = [:]

    mutating func rebuild(from documents: [KBDocument], encoder: KBHashedVectorEncoder) {
        vectors.removeAll(keepingCapacity: true)
        for document in documents where document.isEnabled {
            for chunk in document.chunks {
                vectors[chunk.id] = encoder.encode(chunk.text)
            }
        }
    }

    func ranked(queryVector: [Double], topK: Int) -> [(uuid: UUID, score: Double)] {
        guard !queryVector.isEmpty, !vectors.isEmpty else { return [] }
        var scored: [(uuid: UUID, score: Double)] = []
        scored.reserveCapacity(vectors.count)

        for (uuid, vec) in vectors {
            let score: Double = Self.dot(queryVector, vec)
            if score > 0 {
                scored.append((uuid: uuid, score: score))
            }
        }
        let ordered: [(uuid: UUID, score: Double)] = scored.sorted { a, b in
            a.score > b.score
        }
        return Array(ordered.prefix(max(1, topK)))
    }

    private static func dot(_ a: [Double], _ b: [Double]) -> Double {
        let count: Int = min(a.count, b.count)
        guard count > 0 else { return 0.0 }
        var sum: Double = 0.0
        for i in 0..<count {
            sum += a[i] * b[i]
        }
        return sum
    }
}

// MARK: - 元数据持久化（独立 JSON，不污染知识库主文件）

struct KBMetaRecord: Codable, Identifiable {
    let documentID: UUID
    var tags: [String]
    var source: String
    var addedAt: Date
    var note: String

    var id: UUID { documentID }

    init(documentID: UUID, tags: [String], source: String, addedAt: Date, note: String = "") {
        self.documentID = documentID
        self.tags = tags
        self.source = source
        self.addedAt = addedAt
        self.note = note
    }
}

@MainActor
final class KBMetadataStore: ObservableObject {
    static let shared = KBMetadataStore()

    @Published private(set) var records: [KBMetaRecord] = []

    private let storageURL: URL = {
        let dir: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("kb_boost_metadata.json")
    }()

    private init() { load() }

    func record(for documentID: UUID) -> KBMetaRecord? {
        records.first { $0.documentID == documentID }
    }

    func upsert(documentID: UUID, tags: [String], source: String, addedAt: Date, note: String = "") {
        let record: KBMetaRecord = KBMetaRecord(
            documentID: documentID,
            tags: tags,
            source: source,
            addedAt: addedAt,
            note: note
        )
        if let index: Int = records.firstIndex(where: { $0.documentID == documentID }) {
            records[index] = record
        } else {
            records.append(record)
        }
        save()
    }

    func setTags(_ tags: [String], for documentID: UUID) {
        let cleaned: [String] = tags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var existing: KBMetaRecord = record(for: documentID) ?? KBMetaRecord(
            documentID: documentID,
            tags: [],
            source: "",
            addedAt: Date(),
            note: ""
        )
        existing.tags = cleaned
        upsert(
            documentID: existing.documentID,
            tags: existing.tags,
            source: existing.source,
            addedAt: existing.addedAt,
            note: existing.note
        )
    }

    func allTags() -> [String] {
        var set: Set<String> = []
        for record in records {
            for tag in record.tags { set.insert(tag) }
        }
        return set.sorted()
    }

    func purge(documentID: UUID) {
        records.removeAll { $0.documentID == documentID }
        save()
    }

    private func save() {
        guard let data: Data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }

    private func load() {
        guard let data: Data = try? Data(contentsOf: storageURL),
              let decoded: [KBMetaRecord] = try? JSONDecoder().decode([KBMetaRecord].self, from: data)
        else { return }
        records = decoded
    }
}

// MARK: - 混合检索服务

@MainActor
final class HybridKnowledgeService: ObservableObject {
    static let shared = HybridKnowledgeService()

    @Published private(set) var documents: [KBDocument] = []
    @Published private(set) var mode: KBRankMode = .hybrid
    @Published private(set) var lastHits: [KBHit] = []
    @Published private(set) var lastCitations: [KBCitation] = []

    private let encoder: KBHashedVectorEncoder = KBHashedVectorEncoder(dimension: 256)
    private var bm25Index: KBBm25Index = KBBm25Index()
    private var vectorIndex: KBVectorIndex = KBVectorIndex()

    private let storageURL: URL = {
        let dir: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("kb_boost_documents.json")
    }()

    private init() { load() }

    // MARK: 文档管理

    @discardableResult
    func add(_ document: KBDocument) -> KBDocument {
        documents.append(document)
        commit()
        KBMetadataStore.shared.upsert(
            documentID: document.id,
            tags: document.tags,
            source: document.source,
            addedAt: document.addedAt,
            note: ""
        )
        return document
    }

    @discardableResult
    func addText(
        _ text: String,
        name: String = "纯文本",
        source: String = "手动输入",
        tags: [String] = [],
        strategy: KBChunkStrategy = .paragraph(targetChars: 500)
    ) -> KBDocument? {
        guard let document: KBDocument = KBImportEnhancer.makeDocument(
            text: text,
            name: name,
            source: source,
            tags: tags,
            strategy: strategy
        ) else { return nil }
        return add(document)
    }

    func setEnabled(_ id: UUID, _ enabled: Bool) {
        guard let index: Int = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[index].isEnabled = enabled
        commit()
    }

    func setTags(_ tags: [String], for id: UUID) {
        guard let index: Int = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[index].tags = tags
        KBMetadataStore.shared.setTags(tags, for: id)
        commit()
    }

    func delete(_ id: UUID) {
        documents.removeAll { $0.id == id }
        KBMetadataStore.shared.purge(documentID: id)
        commit()
    }

    func delete(at offsets: IndexSet) {
        let ids: [UUID] = offsets.compactMap { index in
            documents.indices.contains(index) ? documents[index].id : nil
        }
        guard !ids.isEmpty else { return }
        for id in ids { KBMetadataStore.shared.purge(documentID: id) }
        documents.removeAll { ids.contains($0.id) }
        commit()
    }

    func clear() {
        for document in documents { KBMetadataStore.shared.purge(documentID: document.id) }
        documents.removeAll()
        commit()
    }

    func setMode(_ newMode: KBRankMode) { mode = newMode }

    /// 文档内容变化后手动重建索引。
    func refresh() {
        bm25Index.rebuild(from: documents)
        vectorIndex.rebuild(from: documents, encoder: encoder)
    }

    // MARK: 检索

    @discardableResult
    func search(_ query: String, topK: Int = 8, mode overrideMode: KBRankMode? = nil) -> [KBHit] {
        let activeMode: KBRankMode = overrideMode ?? mode
        let k: Int = max(1, min(topK, 50))
        let text: String = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            lastHits = []
            lastCitations = []
            return []
        }
        refreshIfNeeded()

        let recall: Int = max(k * 3, 24)
        let bm25List: [(uuid: UUID, score: Double)] = bm25Index.ranked(query: text, topK: recall)
        let queryVector: [Double] = encoder.encode(text)
        let vectorList: [(uuid: UUID, score: Double)] = vectorIndex.ranked(queryVector: queryVector, topK: recall)

        let fused: [(uuid: UUID, score: Double)]
        switch activeMode {
        case .bm25:
            fused = Array(bm25List.prefix(k))
        case .vector:
            fused = Array(vectorList.prefix(k))
        case .hybrid:
            fused = Self.reciprocalRankFusion(bm25: bm25List, vector: vectorList, topK: k)
        }

        guard !fused.isEmpty else {
            lastHits = []
            lastCitations = []
            return []
        }

        var lookup: [UUID: (document: KBDocument, chunk: KBChunk)] = [:]
        for document in documents where document.isEnabled {
            for chunk in document.chunks {
                lookup[chunk.id] = (document, chunk)
            }
        }
        var bm25Map: [UUID: Double] = [:]
        for item in bm25List { bm25Map[item.uuid] = item.score }
        var vectorMap: [UUID: Double] = [:]
        for item in vectorList { vectorMap[item.uuid] = item.score }

        var hits: [KBHit] = []
        var seenText: Set<String> = []
        var perDocument: [UUID: Int] = [:]

        for item in fused {
            guard let pair = lookup[item.uuid] else { continue }
            let used: Int = perDocument[pair.document.id] ?? 0
            if used >= 2 { continue }
            let dedupKey: String = String(pair.chunk.text.prefix(80))
            guard seenText.insert(dedupKey).inserted else { continue }
            perDocument[pair.document.id] = used + 1

            let hit: KBHit = KBHit(
                id: item.uuid,
                document: pair.document,
                chunk: pair.chunk,
                bm25Score: bm25Map[item.uuid] ?? 0.0,
                vectorScore: vectorMap[item.uuid] ?? 0.0,
                fusedScore: item.score,
                rank: hits.count + 1
            )
            hits.append(hit)
            if hits.count >= k { break }
        }

        lastHits = hits
        lastCitations = citations(from: hits)
        return hits
    }

    /// 生成可直接拼到 system prompt 的参考资料块，编号与 lastCitations 一致。
    @discardableResult
    func citationBlock(hits: [KBHit], maxChars: Int = 3000) -> String {
        var lines: [String] = []
        var used: [UUID: Int] = [:]
        var cited: [KBCitation] = []
        var total: Int = 0

        for hit in hits {
            let count: Int = used[hit.document.id] ?? 0
            if count >= 2 { continue }
            let line: String = "\(hit.citationMark) \(hit.document.name)（\(hit.location)）：\(hit.chunk.text)"
            if total + line.count > maxChars { break }
            used[hit.document.id] = count + 1
            lines.append(line)
            total += line.count

            let citation: KBCitation = KBCitation(
                id: hit.id,
                rank: hit.rank,
                documentID: hit.document.id,
                documentName: hit.document.name,
                source: hit.document.source,
                chunkIndex: hit.chunk.index,
                offset: hit.chunk.offset,
                text: hit.chunk.text
            )
            cited.append(citation)
        }
        lastCitations = cited
        guard !lines.isEmpty else { return "" }
        let header: String = "\n【参考资料 · 仅据此回答并标注[编号]；与问题无关则忽略】\n"
        return header + lines.joined(separator: "\n")
    }

    // MARK: 内部实现

    /// 索引为空但文档非空时补齐构建（首次使用或反序列化后）。
    private func refreshIfNeeded() {
        let hasEnabled: Bool = documents.contains { $0.isEnabled }
        if hasEnabled && lastIndexSignature != signature() {
            refresh()
            lastIndexSignature = signature()
        }
    }

    private var lastIndexSignature: String = ""

    private func signature() -> String {
        var parts: [String] = []
        for document in documents where document.isEnabled {
            for chunk in document.chunks {
                parts.append(chunk.id.uuidString)
            }
        }
        return parts.joined(separator: ",")
    }

    private func citations(from hits: [KBHit]) -> [KBCitation] {
        var result: [KBCitation] = []
        for hit in hits {
            let citation: KBCitation = KBCitation(
                id: hit.id,
                rank: hit.rank,
                documentID: hit.document.id,
                documentName: hit.document.name,
                source: hit.document.source,
                chunkIndex: hit.chunk.index,
                offset: hit.chunk.offset,
                text: hit.chunk.text
            )
            result.append(citation)
        }
        return result
    }

    /// RRF(d) = Σ 1 / (60 + rank_i(d))，只依赖排名，天然免疫两路分数尺度差异。
    private static func reciprocalRankFusion(
        bm25: [(uuid: UUID, score: Double)],
        vector: [(uuid: UUID, score: Double)],
        topK: Int
    ) -> [(uuid: UUID, score: Double)] {
        let constant: Double = 60.0
        var fused: [UUID: Double] = [:]

        for (offset, item) in bm25.enumerated() {
            let rank: Double = Double(offset + 1)
            let contribution: Double = 1.0 / (constant + rank)
            fused[item.uuid, default: 0.0] += contribution
        }
        for (offset, item) in vector.enumerated() {
            let rank: Double = Double(offset + 1)
            let contribution: Double = 1.0 / (constant + rank)
            fused[item.uuid, default: 0.0] += contribution
        }

        let pairs: [(uuid: UUID, score: Double)] = fused.map { entry in
            (uuid: entry.key, score: entry.value)
        }
        let ordered: [(uuid: UUID, score: Double)] = pairs.sorted { a, b in
            a.score > b.score
        }
        return Array(ordered.prefix(max(1, topK)))
    }

    // MARK: 持久化

    private func commit() {
        lastIndexSignature = ""
        refresh()
        lastIndexSignature = signature()
        save()
    }

    private func save() {
        guard let data: Data = try? JSONEncoder().encode(documents) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }

    private func load() {
        guard let data: Data = try? Data(contentsOf: storageURL),
              let decoded: [KBDocument] = try? JSONDecoder().decode([KBDocument].self, from: data)
        else { return }
        documents = decoded
        refresh()
        lastIndexSignature = signature()
    }
}
