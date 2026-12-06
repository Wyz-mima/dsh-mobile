import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var vm: ChatViewModel
    @State private var showSettings = false
    @State private var showPlugins = false
    @State private var showSandbox = false
    @State private var showSessions = false
    @State private var showEndpoints = false
    @State private var input = ""
    @FocusState private var inputFocused: Bool
    @State private var showFileImporter = false
    @State private var pendingAttachments: [MediaAttachment] = []
    @State private var attachError = ""

    var body: some View {
        NavigationStack {
            ZStack {
                // 动态光晕背景
                LinearGradient(colors: [Color(hex: "0b1020"), Color(hex: "141a35"), Color(hex: "0b1020")],
                               startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                Circle().fill(Color.blue.opacity(0.18)).blur(radius: 90)
                    .frame(width: 320, height: 320).offset(x: -130, y: -280)
                Circle().fill(Color.purple.opacity(0.15)).blur(radius: 90)
                    .frame(width: 340, height: 340).offset(x: 150, y: 300)

                VStack(spacing: 0) {
                    // 模式条（液态玻璃 chip）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(RunMode.allCases) { m in
                                chip(m.rawValue, on: vm.settings.mode == m) { vm.settings.mode = m; vm.saveCfg() }
                            }
                            chip("Agent \(vm.settings.agentEnabled ? "✓" : "✗")", on: vm.settings.agentEnabled) {
                                vm.settings.agentEnabled.toggle(); vm.saveCfg()
                            }
                        }.padding(.horizontal, 14).padding(.vertical, 8)
                    }
                    .background(.ultraThinMaterial)

                    // 能力快捷选择（图片/视频/语音一键调用）
                    let caps = vm.settings.endpoints.filter { $0.enabled }
                    if !caps.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                chip("💬 对话", on: vm.settings.activeEndpointID == nil) {
                                    vm.settings.activeEndpointID = nil; vm.saveCfg()
                                }
                                ForEach(caps) { ep in
                                    chip("\(ep.kind.label)·\(ep.name)", on: vm.settings.activeEndpointID == ep.id && ep.kind == .chat) {
                                        if ep.kind == .chat {
                                            vm.settings.activeEndpointID = ep.id; vm.saveCfg()
                                        } else {
                                            // 生成类：点一下用当前输入生成
                                            let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
                                            if !t.isEmpty { input = ""; vm.enqueue(t, endpointID: ep.id) }
                                            else { vm.statusText = "先输入描述，再点此\(ep.kind.label)" }
                                        }
                                    }
                                }
                            }.padding(.horizontal, 14).padding(.bottom, 8)
                        }
                    }

                    // 队列 / 状态条
                    if !vm.queue.isEmpty || !vm.statusText.isEmpty || !vm.generatingKind.isEmpty {
                        HStack(spacing: 8) {
                            if !vm.generatingKind.isEmpty {
                                ProgressView().scaleEffect(0.7)
                                Text("正在\(vm.generatingKind)…").font(.caption2)
                            } else if vm.isBusy {
                                ProgressView().scaleEffect(0.7)
                                Text("处理中").font(.caption2)
                            }
                            if !vm.queue.isEmpty { Text("队列 \(vm.queue.count)").font(.caption2).foregroundStyle(.orange) }
                            if !vm.statusText.isEmpty { Text(vm.statusText).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                            Spacer()
                            if !vm.queue.isEmpty {
                                Button("清空") { vm.clearQueue() }.font(.caption2)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        .background(.ultraThinMaterial)
                    }

                    // 消息列表
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(vm.current.messages) { msg in MessageBubble(message: msg) }
                        }.padding(12)
                    }
                    .scrollContentBackground(.hidden)

                    // 待发送附件预览条（可单个移除）
                    if !pendingAttachments.isEmpty || !attachError.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            if !attachError.isEmpty {
                                Text(attachError).font(.caption2).foregroundStyle(.red)
                            }
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(pendingAttachments) { a in
                                        HStack(spacing: 4) {
                                            Image(systemName: a.kind.icon).foregroundStyle(.blue)
                                            Text(a.name.isEmpty ? a.kind.label : a.name).font(.caption2).lineLimit(1)
                                            Button { pendingAttachments.removeAll { $0.id == a.id } } label: {
                                                Image(systemName: "xmark.circle.fill").font(.caption)
                                            }.buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 8).padding(.vertical, 5)
                                        .background(.ultraThinMaterial, in: Capsule())
                                    }
                                }
                            }
                        }.padding(.horizontal, 12).padding(.bottom, 4)
                    }

                    // 输入区：固定在底部；TextEditor 不自动聚焦（进页面不弹键盘）
                    HStack(alignment: .bottom, spacing: 8) {
                        // 附件按钮：从"文件"App 选图片或任意文件，可多选
                        Button { showFileImporter = true } label: {
                            Image(systemName: "paperclip.circle.fill").font(.system(size: 28))
                                .foregroundStyle(.cyan)
                        }.disabled(vm.isBusy)
                        TextEditor(text: $input).frame(minHeight: 40, maxHeight: 100)
                            .focused($inputFocused)
                            .padding(8).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.15)))
                        // 生成中显示停止按钮，点一下立刻打断回答
                        if vm.isBusy {
                            Button { vm.stopGeneration(); inputFocused = false } label: {
                                Image(systemName: "stop.circle.fill").font(.system(size: 30))
                                    .foregroundStyle(.red)
                            }
                        } else {
                            Button {
                                let t = input; input = ""; inputFocused = false
                                let atts = pendingAttachments; pendingAttachments = []
                                vm.enqueue(t, attachments: atts)
                            } label: {
                                Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                                    .foregroundStyle(.blue)
                            }.disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingAttachments.isEmpty)
                        }
                    }
                    .padding(12).background(.ultraThinMaterial)
                }
            }
            .navigationTitle("DSH Mobile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 4) {
                        Button { showEndpoints = true } label: { Image(systemName: "sparkles") }
                        Button { showPlugins = true } label: { Image(systemName: "puzzlepiece.extension") }
                        Button { showSandbox = true } label: { Image(systemName: "terminal") }
                        Button { showSessions = true } label: { Image(systemName: "bubble.left.and.bubble.right") }
                        Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    }
                }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(vm) }
        .sheet(isPresented: $showPlugins) { PluginsView().environmentObject(vm) }
        .sheet(isPresented: $showSandbox) { SandboxView() }
        .sheet(isPresented: $showSessions) { SessionsView().environmentObject(vm) }
        .sheet(isPresented: $showEndpoints) { EndpointsView().environmentObject(vm) }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                attachError = ""
                Task { @MainActor in
                    for u in urls {
                        let r = await FileAttachmentService.from(url: u)
                        if let a = r.attachment { pendingAttachments.append(a) }
                        else if let e = r.error { attachError = e }
                    }
                }
            case .failure(let e):
                attachError = "选择失败：\(e.localizedDescription)"
            }
        }
        .onAppear { vm.resumeIfNeeded(); if vm.settings.keepAlive { KeepAliveService.shared.start() } }
    }

    func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caption).fontWeight(on ? .bold : .regular)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(on ? AnyShapeStyle(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                              : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                .foregroundStyle(on ? .white : .secondary)
                .overlay(Capsule().stroke(.white.opacity(0.15)))
        }.buttonStyle(.plain)
    }
}

