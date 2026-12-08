import SwiftUI
import UIKit

// ============================================================================
// DeveloperToolboxView.swift
// DSHMobile · 开发者工具箱界面（JSON / 正则 / Base64 / 时间戳）
//
// 拆成 4 个独立子 View + 多个 @ViewBuilder 小片段，
// 避免单个 body 过重导致 SwiftUI 类型检查超时。
// 只用 SwiftUI / UIKit 系统框架，不含 iOS 26 API。
// ============================================================================

@MainActor
struct DeveloperToolboxView: View {
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack { DTJSONView() }
                .tabItem { Label("JSON", systemImage: "code") }
                .tag(0)
            NavigationStack { DTRegexView() }
                .tabItem { Label("正则", systemImage: "magnifyingglass") }
                .tag(1)
            NavigationStack { DTBase64View() }
                .tabItem { Label("Base64", systemImage: "arrow.2.squarepath") }
                .tag(2)
            NavigationStack { DTTimestampView() }
                .tabItem { Label("时间戳", systemImage: "clock") }
                .tag(3)
        }
    }
}

// MARK: - JSON

@MainActor
struct DTJSONView: View {
    private enum Action {
        case beautify
        case compact
        case validate
    }

    @State private var input = "{\"name\":\"DeepSeek\",\"ok\":true,\"items\":[1,2,3]}"
    @State private var result = DTJSONResult.empty
    @State private var sortKeys = false
    @State private var notice = ""
    @State private var showNotice = false

    var body: some View {
        Form {
            Section("输入 JSON") {
                TextEditor(text: $input)
                    .frame(minHeight: 130)
                    .font(.system(.caption, design: .monospaced))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
            Section("操作") {
                Toggle("键名排序（美化时生效）", isOn: $sortKeys)
                HStack(spacing: 8) {
                    Button("美化") { run(.beautify) }
                    Button("压缩") { run(.compact) }
                    Button("校验") { run(.validate) }
                }
                .buttonStyle(.bordered)
            }
            Section("结果") {
                resultContent
            }
        }
        .navigationTitle("JSON 工具")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("复制结果") { copyResult() }
                    .disabled(result.output.isEmpty)
            }
        }
        .alert("提示", isPresented: $showNotice) {
            Button("好", role: .cancel) {}
        } message: {
            Text(notice)
        }
    }

    @ViewBuilder
    private var resultContent: some View {
        if let error = result.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        } else if result.output.isEmpty {
            Text("点击上方按钮开始")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(result.lineCount) 行 · \(result.charCount) 字符")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(result.output)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func run(_ action: Action) {
        switch action {
        case .beautify:
            result = DTJSON.beautify(input, sortKeys: sortKeys)
        case .compact:
            result = DTJSON.compact(input)
        case .validate:
            result = DTJSON.validate(input)
        }
    }

    private func copyResult() {
        UIPasteboard.general.string = result.output
        notice = "结果已复制"
        showNotice = true
    }
}

// MARK: - 正则

@MainActor
struct DTRegexView: View {
    @State private var pattern = "\\b\\w+@\\w+\\.com\\b"
    @State private var text = "联系 a@b.com 或 c@d.com；无效：e@"
    @State private var flags = DTRegexFlags.standard
    @State private var replacement = "[$0]"
    @State private var replaced = ""
    @State private var outcome = DTRegex.evaluate(
        pattern: "\\b\\w+@\\w+\\.com\\b",
        flags: DTRegexFlags.standard,
        text: "联系 a@b.com 或 c@d.com；无效：e@"
    )

