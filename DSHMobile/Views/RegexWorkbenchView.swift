import SwiftUI
import Foundation

// MARK: - 入口视图（无参初始化：RegexWorkbenchView()）

struct RegexWorkbenchView: View {
    @StateObject private var core = RegexWorkbenchCore()
    @State private var showTemplates = false
    @State private var showSyntax = false
    @State private var showSaved = false
    @State private var expressionName = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    patternSection
                    flagsSection
                    testTextSection
                    statusSection
                    highlightSection
                    matchesSection
                    saveSection
                }
                .padding()
            }
            .navigationTitle("专业正则调试器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showTemplates = true
                        } label: {
                            Label("常用正则模板", systemImage: "book")
                        }
                        Button {
                            showSyntax = true
                        } label: {
                            Label("正则语法速查", systemImage: "questionmark.circle")
                        }
                        Button {
                            showSaved = true
                        } label: {
                            Label("已保存表达式", systemImage: "bookmark")
                        }
                        Divider()
                        Button {
                            core.resetAll()
                        } label: {
                            Label("清空输入", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showTemplates) {
                RWTemplateSheet(core: core)
            }
            .sheet(isPresented: $showSyntax) {
                RWSyntaxSheet()
            }
            .sheet(isPresented: $showSaved) {
                RWSavedSheet(core: core)
            }
            .onChange(of: core.pattern) { _, _ in
                core.rebuild()
            }
            .onChange(of: core.testText) { _, _ in
                core.rebuild()
            }
            .onChange(of: core.flags) { _, _ in
                core.rebuild()
            }
            .onAppear {
                core.rebuild()
            }
        }
    }

    // MARK: 表达式输入

    private var patternSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("正则表达式").font(.headline)
            HStack(spacing: 8) {
                TextField(#"例如：\d{4}-\d{2}-\d{2}"#, text: $core.pattern)
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                if !core.pattern.isEmpty {
                    Button {
                        core.pattern = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: 匹配选项

    private var flagsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("匹配选项").font(.headline)
            VStack(spacing: 6) {
                Toggle("忽略大小写（i）", isOn: Binding(
                    get: { core.flags.ignoreCase },
                    set: { core.flags.ignoreCase = $0 }
                ))
                Toggle("多行模式（^ $ 匹配每行首尾）", isOn: Binding(
                    get: { core.flags.multiline },
                    set: { core.flags.multiline = $0 }
                ))
                Toggle("点号匹配换行（s）", isOn: Binding(
                    get: { core.flags.dotMatchesNewline },
                    set: { core.flags.dotMatchesNewline = $0 }
                ))
            }
            .font(.subheadline)
        }
    }

    // MARK: 测试文本

    private var testTextSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("测试文本").font(.headline)
                Spacer()
                Text("\(core.testText.count) 字符").font(.caption).foregroundColor(.secondary)
            }
            TextEditor(text: $core.testText)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 140)
                .padding(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                )
        }
    }

    // MARK: 状态提示

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch core.compileState {
            case .idle:
                Text("输入正则表达式后开始实时匹配")
                    .font(.caption)
                    .foregroundColor(.secondary)
            case .failure(let message):
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.red)
                }
                .padding(10)
                .background(Color.red.opacity(0.10))
                .cornerRadius(8)
            case .success:
                HStack(spacing: 12) {
                    Label("匹配 \(core.matches.count) 处", systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    let groupCount = core.matches.reduce(0) { (sum: Int, item: RWMatchResult) -> Int in
                        return sum + item.captureGroups.count
                    }
                    Text("捕获组 \(groupCount) 个")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .font(.caption)
            }
        }
    }

    // MARK: 高亮区

    private var highlightSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("匹配高亮").font(.headline)
                Spacer()
                Text("蓝色下划线标出匹配位置")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.08))
                if core.testText.isEmpty {
                    Text("测试文本为空")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(12)
                } else {
                    ScrollView {
                        highlightedText
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .frame(minHeight: 100, maxHeight: 220)
                }
            }
        }
    }

    /// 将分段结果拼接为一段可自动换行的富文本
    private var highlightedText: Text {
        return core.highlightedSegments.reduce(Text("")) {
            (result: Text, segment: RWHighlightSegment) -> Text in
            if segment.isMatch {
                return result + Text(segment.text)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.blue)
                    .bold()
                    .underline(true, color: .blue)
            }
            return result + Text(segment.text)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(.primary)
        }
    }

    // MARK: 匹配详情

    private var matchesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("匹配详情").font(.headline)
            if case .success = core.compileState {
                if core.matches.isEmpty {
                    Text("没有找到匹配结果")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding()
                } else {
                    ForEach(core.matches) { match in
                        RWMatchCard(match: match)
                    }
                }
            } else {
                Text("暂无匹配结果")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    // MARK: 保存区

    private var saveSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("保存当前表达式").font(.headline)
            HStack(spacing: 8) {
                TextField("表达式名称", text: $expressionName)
                    .textFieldStyle(.roundedBorder)
                Button {
                    core.saveCurrentExpression(name: expressionName)
                    expressionName = ""
                } label: {
                    Text("保存")
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.pattern.isEmpty)
            }
            Button {
                showSaved = true
            } label: {
                Label("已保存表达式（\(core.savedExpressions.count)）", systemImage: "bookmark")
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
    }
}