// 消息气泡：思考过程默认展开 + 多模态渲染
struct MessageBubble: View {
    let message: ChatMessage
    @State private var showReasoning = false
    var body: some View {
        HStack {
            if message.role == "user" { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 8) {
                if !message.reasoning.isEmpty {
                    DisclosureGroup("💭 思考过程", isExpanded: $showReasoning) {
                        Text(message.reasoning).font(.caption).foregroundStyle(.purple)
                            .textSelection(.enabled)
                    }
                }
                ForEach(message.traces) { t in
                    DisclosureGroup(t.type == "call" ? "🔧 调用 \(t.name)" : "📤 结果 \(t.name)") {
                        Text(t.data).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                if !message.content.isEmpty {
                    Text(message.content).textSelection(.enabled)
                    if message.streaming { ProgressView().scaleEffect(0.6) }
                } else if message.role == "assistant" && message.reasoning.isEmpty && message.streaming {
                    HStack(spacing: 6) { ProgressView().scaleEffect(0.6); Text("生成中…").font(.caption2).foregroundStyle(.secondary) }
                }
                // 多模态附件
                if !message.attachments.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(message.attachments) { att in MediaAttachmentView(att: att) }
                    }
                }
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.15)))
            if message.role != "user" { Spacer(minLength: 40) }
        }
    }
}

extension Color {
    init(hex: String) {
        let h = hex; var r: UInt64 = 0; Scanner(string: String(h.dropFirst())).scanHexInt64(&r)
        self.init(red: Double((r >> 16) & 0xff)/255, green: Double((r >> 8) & 0xff)/255, blue: Double(r & 0xff)/255)
    }
}
