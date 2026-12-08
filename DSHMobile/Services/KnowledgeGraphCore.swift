import Foundation
import CoreGraphics
import NaturalLanguage

// ============================================================================
// KnowledgeGraphCore.swift
// 轻量知识图谱：从 LocalKnowledgeService 的文档中抽取实体与关系，
// 在 SwiftUI Canvas 上以力导向图呈现，点击节点可溯源到原文片段。
//
// 设计原则：
//  1. 只读接入：仅消费 KnowledgeDocument / KnowledgeChunk，不修改服务、不写
//     local_knowledge.json；图谱本身是内存派生数据，可随时重建。
//  2. 全部类型加 KG 前缀，与已有 KnowledgeHit / KBHit 等类型零冲突。
//  3. Swift 5.9 / iOS 17+；只用 Foundation / CoreGraphics / NaturalLanguage，
//     不调用任何 iOS 26 API，无第三方库。
//  4. 所有重计算拆成带显式类型标注的中间变量，规避 Swift 类型检查超时。
//  5. 实体识别为「规则 + 词频」的轻量启发式（非完整 NER），关系为
//     「句内 cues 三元组 + 块内共现」两类，结果稳定可复现。
// ============================================================================

// MARK: - 对外数据模型

/// 节点类型。仅用于着色与图例，不影响检索逻辑。
enum KGEntityKind: String, Codable, CaseIterable, Identifiable {
    case concept
    case person
    case organization
    case location

    var id: String { rawValue }

    var label: String {
        switch self {
        case .concept: return "概念"
        case .person: return "人物"
        case .organization: return "组织"
        case .location: return "地点"
        }
    }
}

/// 一条可溯源的原文引用。id 即 chunk.id，保证同一块只出现一条。
struct KGSourceRef: Identifiable, Hashable {
    let id: UUID
    let documentID: UUID
    let documentName: String
    let chunkIndex: Int
    let offset: Int
    let text: String

    var location: String { "第 \(chunkIndex + 1) 段 · 偏移 \(offset)" }
}

/// 图谱节点。id 为规范化词形，weight 为出现的文档块数量。
struct KGNode: Identifiable, Hashable {
    let id: String
    let label: String
    let kind: KGEntityKind
    var weight: Int
    var sources: [KGSourceRef]

    var radius: CGFloat {
        let base: CGFloat = 9
        let extra: CGFloat = min(9, CGFloat(weight) * 1.4)
        return base + extra
    }
}

/// 图谱边。relation 为 "共现" 或抽取出的关系词（如 "是"、"位于"）。
struct KGEdge: Identifiable, Hashable {
    let id: String
    let sourceID: String
    let targetID: String
    let relation: String
    let directed: Bool
    var weight: Int
    var documentIDs: [UUID]

    var lineWidth: CGFloat { min(4.2, 0.9 + CGFloat(weight) * 0.55) }
}

/// 一次构建的完整图谱快照。
struct KGGraph: Identifiable {
    let id: UUID
    var nodes: [KGNode]
    var edges: [KGEdge]
    var documentCount: Int
    var chunkCount: Int
    var builtAt: Date

    init(
        id: UUID = UUID(),
        nodes: [KGNode] = [],
        edges: [KGEdge] = [],
        documentCount: Int = 0,
        chunkCount: Int = 0,
        builtAt: Date = Date()
    ) {
        self.id = id
        self.nodes = nodes
        self.edges = edges
        self.documentCount = documentCount
        self.chunkCount = chunkCount
        self.builtAt = builtAt
    }

    var isEmpty: Bool { nodes.isEmpty }
}

// MARK: - 文本分析（纯系统框架，确定性输出）

private enum KGTextAnalyzer {
    static let stopwords: Set<String> = [
        "的", "了", "和", "是", "在", "也", "与", "及", "我", "你", "他", "她", "它",
        "这", "那", "有", "就", "都", "而", "被", "把", "从", "对", "为", "以", "等",
        "一个", "一种", "可以", "通过", "使用", "进行", "我们", "你们", "他们", "以及",
        "the", "and", "for", "with", "that", "this", "from", "are", "was", "were"
    ]

