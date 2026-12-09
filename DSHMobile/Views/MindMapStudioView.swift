import SwiftUI
import UIKit

// MARK: - 图形模式布局

/// 图形模式中带坐标的节点。
struct MindMapPlacedNode: Identifiable {
    let id: UUID
    let node: MindMapNode
    let center: CGPoint
    let depth: Int
}

/// 图形模式的布局结果：节点、连线与画布尺寸。
struct MindMapGraphLayout {
    var nodes: [MindMapPlacedNode] = []
    var edges: [(UUID, UUID)] = []
    var width: CGFloat = 0
    var height: CGFloat = 0
}

/// 简易树形布局：根在左，子节点逐级向右展开，叶子纵向均匀排布。
/// 折叠的节点视为叶子，其子节点不参与布局。
private func computeMindMapLayout(root: MindMapNode) -> MindMapGraphLayout {
    var result = MindMapGraphLayout()
    let columnGap: CGFloat = 220
    let rowGap: CGFloat = 76
    let padding: CGFloat = 90
    var nextRow: CGFloat = 0

    func place(_ node: MindMapNode, depth: Int) -> CGFloat {
        var centerY: CGFloat
        if node.children.isEmpty || node.isCollapsed {
            centerY = padding + nextRow * rowGap
            nextRow += 1
        } else {
            var childYs: [CGFloat] = []
            for child in node.children {
                childYs.append(place(child, depth: depth + 1))
            }
            centerY = childYs.reduce(CGFloat(0), +) / CGFloat(max(childYs.count, 1))
        }
        let centerX = padding + CGFloat(depth) * columnGap
        result.nodes.append(MindMapPlacedNode(id: node.id,
                                              node: node,
                                              center: CGPoint(x: centerX, y: centerY),
                                              depth: depth))
        return centerY
    }
    _ = place(root, depth: 0)

    var maxDepth = 0
    for item in result.nodes {
        maxDepth = max(maxDepth, item.depth)
    }
    result.width = padding * 2 + CGFloat(maxDepth) * columnGap
    result.height = padding * 2 + max(nextRow - 1, 0) * rowGap

    func collectEdges(_ node: MindMapNode) {
        guard !node.isCollapsed else { return }
        for child in node.children {
            result.edges.append((node.id, child.id))
            collectEdges(child)
        }
    }
    collectEdges(root)
    return result
}

// MARK: - 导出格式

enum MindMapExportFormat: Int {
    case outline = 0
    case json = 1
}

// MARK: - 主视图

