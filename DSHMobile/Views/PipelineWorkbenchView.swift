//
//  PipelineWorkbenchView.swift
//  DSHMobile · 工具流水线工作台（UI 层）
//
//  仅依赖 SwiftUI / Foundation。Swift 5.9 / iOS 17+，不使用任何 iOS 26 API，
//  无需 #if compiler(>=6.2) + if #available 双保护。
//
//  拆成多个小 View，避免超大 body 触发类型检查超时：
//      PipelineWorkbenchView（入口列表）
//      PipelineSummaryRow / PipelineRunHistoryRow
//      PipelineEditorView / PipelineStepRow / PipelineArgsEditorView / PipelineArgRow
//      PipelineRunView / PipelineRecordList / PipelineTimelineRow / PipelineRunResultView
//      PipelineImportView
//
//  等宽文本用 SwiftUI 的 .system(_, design: .monospaced)；
//  若将来改用 UIFont，请用 UIFont.monospacedSystemFont(ofSize:weight:)。
//

import SwiftUI

// MARK: - 入口

struct PipelineWorkbenchView: View {
    @ObservedObject private var store = ToolPipelineStore.shared
    @State private var draft: ToolPipeline?
    @State private var showImport = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("把多个已存在的工具串成流水线：上一步的输出可注入下一步参数。工具本身不在此重复实现。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("流水线") {
                    if store.pipelines.isEmpty {
                        Text("暂无流水线，点右上角 + 新建或导入。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(store.pipelines) { pipeline in
                        NavigationLink(value: pipeline) {
                            PipelineSummaryRow(pipeline: pipeline)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.delete(pipeline.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            Button {
                                store.duplicate(pipeline.id)
                            } label: {
                                Label("复制", systemImage: "doc.on.doc")
                            }
                            .tint(.blue)
                        }
                    }
                }

                Section("运行历史") {
                    if store.runs.isEmpty {
                        Text("还没有运行记录。").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(store.runs) { run in
                        NavigationLink(value: run) {
                            PipelineRunHistoryRow(run: run)
                        }
                    }
                    if !store.runs.isEmpty {
                        Button("清空历史") { store.clearRuns() }
                    }
                }
            }
            .navigationTitle("工具流水线")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ToolPipeline.self) { pipeline in
                PipelineRunView(pipeline: pipeline)
            }
            .navigationDestination(for: PipelineRun.self) { run in
                PipelineRunDetailView(run: run)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            draft = Self.newPipeline()
                        } label: {
                            Label("新建流水线", systemImage: "plus")
                        }
                        Button {
                            showImport = true
                        } label: {
                            Label("粘贴模型 JSON", systemImage: "doc.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $draft) { pipeline in
                PipelineEditorView(
                    initial: pipeline,
                    onSave: { store.upsert($0); draft = nil },
                    onCancel: { draft = nil }
                )
            }
            .sheet(isPresented: $showImport) {
                PipelineImportView()
            }
        }
    }

    private static func newPipeline() -> ToolPipeline {
        ToolPipeline(
            id: UUID(),
            name: "新流水线",
            summary: "",
            steps: [],
            onError: .stop,
            createdAt: Date(),
            updatedAt: Date()
        )
    }
}

// MARK: - 列表行