    private static let organizationSuffixes: [String] = [
        "公司", "集团", "大学", "学院", "机构", "实验室", "研究院", "协会", "部门", "团队",
        "中心", "工厂", "银行", "医院", "inc", "ltd", "corp", "university", "institute", "lab"
    ]

    private static let locationSuffixes: [String] = [
        "省", "市", "县", "区", "国", "州", "岛", "山", "河", "海", "湖", "广场", "公园"
    ]

    private static let personCues: [String] = [
        "先生", "女士", "教授", "博士", "工程师", "总监", "经理"
    ]

    /// 规范化词形：去首尾标点/空白并小写，中文不受影响。
    static func normalize(_ token: String) -> String {
        let trimmed: String = token.trimmingCharacters(in: .punctuationCharacters)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.lowercased()
    }

    /// 用 NLTokenizer 取词（与 LocalKnowledgeService 的分词方式一致），过滤停用词与噪声。
    static func keywords(_ text: String, limit: Int = 14) -> [String] {
        let tokenizer: NLTokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(.simplifiedChinese)

        var ordered: [String] = []
        var seen: Set<String> = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let raw: String = String(text[range])
            let cleaned: String = raw.trimmingCharacters(in: .punctuationCharacters)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleaned.count >= 2 else { return true }
            guard !stopwords.contains(cleaned) else { return true }
            guard !cleaned.allSatisfy({ $0.isNumber }) else { return true }
            guard cleaned.contains(where: { $0.isLetter }) else { return true }
            let key: String = normalize(cleaned)
            guard seen.insert(key).inserted else { return true }
            ordered.append(key)
            return ordered.count < limit
        }
        return ordered
    }

    /// 按句末标点切句，供关系抽取使用。
    static func sentences(_ text: String) -> [String] {
        let chars: [Character] = Array(text)
        var result: [String] = []
        var buffer: String = ""
        for ch in chars {
            buffer.append(ch)
            if ch == "。" || ch == "！" || ch == "？" || ch == "；" ||
               ch == "." || ch == "!" || ch == "?" || ch == ";" || ch == "\n" {
                let piece: String = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if piece.count >= 4 { result.append(piece) }
                buffer = ""
            }
        }
        let tail: String = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if tail.count >= 4 { result.append(tail) }
        return Array(result.prefix(24))
    }

    /// 启发式实体分类：组织 > 地点 > 人物 > 概念。
    static func classify(_ token: String, context: String) -> KGEntityKind {
        let lowered: String = token.lowercased()
        for suffix in organizationSuffixes where lowered.contains(suffix) {
            return .organization
        }
        for suffix in locationSuffixes where token.hasSuffix(suffix) {
            return .location
        }
        let hanOnly: Bool = token.unicodeScalars.allSatisfy { scalar in
            scalar.value >= 0x4E00 && scalar.value <= 0x9FFF
        }
        let isShortHan: Bool = token.count >= 2 && token.count <= 3 && hanOnly
        if isShortHan {
            for cue in personCues {
                guard let range: Range<String.Index> = context.range(of: cue) else { continue }
                let preceding: String = String(context[..<range.lowerBound])
                if preceding.hasSuffix(token) { return .person }
            }
        }
        return .concept
    }
}

/// 句内抽取的三元组，关系词为触发该抽取的 cue。
private struct KGTriple {
    let head: String
    let relation: String
    let tail: String

    init(head: String, relation: String, tail: String) {
        self.head = head
        self.relation = relation
        self.tail = tail
    }
}

// MARK: - 图谱构建（可在后台线程执行）

enum KGGraphBuilder {
    /// 兜底文档 id，保证共现边的溯源字段稳定可复现。
    private static let emptyDocumentID: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    private static let relationCues: [String] = [
        "属于", "位于", "用于", "包含", "包括", "提供", "依赖", "基于", "连接", "支持", "导致", "是"
    ]

