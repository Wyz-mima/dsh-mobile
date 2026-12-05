import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.dismiss) var dismiss
    @State private var showEndpoints = false
    var body: some View {
        NavigationStack {
            Form {
                Section("连接") {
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
                    Picker("思考强度", selection: $vm.settings.reasoningEffort) {
                        Text("关闭").tag("none"); Text("低").tag("low")
                        Text("中").tag("medium"); Text("高").tag("high")
                    }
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
        }
    }
}