/// 手脑图编辑器入口，可无参初始化：MindMapStudioView()。
struct MindMapStudioView: View {
    @StateObject private var core = MindMapStudioCore()
    @State private var showingExport = false
    @State private var isEditing = false
    @State private var editText = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                // 导图标题
                HStack(spacing: 8) {
                    Text("导图标题")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("请输入标题", text: $core.title)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: core.title) { _, _ in
                            core.save()
                        }
                }
                .padding(.horizontal)

                // 大纲 / 图形双视图切换
                Picker("视图模式", selection: $core.viewMode) {
                    Text("大纲").tag(MindMapViewMode.outline)
                    Text("图形").tag(MindMapViewMode.graph)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .onChange(of: core.viewMode) { _, _ in
                    core.save()
                }

                // 内容区
                ZStack {
                    if core.viewMode == .outline {
                        MindMapOutlineRootView(core: core)
                    } else {
                        MindMapGraphView(core: core)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // 底部操作栏
                HStack(spacing: 18) {
                    Button {
                        addChild()
                    } label: {
                        Label("添加子节点", systemImage: "plus.circle.fill")
                    }
                    Button {
                        beginRename()
                    } label: {
                        Label("编辑", systemImage: "pencil")
                    }
                    Button {
                        deleteSelected()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                    .disabled(core.selectedNodeID == nil || core.selectedNodeID == core.root.id)
                }
                .font(.footnote)
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .navigationTitle("思维导图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        if core.viewMode == .graph {
                            Button {
                                core.scale = max(0.5, core.scale - 0.1)
                                core.save()
                            } label: {
                                Image(systemName: "minus.magnifyingglass")
                            }
                            Button {
                                core.scale = min(2.0, core.scale + 0.1)
                                core.save()
                            } label: {
                                Image(systemName: "plus.magnifyingglass")
                            }
                        }
                        Button {
                            showingExport = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        Menu {
                            Button("添加子节点") {
                                addChild()
                            }
                            Button("重命名选中节点") {
                                beginRename()
                            }
                            Button("删除选中节点", role: .destructive) {
                                deleteSelected()
                            }
                            Divider()
                            Button("全部展开") {
                                core.setAllCollapsed(false)
                            }
                            Button("全部折叠") {
                                core.setAllCollapsed(true)
                            }
                            Divider()
                            Button("重置导图", role: .destructive) {
                                core.resetDocument()
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .sheet(isPresented: $showingExport) {
                MindMapExportView(core: core)
            }
            .alert("编辑节点", isPresented: $isEditing) {
                TextField("节点标题", text: $editText)
                Button("取消", role: .cancel) { }
                Button("保存") {
                    if let id = core.selectedNodeID {
                        core.updateText(id: id, text: editText)
                    }
                }
            } message: {
                Text("修改后会立即保存到本地。")
            }
        }
    }

    private func addChild() {
        let targetID = core.selectedNodeID ?? core.root.id
        core.addChild(to: targetID)
    }

    private func deleteSelected() {
        guard let id = core.selectedNodeID, id != core.root.id else { return }
        core.deleteNode(id: id)
    }

    private func beginRename() {
        guard let id = core.selectedNodeID,
              let node = core.node(withID: id) else { return }
        editText = node.text
        isEditing = true
    }
}

// MARK: - 大纲模式

/// 大纲模式根容器。
struct MindMapOutlineRootView: View {
    @ObservedObject var core: MindMapStudioCore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                MindMapOutlineNodeView(nodeID: core.root.id, depth: 0, core: core)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 大纲模式递归行：自身递归引用合法，按层级缩进展示。
struct MindMapOutlineNodeView: View {
    let nodeID: UUID
    let depth: Int
    @ObservedObject var core: MindMapStudioCore

    var body: some View {
        if let node = core.node(withID: nodeID) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if node.children.isEmpty {
                        Image(systemName: "circle")
                            .opacity(0)
                            .frame(width: 20)
                    } else {
                        Button {
                            core.toggleCollapse(id: node.id)
                        } label: {
                            Image(systemName: node.isCollapsed ? "chevron.right" : "chevron.down")
                                .frame(width: 20)
                        }
                        .buttonStyle(.plain)
                    }

                    TextField("节点标题", text: Binding(
                        get: { core.node(withID: node.id)?.text ?? "" },
                        set: { core.updateText(id: node.id, text: $0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(depth == 0 ? .headline : .body)
                    .onTapGesture {
                        core.selectedNodeID = node.id
                    }

                    if !node.children.isEmpty {
                        Text("\(node.children.count)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        core.addChild(to: node.id)
                    } label: {
                        Image(systemName: "plus.circle")
                    }
                    .buttonStyle(.plain)

                    if depth > 0 {
                        Button {
                            core.deleteNode(id: node.id)
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !node.isCollapsed {
                    ForEach(node.children) { child in
                        MindMapOutlineNodeView(nodeID: child.id, depth: depth + 1, core: core)
                            .padding(.leading, 18)
                    }
                }
            }
        }
    }
}

// MARK: - 图形模式

/// 图形模式：可双轴滚动的画布，缩放通过 scaleEffect 简单实现。
struct MindMapGraphView: View {
    @ObservedObject var core: MindMapStudioCore

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                MindMapCanvasView(layout: computeMindMapLayout(root: core.root))

                ForEach(computeMindMapLayout(root: core.root).nodes) { item in
                    MindMapGraphNodeView(item: item, core: core)
                }
            }
            .frame(width: computeMindMapLayout(root: core.root).width * core.scale,
                   height: computeMindMapLayout(root: core.root).height * core.scale,
                   alignment: .topLeading)
            .scaleEffect(core.scale, anchor: .topLeading)
        }
    }
}

/// 用 Canvas 自绘贝塞尔曲线连线。
struct MindMapCanvasView: View {
    let layout: MindMapGraphLayout

    var body: some View {
        Canvas { context, size in
            _ = size
            var centers: [UUID: CGPoint] = [:]
            for item in layout.nodes {
                centers[item.id] = item.center
            }
            for edge in layout.edges {
                guard let from = centers[edge.0],
                      let to = centers[edge.1] else { continue }
                var path = Path()
                path.move(to: from)
                let controlOffset = max((to.x - from.x) * 0.5, 20)
                path.addCurve(to: to,
                              control1: CGPoint(x: from.x + controlOffset, y: from.y),
                              control2: CGPoint(x: to.x - controlOffset, y: to.y))
                context.stroke(path, with: .color(Color.accentColor.opacity(0.7)), lineWidth: 2)
            }
        }
    }
}

/// 图形模式中的单个节点按钮。
struct MindMapGraphNodeView: View {
    let item: MindMapPlacedNode
    @ObservedObject var core: MindMapStudioCore

    var body: some View {
        Button {
            core.selectedNodeID = item.id
        } label: {
            HStack(spacing: 4) {
                if item.depth == 0 {
                    Image(systemName: "network")
                        .font(.caption)
                }
                Text(item.node.text.isEmpty ? "未命名" : item.node.text)
                    .font(.system(size: 13, weight: item.depth == 0 ? .semibold : .regular))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if item.node.isCollapsed && !item.node.children.isEmpty {
                    Text("+\(item.node.children.count)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(width: 150, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(item.id == core.selectedNodeID
                          ? Color.accentColor.opacity(0.22)
                          : Color.gray.opacity(0.14))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(item.id == core.selectedNodeID
                            ? Color.accentColor
                            : Color.gray.opacity(0.35), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .position(item.center)
    }
}

// MARK: - 导出面板

/// 导出面板：缩进文本 / JSON，支持复制与系统分享。
struct MindMapExportView: View {
    @ObservedObject var core: MindMapStudioCore
    @Environment(\.dismiss) private var dismiss
    @State private var format: MindMapExportFormat = .outline
    @State private var didCopy = false

    private var content: String {
        if format == .outline {
            return core.exportIndentedText()
        }
        return core.exportJSON()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("导出格式", selection: $format) {
                    Text("缩进文本").tag(MindMapExportFormat.outline)
                    Text("JSON").tag(MindMapExportFormat.json)
                }
                .pickerStyle(.segmented)

                ScrollView {
                    Text(content)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                )

                HStack(spacing: 16) {
                    Button {
                        UIPasteboard.general.string = content
                        didCopy = true
                    } label: {
                        Label(didCopy ? "已复制" : "复制",
                              systemImage: didCopy ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)

                    ShareLink(item: content) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("导出导图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}
