import Foundation
import SwiftUI

// MARK: - 沙盒代码编辑器：编辑 / 语法高亮预览 / 运行 JS 或 Python
// 复用现有 SandboxService（JavaScriptCore）与 PythonSandboxService（Pyodide）。
// 建议放置：DSHMobile/Views/CodePlayground.swift

@MainActor
struct CodePlaygroundView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var source: String
    @State private var inputText: String
    @State private var language: String
    @State private var output = ""
    @State private var running = false
    @State private var mode = 0   // 0 = 编辑，1 = 高亮预览

    @ObservedObject private var py = PythonSandboxService.shared
    private let jsSandbox = SandboxService.default

    init(initialCode: String = "", language: String = "js") {
        _source = State(initialValue: initialCode.isEmpty ? Self.sample(for: language) : initialCode)
        _language = State(initialValue: language)
        _inputText = State(initialValue: "{}")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("语言") {
                    Picker("引擎", selection: $language) {
                        Text("JavaScript · JavaScriptCore").tag("js")
                        Text("Python · Pyodide").tag("python")
                    }
                    .pickerStyle(.segmented)
                    if language == "python" {
                        Label(py.statusText,
                              systemImage: py.isReady ? "checkmark.circle.fill" : "hourglass")
                            .font(.caption)
                            .foregroundStyle(py.isReady ? .green : .orange)
                    }
                }

                Section {
                    Picker("视图", selection: $mode) {
                        Text("编辑").tag(0)
                        Text("高亮预览").tag(1)
                    }
                    .pickerStyle(.segmented)

                    if mode == 0 {
                        TextEditor(text: $source)
                            .frame(minHeight: 180)
                            .font(.system(.caption, design: .monospaced))
                    } else {
                        ScrollView(.horizontal) {
                            Text(SyntaxHighlighter.highlight(source, language: language))
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .frame(minHeight: 180)
                    }
                } header: {
                    Text(language == "python"
                         ? "Python 代码（用 result 变量返回结果）"
                         : "JS 代码（return 返回结果）")
                }

                Section("input（JSON）") {
                    TextField("{\"a\":1}", text: $inputText)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .font(.system(.caption, design: .monospaced))
                }

                Section {
                    Button(running ? "运行中…" : "运行代码") { runCode() }
                        .disabled(running)
                }

                Section("输出") {
                    Text(output.isEmpty ? "—" : output)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            .navigationTitle("代码沙盒")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func runCode() {
        running = true
        output = ""
        let data = inputText.data(using: .utf8) ?? Data("{}".utf8)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        Task {
            if language == "python" {
                let r = await py.run(code: source, input: obj)
                output = format(logs: r.logs, value: r.value, error: r.error)
            } else {
                let r = await jsSandbox.run(code: source, input: obj)
                output = format(logs: r.logs, value: r.value, error: r.error)
            }
            running = false
        }
    }

    private func format(logs: [String], value: Any?, error: String?) -> String {
        var lines = logs
        lines.append("结果：\(String(describing: value ?? NSNull()))")
        if let error { lines.append("错误：\(error)") }
        return lines.joined(separator: "\n")
    }

    private static func sample(for language: String) -> String {
        if language == "python" {
            return "print('hello from Pyodide')\nresult = 1 + 2"
        }
        return "console.log('hello from JavaScriptCore');\nreturn 1 + 2;"
    }
}
