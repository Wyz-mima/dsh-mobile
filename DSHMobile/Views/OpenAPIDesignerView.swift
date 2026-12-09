import Foundation
import SwiftUI
import UIKit

// MARK: - 颜色工具

/// 自包含的十六进制颜色初始化；前缀 oad_ 避免与其他模块同名扩展冲突。
extension Color {
    init(oad_hex: String) {
        let cleaned = oad_hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

/// 请求方法对应的稳定色。
private func oad_methodColor(_ method: OpenAPIDesignerMethod) -> Color {
    switch method {
    case .get: return Color(oad_hex: "#2ED47A")
    case .post: return Color(oad_hex: "#4F7CFF")
    case .put: return Color(oad_hex: "#FF9F43")
    case .patch: return Color(oad_hex: "#9B59FF")
    case .delete: return Color(oad_hex: "#FF5E5E")
    }
}

/// 复制到剪贴板（纯本地操作）。
private func oad_copyToPasteboard(_ text: String) {
    UIPasteboard.general.string = text
}

// MARK: - 端点列表行

/// 列表中的单个端点行：左侧方法徽标 + 路径 + 描述 + 参数数。
struct OpenAPIDesignerEndpointRow: View {
    let endpoint: OpenAPIDesignerEndpoint

    var body: some View {
        HStack(spacing: 10) {
            Text(endpoint.method.rawValue)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 50)
                .padding(.vertical, 4)
                .background(Capsule().fill(oad_methodColor(endpoint.method)))

            VStack(alignment: .leading, spacing: 3) {
                Text(endpoint.path)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(endpoint.summary.isEmpty ? "未填写描述" : endpoint.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("\(endpoint.parameters.count) 参数")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 端点编辑表单

/// 新增 / 编辑端点基本信息；endpointID 为 nil 表示新增。
struct OpenAPIDesignerEditorView: View {
    @ObservedObject var core: OpenAPIDesignerCore
    let endpointID: UUID?
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var path: String
    @State private var method: OpenAPIDesignerMethod
    @State private var summary: String
    @State private var detail: String

    init(core: OpenAPIDesignerCore, endpointID: UUID?, onDone: @escaping () -> Void) {
        self.core = core
        self.endpointID = endpointID
        self.onDone = onDone
        if let identifier = endpointID,
           let endpoint = core.store.endpoints.first(where: { $0.id == identifier }) {
            _path = State(initialValue: endpoint.path)
            _method = State(initialValue: endpoint.method)
            _summary = State(initialValue: endpoint.summary)
            _detail = State(initialValue: endpoint.detail)
        } else {
            _path = State(initialValue: "")
            _method = State(initialValue: .get)
            _summary = State(initialValue: "")
            _detail = State(initialValue: "")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("路径，如 /users/{id}", text: $path)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    Picker("请求方法", selection: $method) {
                        ForEach(OpenAPIDesignerMethod.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    TextField("简短描述", text: $summary)
                }
                Section("详细说明") {
                    TextField("接口说明（可选）", text: $detail, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle(endpointID == nil ? "新建端点" : "编辑端点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
    }

    /// 保存编辑并关闭表单。
    private func save() {
        if let identifier = endpointID {
            core.updateEndpoint(id: identifier,
                                path: path,
                                method: method,
                                summary: summary,
                                detail: detail)
        } else {
            core.addEndpoint(path: path,
                             method: method,
                             summary: summary,
                             detail: detail)
        }
        onDone()
        dismiss()
    }
}

// MARK: - 端点详情（参数 / 字段 / Mock 预览）

/// 端点详情页：展示请求参数、响应字段与本地 Mock 响应，支持增删与重新生成示例。
struct OpenAPIDesignerDetailView: View {
    @ObservedObject var core: OpenAPIDesignerCore
    let endpointID: UUID

    @State private var showingParameterEditor = false
    @State private var showingFieldEditor = false
    @State private var newParamName = ""
    @State private var newParamType: OpenAPIDesignerFieldType = .string
    @State private var newParamLocation = "query"
    @State private var newParamRequired = false
    @State private var newParamDesc = ""
    @State private var newFieldName = ""
    @State private var newFieldType: OpenAPIDesignerFieldType = .string
    @State private var newFieldItemType: OpenAPIDesignerFieldType = .string
    @State private var newFieldSample = ""

    /// 从 store 中实时读取端点，保证编辑后立即刷新。
    private var endpoint: OpenAPIDesignerEndpoint? {
        return core.store.endpoints.first(where: { $0.id == endpointID })
    }

    var body: some View {
        Group {
            if let endpoint = endpoint {
                List {
                    overviewSection(endpoint)
                    parametersSection(endpoint)
                    fieldsSection(endpoint)
                    mockSection()
                }
                .navigationTitle(endpoint.path)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button {
                                core.regenerateExample(for: endpointID)
                            } label: {
                                Label("重新生成示例", systemImage: "wand.and.stars")
                            }
                            Button {
                                oad_copyToPasteboard(core.mockResponse(for: endpointID))
                            } label: {
                                Label("复制 Mock 响应", systemImage: "doc.on.doc")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                .sheet(isPresented: $showingParameterEditor) {
                    parameterEditor
                }
                .sheet(isPresented: $showingFieldEditor) {
                    fieldEditor
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("端点已被删除")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: 各部分区块

    @ViewBuilder
    private func overviewSection(_ endpoint: OpenAPIDesignerEndpoint) -> some View {
        Section("概览") {
            HStack {
                Text("请求方法").foregroundStyle(.secondary)
                Spacer()
                Text(endpoint.method.rawValue)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(oad_methodColor(endpoint.method))
            }
            HStack {
                Text("路径").foregroundStyle(.secondary)
                Spacer()
                Text(endpoint.path)
                    .font(.caption)
                    .lineLimit(1)
            }
            if !endpoint.detail.isEmpty {
                Text(endpoint.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func parametersSection(_ endpoint: OpenAPIDesignerEndpoint) -> some View {
        Section {
            if endpoint.parameters.isEmpty {
                Text("暂无请求参数")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(endpoint.parameters) { parameter in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(parameter.name)
                                    .font(.subheadline.weight(.medium))
                                if parameter.isRequired {
                                    Text("必填")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                            Text("\(parameter.location) · \(parameter.type.displayName)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if !parameter.desc.isEmpty {
                                Text(parameter.desc)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Button {
                            core.deleteParameter(endpointID: endpointID, parameterID: parameter.id)
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button {
                newParamName = ""
                newParamDesc = ""
                showingParameterEditor = true
            } label: {
                Label("添加请求参数", systemImage: "plus.circle")
            }
        } header: {
            Text("请求参数（\(endpoint.parameters.count)）")
        }
    }

    @ViewBuilder
    private func fieldsSection(_ endpoint: OpenAPIDesignerEndpoint) -> some View {
        Section {
            if endpoint.fields.isEmpty {
                Text("暂无响应字段，Mock 示例将为空对象")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(endpoint.fields) { field in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(field.name)
                                .font(.subheadline.weight(.medium))
                            Text(field.type == .array
                                 ? "数组<\(field.itemType?.displayName ?? "字符串")>"
                                 : field.type.displayName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if !field.sample.isEmpty {
                                Text("示例：\(field.sample)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Button {
                            core.deleteField(endpointID: endpointID, fieldID: field.id)
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button {
                newFieldName = ""
                newFieldSample = ""
                showingFieldEditor = true
            } label: {
                Label("添加响应字段", systemImage: "plus.circle")
            }
        } header: {
            Text("响应字段（\(endpoint.fields.count)）")
        } footer: {
            Text(fieldHint(endpoint))
        }
    }

    /// 示例来源提示。
    private func fieldHint(_ endpoint: OpenAPIDesignerEndpoint) -> String {
        return endpoint.isGenerated ? "当前示例由字段类型自动生成。" : "当前示例为固定 JSON，可重新生成覆盖。"
    }

    @ViewBuilder
    private func mockSection() -> some View {
        Section {
            Text(core.mockResponse(for: endpointID))
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(0.12)))

            HStack(spacing: 16) {
                Button {
                    core.regenerateExample(for: endpointID)
                } label: {
                    Label("重新生成", systemImage: "wand.and.stars")
                }
                Button {
                    oad_copyToPasteboard(core.mockResponse(for: endpointID))
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
            }
            .font(.caption)
        } header: {
            Text("Mock 预览（本地返回，无网络请求）")
        }
    }

    // MARK: 参数 / 字段编辑弹层

    private var parameterEditor: some View {
        NavigationStack {
            Form {
                Section("新增请求参数") {
                    TextField("参数名", text: $newParamName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    Picker("类型", selection: $newParamType) {
                        ForEach(OpenAPIDesignerFieldType.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    Picker("位置", selection: $newParamLocation) {
                        ForEach(["query", "path", "header"], id: \.self) { location in
                            Text(location).tag(location)
                        }
                    }
                    Toggle("是否必填", isOn: $newParamRequired)
                    TextField("说明（可选）", text: $newParamDesc)
                }
            }
            .navigationTitle("添加请求参数")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingParameterEditor = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        core.addParameter(to: endpointID,
                                          name: newParamName,
                                          type: newParamType,
                                          location: newParamLocation,
                                          isRequired: newParamRequired,
                                          desc: newParamDesc)
                        showingParameterEditor = false
                    }
                }
            }
        }
    }

    private var fieldEditor: some View {
        NavigationStack {
            Form {
                Section("新增响应字段") {
                    TextField("字段名", text: $newFieldName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    Picker("类型", selection: $newFieldType) {
                        ForEach(OpenAPIDesignerFieldType.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    if newFieldType == .array {
                        Picker("元素类型", selection: $newFieldItemType) {
                            ForEach(OpenAPIDesignerFieldType.allCases) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                    }
                    TextField("自定义示例（可选）", text: $newFieldSample)
                }
            }
            .navigationTitle("添加响应字段")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingFieldEditor = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        core.addField(to: endpointID,
                                      name: newFieldName,
                                      type: newFieldType,
                                      itemType: newFieldItemType,
                                      sample: newFieldSample)
                        showingFieldEditor = false
                    }
                }
            }
        }
    }
}

// MARK: - OpenAPI 导出

/// 展示可复制的 OpenAPI 3.0 JSON 文档。
struct OpenAPIDesignerExportView: View {
    @ObservedObject var core: OpenAPIDesignerCore
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(core.openAPIJSON())
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("OpenAPI 3.0")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("复制") {
                        oad_copyToPasteboard(core.openAPIJSON())
                        copied = true
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if copied {
                    Text("已复制到剪贴板")
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .padding(.bottom, 20)
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                copied = false
                            }
                        }
                }
            }
        }
    }
}

// MARK: - JSON 导入

/// 粘贴端点数组或完整备份 JSON 进行导入。
struct OpenAPIDesignerImportView: View {
    @ObservedObject var core: OpenAPIDesignerCore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("粘贴端点数组或完整备份 JSON")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                TextEditor(text: $text)
                    .font(.system(size: 12, design: .monospaced))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )

                if let error = errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
            .navigationTitle("导入 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        let error = core.importJSON(text)
                        if error == nil {
                            dismiss()
                        } else {
                            errorMessage = error
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 文档信息设置

/// 编辑 OpenAPI info.title / version 与 server.url。
struct OpenAPIDesignerSettingsView: View {
    @ObservedObject var core: OpenAPIDesignerCore
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var version: String
    @State private var serverURL: String

    init(core: OpenAPIDesignerCore) {
        self.core = core
        _title = State(initialValue: core.store.title)
        _version = State(initialValue: core.store.version)
        _serverURL = State(initialValue: core.store.serverURL)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("文档信息") {
                    TextField("标题", text: $title)
                    TextField("版本", text: $version)
                    TextField("服务地址", text: $serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                }
            }
            .navigationTitle("文档信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        core.updateDocumentInfo(title: title, version: version, serverURL: serverURL)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 主视图

/// API Mock / OpenAPI 设计器入口，可无参初始化：OpenAPIDesignerView()。
struct OpenAPIDesignerView: View {
    @StateObject private var core = OpenAPIDesignerCore()
    @State private var showingEditor = false
    @State private var editingEndpointID: UUID? = nil
    @State private var showingExport = false
    @State private var showingImport = false
    @State private var showingSettings = false
    @State private var toast: String? = nil

    var body: some View {
        NavigationStack {
            List {
                ForEach(core.store.endpoints) { endpoint in
                    NavigationLink(value: endpoint.id) {
                        OpenAPIDesignerEndpointRow(endpoint: endpoint)
                    }
                }
                .onDelete { offsets in
                    deleteEndpoints(at: offsets)
                }
            }
            .navigationTitle("API 设计器")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { identifier in
                OpenAPIDesignerDetailView(core: core, endpointID: identifier)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            editingEndpointID = nil
                            showingEditor = true
                        } label: {
                            Label("新建端点", systemImage: "plus")
                        }
                        Divider()
                        Button {
                            showingExport = true
                        } label: {
                            Label("导出 OpenAPI", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            oad_copyToPasteboard(core.exportBackupJSON())
                            toast = "备份 JSON 已复制"
                        } label: {
                            Label("复制备份 JSON", systemImage: "doc.on.doc")
                        }
                        Button {
                            showingImport = true
                        } label: {
                            Label("导入 JSON", systemImage: "square.and.arrow.down")
                        }
                        Button {
                            showingSettings = true
                        } label: {
                            Label("文档信息", systemImage: "gear")
                        }
                        Divider()
                        Button(role: .destructive) {
                            core.resetToDefaults()
                            toast = "已恢复示例端点"
                        } label: {
                            Label("恢复示例数据", systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showingEditor) {
                OpenAPIDesignerEditorView(core: core,
                                          endpointID: editingEndpointID,
                                          onDone: {
                                              showingEditor = false
                                              editingEndpointID = nil
                                          })
            }
            .sheet(isPresented: $showingExport) {
                OpenAPIDesignerExportView(core: core)
            }
            .sheet(isPresented: $showingImport) {
                OpenAPIDesignerImportView(core: core)
            }
            .sheet(isPresented: $showingSettings) {
                OpenAPIDesignerSettingsView(core: core)
            }
            .overlay(alignment: .bottom) {
                if let message = toast {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.75)))
                        .padding(.bottom, 20)
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                                toast = nil
                            }
                        }
                }
            }
        }
    }

    /// 根据 ForEach 的删除偏移移除端点。
    private func deleteEndpoints(at offsets: IndexSet) {
        let identifiers = offsets.compactMap { index -> UUID? in
            guard core.store.endpoints.indices.contains(index) else { return nil }
            return core.store.endpoints[index].id
        }
        for identifier in identifiers {
            core.deleteEndpoint(id: identifier)
        }
    }
}
