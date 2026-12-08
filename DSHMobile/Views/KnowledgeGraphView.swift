import SwiftUI
import CoreGraphics

// ============================================================================
// KnowledgeGraphView.swift
// 知识图谱可视化宿主 + Canvas 力导向图 + 节点溯源详情。
// 依赖 KnowledgeGraphCore.swift 与工程已有的 LocalKnowledgeService.swift。
// Swift 5.9 / iOS 17+；仅 SwiftUI / CoreGraphics / Foundation。
// 每个区域拆成独立小 View / 小函数，避免 SwiftUI 类型检查超时。
// Canvas 绘制交给非隔离的 KGGraphRenderer，避免主线程隔离与类型检查问题。
// ============================================================================

@MainActor
struct KnowledgeGraphView: View {
    @ObservedObject private var kb = LocalKnowledgeService.shared
    @ObservedObject private var store = KnowledgeGraphStore.shared

    private var documentsSignature: String {
        var parts: [String] = []
        for document in kb.documents {
            let flag: String = document.isEnabled ? "1" : "0"
            parts.append(document.id.uuidString + "-" + flag + "-" + String(document.chunks.count))
        }
        return parts.joined(separator: ",")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                KGGraphSummaryBar(
                    graph: store.graph,
                    isBuilding: store.isBuilding,
                    message: store.lastMessage
                )
                KGGraphCanvas(graph: store.graph, store: store)
                Divider()
                detailArea()
            }
            .navigationTitle("知识图谱")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        ForEach([24, 48, 72], id: \.self) { limit in
                            Button("\(limit) 节点") { store.maxNodes = limit }
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await store.rebuild(from: kb.documents) }
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .disabled(store.isBuilding)
                }
            }
            .task(id: documentsSignature) {
                await store.rebuild(from: kb.documents)
            }
            .onChange(of: store.maxNodes) { _, _ in
                Task { await store.rebuild(from: kb.documents) }
            }
        }
    }

    @ViewBuilder
    private func detailArea() -> some View {
        if let selected: String = store.selectedNodeID,
           let node: KGNode = store.node(with: selected) {
            KGNodeDetailView(node: node, store: store)
        } else {
            KGGraphLegendView(graph: store.graph)
        }
    }
}

// MARK: - 顶部统计条

struct KGGraphSummaryBar: View {
    let graph: KGGraph
    let isBuilding: Bool
    let message: String

    var body: some View {
        HStack(spacing: 14) {
            stat("节点", value: graph.nodes.count)
            stat("关系", value: graph.edges.count)
            stat("文档", value: graph.documentCount)
            Spacer(minLength: 4)
            if isBuilding {
                ProgressView()
                    .scaleEffect(0.7)
            } else {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.secondary.opacity(0.06))
    }

    private func stat(_ title: String, value: Int) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(String(value))
                .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .semibold)))
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - 非隔离绘制器（纯值输入，供 Canvas 闭包安全调用）

struct KGGraphRenderer {
    let graph: KGGraph
    let positions: [String: CGPoint]
    let manual: [String: CGPoint]
    let scale: CGFloat
    let pan: CGSize
    let selectedID: String?

    /// 把已缓存的图布局映射到屏幕坐标。
    func point(for id: String, center: CGPoint) -> CGPoint? {
        let raw: CGPoint? = manual[id] ?? positions[id]
        guard let raw: CGPoint = raw else { return nil }
        return CGPoint(
            x: center.x + (raw.x - center.x) * scale + pan.width,
            y: center.y + (raw.y - center.y) * scale + pan.height
        )
    }

    func render(in context: GraphicsContext, size: CGSize) {
        let center: CGPoint = CGPoint(x: size.width / 2, y: size.height / 2)
        renderEdges(context: context, center: center)
        renderNodes(context: context, center: center)
    }

