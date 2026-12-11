import Foundation
import SwiftUI

// SwiftUISnippetGenView.swift — 主入口 SwiftUISnippetGenView
// 三个分页: 配置(表单) / 代码(高亮+复制+导出) / 片段库(增删改查+搜索+持久化)

struct SwiftUISnippetGenView: View {
    @State private var config = SGenComponentConfig()
    @State private var templateCode: String?
    @State private var snippetName = ""
    @State private var showSaveAlert = false
    @State private var showCopyToast = false
    @State private var searchText = ""
    @State private var editingSnippet: SGenSnippet?
    @State private var editName = ""
    @State private var editCode = ""
    @StateObject private var store = SGenStore()

    private var generatedCode: String { templateCode ?? SGenCodeGenerator.generateCode(config) }

    private var filteredSnippets: [SGenSnippet] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return store.snippets }
        return store.snippets.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.code.localizedCaseInsensitiveContains(q)
        }
    }

    init() {}

    var body: some View {
        NavigationStack {
            TabView {
                designTab.tabItem { Label("配置", systemImage: "slider.horizontal.3") }
                codeTab.tabItem { Label("代码", systemImage: "chevron.left.forwardslash.chevron.right") }
                libraryTab.tabItem { Label("片段库", systemImage: "folder") }
            }
            .navigationTitle("SwiftUI 代码生成器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { copyCode() } label: { Label("复制代码", systemImage: "doc.on.doc") }
                        Button { showSaveAlert = true } label: { Label("保存到片段库", systemImage: "square.and.arrow.down") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .alert("保存片段", isPresented: $showSaveAlert) {
                TextField("片段名称", text: $snippetName)
                Button("保存") {
                    let name = snippetName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !name.isEmpty { store.add(name: name, code: generatedCode) }
                    snippetName = ""
                }
                Button("取消", role: .cancel) { snippetName = "" }
            } message: { Text("将当前生成的代码保存到本地片段库") }
            .overlay(alignment: .bottom) {
                if showCopyToast {
                    Text("已复制到剪贴板").font(.subheadline)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Color.black.opacity(0.75)).foregroundStyle(Color.white)
                        .clipShape(Capsule()).padding(.bottom, 24).transition(.opacity)
                }
            }
            .animation(.easeInOut, value: showCopyToast)
        }
        .sheet(item: $editingSnippet) { snippet in editSheet(snippet: snippet) }
    }

    // MARK: - 通用辅助

    private func copyCode() {
        UIPasteboard.general.string = generatedCode
        showCopyToast = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            showCopyToast = false
        }
    }

    /// 绑定到配置字段; 任意修改即清除模板覆盖, 恢复实时生成
    private func boundConfig<T>(_ keyPath: WritableKeyPath<SGenComponentConfig, T>) -> Binding<T> {
        let cfg = $config
        let tpl = $templateCode
        return Binding(
            get: { cfg.wrappedValue[keyPath: keyPath] },
            set: { value in
                var updated = cfg.wrappedValue
                updated[keyPath: keyPath] = value
                cfg.wrappedValue = updated
                tpl.wrappedValue = nil
            }
        )
    }

    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func labelled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(Color.secondary)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 配置页

    private var designTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section(title: "组件类型") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                        ForEach(SGenComponentKind.allCases) { kind in componentChip(kind) }
                    }
                }
                section(title: "快速模板") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(SGenTemplates.all) { template in
                                Button {
                                    config = template.config
                                    templateCode = template.code
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Image(systemName: template.icon).font(.title3)
                                        Text(template.name).font(.caption.weight(.medium)).lineLimit(1)
                                    }
                                    .frame(width: 108, alignment: .leading).padding(10)
                                    .background(Color.blue.opacity(0.10))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                section(title: "属性配置") { propertyForm }
            }.padding()
        }
    }

    private func componentChip(_ kind: SGenComponentKind) -> some View {
        let selected = config.kind == kind
        return Button {
            config.kind = kind
            templateCode = nil
        } label: {
            VStack(spacing: 5) {
                Image(systemName: kind.icon).font(.system(size: 20))
                Text(kind.rawValue).font(.caption2).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(selected ? Color.blue.opacity(0.16) : Color.gray.opacity(0.10))
            .foregroundStyle(selected ? Color.blue : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 10).stroke(Color.blue, lineWidth: 1.5) }
            }
        }.buttonStyle(.plain)
    }

    private var propertyForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            if config.kind.usesText {
                labelled("文本内容") { TextField("输入文本", text: boundConfig(\.text)).textFieldStyle(.roundedBorder) }
            }
            if config.kind.usesImage {
                labelled("图标名称 (SF Symbol)") { TextField("star.fill", text: boundConfig(\.systemImage)).textFieldStyle(.roundedBorder) }
            }
            if config.kind == .toggle { Toggle("默认开启", isOn: boundConfig(\.toggleOn)) }
            if config.kind == .slider {
                labelled("初始值: \(String(format: "%.2f", config.sliderValue))") { Slider(value: boundConfig(\.sliderValue), in: 0...1) }
            }
            if config.kind == .stepper {
                labelled("初始值: \(config.stepperValue)") {
                    Stepper(value: boundConfig(\.stepperValue), in: 0...100) { Text("\(config.stepperValue)") }
                }
            }
            if config.kind.usesStack {
                labelled("内部间距: \(Int(config.spacing))") { Slider(value: boundConfig(\.spacing), in: 0...40, step: 1) }
            }
            labelled("字体") {
                Picker("字体", selection: boundConfig(\.font)) {
                    ForEach(SGenFont.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.menu)
            }
            labelled("前景色") {
                Picker("前景色", selection: boundConfig(\.color)) {
                    ForEach(SGenColorOption.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.menu)
            }
            Toggle("使用背景色", isOn: boundConfig(\.useBackground))
            if config.useBackground {
                labelled("背景色") {
                    Picker("背景色", selection: boundConfig(\.backgroundColor)) {
                        ForEach(SGenColorOption.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                    }.pickerStyle(.menu)
                }
                labelled("圆角: \(Int(config.cornerRadius))") { Slider(value: boundConfig(\.cornerRadius), in: 0...40, step: 1) }
            }
            labelled("内边距: \(Int(config.padding))") { Slider(value: boundConfig(\.padding), in: 0...48, step: 1) }
            labelled("对齐方式") {
                Picker("对齐", selection: boundConfig(\.alignment)) {
                    ForEach(SGenAlignment.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(Color.gray.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 代码页

    private var codeTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("生成的代码").font(.headline)
                    Spacer()
                    ShareLink(
                        item: generatedCode.data(using: .utf8) ?? Data(),
                        preview: SharePreview("Preview.swift", image: Image(systemName: "doc.text"))
                    ) {
                        Label("导出 .swift", systemImage: "square.and.arrow.up").font(.caption)
                    }.buttonStyle(.bordered)
                }
                SGenHighlightedCode(code: generatedCode)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(Color.gray.opacity(0.10)).clipShape(RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 12) {
                    Button { copyCode() } label: {
                        Label("复制代码", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent)
                    Button { showSaveAlert = true } label: {
                        Label("保存片段", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)
                }
            }.padding()
        }
    }

    // MARK: - 片段库页

    private var libraryTab: some View {
        VStack(spacing: 12) {
            TextField("搜索名称或代码", text: $searchText).textFieldStyle(.roundedBorder).padding(.horizontal)
            if filteredSnippets.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray").font(.largeTitle).foregroundStyle(Color.secondary)
                    Text("暂无代码片段").font(.headline)
                    Text("在代码页点击“保存片段”来添加").font(.caption).foregroundStyle(Color.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredSnippets) { snippet in snippetRow(snippet) }
                        .onDelete { offsets in delete(at: offsets) }
                }.listStyle(.plain)
            }
        }
    }

    private func snippetRow(_ snippet: SGenSnippet) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(snippet.name).font(.headline)
                Spacer()
                Button { beginEdit(snippet) } label: { Image(systemName: "square.and.pencil") }.buttonStyle(.plain)
            }
            Text(snippet.code).font(.caption.monospaced()).foregroundStyle(Color.secondary)
                .lineLimit(2).truncationMode(.tail)
            HStack {
                Text(snippet.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(Color.secondary)
                Spacer()
                Button("载入") { templateCode = snippet.code }.font(.caption)
            }
        }.padding(.vertical, 4)
    }

    private func delete(at offsets: IndexSet) {
        let items = filteredSnippets
        for index in offsets where index < items.count { store.delete(items[index]) }
    }

    private func beginEdit(_ snippet: SGenSnippet) {
        editName = snippet.name
        editCode = snippet.code
        editingSnippet = snippet
    }

    private func editSheet(snippet: SGenSnippet) -> some View {
        NavigationStack {
            Form {
                Section("名称") { TextField("名称", text: $editName) }
                Section("代码") {
                    TextEditor(text: $editCode).font(.caption.monospaced()).frame(minHeight: 240)
                }
            }
            .navigationTitle("编辑片段").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { editingSnippet = nil } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.update(snippet, name: editName, code: editCode)
                        editingSnippet = nil
                    }
                }
            }
        }
    }
}