    /// 从文档快照构建图谱。maxNodes 控制规模，maxChunks 控制耗时上限。
    /// 所有中间变量显式标注类型，避免编译器类型检查超时。
    static func build(
        from documents: [KnowledgeDocument],
        maxNodes: Int = 48,
        maxChunks: Int = 400
    ) -> KGGraph {
        let nodeLimit: Int = max(6, min(120, maxNodes))
        let chunkLimit: Int = max(20, min(1200, maxChunks))

        var frequency: [String: Int] = [:]
        var kinds: [String: KGEntityKind] = [:]
        var sources: [String: [KGSourceRef]] = [:]
        var cooccurrence: [String: Int] = [:]
        var triples: [KGTriple] = []
        var usedChunks: Int = 0

        for document in documents where document.isEnabled {
            for chunk in document.chunks {
                guard usedChunks < chunkLimit else { break }
                usedChunks += 1

                let words: [String] = KGTextAnalyzer.keywords(chunk.text)
                var seenInChunk: Set<String> = []
                var uniqueWords: [String] = []
                for word in words {
                    if seenInChunk.insert(word).inserted { uniqueWords.append(word) }
                }

                let reference: KGSourceRef = KGSourceRef(
                    id: chunk.id,
                    documentID: document.id,
                    documentName: document.name,
                    chunkIndex: chunk.index,
                    offset: chunk.offset,
                    text: chunk.text
                )

                // 每块内每个词只计一次权重，避免长块刷分。
                for word in uniqueWords {
                    let count: Int = frequency[word] ?? 0
                    frequency[word] = count + 1
                    let detected: KGEntityKind = KGTextAnalyzer.classify(word, context: chunk.text)
                    if let existing: KGEntityKind = kinds[word] {
                        if kindRank(detected) > kindRank(existing) { kinds[word] = detected }
                    } else {
                        kinds[word] = detected
                    }
                    var list: [KGSourceRef] = sources[word] ?? []
                    if list.count < 6 { list.append(reference) }
                    sources[word] = list
                }

                // 块内共现：无序词对，权重按共现块数累加。
                if uniqueWords.count > 1 {
                    for i in 0..<(uniqueWords.count - 1) {
                        for j in (i + 1)..<uniqueWords.count {
                            let left: String = uniqueWords[i]
                            let right: String = uniqueWords[j]
                            let key: String = left < right ? left + "|" + right : right + "|" + left
                            let count: Int = cooccurrence[key] ?? 0
                            cooccurrence[key] = count + 1
                        }
                    }
                }

                // 句内关系抽取：每句最多一条，每块最多三条。
                let sentences: [String] = KGTextAnalyzer.sentences(chunk.text)
                var tripleCount: Int = 0
                for sentence in sentences {
                    guard tripleCount < 3 else { break }
                    if let triple: KGTriple = extractTriple(from: sentence) {
                        triples.append(triple)
                        tripleCount += 1
                    }
                }
            }
        }

        // 取权重最高的节点；同权重按 id 字典序，保证每次构建结果一致。
        let orderedWords: [String] = frequency.keys.sorted { left, right in
            let lc: Int = frequency[left] ?? 0
            let rc: Int = frequency[right] ?? 0
            if lc != rc { return lc > rc }
            return left < right
        }
        let keptWords: [String] = Array(orderedWords.prefix(nodeLimit))
        let keptSet: Set<String> = Set(keptWords)

        let nodes: [KGNode] = keptWords.map { word in
            KGNode(
                id: word,
                label: word,
                kind: kinds[word] ?? .concept,
                weight: frequency[word] ?? 1,
                sources: sources[word] ?? []
            )
        }

        var edges: [KGEdge] = []
        var merged: [String: KGEdge] = [:]

        func addEdge(sourceID: String, targetID: String, relation: String, directed: Bool, documentID: UUID) {
            guard sourceID != targetID else { return }
            guard keptSet.contains(sourceID), keptSet.contains(targetID) else { return }
            let normalizedPair: String = directed
                ? sourceID + ">" + targetID + "#" + relation
                : (sourceID < targetID ? sourceID + "|" + targetID : targetID + "|" + sourceID) + "#" + relation
            if let existing: KGEdge = merged[normalizedPair] {
                var updated: KGEdge = existing
                updated.weight += 1
                if !updated.documentIDs.contains(documentID) { updated.documentIDs.append(documentID) }
                merged[normalizedPair] = updated
            } else {
                let edge: KGEdge = KGEdge(
                    id: normalizedPair,
                    sourceID: sourceID,
                    targetID: targetID,
                    relation: relation,
                    directed: directed,
                    weight: 1,
                    documentIDs: [documentID]
                )
                merged[normalizedPair] = edge
            }
        }

        // 共现边：取回每个词对涉及的代表文档 id。
        var pairDocument: [String: UUID] = [:]
        var scannedChunks: Int = 0
        for document in documents where document.isEnabled {
            for chunk in document.chunks {
                guard scannedChunks < chunkLimit else { break }
                scannedChunks += 1
                let words: [String] = KGTextAnalyzer.keywords(chunk.text, limit: 14)
                var seen: Set<String> = []
                var unique: [String] = []
                for word in words {
                    if seen.insert(word).inserted { unique.append(word) }
                }
                if unique.count > 1 {
                    for i in 0..<(unique.count - 1) {
                        for j in (i + 1)..<unique.count {
                            let left: String = unique[i]
                            let right: String = unique[j]
                            let key: String = left < right ? left + "|" + right : right + "|" + left
                            if pairDocument[key] == nil { pairDocument[key] = document.id }
                        }
                    }
                }
            }
        }
        for (key, count) in cooccurrence {
            let parts: [String] = key.components(separatedBy: "|")
            guard parts.count == 2 else { continue }
            let documentID: UUID = pairDocument[key] ?? KGGraphBuilder.emptyDocumentID
            addEdge(sourceID: parts[0], targetID: parts[1], relation: "共现", directed: false, documentID: documentID)
        }

        // 三元组边：有向，关系词为 cue。
        for triple in triples {
            for reference in sources[triple.head] ?? [] {
                addEdge(
                    sourceID: triple.head,
                    targetID: triple.tail,
                    relation: triple.relation,
                    directed: true,
                    documentID: reference.documentID
                )
                break
            }
        }

        // 共现权重由 addEdge 逐块累加不可行（上方只累加一次键），这里按 cooccurrence 覆盖。
        for (key, count) in cooccurrence {
            let edgeID: String = key + "#共现"
            guard var edge: KGEdge = merged[edgeID] else { continue }
            edge.weight = count
            merged[edgeID] = edge
        }

        edges = merged.values.sorted { left, right in
            if left.weight != right.weight { return left.weight > right.weight }
            return left.id < right.id
        }
        let edgeLimit: Int = nodeLimit * 3
        edges = Array(edges.prefix(edgeLimit))

        return KGGraph(
            nodes: nodes,
            edges: edges,
            documentCount: documents.filter { $0.isEnabled }.count,
            chunkCount: usedChunks,
            builtAt: Date()
        )
    }

