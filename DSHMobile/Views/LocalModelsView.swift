import SwiftUI
import UniformTypeIdentifiers

// 本地大模型管理：导入模型文件、配置推理服务地址、选择当前模型
struct LocalModelsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    @State private var showImporter = false
    @State private var importError = ""
    @State private var editing: LocalModel?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("使用本地大模型", isOn: $vm.settings.useLocalModel)
                    Text("导入模型文件后，需在本机或局域网跑一个 OpenAI 兼容推理服务（如 llama.cpp / Ollama / LocalAI），把它的地址填到下面。模型能否运行取决于你的设备和运行时。")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Section("已导入模型") {
                    if vm.settings.localModels.isEmpty {
                        Text("还没有模型。点下方「导入模型文件」选一个 .gguf / .mlmodelc 等文件。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(vm.settings.localModels) { m in
                        HStack {
                            Image(systemName: vm.settings.activeLocalModelID == m.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(vm.settings.activeLocalModelID == m.id ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.name).font(.subheadline)
                                Text("\(m.format.uppercased()) · \(m.sizeText)").font(.caption2).foregroundStyle(.secondary)
                                Text(m.endpoint).font(.caption2).foregroundStyle(.blue).lineLimit(1)
                            }
                            Spacer()
                            Button { editing = m } label: { Image(systemName: "slider.horizontal.3") }
                                .buttonStyle(.borderless)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { vm.settings.activeLocalModelID = m.id; vm.settings.useLocalModel = true; vm.saveCfg() }
                    }
                    .onDelete { idx in
                        for i in idx {
                            let m = vm.settings.localModels[i]
                            LocalModelService.shared.delete(fileName: m.fileName)
                            if vm.settings.activeLocalModelID == m.id { vm.settings.activeLocalModelID = nil }
                        }
                        vm.settings.localModels.remove(atOffsets: idx)
                        vm.saveCfg()
                    }
                }

                Section {
                    Button { showImporter = true } label: {
                        Label("导入模型文件", systemImage: "square.and.arrow.down")
                    }
                    if !importError.isEmpty {
                        Text(importError).font(.caption2).foregroundStyle(.red)
                    }
                    Text("已占用 \(LocalModelService.shared.totalSize() / 1_048_576) MB · 支持任意文件类型，不限制后缀")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                Section("iPhone A 系列芯片怎么选（GitHub 方案）") {
                    Text("• llama.cpp：C/C++ 推理，Metal + ARM NEON 加速，官方有 XCFramework 和 OpenAI 兼容 server（llama-server）。GGUF 量化模型（Q4_K_M 等）可在 A 系列芯片跑。这是最通用的路。\n• Core ML：苹果原生，A 系列 Neural Engine 最快，但模型要转成 .mlmodelc，转换需在 Mac 上做。\n• MLX Swift：Apple 官方，主要面向 M 系列，iPhone 支持有限。\n\n本 App 不内置推理引擎（体积太大且需 Mac 编译），而是把「导入模型 + 指向推理服务」的框架搭好：你在 iPhone 或局域网上跑起服务，填好地址即可对接。能否跑、跑多快取决于模型大小与你的运行时——这部分由你决定。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Section("怎么用") {
                    Text("1. 在 iPhone/局域网跑 OpenAI 兼容推理服务（llama.cpp server / Ollama / LocalAI），监听 HTTP 端口。\n2. 点模型右侧滑块填服务地址（例 http://192.168.1.5:8080/v1）和 model 名。\n3. 选中模型、打开顶部开关，回聊天页发消息即走本地服务。\n4. 连不上就查地址、端口、局域网权限、服务是否已启动。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("本地大模型")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { vm.saveCfg(); dismiss() } }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data]) { result in
                switch result {
                case .success(let url):
                    switch LocalModelService.shared.importFile(from: url) {
                    case .success(let (fileName, size)):
                        let m = LocalModel(name: url.lastPathComponent, fileName: fileName, sizeBytes: size,
                                           format: LocalModel.format(of: url.lastPathComponent))
                        vm.settings.localModels.append(m)
                        if vm.settings.activeLocalModelID == nil { vm.settings.activeLocalModelID = m.id }
                        importError = ""; vm.saveCfg()
                    case .failure(let e):
                        importError = e
                    }
                case .failure(let e):
                    importError = "选择失败：\(e.localizedDescription)"
                }
            }
            .sheet(item: $editing) { m in LocalModelEditView(model: m).environmentObject(vm) }
        }
    }
}

// 编辑单个模型的推理地址/model 名
struct LocalModelEditView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    let model: LocalModel
    @State private var endpoint = ""
    @State private var modelID = ""
    @State private var apiKey = ""
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("显示名") { TextField("名称", text: $name) }
                Section("推理服务") {
                    TextField("Base URL，如 http://127.0.0.1:8080/v1", text: $endpoint)
                        .autocapitalization(.none).disableAutocorrection(true)
                    TextField("model 名（服务里加载的模型）", text: $modelID)
                        .autocapitalization(.none).disableAutocorrection(true)
                    SecureField("API Key（可留空）", text: $apiKey)
                }
                Section {
                    Text("这是本地/局域网服务，App 会向 \(endpoint.isEmpty ? "该地址" : endpoint)/chat/completions 发标准请求。能否响应由你的运行时决定。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("配置模型")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        guard let i = vm.settings.localModels.firstIndex(where: { $0.id == model.id }) else { return }
                        var m = vm.settings.localModels[i]
                        m.endpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                        m.modelID = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
                        m.apiKey = apiKey
                        if !name.isEmpty { m.name = name }
                        vm.settings.localModels[i] = m
                        vm.saveCfg(); dismiss()
                    }
                }
            }
            .onAppear { endpoint = model.endpoint; modelID = model.modelID; apiKey = model.apiKey; name = model.name }
        }
    }
}
