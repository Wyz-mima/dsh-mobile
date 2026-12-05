import SwiftUI

struct PluginsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var desc = ""
    @State private var language = "python"
    @State private var code = "result = input.get('x', 0) * 2"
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
        }
    }
}