// MARK: - 轻量语法高亮 (逐行分词着色)

private struct SGenHighlightedCode: View {
    let code: String

    private static let keywords: Set<String> = [
        "import", "struct", "var", "let", "some", "func", "return",
        "if", "else", "true", "false", "nil", "in", "self"
    ]
    private static let typeNames: Set<String> = [
        "View", "Text", "Button", "Image", "VStack", "HStack", "List",
        "NavigationStack", "Toggle", "Slider", "Stepper", "Spacer",
        "Divider", "ProgressView", "Label", "TextField", "SecureField",
        "Color", "Font", "String", "Double", "Int", "RoundedRectangle", "CGFloat", "Binding"
    ]

    private struct Token { let text: String; let color: Color }

    var body: some View {
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(0..<lines.count, id: \.self) { index in
                let tokens = Self.tokenize(lines[index])
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    ForEach(0..<tokens.count, id: \.self) { t in
                        Text(tokens[t].text).foregroundStyle(tokens[t].color)
                    }
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.system(size: 11, weight: .regular, design: .monospaced))
        .textSelection(.enabled)
    }

    private static func tokenize(_ line: String) -> [Token] {
        var result: [Token] = []
        var current = ""
        var word = false
        func flush() {
            guard !current.isEmpty else { return }
            var color: Color = .primary
            if word {
                if Self.keywords.contains(current) { color = .purple }
                else if Self.typeNames.contains(current) { color = .blue }
            } else if current.hasPrefix("\"") { color = .orange }
            else if current.hasPrefix("//") { color = .green }
            result.append(Token(text: current, color: color))
            current = ""
        }
        for ch in line {
            let isWord = ch.isLetter || ch.isNumber || ch == "_"
            if isWord == word { current.append(ch) }
            else { flush(); word = isWord; current.append(ch) }
        }
        flush()
        return result
    }
}
