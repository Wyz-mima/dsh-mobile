import SwiftUI

struct PluginsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var desc = ""
    @State private var language = "python"
    @State private var code = "result = input.get('x', 0) * 2"
    @State private var showImporter = false
    @State private var importMsg = ""
    var body: some View {
        NavigationStack {
            List {
                Section("已安装（左滑删除）") {
                    ForEach(vm.pluginStore.plugins) { p in
                        HStack {
                            Image(systemName: p.language == "python" ? "terminal" : "curlybraces")
                                .foregroundStyle(p.language == "python" ? .blue : .purple)
                            VStack(alignment: .leading) {
                                Text(p.name).font(.headline)
                                Text(p.desc).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.onDelete { idx in
                        if let i = idx.first { vm.pluginStore.remove(vm.pluginStore.plugins[i]) }
                    }
                }
                Section("导入压缩包") {
                    Button {
                        showImporter = true
                    } label: {
                        Label("从 ZIP 压缩包导入插件", systemImage: "square.and.arrow.down.on.square")
                    }
                    Text("支持 manifest.json（name/desc/language/code 或 file）列出的插件，或直接把 .py / .js 文件打包成 zip。")
                        .font(.caption).foregroundStyle(.secondary)
                    if !importMsg.isEmpty { Text(importMsg).font(.caption).foregroundStyle(.green) }
                }
                Section("安装新插件") {
                    TextField("名称（英文）", text: $name).autocapitalization(.none)
                    TextField("描述", text: $desc)
                    Picker("语言", selection: $language) {
                        Text("Python").tag("python")
                        Text("JavaScript").tag("js")
                    }.pickerStyle(.segmented)
                    TextEditor(text: $code).frame(minHeight: 100).font(.system(.caption, design: .monospaced))
                    Button("安装") {
                        guard !name.isEmpty else { return }
                        vm.pluginStore.add(Plugin(name: name, desc: desc, code: code, language: language))
                        name = ""; desc = ""
                    }
                }
                Section {
                    Text("Python 插件：从 input 读参数，用 result 变量返回结果，可联网可 pip install。JS 插件：用 return 返回。Agent 通过标准 function calling 自动调用。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("插件").toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip]) { result in
                switch result {
                case .success(let url):
                    let gotAccess = url.startAccessingSecurityScopedResource()
                    defer { if gotAccess { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        let plugins = ZipService.parsePlugins(from: data)
                        if plugins.isEmpty {
                            importMsg = "未识别到插件（需 manifest.json 或 .py/.js 文件）"
                        } else {
                            for p in plugins { vm.pluginStore.add(p) }
                            importMsg = "已导入 \(plugins.count) 个插件"
                        }
                    } else {
                        importMsg = "读取 ZIP 失败"
                    }
                case .failure:
                    importMsg = "选择文件失败"
                }
            }
        }
    }
}
