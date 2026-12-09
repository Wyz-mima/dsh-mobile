import Foundation
import SwiftUI
import UIKit

// MARK: - 呈现目标

/// 节点编辑目标；node 为 nil 表示新增。
struct PromptChainNodeEditorTarget: Identifiable {
    let id = UUID()
    let node: PromptChainNode?
}

/// 导出的 JSON 文档，用于 sheet 展示与复制。
struct PromptChainJSONDocument: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}

// MARK: - 节点编辑表单

/// 新增 / 编辑节点的表单。
struct PromptChainNodeEditorView: View {
    let target: PromptChainNodeEditorTarget
    let core: PromptChainCore

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var systemPrompt: String
    @State private var userTemplate: String

    init(target: PromptChainNodeEditorTarget, core: PromptChainCore) {
        self.target = target
        self.core = core
        if let node = target.node {
            _name = State(initialValue: node.name)
            _systemPrompt = State(initialValue: node.systemPrompt)
            _userTemplate = State(initialValue: node.userTemplate)
        } else {
            _name = State(initialValue: "新节点")
            _systemPrompt = State(initialValue: "你是一位严谨的中文助手，请直接给出结果。")
            _userTemplate = State(initialValue: PromptChainPlaceholder.input)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("节点信息") {
                    TextField("节点名称", text: $name)
                }

                Section("System 提示词") {
                    TextEditor(text: $systemPrompt)
                        .frame(height: 120)
                    Text("设定该节点的角色与输出要求。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Section("User 提示词模板") {
                    TextEditor(text: $userTemplate)
                        .frame(height: 140)
                    Text(PromptChainPlaceholder.hint(for: userTemplate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("{{input}} 代表原始输入，{{prev}} 代表上一节点输出（首节点为空）。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if let node = target.node {
                    Section {
                        Button(role: .destructive) {
                            core.deleteNode(id: node.id)
                            dismiss()
                        } label: {
                            Label("删除此节点", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.node == nil ? "添加节点" : "编辑节点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                }
            }
        }
    }

    /// 保存编辑并关闭表单。
    private func save() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        if let node = target.node {
            core.updateNode(id: node.id,
                            name: cleanName,
                            systemPrompt: systemPrompt,
                            userTemplate: userTemplate)
        } else {
            core.addNode(name: cleanName,
                         systemPrompt: systemPrompt,
                         userTemplate: userTemplate)
        }
        dismiss()
    }
}

// MARK: - 节点行

/// 链中单个节点的展示行，支持展开回看执行细节与排序。
struct PromptChainNodeRow: View {
    let index: Int
    let node: PromptChainNode
    let record: PromptChainRunRecord?
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void

    @State private var expanded = false

    private var status: PromptChainNodeStatus {
        return record?.status ?? .waiting
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("\(index + 1)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(statusColor(status)))

                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name)
                        .font(.subheadline.weight(.semibold))
                    Text(PromptChainPlaceholder.hint(for: node.userTemplate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 2) {
                    Label(status.displayName, systemImage: status.symbolName)
                        .font(.caption2)
                        .foregroundStyle(statusColor(status))
                    if let record = record {
                        Text(record.elapsedText)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let record = record {
                HStack(spacing: 6) {
                    if record.usedFallback {
                        Label("本地回显", systemImage: "wifi.slash")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    Text(record.outputPreview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            if expanded {
                Divider()
                detailView
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) {
                expanded.toggle()
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive, action: onDelete) {
                Label("删除", systemImage: "trash")
            }
        }
    }

    /// 展开后的详情；拆成独立 ViewBuilder 避免 body 过大。
    @ViewBuilder
    private var detailView: some View {
        if let record = record {
            VStack(alignment: .leading, spacing: 8) {
                detailBlock(title: "渲染后的 System", text: record.renderedSystem)
                detailBlock(title: "渲染后的 User", text: record.renderedUser)
                detailBlock(title: "节点输出", text: record.output)
                if let message = record.errorMessage {
                    Text("提示：" + message)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                actionRow
            }
        } else {
            actionRow
        }
    }

    /// 排序与编辑按钮组。
    private var actionRow: some View {
        HStack(spacing: 12) {
            Button("上移") { onMoveUp() }
                .buttonStyle(.bordered)
                .disabled(index == 0)
            Button("下移") { onMoveDown() }
                .buttonStyle(.bordered)
            Button("编辑") { onEdit() }
                .buttonStyle(.bordered)
        }
        .font(.caption)
    }

    /// 详情中的一段文本。
    private func detailBlock(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(text.isEmpty ? "（空）" : text)
                .font(.caption)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 状态对应颜色。
    private func statusColor(_ status: PromptChainNodeStatus) -> Color {
        switch status {
        case .waiting: return .gray
        case .running: return .blue
        case .completed: return .green
        case .failed: return .orange
        }
    }
}

// MARK: - 主视图

/// 提示词链式编排器入口，可无参初始化：PromptChainView()。
struct PromptChainView: View {
    @StateObject private var core = PromptChainCore()
    @State private var editorTarget: PromptChainNodeEditorTarget? = nil
    @State private var jsonDocument: PromptChainJSONDocument? = nil
    @State private var showingNewChain = false
    @State private var newChainName = ""
    @State private var showingRename = false
    @State private var renameText = ""
    @State private var showingImport = false
    @State private var importText = ""
    @State private var showingDeleteConfirm = false

    var body: some View {
        NavigationStack {
            List {
                chainSection
                inputSection
                nodesSection
            }
            .navigationTitle("提示词链式编排")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                toolbarContent
            }
            .sheet(item: $editorTarget) { target in
                PromptChainNodeEditorView(target: target, core: core)
            }
            .sheet(item: $jsonDocument) { document in
                jsonSheet(document: document)
            }
            .alert("新建链", isPresented: $showingNewChain) {
                TextField("链名称", text: $newChainName)
                Button("取消", role: .cancel) {
                    newChainName = ""
                }
                Button("创建") {
                    core.createChain(name: newChainName)
                    newChainName = ""
                }
            } message: {
                Text("创建一条空白链，随后添加节点。")
            }
            .alert("重命名链", isPresented: $showingRename) {
                TextField("链名称", text: $renameText)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    if let id = core.store.selectedChainID {
                        core.renameChain(id: id, name: renameText)
                    }
                }
            } message: {
                Text("修改当前链的名称。")
            }
            .alert("导入 JSON", isPresented: $showingImport) {
                TextField("粘贴链 JSON 数组", text: $importText)
                Button("取消", role: .cancel) {
                    importText = ""
                }
                Button("导入") {
                    let count = core.importChains(from: importText)
                    core.lastErrorMessage = count > 0 ? "已导入 \(count) 条链" : "导入失败：JSON 格式不匹配"
                    importText = ""
                }
            } message: {
                Text("仅接受由“导出全部链 JSON”生成的数组格式。")
            }
            .alert("删除当前链", isPresented: $showingDeleteConfirm) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    if let id = core.store.selectedChainID {
                        core.deleteChain(id: id)
                    }
                }
            } message: {
                Text("删除后不可恢复，确定继续吗？")
            }
        }
    }

    // MARK: 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button {
                    showingNewChain = true
                } label: {
                    Label("新建链", systemImage: "plus")
                }
                Button {
                    renameText = core.currentChain?.name ?? ""
                    showingRename = true
                } label: {
                    Label("重命名当前链", systemImage: "pencil")
                }
                Button {
                    if let id = core.store.selectedChainID {
                        core.duplicateChain(id: id)
                    }
                } label: {
                    Label("复制当前链", systemImage: "doc.on.doc")
                }
                Divider()
                Button {
                    jsonDocument = PromptChainJSONDocument(title: "导出当前链", text: core.exportCurrentJSON())
                } label: {
                    Label("导出当前链 JSON", systemImage: "square.and.arrow.up")
                }
                Button {
                    jsonDocument = PromptChainJSONDocument(title: "导出全部链", text: core.exportAllJSON())
                } label: {
                    Label("导出全部链 JSON", systemImage: "square.stack.3d.up")
                }
                Button {
                    showingImport = true
                } label: {
                    Label("导入 JSON", systemImage: "square.and.arrow.down")
                }
                Divider()
                Button(role: .destructive) {
                    showingDeleteConfirm = true
                } label: {
                    Label("删除当前链", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    // MARK: 链区

    private var chainSection: some View {
        Section("链") {
            if core.store.chains.isEmpty {
                Text("还没有链，请从右上角菜单新建。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker("当前链", selection: Binding(
                    get: { return core.store.selectedChainID },
                    set: { newValue in
                        if let identifier = newValue {
                            core.selectChain(id: identifier)
                        }
                    }
                )) {
                    ForEach(core.store.chains) { chain in
                        Text(chain.name).tag(Optional(chain.id))
                    }
                }
                .pickerStyle(.menu)
            }

            HStack {
                Text("节点 \(core.currentNodeCount) 个")
                Spacer()
                Text("累计耗时 \(String(format: "%.2f", core.totalElapsed)) 秒")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: 输入区

    private var inputSection: some View {
        Section("原始输入") {
            TextEditor(text: $core.inputText)
                .frame(height: 90)
            Text("该内容会替换所有节点模板中的 {{input}} 占位符。")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button {
                    Task {
                        await core.runChain()
                    }
                } label: {
                    Label(core.isRunning ? "执行中…" : "执行整条链",
                          systemImage: core.isRunning ? "hourglass" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.isRunning || core.currentNodeCount == 0)

                Button("重置结果") {
                    core.resetRecords()
                }
                .buttonStyle(.bordered)
                .disabled(core.isRunning)
            }

            if core.isRunning {
                ProgressView()
            } else if !core.records.isEmpty {
                HStack {
                    Text("完成 \(core.completedCount)/\(core.currentNodeCount)")
                    Spacer()
                    Button("清空输入") {
                        core.inputText = ""
                    }
                    .font(.caption)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if let message = core.lastErrorMessage {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: 节点区

    private var nodesSection: some View {
        Section("节点链（按顺序执行，上一节点输出注入下一节点）") {
            if core.currentChain?.nodes.isEmpty ?? true {
                Text("暂无节点，点击下方按钮添加。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(core.currentChain?.nodes ?? []) { node in
                let nodeIndex = core.currentChain?.nodes.firstIndex(where: { $0.id == node.id }) ?? 0
                PromptChainNodeRow(
                    index: nodeIndex,
                    node: node,
                    record: core.record(for: node.id),
                    onEdit: {
                        editorTarget = PromptChainNodeEditorTarget(node: node)
                    },
                    onDelete: {
                        core.deleteNode(id: node.id)
                    },
                    onMoveUp: {
                        core.moveNode(id: node.id, offset: -1)
                    },
                    onMoveDown: {
                        core.moveNode(id: node.id, offset: 1)
                    }
                )
            }

            Button {
                editorTarget = PromptChainNodeEditorTarget(node: nil)
            } label: {
                Label("添加节点", systemImage: "plus.circle.fill")
            }
            .disabled(core.currentChain == nil)
        }
    }

    // MARK: JSON 展示

    private func jsonSheet(document: PromptChainJSONDocument) -> some View {
        NavigationStack {
            VStack(spacing: 10) {
                Text("复制下面的 JSON 以保存或分享。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ScrollView {
                    Text(document.text.isEmpty ? "（暂无可导出的数据）" : document.text)
                        .font(.footnote)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    UIPasteboard.general.string = document.text
                } label: {
                    Label("复制到剪贴板", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .disabled(document.text.isEmpty)
            }
            .padding()
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        jsonDocument = nil
                    }
                }
            }
        }
    }
}
