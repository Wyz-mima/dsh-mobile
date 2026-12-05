import SwiftUI

struct EndpointsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    @State private var editing: CustomEndpoint?
    @State private var showEditor = false

    var body: some View {
        NavigationStack {
            List {
                Section("已添加的能力") {
                    if vm.settings.endpoints.isEmpty {
                        Text("还没有能力。点右上角 + 添加绘图/视频/语音等任意兼容接口。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(vm.settings.endpoints.indices, id: \.self) { i in
                        let ep = vm.settings.endpoints[i]
                        HStack(spacing: 10) {
                            Image(systemName: ep.kind.icon).foregroundStyle(.blue).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ep.name).font(.subheadline).fontWeight(.medium)
                                Text("\(ep.kind.label) · \(ep.model.isEmpty ? "默认模型" : ep.model)")
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { vm.settings.endpoints[i].enabled },
                                set: { vm.settings.endpoints[i].enabled = $0; vm.saveCfg() }
                            )).labelsHidden().frame(width: 46)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                vm.settings.endpoints.removeAll { $0.id == ep.id }; vm.saveCfg()
                            } label: { Label("删除", systemImage: "trash") }
                            Button {
                                editing = ep; showEditor = true
                            } label: { Label("编辑", systemImage: "pencil") }.tint(.orange)
                        }
                        .onTapGesture { editing = ep; showEditor = true }
                    }
                }
                Section {
                    Text("支持 OpenAI 兼容接口。图片填 /images/generations、视频 /videos/generations、语音 /audio/speech。返回的 url 或 base64 会自动显示。也可填任意自建服务，额外参数写进「额外请求体」。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("能力 / 模型")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = CustomEndpoint(name: "", kind: .image, baseURL: "")
                        showEditor = true
                    } label: { Image(systemName: "plus") }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("完成") { vm.saveCfg(); dismiss() }
                }
            }
            .sheet(isPresented: $showEditor) {
                if let e = editing {
                    EndpointEditor(endpoint: e) { saved in
                        if let i = vm.settings.endpoints.firstIndex(where: { $0.id == saved.id }) {
                            vm.settings.endpoints[i] = saved
                        } else {
                            vm.settings.endpoints.append(saved)
                        }
                        vm.saveCfg()
                    }
                }
            }
        }
    }
}

struct EndpointEditor: View {
    @State var endpoint: CustomEndpoint
    let onSave: (CustomEndpoint) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("名称（如：绘图-豆包）", text: $endpoint.name)
                    Picker("类型", selection: $endpoint.kind) {
                        ForEach(CapabilityKind.allCases) { Text($0.label).tag($0) }
                    }
                    TextField("模型名", text: $endpoint.model).autocapitalization(.none).disableAutocorrection(true)
                }
                Section("连接") {
                    TextField("Base URL（如 https://api.xxx.com/v1）", text: $endpoint.baseURL)
                        .autocapitalization(.none).disableAutocorrection(true)
                    TextField("接口路径（留空自动推断）", text: $endpoint.path)
                        .autocapitalization(.none).disableAutocorrection(true)
                    SecureField("API Key", text: $endpoint.apiKey)
                    Text("完整地址：\(endpoint.fullURL)").font(.caption2).foregroundStyle(.secondary)
                }
                Section("高级") {
                    Text("额外请求体（JSON，会合并进请求）").font(.caption)
                    TextEditor(text: $endpoint.extraBody).frame(minHeight: 70)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.15)))
                    TextField("示例：{\"size\":\"1024x1024\",\"n\":1}", text: .constant(""))
                        .font(.caption2).foregroundStyle(.secondary).disabled(true)
                }
            }
            .navigationTitle("编辑能力")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { onSave(endpoint); dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
            }
        }
    }
}