    private static func kindRank(_ kind: KGEntityKind) -> Int {
        switch kind {
        case .concept: return 0
        case .person: return 1
        case .location: return 2
        case .organization: return 3
        }
    }

    /// 在句中找 cue，取两侧最靠近 cue 的关键词作为 head / tail。
    private static func extractTriple(from sentence: String) -> KGTriple? {
        for cue in relationCues {
            guard let range: Range<String.Index> = sentence.range(of: cue) else { continue }
            let leftText: String = String(sentence[..<range.lowerBound])
            let rightText: String = String(sentence[range.upperBound...])
            let leftWords: [String] = KGTextAnalyzer.keywords(leftText, limit: 8)
            let rightWords: [String] = KGTextAnalyzer.keywords(rightText, limit: 8)
            guard let head: String = leftWords.last, let tail: String = rightWords.first else { continue }
            guard head != tail else { continue }
            return KGTriple(head: head, relation: cue, tail: tail)
        }
        return nil
    }
}

// MARK: - 确定性力导向布局

/// 布局结果随图快照一起缓存，避免 SwiftUI 每次重绘都重算。
struct KGLayoutResult {
    let graphID: UUID
    let size: CGSize
    let positions: [String: CGPoint]
}

enum KGForceLayout {
    /// Fruchterman-Reingold 风格的简化迭代：斥力 + 弹簧引力 + 向心力 + 降温限幅。
    /// 初始位置按索引圆周分布，不引入随机数，结果可复现。
    static func compute(nodes: [KGNode], edges: [KGEdge], in size: CGSize, iterations: Int = 140) -> [String: CGPoint] {
        let count: Int = nodes.count
        guard count > 0 else { return [:] }

        let width: CGFloat = max(320, size.width)
        let height: CGFloat = max(320, size.height)
        let center: CGPoint = CGPoint(x: width / 2, y: height / 2)
        let area: CGFloat = width * height
        let ideal: CGFloat = sqrt(area / CGFloat(count)) * 0.55
        let stepCount: Int = max(20, min(220, iterations))

        var positions: [String: CGPoint] = [:]
        for (index, node) in nodes.enumerated() {
            let angle: CGFloat = CGFloat(index) / CGFloat(count) * CGFloat.pi * 2
            let wave: CGFloat = 0.68 + 0.32 * CGFloat(index % 5) / 4
            let radius: CGFloat = min(width, height) * 0.33 * wave
            let x: CGFloat = center.x + cos(angle) * radius
            let y: CGFloat = center.y + sin(angle) * radius
            positions[node.id] = CGPoint(x: x, y: y)
        }

        for step in 0..<stepCount {
            let progress: CGFloat = CGFloat(step) / CGFloat(stepCount)
            let temperature: CGFloat = max(2, min(width, height) * 0.16) * (1 - progress)
            var displacement: [String: CGPoint] = [:]
            for node in nodes { displacement[node.id] = .zero }

            // 斥力：所有节点两两相斥。
            for i in 0..<count {
                for j in (i + 1)..<count {
                    let leftID: String = nodes[i].id
                    let rightID: String = nodes[j].id
                    guard let leftPoint: CGPoint = positions[leftID] else { continue }
                    guard let rightPoint: CGPoint = positions[rightID] else { continue }
                    let dx: CGFloat = leftPoint.x - rightPoint.x
                    let dy: CGFloat = leftPoint.y - rightPoint.y
                    let distanceSquared: CGFloat = dx * dx + dy * dy + 1
                    let distance: CGFloat = sqrt(distanceSquared)
                    let magnitude: CGFloat = ideal * ideal / distanceSquared
                    let ux: CGFloat = dx / distance
                    let uy: CGFloat = dy / distance
                    let leftDelta: CGPoint = displacement[leftID] ?? .zero
                    let rightDelta: CGPoint = displacement[rightID] ?? .zero
                    displacement[leftID] = CGPoint(x: leftDelta.x + ux * magnitude, y: leftDelta.y + uy * magnitude)
                    displacement[rightID] = CGPoint(x: rightDelta.x - ux * magnitude, y: rightDelta.y - uy * magnitude)
                }
            }

            // 引力：边两端相互靠近，权重越高拉力越大。
            for edge in edges {
                guard let sourcePoint: CGPoint = positions[edge.sourceID] else { continue }
                guard let targetPoint: CGPoint = positions[edge.targetID] else { continue }
                let dx: CGFloat = targetPoint.x - sourcePoint.x
                let dy: CGFloat = targetPoint.y - sourcePoint.y
                let distance: CGFloat = max(1, sqrt(dx * dx + dy * dy))
                let strength: CGFloat = min(distance * distance / ideal, ideal * 4)
                let weightFactor: CGFloat = min(2.4, 0.9 + CGFloat(edge.weight) * 0.22)
                let ux: CGFloat = dx / distance
                let uy: CGFloat = dy / distance
                let sourceDelta: CGPoint = displacement[edge.sourceID] ?? .zero
                let targetDelta: CGPoint = displacement[edge.targetID] ?? .zero
                displacement[edge.sourceID] = CGPoint(
                    x: sourceDelta.x + ux * strength * weightFactor,
                    y: sourceDelta.y + uy * strength * weightFactor
                )
                displacement[edge.targetID] = CGPoint(
                    x: targetDelta.x - ux * strength * weightFactor,
                    y: targetDelta.y - uy * strength * weightFactor
                )
            }

            // 向心力 + 限幅 + 边界收敛。
            for node in nodes {
                guard let point: CGPoint = positions[node.id] else { continue }
                guard let delta: CGPoint = displacement[node.id] else { continue }
                let pullX: CGFloat = (center.x - point.x) * 0.012
                let pullY: CGFloat = (center.y - point.y) * 0.012
                let vx: CGFloat = delta.x + pullX
                let vy: CGFloat = delta.y + pullY
                let length: CGFloat = max(1, sqrt(vx * vx + vy * vy))
                let limited: CGFloat = min(length, temperature)
                let nextX: CGFloat = point.x + vx / length * limited
                let nextY: CGFloat = point.y + vy / length * limited
                positions[node.id] = CGPoint(
                    x: min(width - 30, max(30, nextX)),
                    y: min(height - 30, max(30, nextY))
                )
            }
        }
        return positions
    }
}

