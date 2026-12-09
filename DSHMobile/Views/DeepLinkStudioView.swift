import SwiftUI

/// 深链管理器主界面：模板列表、参数填充、生成结果、解析展示、二维码与测试唤起
/// 可无参初始化：DeepLinkStudioView()
struct DeepLinkStudioView: View {
    @StateObject private var core = DeepLinkStudioCore()
    @State private var editingTemplate: DeepLinkStudioTemplate?
    @State private var isEditingNew = false

    var body: some View {
        NavigationStack {
            List {
                templatesSection
                parametersSection
                resultSection
            }
            .navigationTitle("深链管理器")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        isEditingNew = true
                        editingTemplate = makeBlankTemplate()
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editingTemplate) { template in
                DeepLinkStudioEditorView(template: template) { updated in
                    if isEditingNew {
                        core.addTemplate(updated)
                    } else {
                        core.updateTemplate(updated)
                    }
                }
            }
            .alert(Text(core.message), isPresented: $core.showMessage) {
                Button("好的", role: .cancel) {}
            }
        }
    }

    // MARK: 模板列表

    private var templatesSection: some View {
        Section("深链模板") {
            if core.templates.isEmpty {
                Text("暂无模板，点击右上角 + 添加").foregroundStyle(.secondary)
            } else {
                ForEach(core.templates) { template in
                    HStack {
                        Image(systemName: template.id == core.selectedTemplateID ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(template.id == core.selectedTemplateID ? .blue : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(template.name).font(.body)
                            Text(templatePreview(template))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        core.selectTemplate(id: template.id)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            core.deleteTemplate(id: template.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            isEditingNew = false
                            editingTemplate = template
                        } label: {
                            Label("编辑", systemImage: "square.and.pencil")
                        }
                        .tint(.orange)
                    }
                }
            }
        }
    }

    /// 模板预览文案
    private func templatePreview(_ template: DeepLinkStudioTemplate) -> String {
        var text = "\(template.scheme)://\(template.host)\(template.path)"
        if !template.parameters.isEmpty {
            text += "  · \(template.parameters.count) 个参数"
        }
        return text
    }

    // MARK: 参数填充

    private var parametersSection: some View {
        Section("参数填充") {
            if let template = core.selectedTemplate {
                if template.parameters.isEmpty {
                    Text("该模板没有查询参数").foregroundStyle(.secondary)
                } else {
                    ForEach(template.parameters) { parameter in
                        HStack {
                            Text(parameter.key)
                                .frame(width: 90, alignment: .leading)
                                .font(.caption)
                            TextField(parameter.defaultValue, text: Binding(
                                get: { core.parameterValues[parameter.id.uuidString] ?? parameter.defaultValue },
                                set: { newValue in
                                    core.parameterValues[parameter.id.uuidString] = newValue
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }
                    }
                }
                Button("生成完整链接") {
                    core.generateURL()
                }
            } else {
                Text("请先添加或选择一个模板").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 生成结果

    private var resultSection: some View {
        Section("生成结果") {
            if !core.generatedURL.isEmpty {
                Text(core.generatedURL)
                    .font(.footnote)
                    .textSelection(.enabled)

                HStack(spacing: 12) {
                    Button("复制到剪贴板") {
                        core.copyToClipboard()
                    }
                    Button("测试打开") {
                        core.testOpen()
                    }
                }

                if let result = core.parseResult {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("解析结果", systemImage: "link")
                        detailRow("Scheme", result.scheme)
                        detailRow("Host", result.host)
                        detailRow("Path", result.path)
                        detailRow("Fragment", result.fragment)
                        if result.queryItems.isEmpty {
                            Text("查询参数：无")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(result.queryItems) { item in
                                detailRow(item.name, item.value)
                            }
                        }
                    }
                    .padding(.top, 4)
                }

                if let qr = core.qrImage {
                    VStack(spacing: 6) {
                        Image(uiImage: qr)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(width: 200, height: 200)
                        Text("扫码打开该深链")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                }
            } else {
                Text("填写参数后点击“生成完整链接”").foregroundStyle(.secondary)
            }
        }
    }

    /// 解析结果单行展示
    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            Text(value.isEmpty ? "（空）" : value)
                .textSelection(.enabled)
            Spacer()
        }
        .font(.caption)
    }

    /// 新建空白模板
    private func makeBlankTemplate() -> DeepLinkStudioTemplate {
        var template = DeepLinkStudioTemplate()
        template.name = "新模板"
        template.scheme = "dshmobile"
        template.host = ""
        template.path = ""
        template.parameters = []
        return template
    }
}

/// 模板编辑界面：scheme / host / path / 查询参数
struct DeepLinkStudioEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DeepLinkStudioTemplate
    @State private var newParamKey: String = ""
    @State private var newParamValue: String = ""
    var onSave: (DeepLinkStudioTemplate) -> Void

    init(template: DeepLinkStudioTemplate, onSave: @escaping (DeepLinkStudioTemplate) -> Void) {
        _draft = State(initialValue: template)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("名称", text: $draft.name)
                    TextField("Scheme（如 dshmobile）", text: $draft.scheme)
                        .textInputAutocapitalization(.never)
                    TextField("Host（如 chat）", text: $draft.host)
                        .textInputAutocapitalization(.never)
                    TextField("Path（如 /detail）", text: $draft.path)
                        .textInputAutocapitalization(.never)
                }

                Section("查询参数") {
                    ForEach(draft.parameters.indices, id: \.self) { index in
                        HStack {
                            TextField("键", text: $draft.parameters[index].key)
                                .textFieldStyle(.roundedBorder)
                            TextField("默认值", text: $draft.parameters[index].defaultValue)
                                .textFieldStyle(.roundedBorder)
                            Button(role: .destructive) {
                                draft.parameters.remove(at: index)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    HStack {
                        TextField("新参数键", text: $newParamKey)
                            .textFieldStyle(.roundedBorder)
                        TextField("默认值", text: $newParamValue)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            addParameter()
                        } label: {
                            Image(systemName: "plus.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .disabled(newParamKey.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle("编辑模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(draft)
                        dismiss()
                    }
                }
            }
        }
    }

    /// 添加新查询参数
    private func addParameter() {
        var parameter = DeepLinkStudioParameter()
        parameter.key = newParamKey.trimmingCharacters(in: .whitespaces)
        parameter.defaultValue = newParamValue
        draft.parameters.append(parameter)
        newParamKey = ""
        newParamValue = ""
    }
}
