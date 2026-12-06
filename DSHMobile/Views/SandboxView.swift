import SwiftUI

struct SandboxView: View {
    @Environment(\.dismiss) var dismiss
    @State private var language = "python"
    @State private var pyCode = """
# input 是模型给的参数字典；用 result 变量返回结果
code = input.get('code', 'print("hi")')
g = {'input': input, '__builtins__': __builtins__}
exec(compile(code, '<dsh>', 'exec'), g)
g.get('result', None)
"""
    @State private var jsCode = "return { sum: Number(input.a||0) + Number(input.b||0) };"
    @State private var inputText = "{\"a\": 40, \"b\": 2, \"code\": \"result = input['a'] + input['b']\"}"
    @State private var output = ""
    @State private var running = false
    @State private var pkgName = ""
    @State private var showWasm = false
    @ObservedObject private var py = PythonSandboxService.shared

    private let jsSandbox = SandboxService.default

    var body: some View {
        NavigationStack {
            Form {
                Section("语言") {
                    Picker("沙盒引擎", selection: $language) {
                        Text("Python (Pyodide)").tag("python")
                        Text("JavaScript (JavaScriptCore)").tag("js")
                    }.pickerStyle(.segmented)
                    if language == "python" {
                        Label(py.statusText, systemImage: py.isReady ? "checkmark.circle.fill" : "hourglass")
                            .font(.caption).foregroundStyle(py.isReady ? .green : .orange)
                    }
                }
                Section(language == "python" ? "Python 代码（用 result 返回结果）" : "JS 代码（return 返回结果）") {
                    TextEditor(text: language == "python" ? $pyCode : $jsCode)
                        .frame(minHeight: 150).font(.system(.caption, design: .monospaced))
                }
                Section("input（JSON）") {
                    TextField("{\"a\":1}", text: $inputText).autocapitalization(.none)
                        .font(.system(.caption, design: .monospaced))
                }
                Section {
                    Button(running ? "运行中…" : "运行") { runCode() }.disabled(running)
                }
                Section("输出") {
                    Text(output.isEmpty ? "—" : output).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    if !py.logs.isEmpty {
                        Divider()
                        Text(py.logs.suffix(8).joined(separator: "\n"))
                            .font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                if language == "python" {
                    Section("安装 Python 库（PyPI / wheel 直链 / GitHub）") {
                        HStack {
                            TextField("包名，如 numpy；或 .whl 直链", text: $pkgName)
                                .autocapitalization(.none).disableAutocorrection(true)
                                .font(.system(.caption, design: .monospaced))
                            Button("安装") {
                                let p = pkgName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !p.isEmpty else { return }
                                pkgName = ""
                                Task { _ = await py.install(package: p) }
                            }.buttonStyle(.borderedProminent)
                        }
                        Text("纯 Python 包基本都能装；带 C 扩展的包需 Pyodide 官方预编译 wheel，装不上会明确报错。GitHub 源码仅纯 Python 可靠。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Section("扩展运行时（实验性）") {
                    Button { showWasm = true } label: {
                        Label("打开 WASM 运行时（Linux / C 编译）", systemImage: "terminal.fill")
                    }
                    Text("iOS 不给第三方 App 真内核/JIT 权限，无法跑原生 Linux 内核或本地 clang 编译。这里提供 v86 / JSLinux / C 在线编译器的 wasm 页面，能否运行取决于引擎和机型——能跑就跑，跑不动是运行时限制，不是 App 的问题。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Section {
                    Text("Python 走 Pyodide（真 CPython/WASM，首次加载约 10MB，可联网、可 pip install 任意纯 Python 库）；JS 走原生 JavaScriptCore。软件配置也可用 AI 让它在对话里用 python_exec 工具改（设置存于沙盒 UserDefaults）。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("沙盒").toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
            .sheet(isPresented: $showWasm) { WasmBrowserView() }
        }
    }

    private func runCode() {
        running = true; output = ""
        let data = inputText.data(using: .utf8) ?? Data("{}".utf8)
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        Task {
            if language == "python" {
                let r = await py.run(code: pyCode, input: obj)
                var lines = r.logs
                lines.append("结果：\(String(describing: r.value ?? NSNull()))")
                if let e = r.error { lines.append("错误：\(e)") }
                output = lines.joined(separator: "\n")
            } else {
                let r = await jsSandbox.run(code: jsCode, input: obj)
                var lines = r.logs
                lines.append("结果：\(String(describing: r.value ?? NSNull()))")
                if let e = r.error { lines.append("错误：\(e)") }
                output = lines.joined(separator: "\n")
            }
            running = false
        }
    }
}
