import SwiftUI

/// 主视图：文件名是 GitGraphView.swift，但类名按规范命名为 GitGraphLabView（无参构造）
struct GitGraphLabView: View {
    @State private var selectedIndex: Int = 0
    @State private var selectedCommitID: String? = nil
    @State private var zoom: CGFloat = 1.0
    @State private var viewed: Set<String> = []
    @State private var showingCheatSheet = false

    private let core = GitGraphCore.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                scenarioPicker
                explanationCard
                zoomBar
                graphArea
                detailCard
            }
            .padding(.horizontal, 12)
            .navigationTitle("Git 提交图演练场")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("命令速查") { showingCheatSheet = true }
                }
            }
            .sheet(isPresented: $showingCheatSheet) { cheatSheet }
            .onAppear {
                viewed = core.loadViewed()
                selectScenario(at: selectedIndex)
            }
        }
    }

    // MARK: 当前场景
    private var currentScenario: CommitScenario {
        core.scenarios[selectedIndex]
    }

    // MARK: 场景切换（横向胶囊按钮，已看过的打勾）
    private var scenarioPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(core.scenarios.indices, id: \.self) { index in
                    let scenario = core.scenarios[index]
                    Button {
                        selectScenario(at: index)
                    } label: {
                        HStack(spacing: 4) {
                            if viewed.contains(scenario.id) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                            Text(scenario.title)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule().fill(index == selectedIndex
                                ? Color.accentColor.opacity(0.18)
                                : Color(.systemGray5))
                        )
                        .foregroundStyle(index == selectedIndex ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: 场景说明
    private var explanationCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(currentScenario.title)
                    .font(.headline)
                Spacer()
                Text(currentScenario.summary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(currentScenario.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.systemGray6)))
    }

    // MARK: 缩放滑块
    private var zoomBar: some View {
        HStack(spacing: 8) {
            Text("缩放").font(.caption)
            Slider(value: $zoom, in: 0.6...1.6, step: 0.1)
            Text("\(Int(zoom * 100))%")
                .font(.caption)
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
        }
    }

    // MARK: 提交图绘制区（Path 连线 + Circle 节点 + Text 标签，不用 Canvas）
    private var graphArea: some View {
        let nodes = core.layout(scenario: currentScenario)
        let maxLane = nodes.map { $0.lane }.max() ?? 0
        let maxDepth = nodes.map { $0.depth }.max() ?? 0
        let baseW = core.padding * 2 + CGFloat(maxLane) * core.laneWidth + 80
        let baseH = core.padding * 2 + CGFloat(maxDepth) * core.rowHeight + 40
        let legend = core.branchLegend(for: currentScenario)
        let byID: [String: GraphNode] = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })

        return AnyView(
            VStack(alignment: .leading, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(legend) { item in
                            HStack(spacing: 4) {
                                Circle().fill(item.color.swiftUIColor).frame(width: 8, height: 8)
                                Text(item.branch).font(.caption2)
                            }
                        }
                        Spacer()
                    }
                }
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        // 连线（子节点 -> 每个父节点）
                        ForEach(nodes) { node in
                            ForEach(node.commit.parents, id: \.self) { parentID in
                                if let parent = byID[parentID] {
                                    edgePath(from: node, to: parent)
                                        .stroke(
                                            edgeOnHeadPath(node, parent)
                                                ? Color.accentColor
                                                : Color(.systemGray3),
                                            lineWidth: edgeOnHeadPath(node, parent) ? 3.5 : 2
                                        )
                                }
                            }
                        }
                        // 泳道顶部的分支标签
                        ForEach(legend) { item in
                            Text(item.branch)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(item.color.swiftUIColor.opacity(0.18)))
                                .foregroundStyle(item.color.swiftUIColor)
                                .position(
                                    x: core.padding + CGFloat(item.lane) * core.laneWidth,
                                    y: 16
                                )
                        }
                        // 节点
                        ForEach(nodes) { node in
                            nodeView(node)
                        }
                    }
                    .frame(width: baseW, height: baseH, alignment: .topLeading)
                    .scaleEffect(zoom, anchor: .topLeading)
                    .frame(width: baseW * zoom, height: baseH * zoom, alignment: .topLeading)
                }
                .frame(height: 300)
                .border(Color(.systemGray4), width: 1)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                Text("拖动滑块缩放 · 点击圆点查看提交详情 · 高亮线为 HEAD 回溯路径")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        )
    }

    // MARK: 贝塞尔连线
    private func edgePath(from child: GraphNode, to parent: GraphNode) -> Path {
        var path = Path()
        let start = CGPoint(x: child.x, y: child.y)
        let end = CGPoint(x: parent.x, y: parent.y)
        let midY = (start.y + end.y) / 2
        path.move(to: start)
        path.addCurve(
            to: end,
            control1: CGPoint(x: start.x, y: midY),
            control2: CGPoint(x: end.x, y: midY)
        )
        return path
    }

    private func edgeOnHeadPath(_ child: GraphNode, _ parent: GraphNode) -> Bool {
        child.onHeadPath && parent.onHeadPath
    }

    // MARK: 单个节点（用 ZStack + position 布局，不用 Canvas 画文字）
    private func nodeView(_ node: GraphNode) -> some View {
        let isSelected = (selectedCommitID == node.id)
        let radius: CGFloat = node.isHead ? 15 : 12

        return ZStack {
            if node.isHead {
                Circle()
                    .fill(node.commit.color.swiftUIColor.opacity(0.18))
                    .frame(width: radius * 2 + 12, height: radius * 2 + 12)
            }
            Circle()
                .fill(node.commit.color.swiftUIColor)
                .frame(width: radius * 2, height: radius * 2)
                .overlay(
                    Circle().stroke(
                        isSelected ? Color.primary : (node.onHeadPath ? Color.white : Color.clear),
                        lineWidth: isSelected ? 3 : 2
                    )
                )
                .overlay(
                    Text(node.commit.id)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                )
        }
        .position(x: node.x, y: node.y)
        .contentShape(Circle())
        .onTapGesture { selectedCommitID = node.id }
        .animation(.spring(response: 0.3), value: isSelected)
    }

    // MARK: 提交详情卡
    private var detailCard: some View {
        let nodes = core.layout(scenario: currentScenario)
        let node = nodes.first { $0.id == selectedCommitID }

        return Group {
            if let node = node {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Circle().fill(node.commit.color.swiftUIColor).frame(width: 10, height: 10)
                        Text("提交 \(node.commit.id)")
                            .font(.headline)
                        Spacer()
                        if node.isHead {
                            Text("HEAD")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.accentColor.opacity(0.2)))
                        }
                    }
                    Text(node.commit.message)
                        .font(.subheadline)
                    HStack(spacing: 14) {
                        Label(node.commit.author, systemImage: "person.circle")
                        Label(node.commit.time, systemImage: "clock")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Text("父提交：" +
                        (node.commit.parents.isEmpty ? "无（根节点）" : node.commit.parents.joined(separator: "、")))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("所在分支：\(node.commit.branch)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.systemGray6)))
            } else {
                Text("点击圆点查看提交详情")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(12)
            }
        }
    }

    // MARK: 命令速查表
    private var cheatSheet: some View {
        NavigationStack {
            List(core.commands) { cmd in
                VStack(alignment: .leading, spacing: 4) {
                    Text(cmd.command)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.blue)
                    Text(cmd.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("Git 命令速查表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showingCheatSheet = false }
                }
            }
        }
    }

    // MARK: 切换场景：重置选中节点 + 记录学习进度
    private func selectScenario(at index: Int) {
        guard index >= 0, index < core.scenarios.count else { return }
        selectedIndex = index
        selectedCommitID = core.scenarios[index].headID
        viewed.insert(core.scenarios[index].id)
        core.saveViewed(viewed)
    }
}