private struct PipelineSummaryRow: View {
    let pipeline: ToolPipeline

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(pipeline.name).font(.headline)
            if !pipeline.summary.isEmpty {
                Text(pipeline.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            HStack(spacing: 8) {
                Label("\(pipeline.steps.count) 步", systemImage: "link")
                Label(pipeline.onError.label, systemImage: "exclamationmark.triangle")
            }
            .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}

private struct PipelineRunHistoryRow: View {
    let run: PipelineRun

    var body: some View {
        HStack {
            Image(systemName: run.status.symbol).foregroundStyle(run.status == .completed ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(run.pipelineName).font(.subheadline)
                Text("\(run.status.label) · \(run.records.count) 步 · \(run.elapsedMS) ms")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - 编辑器

private struct PipelineEditorView: View {
    @State private var local: ToolPipeline
    @Environment(\.dismiss) private var dismiss
    @State private var editingStep: PipelineStep?

    let onSave: (ToolPipeline) -> Void
    let onCancel: () -> Void

    init(initial: ToolPipeline,
         onSave: @escaping (ToolPipeline) -> Void,
         onCancel: @escaping () -> Void) {
        _local = State(initialValue: initial)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("名称", text: $local.name)
                    TextField("说明", text: $local.summary)
                    Picker("失败处理", selection: $local.onError) {
                        ForEach(PipelineErrorPolicy.allCases) { Text($0.label).tag($0) }
                    }
                }

                Section("步骤（按顺序执行）") {
                    ForEach($local.steps, id: \.id) { $step in
                        PipelineStepRow(step: $step, onEditArgs: {
                            editingStep = $step.wrappedValue
                        })
                    }
                    .onMove { source, destination in
                        local.steps.move(fromOffsets: source, toOffset: destination)
                    }
                    .onDelete { offsets in
                        local.steps.remove(atOffsets: offsets)
                    }
                    Button {
                        addStep()
                    } label: {
                        Label("添加步骤", systemImage: "plus.circle")
                    }
                }

                if !local.validationErrors.isEmpty {
                    Section("配置问题") {
                        ForEach(local.validationErrors, id: \.self) { problem in
                            Text(problem).font(.caption).foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle("编辑流水线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onCancel(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { onSave(local); dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }
            .sheet(item: $editingStep) { step in
                if let index = local.steps.firstIndex(where: { $0.id == step.id }) {
                    PipelineArgsEditorView(args: Binding(
                        get: { local.steps[index].args },
                        set: { local.steps[index].args = $0 }
                    ))
                }
            }
        }
    }

    private func addStep() {
        let count = local.steps.count + 1
        let step = PipelineStep(
            id: UUID(),
            alias: "step\(count)",
            tool: "",
            args: [:],
            note: ""
        )
        local.steps.append(step)
    }
}

private struct PipelineStepRow: View {
    @Binding var step: PipelineStep
    let onEditArgs: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("别名", text: $step.alias)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                TextField("工具名", text: $step.tool)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
            }
            TextField("用途说明（可选）", text: $step.note)
                .textFieldStyle(.roundedBorder)
            Button(action: onEditArgs) {
                Label("参数 \(step.args.count) 项", systemImage: "curlybraces")
                    .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct PipelineArgsEditorView: View {
    @Binding var args: [String: PipelineValue]
    @Environment(\.dismiss) private var dismiss

    private var keys: [String] { args.keys.sorted() }

    var body: some View {
        NavigationStack {
            List {
                ForEach(keys, id: \.self) { key in
                    PipelineArgRow(
                        key: key,
                        value: Binding(
                            get: { args[key] ?? PipelineValue.literal("") },
                            set: { args[key] = $0 }
                        )
                    )
                }
                .onDelete { offsets in
                    for index in offsets where keys.indices.contains(index) {
                        args.removeValue(forKey: keys[index])
                    }
                }
                Button {
                    addArgument()
                } label: {
                    Label("添加参数", systemImage: "plus")
                }
            }
            .navigationTitle("参数模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func addArgument() {
        var index = 1
        while args["arg\(index)"] != nil { index += 1 }
        args["arg\(index)"] = PipelineValue.literal("")
    }
}

private struct PipelineArgRow: View {
    let key: String
    @Binding var value: PipelineValue

    private var pathText: Binding<String> {
        Binding(
            get: { value.path.joined(separator: ",") },
            set: { text in
                value.path = text.split(separator: ",")
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(key)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
            Picker("来源", selection: $value.kind) {
                Text("字面量").tag(PipelineValue.Kind.literal)
                Text("步骤输出").tag(PipelineValue.Kind.fromStep)
                Text("流水线输入").tag(PipelineValue.Kind.fromInput)
            }
            .pickerStyle(.segmented)
            TextField(placeholder, text: $value.text)
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
            if value.kind != .literal {
                TextField("路径，逗号分隔（如 result,contacts,0,name）", text: pathText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption2, design: .monospaced))
                TextField("取不到时的默认值", text: $value.fallback)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.vertical, 4)
    }

    private var placeholder: String {
        switch value.kind {
        case .literal: return "字面量（支持 JSON 对象/数组）"
        case .fromStep: return "来源步骤的 alias"
        case .fromInput: return "输入 JSON 的 key"
        }
    }
}

// MARK: - 运行页

private struct PipelineRunView: View {
    let pipeline: ToolPipeline
    @ObservedObject private var store = ToolPipelineStore.shared
    @State private var inputText = "{}"
    @State private var showConfirm = false
    @State private var parseError = ""

    private var current: PipelineRun? {
        guard let run = store.currentRun, run.pipelineID == pipeline.id else { return nil }
        return run
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PipelineHeader(pipeline: pipeline)

                VStack(alignment: .leading, spacing: 6) {
                    Text("输入 JSON（可用 $fromInput 引用）").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $inputText)
                        .font(.system(.caption, design: .monospaced))
                        .frame(height: 90)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                    if !parseError.isEmpty {
                        Text(parseError).font(.caption).foregroundStyle(.red)
                    }
                }

                HStack {
                    Button {
                        showConfirm = true
                    } label: {
                        Label("运行", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isRunning)

                    Button(role: .destructive) {
                        store.cancel()
                    } label: {
                        Label("停止", systemImage: "stop.fill")
                    }
                    .disabled(!store.isRunning)

                    Spacer()
                    if !store.statusText.isEmpty {
                        Text(store.statusText).font(.caption).foregroundStyle(.secondary)
                    }
                }

                if let current {
                    PipelineRunResultView(run: current)
                }

                if let current, !current.records.isEmpty {
                    SectionLabel(title: "执行时间线")
                    PipelineRecordList(records: current.records)
                } else if !store.liveRecords.isEmpty {
                    SectionLabel(title: "执行时间线")
                    PipelineRecordList(records: store.liveRecords)
                }
            }
            .padding()
        }
        .navigationTitle("运行流水线")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("确认执行", isPresented: $showConfirm) {
            Button("依次执行 \(pipeline.steps.count) 步") { launch() }
        } message: {
            Text("将调用：" + pipeline.steps.map { $0.tool }.joined(separator: " → "))
        }
    }

    private func launch() {
        parseError = ""
        guard let data = inputText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dict = object as? [String: Any] else {
            parseError = "输入必须是 JSON 对象"
            return
        }
        guard pipeline.validationErrors.isEmpty else {
            parseError = pipeline.validationErrors.first ?? "流水线校验未通过"
            return
        }
        Task { await store.run(pipeline: pipeline, input: dict) }
    }
}

private struct PipelineHeader: View {
    let pipeline: ToolPipeline

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(pipeline.name).font(.title3.bold())
            if !pipeline.summary.isEmpty {
                Text(pipeline.summary).font(.caption).foregroundStyle(.secondary)
            }
            Text("步骤：\(pipeline.steps.map { $0.alias }.joined(separator: " → "))")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
    }
}

private struct SectionLabel: View {
    let title: String
    var body: some View {
        Text(title).font(.headline).padding(.top, 4)
    }
}

private struct PipelineRecordList: View {
    let records: [PipelineStepRecord]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(records) { record in
                PipelineTimelineRow(record: record)
            }
        }
    }
}

private struct PipelineTimelineRow: View {
    let record: PipelineStepRecord

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: record.symbol)
                .foregroundStyle(record.ok ? .green : .red)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(record.alias).font(.subheadline.bold())
                    Text(record.tool)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Text("\(record.elapsedMS) ms · 参数 \(record.resolvedArgsJSON)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                if !record.ok {
                    Text(record.errorText).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct PipelineRunResultView: View {
    let run: PipelineRun

    private var pretty: String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: run.finalPayload, options: [.prettyPrinted, .sortedKeys]
        ), let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: run.status.symbol)
                Text("运行结果：\(run.status.label) · \(run.elapsedMS) ms")
                    .font(.subheadline.bold())
            }
            Text(pretty)
                .font(.system(.caption2, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

private struct PipelineRunDetailView: View {
    let run: PipelineRun

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PipelineRunResultView(run: run)
                if !run.records.isEmpty {
                    SectionLabel(title: "时间线")
                    PipelineRecordList(records: run.records)
                }
                Text("输入：\(run.inputJSON)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle(run.pipelineName)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 模型 JSON 导入

private struct PipelineImportView: View {
    @ObservedObject private var store = ToolPipelineStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var text = PipelineImportView.sample
    @State private var message = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("粘贴模型输出的流水线 JSON（自动跳过 ```json 围栏与说明文字）。")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.system(.caption, design: .monospaced))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                Text(message).font(.caption).foregroundStyle(.red)
                HStack {
                    Button("填入示例") { text = PipelineImportView.sample }
                    Spacer()
                    Button("解析并保存") { commit() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .navigationTitle("导入流水线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func commit() {
        guard let pipeline = PipelineParser.parse(text) else {
            message = "解析失败：未找到合法的 steps 数组"
            return
        }
        guard pipeline.validationErrors.isEmpty else {
            message = pipeline.validationErrors.first ?? "流水线校验未通过"
            return
        }
        store.upsert(pipeline)
        dismiss()
    }

    private static let sample = """
    {
      "name": "查联系人并拨号",
      "summary": "先按姓名查通讯录，再把第一个号码喂给拨号工具",
      "onError": "stop",
      "steps": [
        {
          "alias": "find",
          "tool": "native_contacts",
          "args": { "query": { "$literal": "张三" }, "limit": "5" }
        },
        {
          "alias": "call",
          "tool": "native_open",
          "args": {
            "phone": { "$fromStep": "find", "path": ["result", "contacts", "0", "phones", "0"], "fallback": "" }
          }
        }
      ]
    }
    """
}
