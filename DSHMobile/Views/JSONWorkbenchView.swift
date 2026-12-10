//
//  JSONWorkbenchView.swift
//  DSHMobile
//
//  JSON 工作台 · 界面层
//  纯 SwiftUI + Foundation；无第三方依赖、无预览宏、无新版系统专属 API。
//  构造无需传参：JSONWorkbenchView()
//

import SwiftUI

struct JSONWorkbenchView: View {

    @StateObject private var core = JSONWorkbenchCore.shared

    @State private var showExamples = false
    @State private var showHistory = false
    @State private var expandedNodeIDs: Set<UUID> = []
    @State private var toastMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    modeSection
                    inputSection
                    actionSection
                    statusSection
                    resultSection
                    if core.selectedMode == .swiftModel {
                        rootNameSection
                    }
                    if core.selectedMode == .keypath {
                        keypathSection
                    }
                    if core.selectedMode == .tree {
                        treeSection
                    }
                    statsSection
                }
                .padding()
            }
            .navigationTitle("JSON 工作台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showExamples) { examplesSheet }
            .sheet(isPresented: $showHistory) { historySheet }
            .onChange(of: core.inputText) { _, _ in core.updateSettings() }
            .onChange(of: core.keypathQuery) { _, _ in core.updateSettings() }
            .onChange(of: core.rootTypeName) { _, _ in core.updateSettings() }
            .overlay(alignment: .bottom) { toastOverlay }
            .animation(.easeInOut(duration: 0.2), value: toastMessage)
        }
    }

    // MARK: - 模式选择

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("处理模式", systemImage: "square.stack.3d.up")
                    .font(.headline)
                Spacer()
                Text(core.selectedMode.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(JSONWorkbenchMode.allCases) { mode in
                    modeButton(mode)
                }
            }
        }
    }

    private func modeButton(_ mode: JSONWorkbenchMode) -> some View {
        let active = core.selectedMode == mode
        return Button {
            core.selectedMode = mode
            core.updateSettings()
            core.run()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 18))
                Text(mode.title)
                    .font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(active ? Color.jsonWorkbenchAccent.opacity(0.18) : Color.secondary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(active ? Color.jsonWorkbenchAccent : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .foregroundStyle(active ? Color.jsonWorkbenchAccent : Color.primary)
        .accessibilityLabel(mode.title)
    }

    // MARK: - 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("JSON 输入", systemImage: "chevron.left.forwardslash.chevron.right")
                    .font(.headline)
                Spacer()
                Button {
                    showExamples = true
                } label: {
                    Label("示例库", systemImage: "books.vertical")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                Button {
                    core.clearInput()
                    toastMessage = "已清空输入"
                } label: {
                    Label("清空", systemImage: "trash")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }
            TextEditor(text: $core.inputText)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 150)
                .padding(8)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                )
            Text("支持对象、数组及顶层基础值；输入会自动保存到本地。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 操作区

    private var actionSection: some View {
        HStack(spacing: 12) {
            Button {
                core.run()
            } label: {
                Label("运行处理", systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(core.inputText.isEmpty ? Color.gray.opacity(0.4) : Color.jsonWorkbenchAccent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .disabled(core.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button {
                core.saveToHistory()
                toastMessage = "已存入历史"
            } label: {
                Label("存历史", systemImage: "bookmark")
                    .font(.subheadline)
                    .padding(.vertical, 11)
                    .padding(.horizontal, 12)
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .disabled(core.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    // MARK: - 状态条

    private var statusSection: some View {
        HStack(spacing: 8) {
            Image(systemName: core.isValid ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(core.isValid ? Color.jsonWorkbenchGreen : Color.jsonWorkbenchOrange)
            Text(core.validationMessage.isEmpty ? "等待运行" : core.validationMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.secondary.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - 结果区

    @ViewBuilder
    private var resultSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("处理结果", systemImage: "doc.text")
                    .font(.headline)
                Spacer()
                if !core.shareableText.isEmpty {
                    ShareLink(item: core.shareableText, subject: Text("JSON 工作台输出")) {
                        Label("分享", systemImage: "square.and.arrow.up")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                }
            }

            if core.selectedMode == .swiftModel {
                if core.generatedSwift.isEmpty {
                    emptyResultView(text: "点击“运行处理”生成 Swift 模型")
                } else {
                    codeBlock(core.generatedSwift)
                }
            } else if core.selectedMode == .keypath {
                if core.keypathResults.isEmpty {
                    emptyResultView(text: "输入路径后点击“运行处理”查询")
                } else {
                    codeBlock(core.outputText)
                }
            } else if core.selectedMode == .tree {
                emptyResultView(text: "树形结构见下方“树形浏览”区")
            } else if core.outputText.isEmpty {
                emptyResultView(text: "点击“运行处理”查看结果")
            } else {
                codeBlock(core.outputText)
            }

            if let error = core.errorMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(error)
                        .font(.caption)
                        .textSelection(.enabled)
                }
                .foregroundStyle(Color.jsonWorkbenchOrange)
                .padding(10)
                .background(Color.jsonWorkbenchOrange.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func codeBlock(_ text: String) -> some View {
        ScrollView(.horizontal) {
            Text(text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .frame(maxHeight: 240)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }

    private func emptyResultView(text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "curlybraces")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 根类型名（转模型）

    private var rootNameSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("生成设置", systemImage: "gearshape")
                .font(.headline)
            HStack {
                Text("根类型名")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("RootModel", text: $core.rootTypeName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                    .onSubmit { core.generateSwiftModel() }
            }
            Text("字段名会转成小驼峰合法标识，关键字自动加下划线；嵌套对象生成独立 Codable 结构体。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 路径查询

    private var keypathSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("路径查询", systemImage: "magnifyingglass")
                .font(.headline)
            HStack(spacing: 8) {
                TextField("如 profile.city、orders[0].amount 或 *.id", text: $core.keypathQuery)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                    .onSubmit { core.queryKeypath() }
                Button("查询") { core.queryKeypath() }
                    .buttonStyle(.borderedProminent)
            }
            Text("规则：点号取字段、[n] 取数组下标、* 遍历全部子项；结果同时写入上方输出区。")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if !core.keypathResults.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("匹配 \(core.keypathResults.count) 项")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                    ForEach(core.keypathResults.prefix(50)) { result in
                        keypathRow(result)
                    }
                }
            }
        }
    }

    private func keypathRow(_ result: JSONWorkbenchKeypathResult) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(result.path)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Color.jsonWorkbenchAccent)
                .textSelection(.enabled)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(result.value)
                    .font(.system(.caption2, design: .monospaced))
                    .lineLimit(2)
                    .textSelection(.enabled)
                Text(result.typeLabel)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .padding(.bottom, 4)
    }

    // MARK: - 树形浏览

    private var treeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("树形浏览", systemImage: "list.bullet.indent")
                    .font(.headline)
                Spacer()
                Button("展开") { expandAllNodes() }
                    .font(.caption)
                    .buttonStyle(.bordered)
                Button("折叠") { withAnimation(.easeInOut(duration: 0.15)) { expandedNodeIDs.removeAll() } }
                    .font(.caption)
                    .buttonStyle(.bordered)
            }
            if core.treeNodes.isEmpty {
                emptyResultView(text: "切换到“树形浏览”并运行后显示结构树")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(core.treeNodes) { node in
                        jsonWorkbenchTreeNodeView(node)
                    }
                }
                .padding(8)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    /// 递归节点视图：用 AnyView 斩断 some View 的递归类型推导
    private func jsonWorkbenchTreeNodeView(_ node: JSONWorkbenchTreeNode) -> AnyView {
        let expanded = expandedNodeIDs.contains(node.id)
        let hasChildren = !node.children.isEmpty
        let indent = CGFloat(node.depth) * 14

        let row = HStack(spacing: 6) {
            if hasChildren {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "circle.fill")
                    .font(.system(size: 5))
                    .foregroundStyle(.secondary)
            }
            Text(node.key)
                .font(.system(.caption, design: .monospaced))
                .fontWeight(.semibold)
                .textSelection(.enabled)
            Text(node.typeLabel)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Color.jsonWorkbenchAccent)
            Spacer(minLength: 2)
            Text(node.valuePreview)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture {
            if hasChildren { toggleNode(node.id) }
        }

        let content = VStack(alignment: .leading, spacing: 0) {
            row
            if expanded && hasChildren {
                ForEach(node.children) { child in
                    jsonWorkbenchTreeNodeView(child)
                }
            }
        }
        .padding(.leading, indent)

        return AnyView(content)
    }

    private func toggleNode(_ id: UUID) {
        withAnimation(.easeInOut(duration: 0.15)) {
            if expandedNodeIDs.contains(id) {
                expandedNodeIDs.remove(id)
            } else {
                expandedNodeIDs.insert(id)
            }
        }
    }

    private func expandAllNodes() {
        var ids: Set<UUID> = []
        func collect(_ node: JSONWorkbenchTreeNode) {
            if !node.children.isEmpty { ids.insert(node.id) }
            for child in node.children { collect(child) }
        }
        for node in core.treeNodes { collect(node) }
        withAnimation(.easeInOut(duration: 0.15)) { expandedNodeIDs = ids }
    }

    // MARK: - 统计

    private var statsSection: some View {
        HStack(spacing: 10) {
            statCard(title: "字符数", value: "\(core.inputText.count)")
            statCard(title: "行数", value: "\(core.inputText.components(separatedBy: .newlines).count)")
            statCard(title: "历史", value: "\(core.history.count)")
            statCard(title: "匹配项", value: "\(core.keypathResults.count)")
        }
    }

    private func statCard(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.subheadline.weight(.semibold))
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button { showExamples = true } label: {
                    Label("示例库", systemImage: "books.vertical")
                }
                Button { showHistory = true } label: {
                    Label("历史记录", systemImage: "clock.arrow.circlepath")
                }
                Divider()
                if !core.shareableText.isEmpty {
                    ShareLink(item: core.shareableText, subject: Text("JSON 工作台输出")) {
                        Label("分享结果", systemImage: "square.and.arrow.up")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    // MARK: - 示例库面板

    private var examplesSheet: some View {
        NavigationStack {
            List(core.examples) { example in
                Button {
                    core.loadExample(example)
                    showExamples = false
                    toastMessage = "已载入示例：\(example.name)"
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "curlybraces")
                            .foregroundStyle(Color.jsonWorkbenchAccent)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(example.name)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(example.category)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.jsonWorkbenchAccent.opacity(0.14))
                                    .clipShape(Capsule())
                            }
                            Text(example.json.components(separatedBy: .newlines).first ?? "")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("示例库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showExamples = false }
                }
            }
        }
    }

    // MARK: - 历史面板

    private var historySheet: some View {
        NavigationStack {
            List {
                if core.history.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("暂无历史记录")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                } else {
                    ForEach(core.history) { item in
                        HStack(spacing: 8) {
                            Button {
                                core.loadHistoryItem(item)
                                showHistory = false
                                toastMessage = "已恢复历史记录"
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text("\(JSONWorkbenchMode(rawValue: item.modeRaw)?.title ?? item.modeRaw) · \(item.characterCount) 字符 · \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            Button(role: .destructive) {
                                core.deleteHistoryItem(id: item.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 3)
                    }
                    Button(role: .destructive) {
                        core.clearHistory()
                        toastMessage = "历史已清空"
                    } label: {
                        HStack {
                            Image(systemName: "trash")
                            Text("清空全部历史")
                        }
                    }
                }
            }
            .navigationTitle("历史记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showHistory = false }
                }
            }
        }
    }

    // MARK: - 轻提示

    @ViewBuilder
    private var toastOverlay: some View {
        if let message = toastMessage {
            Text(message)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .shadow(radius: 4)
                .padding(.bottom, 24)
                .onTapGesture { toastMessage = nil }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - 颜色（私有扩展，名称带前缀避免冲突）

private extension Color {
    static var jsonWorkbenchAccent: Color {
        Color(red: 0.30, green: 0.52, blue: 0.92)
    }

    static var jsonWorkbenchGreen: Color {
        Color(red: 0.18, green: 0.68, blue: 0.38)
    }

    static var jsonWorkbenchOrange: Color {
        Color(red: 0.92, green: 0.55, blue: 0.18)
    }
}
