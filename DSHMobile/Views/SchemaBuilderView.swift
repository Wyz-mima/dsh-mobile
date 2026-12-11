import SwiftUI

struct SchemaBuilderView: View {
    @StateObject private var store = SchemaBuilderStore()
    @State private var selection = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("面板", selection: $selection) {
                    Text("字段").tag(0)
                    Text("Schema").tag(1)
                    Text("校验").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                Group {
                    if selection == 0 {
                        fieldsPanel
                    } else if selection == 1 {
                        schemaPanel
                    } else {
                        validationPanel
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !store.status.isEmpty {
                    Text(store.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                }
            }
            .navigationTitle("SchemaBuilder AI")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var fieldsPanel: some View {
        List {
            Section {
                ForEach(store.fields) { field in
                    SchemaBuilderFieldCard(field: field, store: store)
                }
                .onMove { indices, destination in
                    guard let from = indices.first,
                          store.fields.indices.contains(from),
                          store.fields.indices.contains(min(max(destination, 0), store.fields.count - 1)) else { return }
                    let src = store.fields[from].id
                    let dst = store.fields[min(max(destination, 0), store.fields.count - 1)].id
                    store.move(from: src, to: dst)
                }
                .onDelete { set in
                    let ids = set.compactMap { store.fields.indices.contains($0) ? store.fields[$0].id : nil }
                    for id in ids { store.remove(id) }
                }
            } header: {
                HStack {
                    Text("字段定义（拖动排序）")
                    Spacer()
                    Button("添加") { store.addField() }
                }
            }
        }
        .toolbar { EditButton() }
    }

    private var schemaPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("JSON Schema · Draft 2020-12").font(.headline)
                SchemaBuilderCodeBlock(title: "实时 Schema", text: store.schemaText)

                ShareLink(item: store.exportData, preview: SharePreview("schema.json")) {
                    Label("导出 .json 文件", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)

                Divider()

                Text("给 AI 的 System Prompt 片段").font(.headline)
                SchemaBuilderCodeBlock(title: "Prompt", text: store.promptText)

                Divider()

                Text("反向导入 Schema").font(.headline)
                TextEditor(text: $store.importText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 110)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                HStack {
                    Button("解析并替换字段") { store.importSchema() }
                        .buttonStyle(.borderedProminent)
                    Button("填入当前 Schema") { store.importText = store.schemaText }
                        .buttonStyle(.bordered)
                }
            }
            .padding()
        }
    }

    private var validationPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("样例 JSON 校验").font(.headline)
                TextEditor(text: $store.validationText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                HStack {
                    Button("运行校验") { store.runValidation() }
                        .buttonStyle(.borderedProminent)
                    Button("生成符合 Schema 的样例") { store.fillSample() }
                        .buttonStyle(.bordered)
                }
                Divider()
                if store.issues.isEmpty {
                    if !store.validationText.isEmpty {
                        Label("未发现问题", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                } else {
                    ForEach(store.issues) { issue in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(issue.path).font(.caption.monospaced()).foregroundStyle(.secondary)
                                Text(issue.message).font(.subheadline)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .padding()
        }
    }
}

struct SchemaBuilderFieldCard: View {
    let field: SchemaBuilderField
    @ObservedObject var store: SchemaBuilderStore
    @State private var enumDraft = ""

    private func bind<T>(_ keyPath: WritableKeyPath<SchemaBuilderField, T>) -> Binding<T> {
        Binding(
            get: { field[keyPath: keyPath] },
            set: { value in store.update(field.id) { $0[keyPath: keyPath] = value } }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                TextField("字段名", text: bind(\.name)).textFieldStyle(.roundedBorder)
                Picker("", selection: bind(\.type)) {
                    ForEach(SchemaBuilderFieldType.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .frame(width: 100)
                Toggle("必填", isOn: bind(\.isRequired)).toggleStyle(.switch)
            }

            HStack(spacing: 6) {
                TextField("字段描述（可 AI 润色）", text: bind(\.desc)).textFieldStyle(.roundedBorder)
                Button {
                    let s = store
                    let id = field.id
                    Task { await s.polish(id) }
                } label: {
                    if store.polishingID == field.id {
                        ProgressView()
                    } else {
                        Image(systemName: "sparkles")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(store.polishingID != nil)
            }

            TextField("默认值（留空自动生成）", text: bind(\.defaultValue)).textFieldStyle(.roundedBorder)

            enumEditor

            if field.type == .object || field.type == .array {
                DisclosureGroup("子字段（\(field.children.count)）") {
                    ForEach(field.children) { child in
                        SchemaBuilderChildRow(parentID: field.id, child: child, store: store)
                    }
                    Button("添加子字段") { store.addChild(field.id) }
                        .buttonStyle(.borderless)
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 6)
    }

    private var enumEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !field.enumValues.isEmpty {
                HStack(spacing: 6) {
                    ForEach(field.enumValues.indices, id: \.self) { i in
                        HStack(spacing: 2) {
                            Text(field.enumValues[i]).font(.caption)
                            Button { store.removeEnum(field.id, at: i) } label: {
                                Image(systemName: "xmark.circle.fill").font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                    }
                }
            }
            HStack {
                TextField("新增枚举值", text: $enumDraft).textFieldStyle(.roundedBorder)
                Button("添加") {
                    store.addEnum(field.id, value: enumDraft)
                    enumDraft = ""
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

struct SchemaBuilderChildRow: View {
    let parentID: UUID
    let child: SchemaBuilderField
    @ObservedObject var store: SchemaBuilderStore

    private func bind<T>(_ keyPath: WritableKeyPath<SchemaBuilderField, T>) -> Binding<T> {
        Binding(
            get: { child[keyPath: keyPath] },
            set: { value in store.updateChild(parentID, child.id) { $0[keyPath: keyPath] = value } }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                TextField("子字段名", text: bind(\.name)).textFieldStyle(.roundedBorder)
                Picker("", selection: bind(\.type)) {
                    ForEach(SchemaBuilderFieldType.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .frame(width: 88)
                Toggle("必填", isOn: bind(\.isRequired)).labelsHidden()
                Button(role: .destructive) { store.removeChild(parentID, child.id) } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }
            TextField("子字段描述", text: bind(\.desc)).textFieldStyle(.roundedBorder)
        }
        .padding(.leading, 10)
        .font(.caption)
    }
}

struct SchemaBuilderCodeBlock: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Button { SchemaBuilderClipboard.copy(text) } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderless)
            }
            Text(text.isEmpty ? " " : text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
