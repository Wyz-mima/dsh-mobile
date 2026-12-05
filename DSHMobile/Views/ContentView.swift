import SwiftUI

struct ContentView: View {
    @EnvironmentObject var vm: ChatViewModel
    @State private var showSettings = false
    @State private var showPlugins = false
    @State private var showSandbox = false
    @State private var showSessions = false
    @State private var input = ""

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

                    // 消息列表
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(vm.current.messages) { msg in MessageBubble(message: msg) }
                        }.padding(12)
                    }
                    .scrollContentBackground(.hidden)

                    // 输入区
                    HStack(alignment: .bottom, spacing: 10) {
                        TextEditor(text: $input).frame(minHeight: 40, maxHeight: 100)
                            .padding(8).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.15)))
                        Button {
                            let t = input; input = ""
                            Task { await vm.send(t) }
                        } label: {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                                .foregroundStyle(.blue)
                        }.disabled(vm.isBusy || input.isEmpty)
                    }
                    .padding(12).background(.ultraThinMaterial)
                }
            }
            .navigationTitle("DSH Mobile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 4) {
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

// 消息气泡：思考过程默认展开可见
struct MessageBubble: View {
    let message: ChatMessage
    @State private var showReasoning = true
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
                } else if message.role == "assistant" && message.reasoning.isEmpty {
                    ProgressView()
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
        let h = h; var r: UInt64 = 0; Scanner(string: String(h.dropFirst())).scanHexInt64(&r)
        self.init(red: Double((r >> 16) & 0xff)/255, green: Double((r >> 8) & 0xff)/255, blue: Double(r & 0xff)/255)
    }
}