    var body: some View {
        Form {
            Section("模式与标志") {
                TextField("正则表达式", text: $pattern)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .font(.system(.caption, design: .monospaced))
                Toggle("忽略大小写", isOn: $flags.caseInsensitive)
                Toggle("多行锚点（^ $ 匹配每行）", isOn: $flags.multiline)
                Toggle("点号匹配换行", isOn: $flags.dotMatchesNewline)
                Toggle("允许注释与空白", isOn: $flags.allowComments)
            }
            Section("测试文本") {
                TextEditor(text: $text)
                    .frame(minHeight: 90)
                    .font(.system(.caption, design: .monospaced))
            }
            Section {
                Button("匹配并高亮") { rematch() }
            }
            Section("高亮预览") {
                highlightContent
            }
            Section("匹配明细") {
                matchesContent
            }
            Section("替换预览") {
                TextField("替换模板，$0 为整体，$1 为第 1 组", text: $replacement)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .font(.system(.caption, design: .monospaced))
                Button("生成替换结果") {
                    replaced = DTRegex.replace(pattern: pattern, flags: flags,
                                               text: text, template: replacement)
                }
                if !replaced.isEmpty {
                    Text(replaced)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("正则测试")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var highlightContent: some View {
        if let error = outcome.error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        } else if outcome.matches.isEmpty {
            Text("无匹配")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text(outcome.highlighted)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var matchesContent: some View {
        if outcome.matches.isEmpty {
            Text("暂无匹配")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            ForEach(outcome.matches) { match in
                matchRow(match)
            }
        }
    }

    @ViewBuilder
    private func matchRow(_ match: DTMatch) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("#\(match.id + 1)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("位置 \(match.range.location) · 长度 \(match.range.length)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Text(match.text)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.orange)
            ForEach(match.groups.indices, id: \.self) { index in
                Text("组 \(index + 1)：\(match.groups[index])")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func rematch() {
        outcome = DTRegex.evaluate(pattern: pattern, flags: flags, text: text)
        replaced = ""
    }
}

// MARK: - Base64

@MainActor
struct DTBase64View: View {
    @State private var input = "DeepSeek Harness"
    @State private var mode = 0
    @State private var outcome = DTBase64.encode("DeepSeek Harness")
    @State private var notice = ""
    @State private var showNotice = false

    var body: some View {
        Form {
            Section("方向") {
                Picker("方向", selection: $mode) {
                    Text("编码").tag(0)
                    Text("解码").tag(1)
                }
                .pickerStyle(.segmented)
            }
            Section("输入") {
                TextEditor(text: $input)
                    .frame(minHeight: 100)
                    .font(.system(.caption, design: .monospaced))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
            Section {
                Button("开始转换") { convert() }
            }
            Section("输出") {
                outputContent
            }
        }
        .navigationTitle("Base64")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("复制") { copy() }
                    .disabled(outcome.output.isEmpty)
            }
        }
        .alert("提示", isPresented: $showNotice) {
            Button("好", role: .cancel) {}
        } message: {
            Text(notice)
        }
    }

    @ViewBuilder
    private var outputContent: some View {
        if let error = outcome.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        } else if outcome.output.isEmpty {
            Text("点击「开始转换」")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if outcome.isBinary {
                    Text("解码结果非 UTF-8，已按十六进制显示")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Text(outcome.output)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func convert() {
        if mode == 0 {
            outcome = DTBase64.encode(input)
        } else {
            outcome = DTBase64.decode(input)
        }
    }

    private func copy() {
        UIPasteboard.general.string = outcome.output
        notice = "已复制"
        showNotice = true
    }
}

// MARK: - 时间戳

@MainActor
struct DTTimestampView: View {
    @State private var mode = 0
    @State private var input = ""
    @State private var result = DTTimestampResult(primary: "", secondary: "", errorMessage: nil)

    var body: some View {
        Form {
            Section("方向") {
                Picker("方向", selection: $mode) {
                    Text("时间戳 → 日期").tag(0)
                    Text("日期 → 时间戳").tag(1)
                }
                .pickerStyle(.segmented)
            }
            Section("输入") {
                TextField(mode == 0 ? "秒或毫秒时间戳" : "2026-12-08 12:00:00", text: $input)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .font(.system(.caption, design: .monospaced))
                if mode == 0 {
                    Button("填入当前毫秒时间戳") {
                        input = DTTimestamp.nowMilliseconds()
                        convert()
                    }
                }
            }
            Section {
                Button("转换") { convert() }
            }
            Section("结果") {
                resultContent
            }
        }
        .navigationTitle("时间戳转换")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var resultContent: some View {
        if let error = result.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        } else if result.primary.isEmpty {
            Text("等待输入")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(result.primary)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                Text(result.secondary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func convert() {
        if mode == 0 {
            result = DTTimestamp.fromTimestamp(input)
        } else {
            result = DTTimestamp.fromDate(input)
        }
    }
}
