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
    // 新增：语音、滚动锚点、锁定
    @StateObject private var speech = SpeechService.shared
    @EnvironmentObject private var lock: LockService
    @State private var scrollProxy: ScrollViewProxy? = nil
    @State private var showScrollToBottom = false
    @State private var copiedToast = ""
    @State private var showRecovery = false

    var body: some View {
        NavigationStack {
            ZStack {
                // 动态光晕背景（跟随主题）
                let theme = vm.settings.theme
                LinearGradient(colors: theme.background,
                               startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                Circle().fill(theme.glowA.opacity(0.18)).blur(radius: 90)
                    .frame(width: 320, height: 320).offset(x: -130, y: -280)
                Circle().fill(theme.glowB.opacity(0.15)).blur(radius: 90)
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

                    // 消息列表（带滚动锚点 + 跳到最新）
                    ZStack {
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(spacing: 12) {
                                    ForEach(vm.current.messages) { msg in
                                        MessageBubble(message: msg)
                                            .id(msg.id)
                                    }
                                    // 锚点：最后一条之后
                                    Color.clear.frame(height: 1).id("bottomAnchor")
                                }.padding(12)
                            }
                            .scrollContentBackground(.hidden)
                            .onAppear { scrollProxy = proxy }
                            .onChange(of: vm.current.messages.count) { _, _ in
                                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottomAnchor", anchor: .bottom) }
                            }
                        }
                        // 上滑时浮现"跳到最新"玻璃胶囊
                        if showScrollToBottom {
                            VStack {
                                Spacer()
                                Button {
                                    withAnimation { scrollProxy?.scrollTo("bottomAnchor", anchor: .bottom) }
                                    showScrollToBottom = false
                                } label: {
                                    Image(systemName: "chevron.down.circle.fill")
                                        .font(.system(size: 30))
                                        .foregroundStyle(.white)
                                        .background(.ultraThinMaterial, in: Circle())
                                }
                                .padding(.bottom, 8)
                            }
                        }
                    }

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
                        // 拍照问 AI：压缩后复用附件管线
                        CameraCaptureButton { image in
                            let data = ImageUtils.compress(image, toMaxKB: 1024) ?? Data()
                            var att = MediaAttachment(kind: .image, mime: "image/jpeg", name: "照片.jpg")
                            att.base64 = data.base64EncodedString()
                            pendingAttachments.append(att)
                        } onError: { msg in attachError = msg }
                        .disabled(vm.isBusy)
                        // 语音输入按钮：点一下开始听写，再点停止
                        if vm.settings.speechEnabled {
                            Button {
                                if speech.isListening { speech.stopListening() }
                                else {
                                    Task { await speech.requestAuth() }
                                    speech.startListening { text in input = text }
                                }
                            } label: {
                                Image(systemName: speech.isListening ? "mic.circle.fill" : "mic.circle")
                                    .font(.system(size: 28))
                                    .foregroundStyle(speech.isListening ? .red : .green)
                                    .symbolEffect(.pulse, isActive: speech.isListening)
                            }.disabled(vm.isBusy)
                        }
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
            .overlay(alignment: .top) {
                // 语音/复制提示条
                if !speech.speechError.isEmpty || !copiedToast.isEmpty {
                    Text(!copiedToast.isEmpty ? copiedToast : speech.speechError)
                        .font(.caption).padding(.horizontal, 14).padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 4)
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                copiedToast = ""; speech.speechError = ""
                            }
                        }
                }
            }
            // 启动锁遮罩
            .overlay {
                if lock.lockEnabled && !lock.isUnlocked {
                    ZStack {
                        Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                        VStack(spacing: 20) {
                            Image(systemName: "lock.shield.fill").font(.system(size: 56)).foregroundStyle(vm.settings.theme.accent)
                            Text("DSH Mobile 已锁定").font(.title2.bold())
                            Button {
                                Task { _ = await lock.unlock() }
                            } label: {
                                Label("解锁（\(lock.biometryLabel)）", systemImage: "faceid")
                                    .padding().background(.ultraThinMaterial, in: Capsule())
                            }
                        }
                    }
                }
            }
            .environment(\.appTheme, vm.settings.theme)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 4) {
                        Button { showEndpoints = true } label: { Image(systemName: "sparkles") }
                        Button { showPlugins = true } label: { Image(systemName: "puzzlepiece.extension") }
                        Button { showSandbox = true } label: { Image(systemName: "terminal") }
                        Button { showSessions = true } label: { Image(systemName: "bubble.left.and.bubble.right") }
                        if speech.isSpeaking {
                            Button { speech.stopSpeaking() } label: { Image(systemName: "speaker.slash.fill").foregroundStyle(.red) }
                        }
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
        .onAppear {
            vm.resumeIfNeeded()
            if vm.settings.keepAlive { KeepAliveService.shared.start() }
            if !lock.lockEnabled { lock.isUnlocked = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            lock.appDidEnterBackground()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            lock.appWillEnterForeground()
        }
        // 回答完成后自动朗读（检测最后一条 assistant 完成）
        .onChange(of: vm.isBusy) { _, busy in
            if !busy && vm.settings.autoSpeak,
               let last = vm.current.messages.last, last.role == "assistant", !last.content.isEmpty {
                speech.speak(last.content, rate: Float(vm.settings.speechRate))
            }
        }
        // 崩溃恢复：有紧急快照才提示，不自动覆盖现有会话
        .onAppear { showRecovery = CrashGuard.checkAndOfferRecovery() }
        .alert("上次异常退出", isPresented: $showRecovery) {
            Button("恢复上次会话") {
                if !CrashGuard.restore(into: vm) { vm.statusText = "快照已损坏，无法恢复" }
                showRecovery = false
            }
            Button("丢弃", role: .destructive) {
                CrashGuard.clearSnapshot()
                showRecovery = false
            }
        } message: {
            Text("检测到崩溃时保存的紧急快照，是否恢复到上次会话状态？")
        }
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

// 消息气泡：思考过程 + 多模态 + 代码高亮 + 长按菜单 + 字体缩放
struct MessageBubble: View {
    let message: ChatMessage
    @State private var showReasoning = false
    @EnvironmentObject var vm: ChatViewModel
    @Environment(\.appTheme) var theme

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
                    messageContent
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
            .contextMenu { contextMenuItems }
            if message.role != "user" { Spacer(minLength: 40) }
        }
    }

    // 正文渲染：流式时纯文本（省性能），完成后按代码块高亮
    @ViewBuilder
    private var messageContent: some View {
        let scale = vm.settings.fontScale
        if !message.streaming && vm.settings.showCodeHighlight {
            let blocks = SyntaxHighlighter.codeBlocks(in: message.content)
            if blocks.isEmpty {
                Text(message.content).font(.system(size: 15 * scale)).textSelection(.enabled)
            } else {
                enrichedContent(blocks, scale: scale)
            }
        } else {
            Text(message.content).font(.system(size: 15 * scale)).textSelection(.enabled)
        }
    }

    // 把正文按代码块切成：普通文本 + 高亮代码块（保留所有文字）
    @ViewBuilder
    private func enrichedContent(_ blocks: [(lang: String, code: String)], scale: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(segments(in: message.content, blocks: blocks).enumerated()), id: \.offset) { _, seg in
                if seg.isCode {
                    codeBlockView((lang: seg.lang, code: seg.text), scale: scale)
                } else if !seg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(seg.text).font(.system(size: 15 * scale)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private struct Segment { let text: String; let lang: String; let isCode: Bool }

    // 用代码块围栏把正文切成有序片段，普通文字不丢
    private func segments(in markdown: String, blocks: [(lang: String, code: String)]) -> [Segment] {
        var result: [Segment] = []
        let ns = markdown as NSString
        guard let re = try? NSRegularExpression(pattern: "```([\\w+-]*)\\n([\\s\\S]*?)```", options: []) else {
            return [Segment(text: markdown, lang: "", isCode: false)]
        }
        var last = 0
        for m in re.matches(in: markdown, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last {
                let plain = ns.substring(with: NSRange(location: last, length: m.range.location - last))
                result.append(Segment(text: plain, lang: "", isCode: false))
            }
            let lang = ns.substring(with: m.range(at: 1))
            let code = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(Segment(text: code, lang: lang, isCode: true))
            last = NSMaxRange(m.range)
        }
        if last < ns.length {
            result.append(Segment(text: ns.substring(from: last), lang: "", isCode: false))
        }
        return result
    }

    @ViewBuilder
    private func codeBlockView(_ block: (lang: String, code: String), scale: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(block.lang.isEmpty ? "代码" : block.lang).font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = block.code
                } label: {
                    Image(systemName: "doc.on.doc").font(.caption2)
                }.buttonStyle(.plain)
            }
            ScrollView(.horizontal) {
                Text(SyntaxHighlighter.highlight(block.code, language: block.lang))
                    .font(.system(size: 13 * scale, design: .monospaced))
                    .textSelection(.enabled)
            }
            .padding(8).background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(8).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private var contextMenuItems: some View {
        Button {
            UIPasteboard.general.string = message.content
        } label: { Label("复制内容", systemImage: "doc.on.doc") }
        Button {
            SpeechService.shared.speak(message.content, rate: Float(vm.settings.speechRate))
        } label: { Label("朗读", systemImage: "speaker.wave.2") }
        // 对图片附件做 OCR
        ForEach(message.attachments.filter { $0.kind == .image }) { att in
            Button {
                Task {
                    let text = if let b64 = att.base64.isEmpty ? nil : att.base64, !b64.isEmpty {
                        await OCRService.recognize(base64: b64)
                    } else if let u = att.loadURL {
                        await OCRService.recognize(textFromURL: u)
                    } else { "" }
                    if !text.isEmpty { vm.enqueue("识别图中文字并说明：\n\(text)") }
                }
            } label: { Label("识别图中文字（OCR）", systemImage: "text.viewfinder") }
        }
    }
}

extension Color {
    init(hex: String) {
        let h = hex; var r: UInt64 = 0; Scanner(string: String(h.dropFirst())).scanHexInt64(&r)
        self.init(red: Double((r >> 16) & 0xff)/255, green: Double((r >> 8) & 0xff)/255, blue: Double(r & 0xff)/255)
    }
}