    private func renderEdges(context: GraphicsContext, center: CGPoint) {
        for edge in graph.edges {
            guard let source: CGPoint = point(for: edge.sourceID, center: center) else { continue }
            guard let target: CGPoint = point(for: edge.targetID, center: center) else { continue }
            let highlighted: Bool = selectedID == edge.sourceID || selectedID == edge.targetID
            let color: Color = highlighted ? Color.accentColor : Color.secondary.opacity(0.32)
            let width: CGFloat = highlighted ? edge.lineWidth + 0.7 : edge.lineWidth

            var path: Path = Path()
            if edge.directed {
                let dx: CGFloat = target.x - source.x
                let dy: CGFloat = target.y - source.y
                let length: CGFloat = max(1, hypot(dx, dy))
                let ux: CGFloat = dx / length
                let uy: CGFloat = dy / length
                let tip: CGPoint = CGPoint(x: target.x - ux * 16, y: target.y - uy * 16)
                path.move(to: source)
                path.addLine(to: tip)
                context.stroke(path, with: .color(color), lineWidth: width)
                renderArrowhead(context: context, tip: tip, ux: ux, uy: uy, color: color)
            } else {
                path.move(to: source)
                path.addLine(to: target)
                context.stroke(path, with: .color(color), lineWidth: width)
            }
        }
    }

    private func renderArrowhead(context: GraphicsContext, tip: CGPoint, ux: CGFloat, uy: CGFloat, color: Color) {
        let wing: CGFloat = 5.5
        let back: CGFloat = 8
        let left: CGPoint = CGPoint(
            x: tip.x - ux * back - uy * wing,
            y: tip.y - uy * back + ux * wing
        )
        let right: CGPoint = CGPoint(
            x: tip.x - ux * back + uy * wing,
            y: tip.y - uy * back - ux * wing
        )
        var arrow: Path = Path()
        arrow.move(to: left)
        arrow.addLine(to: tip)
        arrow.addLine(to: right)
        context.stroke(arrow, with: .color(color), lineWidth: 1.1)
    }

    private func renderNodes(context: GraphicsContext, center: CGPoint) {
        for node in graph.nodes {
            guard let point: CGPoint = self.point(for: node.id, center: center) else { continue }
            let radius: CGFloat = node.radius * scale
            let rect: CGRect = CGRect(
                x: point.x - radius,
                y: point.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            let selected: Bool = selectedID == node.id
            let fill: Color = color(for: node.kind)
            context.fill(Path(ellipseIn: rect), with: .color(fill.opacity(selected ? 1 : 0.82)))
            if selected {
                let ring: CGRect = rect.insetBy(dx: -3, dy: -3)
                context.stroke(Path(ellipseIn: ring), with: .color(.primary), lineWidth: 1.6)
            }
            if selected || node.weight >= 3 {
                let label: Text = Text(node.label)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(selected ? .primary : .secondary)
                context.draw(label, at: CGPoint(x: point.x, y: point.y + radius + 5), anchor: .top)
            }
        }
    }

    private func color(for kind: KGEntityKind) -> Color {
        switch kind {
        case .concept: return .teal
        case .person: return .orange
        case .organization: return .indigo
        case .location: return .green
        }
    }
}

// MARK: - Canvas 力导向图

@MainActor
struct KGGraphCanvas: View {
    let graph: KGGraph
    @ObservedObject var store: KnowledgeGraphStore

