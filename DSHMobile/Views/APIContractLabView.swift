import Foundation
import SwiftUI
import UIKit

// MARK: - 界面专用辅助类型（全部带 APIContractLab 前缀）

/// 主界面分区。
enum APIContractLabSection: String, CaseIterable, Identifiable {
    case endpoints = "接口"
    case validation = "校验"
    case documents = "文档"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .endpoints: return "square.stack.3d.up"
        case .validation: return "checkmark.shield"
        case .documents: return "doc.text"
        }
    }
}

/// 文档导出类型。
enum APIContractLabExportKind: String, Identifiable {
    case markdown = "Markdown"
    case openapi = "OpenAPI JSON"

    var id: String { rawValue }
}

/// 详情导航路由，避免直接使用 UUID 作为导航目标类型。
struct APIContractLabRoute: Identifiable, Hashable {
    let id: UUID
    let endpointID: UUID

    init(endpointID: UUID) {
        self.id = UUID()
        self.endpointID = endpointID
    }
}

// MARK: - 主视图

struct APIContractLabView: View {
    @StateObject private var core = APIContractLabCore.shared

    @State private var section: APIContractLabSection = .endpoints
    @State private var route: APIContractLabRoute?
    @State private var showExport = false
    @State private var exportKind: APIContractLabExportKind = .markdown
    @State private var exportText: String = ""
    @State private var showImport = false
    @State private var importText: String = ""
    @State private var alertMessage: String = ""