// MARK: - 单处匹配卡片

struct RWMatchCard: View {
    let match: RWMatchResult

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("#\(match.id + 1)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.blue)
                Text(match.rangeDescription)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text("长度 \(match.length)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(match.fullText.isEmpty ? "（空匹配）" : match.fullText)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.primary)
                .textSelection(.enabled)

            if !match.captureGroups.isEmpty {
                DisclosureGroup("捕获组 \(match.captureGroups.count) 个") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(match.captureGroups) { group in
                            HStack(alignment: .top, spacing: 8) {
                                Text("组\(group.index)")
                                    .font(.caption)
                                    .foregroundColor(.blue)
                                    .frame(width: 38, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.isParticipating
                                         ? (group.text.isEmpty ? "（空）" : group.text)
                                         : "未参与匹配")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundColor(group.isParticipating ? .primary : .secondary)
                                        .textSelection(.enabled)
                                    Text(group.rangeDescription)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.caption)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }
}

// MARK: - 常用模板库 Sheet

struct RWTemplateSheet: View {
    @ObservedObject var core: RegexWorkbenchCore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(RWTemplateCategory.allCases) { category in
                    Section(category.rawValue) {
                        ForEach(RWTemplateLibrary.all.filter { (item: RWTemplate) -> Bool in
                            return item.category == category
                        }) { template in
                            RWTemplateRow(template: template, core: core)
                        }
                    }
                }
            }
            .navigationTitle("常用正则模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct RWTemplateRow: View {
    let template: RWTemplate
    @ObservedObject var core: RegexWorkbenchCore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(template.name).font(.headline)
                Spacer()
                Text(template.category.rawValue)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(template.note)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(template.pattern)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.blue)
                .textSelection(.enabled)
            HStack(spacing: 16) {
                Button("填入表达式") {
                    core.applyPatternOnly(template)
                }
                Button("载入示例") {
                    core.applyTemplate(template)
                    dismiss()
                }
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 语法速查 Sheet

struct RWSyntaxSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(RWSyntaxReference.sections) { section in
                    Section(section.title) {
                        ForEach(section.items) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(item.token)
                                        .font(.system(.body, design: .monospaced))
                                        .foregroundColor(.blue)
                                        .bold()
                                    Spacer()
                                    Text(item.example)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Text(item.meaning)
                                    .font(.caption)
                                    .foregroundColor(.primary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("正则语法速查")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 已保存表达式 Sheet

struct RWSavedSheet: View {
    @ObservedObject var core: RegexWorkbenchCore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if core.savedExpressions.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bookmark.slash")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("还没有保存的表达式")
                            .foregroundColor(.secondary)
                    }
                } else {
                    List {
                        ForEach(core.savedExpressions) { entry in
                            RWSavedRow(
                                entry: entry,
                                onApply: {
                                    core.applySavedExpression(entry)
                                    dismiss()
                                },
                                onDelete: {
                                    core.deleteSavedExpression(entry)
                                }
                            )
                        }
                    }
                }
            }
            .navigationTitle("已保存表达式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}

struct RWSavedRow: View {
    let entry: RWSavedExpression
    let onApply: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.name).font(.headline)
                Spacer()
                Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Text(entry.pattern)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.blue)
                .lineLimit(2)
                .textSelection(.enabled)
            Text("示例：\(entry.sampleText)")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
            HStack(spacing: 16) {
                Button("载入", action: onApply)
                Button("删除", action: onDelete)
                    .foregroundColor(.red)
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.vertical, 4)
    }
}
