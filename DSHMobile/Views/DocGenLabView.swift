import SwiftUI

struct DocGenLabView: View {
    @StateObject private var core = DocGenLabCore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerBanner
                    configSection
                    editorCard
                    signatureCard
                    actionRow
                    docSection
                    historySection
                }
                .padding()
            }
            .navigationTitle("文档生成器")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { if core.generatedDoc.isEmpty { core.regenerate() } }
            .overlay(alignment: .bottom) { toast }
        }
    }

    // 顶部渐变横幅
    private var headerBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass").font(.title).foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text("代码注释与文档生成器").font(.headline.bold()).foregroundStyle(.white)
                Text("解析签名 · 套用模板 · AI 优化 · 一键复制").font(.caption).foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
        }
        .padding(14)
        .background(
            LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 16)
        )
    }

    // 语言 / 风格选择
    private var configSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("代码语言").font(.subheadline).foregroundStyle(.secondary)
                Picker("语言", selection: $core.language) {
                    ForEach(DocGenLabLanguage.allCases) { lang in Text(lang.rawValue).tag(lang) }
                }
                .pickerStyle(.segmented)
                .onChange(of: core.language) { _, _ in core.applySuggestedStyle() }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("文档风格").font(.subheadline).foregroundStyle(.secondary)
                Picker("风格", selection: $core.style) {
                    ForEach(DocGenLabDocStyle.allCases) { item in Text(item.rawValue).tag(item) }
                }
                .pickerStyle(.menu)
                .onChange(of: core.style) { _, _ in core.regenerate() }
                Text(core.style.caption).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // 代码输入
    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("函数代码", systemImage: "chevron.left.forwardslash.chevron.right").font(.headline)
                Spacer()
                Button("载入示例") {
                    core.sourceCode = DocGenLabParser.sampleCode
                    core.applySuggestedStyle()
                }
                .font(.caption)
                Text("\(core.sourceCode.count) 字符").font(.caption).foregroundStyle(.secondary)
            }
            TextEditor(text: $core.sourceCode)
                .frame(minHeight: 150)
                .font(.system(.footnote, design: .monospaced))
                .padding(8)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(.quaternary, lineWidth: 1) }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // 签名预览
    private var signatureCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("解析结果", systemImage: "function").font(.headline)
            HStack(spacing: 6) {
                Text("func").font(.caption.bold()).foregroundStyle(.purple)
                Text(core.signature.functionName).font(.body.bold()).textSelection(.enabled)
            }
            if core.signature.params.isEmpty {
                Text("未识别到参数").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("参数 \(core.signature.params.count) 个").font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 8) {
                    ForEach(core.signature.params) { param in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(param.name).font(.caption.bold())
                            Text(param.type).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            HStack(spacing: 12) {
                badge("返回", core.signature.returnType ?? "无")
                if core.signature.isAsync { badge("async", "是") }
                if core.signature.canThrow { badge("throws", "是") }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func badge(_ title: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.bold()).foregroundStyle(.blue)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.thinMaterial, in: Capsule())
    }

    // 操作区
    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                core.generateLocal()
            } label: {
                Label("生成骨架", systemImage: "text.badge.plus").font(.caption.bold()).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button {
                Task { await core.requestAIDoc() }
            } label: {
                Label("AI 优化", systemImage: "sparkles").font(.caption.bold()).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(core.isGenerating)
            Button {
                core.copyToPasteboard(core.displayedDoc)
            } label: {
                Label("复制", systemImage: "doc.on.doc").font(.caption.bold()).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(core.displayedDoc.isEmpty)
        }
    }

    // 文档展示
    private var docSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("生成的文档", systemImage: "doc.text").font(.headline)
                Spacer()
                statusBadge
            }
            if core.aiStatus == .loading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("AI 生成中…").font(.caption).foregroundStyle(.secondary)
                }
                .frame(height: 60)
            } else {
                Text(core.displayedDoc)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var statusBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: statusIcon)
            Text(statusText)
        }
        .font(.caption2.bold())
        .foregroundStyle(statusColor)
    }

    // 历史记录
    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("生成历史", systemImage: "clock.arrow.circlepath").font(.headline)
                Spacer()
                Button("清空") { core.clearHistory() }.font(.caption).disabled(core.history.isEmpty)
            }
            if core.history.isEmpty {
                Text("暂无历史，生成一次文档后会自动本地保存。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(core.history) { item in historyRow(item) }
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func historyRow(_ item: DocGenLabHistoryItem) -> some View {
        HStack(spacing: 10) {
            Button {
                core.restore(item)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.functionName).font(.subheadline.bold())
                        if item.isAI { Image(systemName: "sparkles").font(.caption2).foregroundStyle(.purple) }
                    }
                    Text(item.language.rawValue + " · " + item.style.rawValue + " · " + dateString(item.createdAt))
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(item.doc).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                core.removeHistoryItem(item)
            } label: {
                Image(systemName: "trash").foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
        }
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    // 轻量提示
    private var toast: some View {
        Group {
            if !core.notice.isEmpty {
                Text(core.notice)
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.black.opacity(0.75), in: Capsule())
                    .padding(.bottom, 20)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { core.notice = "" }
                    }
            }
        }
    }

    // 状态映射
    private var statusText: String {
        switch core.aiStatus {
        case .idle: return "本地模板"
        case .loading: return "生成中"
        case .success: return "AI 在线"
        case .degraded: return "本地降级"
        }
    }
    private var statusIcon: String {
        switch core.aiStatus {
        case .idle: return "doc.text"
        case .loading: return "hourglass"
        case .success: return "checkmark.circle.fill"
        case .degraded: return "wifi.slash"
        }
    }
    private var statusColor: Color {
        switch core.aiStatus {
        case .idle: return .secondary
        case .loading, .degraded: return .orange
        case .success: return .green
        }
    }
    private func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short; formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
