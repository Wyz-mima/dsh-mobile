import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    @State private var showEndpoints = false
    @State private var showMemory = false
    @State private var showLocalModels = false
    @State private var showApiProfiles = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showApiProfiles = true
                    } label: {
                        HStack {
                            Image(systemName: "network").foregroundStyle(.blue)
                            Text("API 配置（可添加多个）")
                            Spacer()
                            Text("\(vm.settings.apiProfiles.filter { $0.enabled }.count) 个").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("连接（默认 API，可被上面选中的配置覆盖）") {
                    Picker("模式", selection: $vm.settings.useLocalBackend) {
                        Text("直连（独立）").tag(false)
                        Text("本地后端").tag(true)
                    }
                    TextField("API Base URL", text: $vm.settings.baseURL).autocapitalization(.none).disableAutocorrection(true)
                    SecureField("API Key", text: $vm.settings.apiKey)
                    TextField("模型", text: $vm.settings.model).autocapitalization(.none).disableAutocorrection(true)
                    if vm.settings.useLocalBackend {
                        TextField("本地后端地址", text: $vm.settings.localBackendURL).autocapitalization(.none)
                    }
                }
                Section("思考与上下文") {
                    Picker("默认思考强度", selection: $vm.settings.reasoningEffort) {
                        Text("关闭").tag("none"); Text("低").tag("low")
                        Text("中").tag("medium"); Text("高").tag("high")
                    }
                    Text("每个 API 配置可单独设思考档位（支持任意字符串，适配不同模型）；选中 API 时以它自己的档位为准。")
                        .font(.caption2).foregroundStyle(.secondary)
                    Stepper("上下文长度：\(vm.settings.maxContext)", value: $vm.settings.maxContext, in: 1...100)
                    Stepper("最大工具轮次：\(vm.settings.maxToolTurns)", value: $vm.settings.maxToolTurns, in: 1...20)
                }
                Section("能力与多模态") {
                    Button {
                        showEndpoints = true
                    } label: {
                        HStack {
                            Image(systemName: "sparkles").foregroundStyle(.blue)
                            Text("自定义能力 / 模型（绘图·视频·语音）")
                            Spacer()
                            Text("\(vm.settings.endpoints.filter { $0.enabled }.count)").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("队列逐条发送（流式不打架）", isOn: $vm.settings.streamQueue)
                    Toggle("自动识别回复里的图片/视频/音频", isOn: $vm.settings.autoDetectMedia)
                }
                Section {
                    Button {
                        showMemory = true
                    } label: {
                        HStack {
                            Image(systemName: "brain").foregroundStyle(.purple)
                            Text("长期记忆")
                            Spacer()
                            Text("\(vm.memory.items.count) 条").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        showLocalModels = true
                    } label: {
                        HStack {
                            Image(systemName: "cpu").foregroundStyle(.green)
                            Text("本地大模型（导入模型文件）")
                            Spacer()
                            Text(vm.settings.useLocalModel ? "已启用" : "\(vm.settings.localModels.count) 个").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("其他") {
                    Picker("运行模式", selection: $vm.settings.mode) {
                        ForEach(RunMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Agent 工具调用", isOn: $vm.settings.agentEnabled)
                    Toggle("后台保活（静音音频+唤醒锁）", isOn: $vm.settings.keepAlive)
                    TextField("系统提示词（附加）", text: $vm.settings.systemPrompt, axis: .vertical)
                }
                Section {
                    Button("保存") { vm.saveCfg(); dismiss() }
                }
            }
            .navigationTitle("设置").toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { vm.saveCfg(); dismiss() } }
            }
            .sheet(isPresented: $showEndpoints) { EndpointsView().environmentObject(vm) }
            .sheet(isPresented: $showMemory) { MemoryView().environmentObject(vm) }
            .sheet(isPresented: $showLocalModels) { LocalModelsView().environmentObject(vm) }
            .sheet(isPresented: $showApiProfiles) { ApiProfilesView().environmentObject(vm) }
        }
    }
}

// 长期记忆管理：让 App 记住的事实，每条对话都会带上
struct MemoryView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    @State private var draft = ""
    var body: some View {
        NavigationStack {
            List {
                Section("已记住（左滑删除）") {
                    if vm.memory.items.isEmpty {
                        Text("还没有记忆。添加后，每次对话都会自动带上。").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(vm.memory.items, id: \.self) { item in
                        Text(item).font(.body)
                    }.onDelete { idx in vm.memory.remove(at: idx) }
                }
                Section("添加记忆") {
                    TextField("例：我偏好简洁回答，用中文", text: $draft, axis: .vertical)
                    Button("添加") {
                        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        vm.memory.add(t); draft = ""
                    }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section {
                    Button("清空全部记忆", role: .destructive) { vm.memory.clear() }
                }
            }
            .navigationTitle("长期记忆").toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
    }
}
