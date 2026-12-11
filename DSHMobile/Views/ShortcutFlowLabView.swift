import SwiftUI

/// 快捷指令实验室主界面：可视化编排 Shortcuts 风格动作链。
/// 全程使用本地演示数据，不调用任何权限框架，零权限即可完整运行。
struct ShortcutFlowLabView: View {
    @StateObject private var core = ShortcutFlowLabCore()

    @State private var showingAddFlow = false
    @State private var newFlowName = ""
    @State private var showingExport = false
    @State private var showingImport = false
    @State private var importText = ""

    var body: some View {
        NavigationStack {
            List {
                flowSection

                if let flow = core.selectedFlow {
                    nameSection
                    actionSection(flow: flow)
                    paletteSection
                    simulationSection
                }
            }
            .navigationTitle("快捷指令实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .alert("新建流程", isPresented: $showingAddFlow) {
                TextField("流程名称", text: $newFlowName)
                Button("取消", role: .cancel) { }
                Button("创建") {
                    core.addFlow(name: newFlowName)
                    newFlowName = ""
                }
            }
            .sheet(isPresented: $showingExport) { exportSheet }
            .sheet(isPresented: $showingImport) { importSheet }
            .overlay(alignment: .bottom) { toastOverlay }
            .onChange(of: core.toastMessage) { _ in
                Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    core.clearToast()
                }
            }
        }
    }

    // MARK: - 流程选择
    private var flowSection: some View {
        Section("流程") {
            Picker("选择流程", selection: Binding(
                get: { core.selectedFlowID ?? UUID() },
                set: { core.selectFlow(id: $0) }
            )) {
                ForEach(core.flows) { flow in
                    Text(flow.name).tag(flow.id)
                }
            }
            .pickerStyle(.menu)

            HStack(spacing: 12) {
                Button {
                    showingAddFlow = true
                    newFlowName = ""
                } label: {
                    Label("新建", systemImage: "plus")
                }
                Button {
                    if let id = core.selectedFlowID { core.duplicateFlow(id: id) }
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                Button(role: .destructive) {
                    if let id = core.selectedFlowID { core.deleteFlow(id: id) }
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
            .buttonStyle(.borderless)
        }
    }

    // MARK: - 流程名称
    private var nameSection: some View {
        Section("流程名称") {
            TextField("名称", text: Binding(
                get: { core.selectedFlow?.name ?? "" },
                set: { core.updateFlowName($0) }
            ))
            .textFieldStyle(.roundedBorder)
        }
    }

    // MARK: - 动作链
    private func actionSection(flow: ShortcutFlowLabFlow) -> some View {
        Section("动作链（\(flow.actions.count)）") {
            if flow.actions.isEmpty {
                Text("还没有动作，从下方「添加动作」开始编排。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(flow.actions) { action in
                actionRow(action: action)
            }
        }
    }

    private func actionRow(action: ShortcutFlowLabAction) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: action.kind.symbol)
                .foregroundStyle(flowColor(action.kind.tintKey))
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 4) {
                Text(action.kind.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(action.isEnabled ? .primary : .secondary)
                TextField(action.kind.paramLabel, text: Binding(
                    get: { action.param },
                    set: { core.updateActionParam(id: action.id, param: $0) }
                ))
                .font(.caption)
                .textFieldStyle(.roundedBorder)
                .disabled(!action.isEnabled)
            }

            Spacer(minLength: 4)

            VStack(spacing: 2) {
                Button { core.moveAction(id: action.id, offset: -1) } label: {
                    Image(systemName: "chevron.up")
                }
                Button { core.moveAction(id: action.id, offset: 1) } label: {
                    Image(systemName: "chevron.down")
                }
            }
            .buttonStyle(.borderless)

            Toggle("", isOn: Binding(
                get: { action.isEnabled },
                set: { newValue in
                    if newValue != action.isEnabled { core.toggleAction(id: action.id) }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)

            Button(role: .destructive) {
                core.removeAction(id: action.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    // MARK: - 动作面板
    private var paletteSection: some View {
        Section("添加动作") {
            ForEach(ShortcutFlowLabActionKind.allCases) { kind in
                Button {
                    core.addAction(kind: kind)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: kind.symbol)
                            .foregroundStyle(flowColor(kind.tintKey))
                        Text(kind.displayName)
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(kind.paramLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - 模拟运行
    private var simulationSection: some View {
        Section("模拟运行") {
            Button {
                core.runSimulation()
            } label: {
                Label("运行当前流程", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)

            ForEach(core.simulationLog, id: \.self) { line in
                Text(line)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 工具栏
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showingExport = true
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showingImport = true
            } label: {
                Image(systemName: "square.and.arrow.down")
            }
        }
    }

    // MARK: - 导出面板
    private var exportSheet: some View {
        NavigationStack {
            ScrollView {
                Text(core.exportJSON())
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("导出 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showingExport = false }
                }
            }
        }
    }

    // MARK: - 导入面板
    private var importSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("粘贴之前导出的 JSON 文本，点击导入覆盖当前全部流程。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextEditor(text: $importText)
                    .font(.system(.caption, design: .monospaced))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                    )
                Button {
                    if core.importJSON(importText) {
                        showingImport = false
                        importText = ""
                    }
                } label: {
                    Label("导入", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                Spacer()
            }
            .padding()
            .navigationTitle("导入 JSON")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 轻提示
    private var toastOverlay: some View {
        Group {
            if let message = core.toastMessage {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.75), in: Capsule())
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut, value: core.toastMessage)
    }

    // MARK: - 颜色映射（系统色，兼容深浅色模式）
    private func flowColor(_ key: String) -> Color {
        switch key {
        case "blue":   return .blue
        case "green":  return .green
        case "orange": return .orange
        case "purple": return .purple
        default:       return .gray
        }
    }
}

#Preview {
    ShortcutFlowLabView()
}
