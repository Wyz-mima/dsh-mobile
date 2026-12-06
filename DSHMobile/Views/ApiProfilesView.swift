import SwiftUI

// 多套主 API 配置：可添加任意个，超过 3 个自动折叠，点展开可展开
struct ApiProfilesView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    @State private var showEditor = false
    @State private var editing: ApiProfile?
    @State private var expanded = false

    private var threshold = 3

    var body: some View {
        NavigationStack {
            List {
                Section("已保存的 API（点选即切换）") {
                    if vm.settings.apiProfiles.isEmpty {
                        Text("还没有配置。点右上角 + 添加，例如 DeepSeek、OpenAI、匿名端点、Ollama 等。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    let profiles = vm.settings.apiProfiles
                    let visible = (profiles.count > threshold && !expanded) ? Array(profiles.prefix(threshold)) : profiles
                    ForEach(visible) { p in
                        HStack(spacing: 10) {
                            Image(systemName: vm.settings.activeApiID == p.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(vm.settings.activeApiID == p.id ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.displayName).font(.subheadline).fontWeight(vm.settings.activeApiID == p.id ? .bold : .regular)
                                Text("\(p.model.isEmpty ? "默认模型" : p.model) · \(p.baseURL)")
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { vm.settings.apiProfiles.first { $0.id == p.id }?.enabled ?? false },
                                set: { v in if let i = vm.settings.apiProfiles.firstIndex(where: { $0.id == p.id }) { vm.settings.apiProfiles[i].enabled = v; vm.saveCfg() } }
                            )).labelsHidden().frame(width: 44)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            vm.settings.activeApiID = p.id
                            vm.settings.useLocalModel = false
                            vm.settings.useLocalBackend = false
                            vm.settings.activeEndpointID = nil
                            vm.saveCfg()
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                vm.settings.apiProfiles.removeAll { $0.id == p.id }
                                if vm.settings.activeApiID == p.id { vm.settings.activeApiID = vm.settings.apiProfiles.first?.id }
                                vm.saveCfg()
                            } label: { Label("删除", systemImage: "trash") }
                            Button { editing = p; showEditor = true } label: { Label("编辑", systemImage: "pencil") }.tint(.orange)
                        }
                    }
                    if profiles.count > threshold {
                        Button { expanded.toggle() } label: {
                            HStack {
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                Text(expanded ? "收起" : "展开全部 \(profiles.count) 个")
                            }.font(.caption)
                        }
                    }
                }
                Section("说明") {
                    Text("不同模型的思考档位不一样（有的只有 low/high，有的用 none/xhigh）。每个 API 单独设档位，选「无思考」就不发思考参数。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("API 配置")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = ApiProfile(name: "", baseURL: "https://api.apisfreellm.com/v1", model: "free-ai", effort: "none"); showEditor = true } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .topBarLeading) { Button("完成") { vm.saveCfg(); dismiss() } }
            }
            .sheet(isPresented: $showEditor) {
                if let e = editing {
                    ApiProfileEditor(profile: e) { saved in
                        if let i = vm.settings.apiProfiles.firstIndex(where: { $0.id == saved.id }) {
                            vm.settings.apiProfiles[i] = saved
                        } else {
                            vm.settings.apiProfiles.append(saved)
                            if vm.settings.activeApiID == nil { vm.settings.activeApiID = saved.id }
                        }
                        vm.saveCfg()
                    }
                }
            }
        }
    }
}

struct ApiProfileEditor: View {
    @State var profile: ApiProfile
    let onSave: (ApiProfile) -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("名称（如 DeepSeek / 匿名端点）", text: $profile.name)
                    TextField("API Base URL（结尾 /v1）", text: $profile.baseURL)
                        .autocapitalization(.none).disableAutocorrection(true)
                    SecureField("API Key（匿名端点填 free 或留空）", text: $profile.apiKey)
                    TextField("模型名", text: $profile.model).autocapitalization(.none).disableAutocorrection(true)
                }
                Section("思考档位（按模型能力自定义）") {
                    TextField("档位值，留空或 none 表示不启用", text: $profile.effort)
                        .autocapitalization(.none).disableAutocorrection(true)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(["none", "low", "medium", "high", "xhigh", "minimal"], id: \.self) { v in
                                Button(v) { profile.effort = v }.font(.caption)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(profile.effort == v ? AnyShapeStyle(.blue) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                                    .foregroundStyle(profile.effort == v ? .white : .primary)
                            }
                        }
                    }
                    Text("不同模型档位不同，可直接手动填写任意字符串。并非所有模型都支持思考。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("编辑 API")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        guard !profile.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                        onSave(profile); dismiss()
                    }
                }
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
            }
        }
    }
}
