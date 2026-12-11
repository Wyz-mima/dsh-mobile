import SwiftUI

struct ToolCallDesignerView: View {
    @StateObject private var store = TCDStore()
    @State private var tab = 0
    @State private var draftTool = TCDTool()
    @State private var showEditor = false
    @State private var selectedToolID: UUID? = nil
    @State private var arguments: [String: String] = [:]
    @State private var validationErrors: [String] = []
    @State private var lastResult: TCDCallRecord? = nil
    @State private var showJSONSheet = false
    @State private var jsonText = ""
    @State private var jsonMode: JSONMode = .tools
    @State private var toast: String? = nil

    private enum JSONMode { case tools, library, prompt }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("视图", selection: $tab) {
                    Text("工具库").tag(0)
                    Text("调用模拟").tag(1)
                    Text("时间线").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                switch tab {
                case 0: libraryView
                case 1: simulatorView
                default: timelineView
                }
            }
            .navigationTitle("Tool Call Designer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showEditor) { editorSheet }
            .sheet(isPresented: $showJSONSheet) { jsonSheet }
            .overlay(alignment: .bottom) { toastView }
        }
    }

    // MARK: - 工具库

    private var libraryView: some View {
        List {
            ForEach(store.filteredTools) { tool in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tool.name).font(.headline)
                        Text(tool.desc).font(.caption).foregroundStyle(.secondary)
                        Text("\(tool.parameters.count) 参数 · 调用 \(store.callCount(for: tool.id)) 次")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 4)
                    Button { openEditor(tool) } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .buttonStyle(.borderless)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    selectedToolID = tool.id
                    prepareArguments(for: tool)
                    tab = 1
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) { store.deleteTool(id: tool.id) } label: {
                        Label("删除", systemImage: "trash")
                    }
                }
            }
        }
        .searchable(text: $store.searchText, prompt: "搜索工具名或描述")
        .overlay {
            if store.filteredTools.isEmpty {
                ContentUnavailableView("暂无工具", systemImage: "tray", description: Text("点击 + 新建，或从菜单导入 JSON"))
            }
        }
    }

    // MARK: - 调用模拟器

    private var simulatorView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("选择工具", selection: $selectedToolID) {
                    Text("请选择工具").tag(nil as UUID?)
                    ForEach(store.tools) { tool in
                        Text(tool.name).tag(tool.id as UUID?)
                    }
                }
                .pickerStyle(.menu)
                if let tool = selectedTool {
                    Text(tool.desc).font(.subheadline).foregroundStyle(.secondary)
                    ForEach(tool.parameters) { param in
                        parameterField(param)
                    }
                    if !validationErrors.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(validationErrors, id: \.self) { error in
                                Label(error, systemImage: "exclamationmark.triangle.fill")
                            }
                        }
                        .font(.caption).foregroundStyle(.red)
                    }
                    Button { runSimulation(tool) } label: {
                        Label("模拟调用", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    if let record = lastResult {
                        resultCard(record)
                    }
                } else {
                    ContentUnavailableView("选择工具开始模拟", systemImage: "hammer", description: Text("仅作定义与模拟，不执行真实系统能力"))
                }
            }
            .padding()
        }
        .onChange(of: selectedToolID) { _, newID in
            if let newID, let tool = store.tools.first(where: { $0.id == newID }) {
                prepareArguments(for: tool)
            }
        }
    }

    private func parameterField(_ param: TCDParameter) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(param.name).font(.subheadline.bold())
                if param.isRequired { Text("必填").font(.caption2).foregroundStyle(.red) }
                Spacer()
                Text(param.type.rawValue).font(.caption2).foregroundStyle(.secondary)
            }
            if !param.desc.isEmpty { Text(param.desc).font(.caption).foregroundStyle(.secondary) }
            if param.enumValues.isEmpty {
                TextField("输入 \(param.type.rawValue)", text: binding(for: param.name))
                    .textFieldStyle(.roundedBorder)
            } else {
                Picker("选择取值", selection: binding(for: param.name)) {
                    Text("未选择").tag("")
                    ForEach(param.enumValues, id: \.self) { value in Text(value).tag(value) }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private func resultCard(_ record: TCDCallRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(record.success ? "调用成功" : "调用失败", systemImage: record.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(record.success ? .green : .red)
                Spacer()
                Text(String(format: "%.2f 秒", record.duration)).font(.caption).foregroundStyle(.secondary)
            }
            Text(record.result).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            if !record.errorMessage.isEmpty {
                Text(record.errorMessage).font(.caption).foregroundStyle(.red)
            }
            Text(record.toolName + " · " + record.timestamp.formatted(date: .omitted, time: .shortened))
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding()
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 时间线

    private var timelineView: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    TCDStatTile(title: "总调用", value: "\(store.records.count)")
                    TCDStatTile(title: "成功", value: "\(store.records.filter { $0.success }.count)")
                    TCDStatTile(title: "工具数", value: "\(store.tools.count)")
                }
            }
            Section("调用记录") {
                ForEach(store.records) { record in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Label(record.toolName, systemImage: record.success ? "checkmark.circle" : "xmark.circle")
                                .foregroundStyle(record.success ? .green : .red)
                            Spacer()
                            Text(String(format: "%.2fs", record.duration)).font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(record.result).font(.caption).lineLimit(3)
                        if !record.arguments.isEmpty {
                            Text(record.arguments.map { "\($0.key)=\($0.value)" }.joined(separator: " & "))
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Text(record.timestamp.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    // MARK: - Toolbar / Sheets

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button { openEditor(nil) } label: { Image(systemName: "plus") }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button("生成 Tools JSON") { showJSON(.tools) }
                Button("导出工具库 JSON") { showJSON(.library) }
                Button("导入工具库 JSON") { importJSON() }
                Button("生成 System Prompt") { showJSON(.prompt) }
                Divider()
                Button("清空时间线", role: .destructive) {
                    store.clearRecords(); toast = "时间线已清空"
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    private var editorSheet: some View {
        NavigationStack {
            TCDToolEditorView(tool: $draftTool)
                .navigationTitle("编辑工具")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showEditor = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            store.upsertTool(draftTool); showEditor = false; toast = "工具已保存"
                        }
                    }
                }
        }
    }

    private var jsonSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: $jsonText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .overlay { RoundedRectangle(cornerRadius: 8).stroke(.quaternary, lineWidth: 1) }
                if jsonMode == .library {
                    Button("应用上方 JSON 并导入") { applyImport() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .navigationTitle(jsonMode == .prompt ? "System Prompt" : "JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { showJSONSheet = false } }
                ToolbarItem(placement: .confirmationAction) {
                    ShareLink(item: jsonText) { Label("分享/复制", systemImage: "square.and.arrow.up") }
                }
            }
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let message = toast {
            Text(message)
                .font(.subheadline)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 24)
                .onTapGesture { toast = nil }
        }
    }

    // MARK: - 辅助

    private var selectedTool: TCDTool? {
        guard let id = selectedToolID else { return nil }
        return store.tools.first { $0.id == id }
    }

    private func binding(for name: String) -> Binding<String> {
        Binding(get: { arguments[name] ?? "" }, set: { arguments[name] = $0 })
    }

    private func prepareArguments(for tool: TCDTool) {
        arguments = [:]
        for param in tool.parameters { arguments[param.name] = "" }
        validationErrors = []
        lastResult = nil
    }

    private func runSimulation(_ tool: TCDTool) {
        validationErrors = TCDValidator.validate(tool: tool, arguments: arguments)
        lastResult = store.simulate(tool: tool, arguments: arguments)
    }

    private func openEditor(_ tool: TCDTool?) {
        if let tool {
            draftTool = tool
        } else {
            draftTool = TCDTool(name: "", desc: "", parameters: [], mockReturn: "{}")
        }
        showEditor = true
    }

    private func showJSON(_ mode: JSONMode) {
        jsonMode = mode
        switch mode {
        case .tools: jsonText = TCDJSONExporter.toolsJSON(store.tools)
        case .library: jsonText = TCDLibraryIO.exportJSON(store.tools)
        case .prompt: jsonText = TCDPromptGenerator.systemPrompt(store.tools)
        }
        showJSONSheet = true
    }

    private func importJSON() {
        jsonMode = .library
        jsonText = TCDLibraryIO.exportJSON(store.tools)
        showJSONSheet = true
        toast = "粘贴 JSON 后点「应用上方 JSON 并导入」"
    }

    private func applyImport() {
        switch TCDLibraryIO.importJSON(jsonText) {
        case .success(let tools):
            store.replaceTools(tools)
            showJSONSheet = false
            toast = "已导入 \(tools.count) 个工具"
        case .failure(let error):
            toast = "导入失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 编辑器子视图

struct TCDToolEditorView: View {
    @Binding var tool: TCDTool

    var body: some View {
        Form {
            Section("基本信息") {
                TextField("工具名，如 get_weather", text: $tool.name)
                TextField("工具描述", text: $tool.desc, axis: .vertical).lineLimit(2...)
                TextField("模拟返回样例，可用 {{参数名}} 占位", text: $tool.mockReturn, axis: .vertical)
                    .lineLimit(2...)
                    .font(.system(.caption, design: .monospaced))
            }
            Section("参数 Schema") {
                ForEach($tool.parameters) { $param in
                    TCDParameterRow(param: $param)
                }
                .onDelete { offsets in
                    tool.parameters.remove(atOffsets: offsets)
                }
                Button { tool.parameters.append(TCDParameter(name: "", type: .string)) } label: {
                    Label("添加参数", systemImage: "plus.circle")
                }
            }
        }
    }
}

private struct TCDParameterRow: View {
    @Binding var param: TCDParameter

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("参数名", text: $param.name).textFieldStyle(.roundedBorder)
                Picker("类型", selection: $param.type) {
                    ForEach(TCDParameterType.allCases) { type in Text(type.rawValue).tag(type) }
                }
                .pickerStyle(.menu)
                .frame(width: 112)
            }
            Toggle("必填", isOn: $param.isRequired)
            TextField("参数描述", text: $param.desc).textFieldStyle(.roundedBorder)
            TextField("枚举值（逗号分隔，可留空）", text: enumBinding).textFieldStyle(.roundedBorder)
        }
        .padding(.vertical, 4)
    }

    private var enumBinding: Binding<String> {
        Binding(
            get: { param.enumValues.joined(separator: ", ") },
            set: { text in
                param.enumValues = text.split(separator: ",")
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
        )
    }
}

private struct TCDStatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.bold())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}