    @State private var layout: KGLayoutResult?
    @State private var manualPositions: [String: CGPoint] = [:]
    @State private var pan: CGSize = .zero
    @State private var panBase: CGSize = .zero
    @State private var scale: CGFloat = 1
    @State private var dragNodeID: String?
    @State private var isPanning: Bool = false
    @State private var layoutSeed: Int = 0

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomTrailing) {
                canvasLayer(geometry: geometry)
                controlStrip()
                    .padding(10)
            }
            .clipped()
            .task(id: taskSignature) {
                await prepareLayout(size: geometry.size)
            }
        }
        .frame(minHeight: 300, maxHeight: 460)
    }

    private var taskSignature: String {
        graph.id.uuidString + "-" + String(layoutSeed)
    }

    // MARK: 布局

    private func prepareLayout(size: CGSize) async {
        let nodes: [KGNode] = graph.nodes
        let edges: [KGEdge] = graph.edges
        let graphID: UUID = graph.id
        let result: KGLayoutResult = await Task.detached(priority: .userInitiated) {
            let positions: [String: CGPoint] = KGForceLayout.compute(
                nodes: nodes,
                edges: edges,
                in: size
            )
            return KGLayoutResult(graphID: graphID, size: size, positions: positions)
        }.value
        layout = result
        manualPositions = [:]
        pan = .zero
        panBase = .zero
        scale = 1
    }

    // MARK: Canvas 本体

    private func canvasLayer(geometry: GeometryProxy) -> some View {
        let renderer: KGGraphRenderer = KGGraphRenderer(
            graph: graph,
            positions: layout?.positions ?? [:],
            manual: manualPositions,
            scale: scale,
            pan: pan,
            selectedID: store.selectedNodeID
        )
        return Canvas { context, canvasSize in
            renderer.render(in: context, size: canvasSize)
        }
        .background(Color(uiColor: .systemGroupedBackground).opacity(0.35))
        .gesture(canvasGesture(size: geometry.size))
        .simultaneousGesture(
            MagnificationGesture()
                .onChanged { value in
                    scale = min(2.6, max(0.55, value))
                }
        )
    }

    // MARK: 坐标变换与命中（由 @MainActor 手势回调调用）

    private func point(for id: String, center: CGPoint) -> CGPoint? {
        let raw: CGPoint? = manualPositions[id] ?? layout?.positions[id]
        guard let raw: CGPoint = raw else { return nil }
        return CGPoint(
            x: center.x + (raw.x - center.x) * scale + pan.width,
            y: center.y + (raw.y - center.y) * scale + pan.height
        )
    }

    private func graphPoint(from screen: CGPoint, center: CGPoint) -> CGPoint {
        CGPoint(
            x: center.x + (screen.x - center.x - pan.width) / scale,
            y: center.y + (screen.y - center.y - pan.height) / scale
        )
    }

    private func hitTest(at screen: CGPoint, center: CGPoint) -> String? {
        var bestID: String?
        var bestDistance: CGFloat = CGFloat.greatestFiniteMagnitude
        for node in graph.nodes {
            guard let point: CGPoint = self.point(for: node.id, center: center) else { continue }
            let distance: CGFloat = hypot(point.x - screen.x, point.y - screen.y)
            let threshold: CGFloat = node.radius * scale + 12
            if distance < threshold && distance < bestDistance {
                bestID = node.id
                bestDistance = distance
            }
        }
        return bestID
    }

    // MARK: 手势

    private func canvasGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let center: CGPoint = CGPoint(x: size.width / 2, y: size.height / 2)
                let moved: CGFloat = hypot(value.translation.width, value.translation.height)
                guard moved > 6 else { return }
                if dragNodeID == nil && !isPanning {
                    if let hit: String = hitTest(at: value.startLocation, center: center) {
                        dragNodeID = hit
                    } else {
                        isPanning = true
                    }
                }
                if let nodeID: String = dragNodeID {
                    manualPositions[nodeID] = graphPoint(from: value.location, center: center)
                } else if isPanning {
                    pan = CGSize(
                        width: panBase.width + value.translation.width,
                        height: panBase.height + value.translation.height
                    )
                }
            }
            .onEnded { value in
                let center: CGPoint = CGPoint(x: size.width / 2, y: size.height / 2)
                let moved: CGFloat = hypot(value.translation.width, value.translation.height)
                if moved <= 6 {
                    if let hit: String = hitTest(at: value.startLocation, center: center) {
                        store.selectedNodeID = (store.selectedNodeID == hit) ? nil : hit
                    } else {
                        store.selectedNodeID = nil
                    }
                }
                if isPanning { panBase = pan }
                dragNodeID = nil
                isPanning = false
            }
    }

    // MARK: 控制条

    private func controlStrip() -> some View {
        VStack(spacing: 6) {
            Button {
                scale = min(2.6, scale + 0.2)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            Button {
                scale = max(0.55, scale - 0.2)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            Button {
                pan = .zero
                panBase = .zero
                scale = 1
                manualPositions = [:]
                layoutSeed += 1
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .background(.regularMaterial, in: Capsule())
    }
}

// MARK: - 图例 / 空态

struct KGGraphLegendView: View {
    let graph: KGGraph

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(graph.isEmpty ? "尚无图谱数据" : "点击节点查看来源与关系")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 14) {
                legendDot(.teal, text: "概念")
                legendDot(.orange, text: "人物")
                legendDot(.indigo, text: "组织")
                legendDot(.green, text: "地点")
            }
            Text("拖拽节点可重排，拖拽空白处平移，右下角按钮缩放/复位。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    private func legendDot(_ color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
            Text(text)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - 节点详情

private struct KGRelationItem: Identifiable {
    let id: String
    let title: String
    let relation: String
    let weight: Int
}

@MainActor
struct KGNodeDetailView: View {
    let node: KGNode
    @ObservedObject var store: KnowledgeGraphStore
    @State private var selectedSource: KGSourceRef?

    private var relationItems: [KGRelationItem] {
        let neighbors: [(node: KGNode, edge: KGEdge)] = store.neighbors(of: node.id)
        return neighbors.map { pair in
            KGRelationItem(
                id: pair.node.id + "-" + pair.edge.id,
                title: pair.node.label,
                relation: pair.edge.relation,
                weight: pair.edge.weight
            )
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                overview
                    .frame(width: 250, alignment: .leading)
                Divider()
                sources
                    .frame(width: 280, alignment: .leading)
            }
            .padding()
        }
        .frame(maxHeight: 280)
        .sheet(item: $selectedSource) { source in
            KGSourceDetailView(source: source)
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(kindColor(node.kind))
                    .frame(width: 12, height: 12)
                Text(node.label)
                    .font(.headline)
                Spacer()
                Text(node.kind.label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text("出现在 \(node.weight) 个文档块 · \(node.sources.count) 条可溯源位置")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("关系 \(relationItems.count) 条")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            if relationItems.isEmpty {
                Text("暂无相连节点")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(relationItems.prefix(4)) { item in
                    HStack(spacing: 6) {
                        Image(systemName: item.relation == "共现" ? "link" : "arrow.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Text(item.relation)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(item.title)
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Text("×\(item.weight)")
                            .font(Font(UIFont.monospacedSystemFont(ofSize: 10, weight: .regular)))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("来源片段（\(node.sources.count)）")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if node.sources.isEmpty {
                Text("无")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(node.sources) { source in
                    Button {
                        selectedSource = source
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(source.documentName)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Spacer()
                                Text(source.location)
                                    .font(Font(UIFont.monospacedSystemFont(ofSize: 9, weight: .regular)))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                            Text(source.text)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func kindColor(_ kind: KGEntityKind) -> Color {
        switch kind {
        case .concept: return .teal
        case .person: return .orange
        case .organization: return .indigo
        case .location: return .green
        }
    }
}

// MARK: - 原文溯源详情

@MainActor
struct KGSourceDetailView: View {
    let source: KGSourceRef
    @Environment(\.dismiss) private var dismiss
    @State private var relatedHits: [KnowledgeHit] = []
    @State private var hasSearched: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(source.documentName)
                        .font(.headline)
                    Text("来源：\(source.location)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(source.text)
                        .font(.body)
                        .textSelection(.enabled)
                    Button("在知识库中检索此片段") {
                        searchInKnowledgeBase()
                    }
                    .buttonStyle(.bordered)
                    if hasSearched {
                        relatedSection()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("原文溯源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func relatedSection() -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("相关命中（\(relatedHits.count)）")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(relatedHits) { hit in
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.document.name)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(hit.chunk.text)
                        .font(.caption2)
                        .lineLimit(3)
                }
            }
        }
    }

    private func searchInKnowledgeBase() {
        let query: String = String(source.text.prefix(28))
        relatedHits = LocalKnowledgeService.shared.search(query, topK: 5)
        hasSearched = true
    }
}