    private var markdownPreview: String { core.generateMarkdown() }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { !alertMessage.isEmpty },
            set: { presented in
                if !presented { alertMessage = "" }
            }
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                sectionPicker
                content
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(APIContractLabConfig.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .navigationDestination(for: APIContractLabRoute.self) { route in
                editorDestination(for: route)
            }
            .sheet(isPresented: $showExport) { exportSheet }
            .sheet(isPresented: $showImport) { importSheet }
            .alert("提示", isPresented: alertBinding) {
                Button("好", role: .cancel) {}
            } message: {
                Text(alertMessage)
            }
        }
    }

    // MARK: 顶部

    private var sectionPicker: some View {
        Picker("分区", selection: $section) {
            ForEach(APIContractLabSection.allCases) { item in
                Label(item.rawValue, systemImage: item.icon).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .endpoints:
            endpointsTab
        case .validation:
            validationTab
        case .documents:
            documentsTab
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button {
                    core.addEndpoint()
                } label: {
                    Label("新增接口", systemImage: "plus")
                }
                Button {
                    core.runAllChecks()
                    section = .validation
                } label: {
                    Label("批量校验", systemImage: "checkmark.seal")
                }
                .disabled(core.isRunning)
                Button {
                    core.resetToSamples()
                    alertMessage = "已恢复内置示例契约"
                } label: {
                    Label("恢复示例", systemImage: "arrow.counterclockwise")
                }
                Divider()
                Button(role: .destructive) {
                    core.clearChecks()
                } label: {
                    Label("清空校验历史", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    // MARK: 接口列表

    private var endpointsTab: some View {
        VStack(spacing: 10) {
            statsRow
            searchAndFilter
            if core.filteredEndpoints.isEmpty {
                Spacer()
                ContentUnavailableView(
                    "没有匹配的接口",
                    systemImage: "magnifyingglass",
                    description: Text("调整搜索词或新增一个接口契约")
                )
                Spacer()
            } else {
                List {
                    Section {
                        ForEach(core.filteredEndpoints) { endpoint in
                            NavigationLink(value: APIContractLabRoute(endpointID: endpoint.id)) {
                                endpointRow(endpoint)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    core.deleteEndpoint(endpoint.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                Button {
                                    core.duplicateEndpoint(endpoint.id)
                                } label: {
                                    Label("复制", systemImage: "doc.on.doc")
                                }
                                .tint(.blue)
                            }
                        }
                    } header: {
                        Text("契约定义 · \(core.filteredEndpoints.count) 项")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private var statsRow: some View {
        HStack(spacing: 10) {
            statCard(title: "接口", value: "\(core.endpointCount)", color: .blue)
            statCard(title: "启用", value: "\(core.enabledCount)", color: .green)
            statCard(title: "校验", value: "\(core.checkCount)", color: .orange)
            statCard(title: "通过率", value: "\(Int(core.passRate * 100))%", color: .purple)
        }
        .padding(.horizontal)
    }

    private func statCard(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var searchAndFilter: some View {
        HStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索名称 / URL / 分组", text: $core.searchText)
                    .textFieldStyle(.plain)
                if !core.searchText.isEmpty {
                    Button {
                        core.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))

            Menu {
                Button {
                    core.methodFilter = APIContractLabConfig.allMethods
                } label: {
                    Label("全部方法", systemImage: core.methodFilter == APIContractLabConfig.allMethods ? "checkmark" : "line.horizontal.3")
                }
                ForEach(APIContractLabMethod.allCases) { method in
                    Button {
                        core.methodFilter = method.rawValue
                    } label: {
                        Label(method.rawValue, systemImage: core.methodFilter == method.rawValue ? "checkmark" : "circle")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(core.methodFilter == APIContractLabConfig.allMethods ? "方法" : core.methodFilter)
                        .font(.caption.weight(.semibold))
                    Image(systemName: "chevron.down")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.horizontal)
    }

    private func endpointRow(_ endpoint: APIContractLabEndpoint) -> some View {
        HStack(spacing: 12) {
            Text(endpoint.method.rawValue)
                .font(.caption2.weight(.bold))
                .foregroundStyle(endpoint.method.accentColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(endpoint.method.accentColor.opacity(0.14), in: Capsule())

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(endpoint.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(endpoint.isEnabled ? .primary : .secondary)
                    if !endpoint.isEnabled {
                        Text("停用").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text(endpoint.urlPreview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Label(endpoint.tag, systemImage: "tag")
                    Label("\(endpoint.fieldCount) 字段", systemImage: "list.bullet.rectangle")
                    Label("\(endpoint.expectedStatus)", systemImage: "arrow.right.circle")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button {
                core.toggleEnabled(endpoint.id)
            } label: {
                Image(systemName: endpoint.isEnabled ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(endpoint.isEnabled ? .green : .secondary)
                    .imageScale(.large)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    // MARK: 校验结果

    private var validationTab: some View {
        VStack(spacing: 12) {
            VStack(spacing: 10) {
                Toggle("强制离线样例（不发起真实请求）", isOn: Binding(
                    get: { core.forceOffline },
                    set: { value in
                        core.forceOffline = value
                        core.persist()
                    }
                ))
                .font(.subheadline)

                HStack(spacing: 10) {
                    Button {
                        core.runAllChecks()
                    } label: {
                        Label(core.isRunning ? "校验中…" : "批量校验全部", systemImage: "checkmark.seal.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(core.isRunning)

                    Button {
                        core.clearChecks()
                    } label: {
                        Label("清空", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .disabled(core.checkCount == 0)
                }

                if core.isRunning {
                    ProgressView().progressViewStyle(.linear)
                }

                HStack(spacing: 10) {
                    statCard(title: "总校验", value: "\(core.checkCount)", color: .blue)
                    statCard(title: "通过", value: "\(core.passedCheckCount)", color: .green)
                    statCard(title: "失败", value: "\(core.checkCount - core.passedCheckCount)", color: .red)
                    statCard(title: "通过率", value: "\(Int(core.passRate * 100))%", color: .purple)
                }

                if !core.lastMessage.isEmpty {
                    Text(core.lastMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal)

            if core.checks.isEmpty {
                Spacer()
                ContentUnavailableView(
                    "暂无校验记录",
                    systemImage: "checkmark.shield",
                    description: Text("点击“批量校验全部”开始契约断言")
                )
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(core.checks) { check in
                            checkCard(check)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 20)
                }
            }
        }
    }

    private func checkCard(_ check: APIContractLabCheck) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: check.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(check.passed ? .green : .red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(check.endpointName)
                        .font(.subheadline.weight(.semibold))
                    Text("\(check.mode) · 状态 \(check.actualStatus)/\(check.expectedStatus) · \(check.createdAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(check.passedCount)/\(check.assertions.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(check.passed ? .green : .orange)
            }

            if !check.note.isEmpty {
                Text(check.note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            DisclosureGroup("断言明细（失败 \(check.failedCount) 项）") {
                VStack(spacing: 6) {
                    ForEach(check.assertions) { assertion in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: assertion.passed ? "checkmark" : "exclamationmark.triangle.fill")
                                .foregroundStyle(assertion.passed ? .green : .red)
                                .font(.caption)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(assertion.keyPath)
                                    .font(.caption.weight(.semibold))
                                Text("期望 \(assertion.expected) · 实际 \(assertion.actual)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                if !assertion.note.isEmpty {
                                    Text(assertion.note)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.top, 6)
            }
            .font(.caption)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 文档与导入导出

    private var documentsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("契约文档与 OpenAPI 互通")
                    .font(.title3.weight(.bold))

                HStack(spacing: 10) {
                    Button {
                        exportKind = .markdown
                        exportText = markdownPreview
                        showExport = true
                    } label: {
                        Label("生成 Markdown", systemImage: "doc.text")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        exportKind = .openapi
                        exportText = core.exportOpenAPIJSON()
                        showExport = true
                    } label: {
                        Label("导出 JSON", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    importText = ""
                    showImport = true
                } label: {
                    Label("导入 OpenAPI JSON", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Markdown 预览", systemImage: "eye")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button {
                            UIPasteboard.general.string = markdownPreview
                            alertMessage = "Markdown 已复制到剪贴板"
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                    }
                    Text(markdownPreview)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("说明").font(.subheadline.weight(.semibold))
                    Text("契约校验会逐条断言 HTTP 状态码与响应字段类型，支持点路径（如 data.items.0.name）。在线请求失败或响应非 JSON 时自动使用本地样例降级，保证流程不中断。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
    }

    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Text(exportKind.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextEditor(text: .constant(exportText))
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 260)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                Button {
                    UIPasteboard.general.string = exportText
                    alertMessage = "\(exportKind.rawValue) 已复制到剪贴板"
                } label: {
                    Label("复制全部内容", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Spacer()
            }
            .padding()
            .navigationTitle("导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showExport = false }
                }
            }
        }
    }

    private var importSheet: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Text("粘贴 OpenAPI 风格 JSON，导入后生成接口契约定义。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextEditor(text: $importText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 280)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                HStack(spacing: 10) {
                    Button {
                        importText = core.exportOpenAPIJSON()
                    } label: {
                        Label("填入当前导出", systemImage: "arrow.right.arrow.left")
                    }
                    .buttonStyle(.bordered)
                    Button {
                        let outcome = core.importOpenAPIJSON(importText)
                        alertMessage = outcome.message
                        if outcome.succeeded { showImport = false }
                    } label: {
                        Label("导入", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { showImport = false }
                }
            }
        }
    }

    // MARK: 详情

    @ViewBuilder
    private func editorDestination(for route: APIContractLabRoute) -> some View {
        if let endpoint = core.endpoint(with: route.endpointID) {
            APIContractLabEndpointEditor(
                endpoint: core.endpointBinding(route.endpointID),
                onValidate: { core.runCheck(for: route.endpointID) },
                onDuplicate: { core.duplicateEndpoint(route.endpointID) },
                onDelete: { core.deleteEndpoint(route.endpointID) }
            )
        } else {
            ContentUnavailableView("接口不存在", systemImage: "questionmark.folder")
        }
    }
}

// MARK: - 接口契约编辑器

struct APIContractLabEndpointEditor: View {
    let endpoint: Binding<APIContractLabEndpoint>
    let onValidate: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var newHeaderKey: String = ""
    @State private var newHeaderValue: String = ""

    private var headerKeys: [String] {
        endpoint.wrappedValue.headers.keys.sorted()
    }

    private func fieldBinding(_ id: UUID) -> Binding<APIContractLabField> {
        Binding(
            get: {
                endpoint.wrappedValue.fields.first { $0.id == id } ?? APIContractLabField()
            },
            set: { newValue in
                if let index = endpoint.wrappedValue.fields.firstIndex(where: { $0.id == id }) {
                    endpoint.wrappedValue.fields[index] = newValue
                }
            }
        )
    }

    private func headerBinding(_ key: String) -> Binding<String> {
        Binding(
            get: { endpoint.wrappedValue.headers[key] ?? "" },
            set: { value in
                var headers = endpoint.wrappedValue.headers
                headers[key] = value
                endpoint.wrappedValue.headers = headers
            }
        )
    }

    var body: some View {
        Form {
            Section("基本信息") {
                TextField("接口名称", text: endpoint.name)
                Picker("HTTP 方法", selection: endpoint.method) {
                    ForEach(APIContractLabMethod.allCases) { method in
                        Text(method.rawValue).tag(method)
                    }
                }
                TextField("https://api.example.com/path", text: endpoint.url)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                TextField("分组标签", text: endpoint.tag)
                Stepper("预期状态码：\(endpoint.wrappedValue.expectedStatus)", value: Binding(
                    get: { endpoint.wrappedValue.expectedStatus },
                    set: { endpoint.wrappedValue.expectedStatus = $0 }
                ), in: 100...599)
                Toggle("启用此契约", isOn: endpoint.isEnabled)
            }

            Section("请求头") {
                ForEach(headerKeys, id: \.self) { key in
                    HStack(spacing: 8) {
                        Text(key)
                            .font(.caption.weight(.semibold))
                            .frame(width: 96, alignment: .leading)
                        TextField("值", text: headerBinding(key))
                            .font(.caption)
                        Button {
                            var headers = endpoint.wrappedValue.headers
                            headers.removeValue(forKey: key)
                            endpoint.wrappedValue.headers = headers
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                HStack(spacing: 8) {
                    TextField("名称", text: $newHeaderKey)
                        .font(.caption)
                    TextField("值", text: $newHeaderValue)
                        .font(.caption)
                    Button {
                        let key = newHeaderKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !key.isEmpty else { return }
                        var headers = endpoint.wrappedValue.headers
                        headers[key] = newHeaderValue
                        endpoint.wrappedValue.headers = headers
                        newHeaderKey = ""
                        newHeaderValue = ""
                    } label: {
                        Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                    }
                    .buttonStyle(.borderless)
                    .disabled(newHeaderKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section("请求体（JSON）") {
                TextEditor(text: endpoint.requestBody)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 90)
            }

            Section {
                ForEach(endpoint.wrappedValue.fields) { field in
                    APIContractLabFieldEditor(field: fieldBinding(field.id)) {
                        endpoint.wrappedValue.fields.removeAll { $0.id == field.id }
                    }
                }
                Button {
                    endpoint.wrappedValue.fields.append(APIContractLabField(keyPath: "data.field"))
                } label: {
                    Label("新增字段断言", systemImage: "plus")
                }
            } header: {
                Text("响应 Schema 断言（\(endpoint.wrappedValue.fields.count)）")
            } footer: {
                Text("字段路径支持 a.b.0.c 形式；any 类型跳过类型检查，仅验证存在性。")
            }

            Section {
                Button {
                    onValidate()
                    dismiss()
                } label: {
                    Label("校验此接口契约", systemImage: "checkmark.shield.fill")
                        .frame(maxWidth: .infinity)
                }
                Button {
                    onDuplicate()
                    dismiss()
                } label: {
                    Label("复制此接口", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                Button(role: .destructive) {
                    onDelete()
                    dismiss()
                } label: {
                    Label("删除此接口", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle(endpoint.wrappedValue.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 单条字段断言编辑行。
struct APIContractLabFieldEditor: View {
    @Binding var field: APIContractLabField
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("字段路径，如 data.token", text: $field.keyPath)
                    .font(.caption.monospaced())
                    .textInputAutocapitalization(.never)
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                }
                .buttonStyle(.borderless)
            }
            HStack(spacing: 8) {
                Picker("类型", selection: $field.expectedType) {
                    ForEach(APIContractLabValueType.allCases) { type in
                        Text(type.rawValue).tag(type)
                    }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: 160)
                Toggle("必填", isOn: $field.isRequired)
                    .font(.caption)
            }
            TextField("备注（可选）", text: $field.note)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
