import SwiftUI
import UIKit
import Foundation

// MARK: - 视图内部辅助类型（带前缀）

private enum TemplateEngineTab: String, CaseIterable, Identifiable {
    case library = "模板库"
    case editor = "编辑"
    case render = "渲染"
    case history = "历史"

    var id: String { rawValue }
}

private enum TemplateEngineSegmentKind {
    case plain
    case placeholder
    case missing
}

private struct TemplateEngineSegment {
    let text: String
    let kind: TemplateEngineSegmentKind
}

// MARK: - 主界面

struct TemplateEngineView: View {
    @StateObject private var core = TemplateEngineCore.shared

    @State private var tab: TemplateEngineTab = .library
    @State private var showNewSheet = false
    @State private var draftName = ""
    @State private var draftBody = ""
    @State private var draftCategory = "通用"

    @State private var draftVarName = ""
    @State private var draftVarType: TemplateEngineVariableType = .text
    @State private var draftVarDefault = ""

    @State private var batchText = ""
    @State private var expandedRecordID: UUID?
    @State private var copied = false

    @State private var showExportSheet = false
    @State private var exportText = ""

    @State private var showAISheet = false
    @State private var aiDescription = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Picker("分区", selection: $tab) {
                    ForEach(TemplateEngineTab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                statusBanner

                switch tab {
                case .library: librarySection
                case .editor: editorSection
                case .render: renderSection
                case .history: historySection
                }
            }
            .navigationTitle("动态模板引擎")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showNewSheet = true
                        } label: {
                            Label("新建模板", systemImage: "plus")
                        }
                        Button {
                            showAISheet = true
                        } label: {
                            Label("AI 生成模板", systemImage: "sparkles")
                        }
                        Button {
                            prepareExport()
                        } label: {
                            Label("导出历史", systemImage: "square.and.arrow.up")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showNewSheet) { newTemplateSheet }
            .sheet(isPresented: $showAISheet) { aiSheet }
            .sheet(isPresented: $showExportSheet) { exportSheet }
        }
    }

    // MARK: - 状态横幅

    @ViewBuilder
    private var statusBanner: some View {
        if !core.statusMessage.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: core.missingVariables.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(core.missingVariables.isEmpty ? .green : .orange)
                Text(core.statusMessage)
                    .font(.caption)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(core.missingVariables.isEmpty ? Color.green.opacity(0.10) : Color.orange.opacity(0.12))
            .cornerRadius(10)
            .padding(.horizontal)
        }
    }

    // MARK: - 模板库

    @ViewBuilder
    private var librarySection: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("搜索名称、正文或分类", text: $core.searchText)
                    .textFieldStyle(.roundedBorder)
                if !core.searchText.isEmpty {
                    Button("清除") { core.searchText = "" }
                        .font(.caption)
                }
            }
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(core.allCategories(), id: \.self) { category in
                        Button {
                            core.selectedCategory = category
                        } label: {
                            Text(category)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(core.selectedCategory == category ? Color.blue : Color(.systemGray5))
                                .foregroundColor(core.selectedCategory == category ? .white : .primary)
                                .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }

            List {
                ForEach(core.filteredTemplates()) { template in
                    templateRow(template)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            core.selectTemplate(template)
                            tab = .editor
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                core.deleteTemplate(template)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    @ViewBuilder
    private func templateRow(_ template: TemplateEngineTemplate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(template.name)
                    .font(.headline)
                Spacer()
                Text(template.category)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.blue.opacity(0.14))
                    .foregroundColor(.blue)
                    .cornerRadius(8)
            }
            Text(template.preview)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
            HStack(spacing: 14) {
                Label("\(template.variables.count) 变量", systemImage: "curlybraces")
                Label("\(core.detectVariables(in: template.body).count) 占位符", systemImage: "number")
                Label(formatShortDate(template.updatedAt), systemImage: "clock")
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }

    // MARK: - 编辑

    @ViewBuilder
    private var editorSection: some View {
        if let template = core.currentTemplate {
            List {
                Section("模板信息") {
                    TextField("模板名称", text: nameBinding)
                    TextField("分类", text: categoryBinding)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("正文（用 {{变量}} 表示占位符）")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextEditor(text: bodyBinding)
                            .frame(minHeight: 130)
                            .font(.system(.body, design: .monospaced))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color(.systemGray4))
                            )
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("高亮预览（红=缺失取值，蓝=已登记）")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(highlightedBody(template.body))
                            .font(.footnote)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.systemGray6))
                    .cornerRadius(8)
                }

                Section("占位符检测") {
                    if detectedNames(for: template).isEmpty {
                        Text("正文中未检测到 {{...}} 占位符")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(detectedNames(for: template), id: \.self) { name in
                                    Text(name)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(isMissing(name) ? Color.red.opacity(0.15) : Color.green.opacity(0.15))
                                        .foregroundColor(isMissing(name) ? .red : .green)
                                        .cornerRadius(12)
                                }
                            }
                        }
                        Button {
                            core.autoFillDetectedVariables()
                        } label: {
                            Label("自动补全变量表", systemImage: "wand.and.stars")
                        }
                    }
                }

                Section("变量表（\(template.variables.count)）") {
                    ForEach(template.variables) { variable in
                        variableRow(variable)
                    }
                    addVariableRow
                }

                Section("模板操作") {
                    HStack(spacing: 14) {
                        Button {
                            core.duplicateTemplate(template)
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                        }
                        Button {
                            tab = .render
                        } label: {
                            Label("去渲染", systemImage: "play.circle")
                        }
                        Button(role: .destructive) {
                            core.deleteTemplate(template)
                            tab = .library
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                    .font(.subheadline)
                }
            }
            .listStyle(.insetGrouped)
        } else {
            emptyHint
        }
    }

    @ViewBuilder
    private func variableRow(_ variable: TemplateEngineVariable) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("变量名", text: varNameBinding(variable))
                    .textFieldStyle(.roundedBorder)
                Picker("类型", selection: varTypeBinding(variable)) {
                    ForEach(TemplateEngineVariableType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 92)
                Button(role: .destructive) {
                    core.removeVariable(id: variable.id)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.plain)
            }
            HStack {
                Text("默认").font(.caption).foregroundColor(.secondary)
                TextField("默认值", text: varDefaultBinding(variable))
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var addVariableRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("添加变量").font(.caption).foregroundColor(.secondary)
            HStack {
                TextField("新变量名", text: $draftVarName)
                    .textFieldStyle(.roundedBorder)
                Picker("类型", selection: $draftVarType) {
                    ForEach(TemplateEngineVariableType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 92)
            }
            HStack {
                TextField("默认值（可留空）", text: $draftVarDefault)
                    .textFieldStyle(.roundedBorder)
                Button("添加") {
                    core.addVariable(name: draftVarName,
                                     type: draftVarType,
                                     defaultValue: draftVarDefault)
                    draftVarName = ""
                    draftVarDefault = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(draftVarName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - 渲染

    @ViewBuilder
    private var renderSection: some View {
        if let template = core.currentTemplate {
            List {
                Section("变量取值（\(template.variables.count) 项）") {
                    if template.variables.isEmpty {
                        Text("当前模板没有变量，可直接渲染")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    ForEach(template.variables) { variable in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(variable.name)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                TextField(variable.type.displayName + "值", text: valueBinding(variable.name))
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 180)
                                    .multilineTextAlignment(.trailing)
                            }
                            if isMissing(variable.name) {
                                Text("缺少取值")
                                    .font(.caption2)
                                    .foregroundColor(.red)
                            }
                        }
                    }
                    Button {
                        core.clearValues()
                    } label: {
                        Label("重置为默认值", systemImage: "arrow.counterclockwise")
                    }
                }

                Section("执行渲染") {
                    Button {
                        core.render()
                        copied = false
                    } label: {
                        HStack {
                            Spacer()
                            Label("一键渲染", systemImage: "wand.and.stars")
                                .font(.headline)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(template.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("渲染结果") {
                    if core.renderedOutput.isEmpty {
                        Text("点击上方按钮生成成品文本")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text(core.renderedOutput)
                            .font(.body)
                            .textSelection(.enabled)
                        HStack(spacing: 16) {
                            Button {
                                copyText(core.renderedOutput)
                            } label: {
                                Label(copied ? "已复制" : "复制结果",
                                      systemImage: copied ? "checkmark.circle" : "doc.on.doc")
                            }
                            ShareLink(item: core.renderedOutput) {
                                Label("分享", systemImage: "square.and.arrow.up")
                            }
                        }
                        .font(.subheadline)
                    }
                }

                Section("批量渲染") {
                    Text("每行一条记录，用 | 分隔各变量值，顺序与占位符检测顺序一致。")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    TextEditor(text: $batchText)
                        .frame(minHeight: 80)
                        .font(.system(.caption, design: .monospaced))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color(.systemGray4))
                        )
                    Button {
                        core.batchRender(lines: batchText)
                    } label: {
                        Label("批量渲染并存入历史", systemImage: "square.stack.3d.down.forward")
                    }
                    .disabled(batchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .listStyle(.insetGrouped)
        } else {
            emptyHint
        }
    }

    // MARK: - 历史

    @ViewBuilder
    private var historySection: some View {
        List {
            if core.history.isEmpty {
                Text("暂无渲染历史，先去渲染一版吧")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ForEach(core.history) { record in
                historyRow(record)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation {
                            expandedRecordID = (expandedRecordID == record.id ? nil : record.id)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            core.removeRecord(record)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
            }
            Section("历史操作") {
                Button {
                    prepareExport()
                } label: {
                    Label("导出全部历史", systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) {
                    core.clearHistory()
                } label: {
                    Label("清空历史", systemImage: "trash")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder
    private func historyRow(_ record: TemplateEngineRenderRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(record.templateName)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(core.formatTimestamp(record.createdAt))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            if expandedRecordID == record.id {
                Text(record.output)
                    .font(.caption)
                    .textSelection(.enabled)
                HStack(spacing: 16) {
                    Button {
                        copyText(record.output)
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    Button {
                        core.loadRecord(record)
                        tab = .render
                    } label: {
                        Label("载入变量", systemImage: "arrow.down.circle")
                    }
                }
                .font(.caption)
            } else {
                Text(record.output.replacingOccurrences(of: "\n", with: " "))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            if record.missingCount > 0 {
                Text("缺失 \(record.missingCount) 个变量")
                    .font(.caption2)
                    .foregroundColor(.orange)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - 空态

    @ViewBuilder
    private var emptyHint: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 46))
                .foregroundColor(.secondary)
            Text("还没有选中模板")
                .font(.headline)
            Text("前往模板库选择，或点击右上角新建。")
                .font(.caption)
                .foregroundColor(.secondary)
            Button("去模板库") { tab = .library }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 弹层

    @ViewBuilder
    private var newTemplateSheet: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("模板名称", text: $draftName)
                    TextField("分类", text: $draftCategory)
                }
                Section("正文") {
                    TextEditor(text: $draftBody)
                        .frame(minHeight: 160)
                    Text("用 {{变量名}} 表示占位符，例如：您好 {{姓名}}")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Section {
                    Button("创建模板") {
                        core.createTemplate(name: draftName,
                                            body: draftBody,
                                            category: draftCategory)
                        draftName = ""
                        draftBody = ""
                        draftCategory = "通用"
                        showNewSheet = false
                        tab = .editor
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(draftBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("新建模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { showNewSheet = false }
                }
            }
        }
    }

    @ViewBuilder
    private var aiSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Text("描述你想要的模板，匿名 AI 会生成带 {{变量}} 的正文；网络失败时自动使用本地规则生成。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextEditor(text: $aiDescription)
                    .frame(minHeight: 140)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(.systemGray4))
                    )
                if core.isGenerating {
                    ProgressView("生成中…")
                }
                HStack(spacing: 12) {
                    Button("本地示例") {
                        applyAITemplate(core.localMockTemplate(from: aiDescription))
                    }
                    .buttonStyle(.bordered)
                    Button("AI 生成") {
                        let description = aiDescription
                        core.generateTemplate(from: description) { template in
                            applyAITemplate(template)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(core.isGenerating || aiDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("AI 生成模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { showAISheet = false }
                }
            }
        }
    }

    @ViewBuilder
    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: Binding.constant(exportText))
                    .font(.system(.caption, design: .monospaced))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(.systemGray4))
                    )
                ShareLink(item: exportText) {
                    Label("分享 / 存储到文件", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle("导出历史")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showExportSheet = false }
                }
            }
        }
    }

    // MARK: - 动作

    private func prepareExport() {
        exportText = core.exportAllText()
        showExportSheet = true
    }

    private func applyAITemplate(_ template: TemplateEngineTemplate) {
        core.createTemplate(name: template.name, body: template.body, category: template.category)
        aiDescription = ""
        showAISheet = false
        tab = .editor
    }

    private func copyText(_ text: String) {
        UIPasteboard.general.string = text
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copied = false
        }
    }

    private func formatShortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd"
        return formatter.string(from: date)
    }

    // MARK: - 绑定

    private var nameBinding: Binding<String> {
        Binding(
            get: { self.core.currentTemplate?.name ?? "" },
            set: { self.core.updateCurrentName($0) }
        )
    }

    private var categoryBinding: Binding<String> {
        Binding(
            get: { self.core.currentTemplate?.category ?? "" },
            set: { self.core.updateCurrentCategory($0) }
        )
    }

    private var bodyBinding: Binding<String> {
        Binding(
            get: { self.core.currentTemplate?.body ?? "" },
            set: { self.core.updateCurrentBody($0) }
        )
    }

    private func varNameBinding(_ variable: TemplateEngineVariable) -> Binding<String> {
        Binding(
            get: { self.core.currentTemplate?.variables.first { $0.id == variable.id }?.name ?? variable.name },
            set: { self.core.renameVariable(id: variable.id, to: $0) }
        )
    }

    private func varTypeBinding(_ variable: TemplateEngineVariable) -> Binding<TemplateEngineVariableType> {
        Binding(
            get: { self.core.currentTemplate?.variables.first { $0.id == variable.id }?.type ?? variable.type },
            set: { self.core.updateVariableType(id: variable.id, type: $0) }
        )
    }

    private func varDefaultBinding(_ variable: TemplateEngineVariable) -> Binding<String> {
        Binding(
            get: { self.core.currentTemplate?.variables.first { $0.id == variable.id }?.defaultValue ?? variable.defaultValue },
            set: { self.core.updateVariableDefault(id: variable.id, defaultValue: $0) }
        )
    }

    private func valueBinding(_ name: String) -> Binding<String> {
        Binding(
            get: { self.core.values[name] ?? "" },
            set: { self.core.setVariableValue(name: name, value: $0) }
        )
    }

    // MARK: - 占位符高亮（纯 Text 叠加，不绘制文字）

    private func detectedNames(for template: TemplateEngineTemplate) -> [String] {
        core.detectVariables(in: template.body)
    }

    private func isMissing(_ name: String) -> Bool {
        core.missingVariables.contains(name)
    }

    private func splitSegments(_ body: String) -> [TemplateEngineSegment] {
        guard let regex = try? NSRegularExpression(pattern: "\\{\\{([^{}]*)\\}\\}", options: []) else {
            return [TemplateEngineSegment(text: body, kind: .plain)]
        }
        let matches = regex.matches(in: body, options: [], range: NSRange(body.startIndex..., in: body))
        var segments: [TemplateEngineSegment] = []
        var cursor = body.startIndex
        for match in matches {
            guard let fullRange = Range(match.range, in: body) else { continue }
            if cursor < fullRange.lowerBound {
                segments.append(TemplateEngineSegment(
                    text: String(body[cursor..<fullRange.lowerBound]),
                    kind: .plain
                ))
            }
            let token = String(body[fullRange])
            var kind: TemplateEngineSegmentKind = .placeholder
            if let innerRange = Range(match.range(at: 1), in: body) {
                let key = String(body[innerRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if isMissing(key) { kind = .missing }
            }
            segments.append(TemplateEngineSegment(text: token, kind: kind))
            cursor = fullRange.upperBound
        }
        if cursor < body.endIndex {
            segments.append(TemplateEngineSegment(text: String(body[cursor...]), kind: .plain))
        }
        return segments
    }

    private func highlightedBody(_ body: String) -> Text {
        var result = Text("")
        for segment in splitSegments(body) {
            switch segment.kind {
            case .plain:
                result = result + Text(segment.text)
            case .placeholder:
                result = result + Text(segment.text).foregroundColor(.blue).fontWeight(.semibold)
            case .missing:
                result = result + Text(segment.text).foregroundColor(.red).fontWeight(.semibold)
            }
        }
        return result
    }
}