// MARK: - 图谱服务（主线程状态 + 后台构建）

@MainActor
final class KnowledgeGraphStore: ObservableObject {
    static let shared: KnowledgeGraphStore = KnowledgeGraphStore()

    @Published private(set) var graph: KGGraph = KGGraph()
    @Published private(set) var isBuilding: Bool = false
    @Published private(set) var lastMessage: String = ""
    @Published var selectedNodeID: String?
    @Published var maxNodes: Int = 48

    private init() {}

    /// 从文档快照重建图谱。构建过程在后台线程，结果回主线程发布。
    func rebuild(from documents: [KnowledgeDocument]) async {
        let enabled: [KnowledgeDocument] = documents.filter { $0.isEnabled }
        guard !enabled.isEmpty else {
            graph = KGGraph()
            selectedNodeID = nil
            lastMessage = "知识库中没有启用的文档"
            return
        }

        isBuilding = true
        let snapshot: [KnowledgeDocument] = enabled
        let limit: Int = maxNodes
        let result: KGGraph = await Task.detached(priority: .userInitiated) {
            KGGraphBuilder.build(from: snapshot, maxNodes: limit)
        }.value

        graph = result
        isBuilding = false
        lastMessage = "已抽取 \(result.nodes.count) 个节点 / \(result.edges.count) 条关系"

        if let selected: String = selectedNodeID,
           !result.nodes.contains(where: { $0.id == selected }) {
            selectedNodeID = nil
        }
    }

    func node(with id: String) -> KGNode? {
        graph.nodes.first { $0.id == id }
    }

    /// 与某节点相连的边，按权重降序，便于详情面板展示。
    func edges(connectedTo id: String) -> [KGEdge] {
        let related: [KGEdge] = graph.edges.filter { $0.sourceID == id || $0.targetID == id }
        return related.sorted { left, right in
            if left.weight != right.weight { return left.weight > right.weight }
            return left.id < right.id
        }
    }

    /// 节点的邻居及其连接关系。
    func neighbors(of id: String) -> [(node: KGNode, edge: KGEdge)] {
        var result: [(node: KGNode, edge: KGEdge)] = []
        for edge in edges(connectedTo: id) {
            let otherID: String = edge.sourceID == id ? edge.targetID : edge.sourceID
            guard let node: KGNode = node(with: otherID) else { continue }
            result.append((node: node, edge: edge))
        }
        return result
    }
}
