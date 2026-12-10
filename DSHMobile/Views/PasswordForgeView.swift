import SwiftUI
import Foundation

// MARK: - 高级密码生成器界面 PasswordForgeView
//
// 纯 SwiftUI + Foundation，零外部依赖，不含预览宏，无需传参即可构造。
// 交互覆盖：模式切换、长度/字符集配置、口令短语配置、实时熵值与强度可视化、
// 单条/批量生成、历史记录（搜索/筛选/收藏/备注/复制/删除/复制副本）、
// 本地加密开关、预览遮挡开关、清空确认与操作提示。

struct PasswordForgeView: View {

    @StateObject private var core = PasswordForgeCore.shared

    @State private var searchText = ""
    @State private var favoritesOnly = false
    @State private var showBatch = false
    @State private var detailEntry: PasswordForgeEntry?
    @State private var editingNoteID: UUID?
    @State private var noteDraft = ""
    @State private var showClearConfirm = false

    // MARK: - 计算属性

    private var filteredHistory: [PasswordForgeEntry] {
        core.history.filter { entry in
            let hitText = searchText.isEmpty
                || entry.password.localizedCaseInsensitiveContains(searchText)
                || entry.note.localizedCaseInsensitiveContains(searchText)
            let hitFavorite = !favoritesOnly || entry.isFavorite
            return hitText && hitFavorite
        }
    }

    private var hasAnyClass: Bool {
        core.config.includeUppercase || core.config.includeLowercase
            || core.config.includeDigits || core.config.includeSymbols
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                resultSection
                configSection
                generateSection
                batchSection
                statsSection
                historySection
                privacySection
            }
            .navigationTitle("密码锻造炉")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索密码或备注")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        core.generate()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .help("重新生成")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        core.setMask(!core.maskPreview)
                    } label: {
                        Image(systemName: core.maskPreview ? "eye.slash" : "eye")
                    }
                    .help(core.maskPreview ? "显示密码" : "遮挡密码")
                }
            }
            .sheet(item: $detailEntry) { entry in
                PasswordForgeDetailSheet(entry: entry, core: core)
            }
            .alert("清空历史", isPresented: $showClearConfirm) {
                Button("清空", role: .destructive) { core.clearHistory() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将删除全部 \(core.history.count) 条历史记录，此操作不可撤销。")
            }
            .overlay(alignment: .bottom) { toastOverlay }
            .onChange(of: core.toastMessage) { message in
                guard !message.isEmpty else { return }
                Task {
                    try? await Task.sleep(nanoseconds: 1_800_000_000)
                    if core.toastMessage == message { core.clearToast() }
                }
            }
        }
    }

    // MARK: - 生成结果区

    private var resultSection: some View {
        Section {
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 10) {
                    Text(display(core.lastEntry?.password ?? "点击生成，开始锻造"))
                        .font(.system(.title3, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(3)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    Button {
                        if let text = core.lastEntry?.password { core.copyToPasteboard(text) }
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.borderless)
                    .disabled(core.lastEntry == nil)
                }

                PasswordForgeStrengthBar(
                    strength: core.currentStrength,
                    entropy: core.currentEntropy
                )

                PasswordForgeEntropyGauge(entropy: core.currentEntropy)

                HStack {
                    Label(core.crackTimeDescription(bits: core.currentEntropy),
                          systemImage: "clock.arrow.circlepath")
                    Spacer()
                    Text(currentPoolText)
                        .foregroundColor(.secondary)
                }
                .font(.caption)

                HStack(spacing: 10) {
                    Button {
                        core.generate()
                    } label: {
                        Label("生成", systemImage: "wand.and.stars")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        core.generateBatch()
                        withAnimation { showBatch = true }
                    } label: {
                        Label("批量", systemImage: "square.stack.3d.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text("生成结果")
        } footer: {
            Text(core.config.mode.hint)
        }
    }

    private var currentPoolText: String {
        core.config.mode == .random ? "字符池 \(core.currentPoolSize) 位" : "词表模式"
    }

    // MARK: - 配置区

    private var configSection: some View {
        Section {
            Picker("模式", selection: Binding(
                get: { core.config.mode },
                set: { core.setMode($0) }
            )) {
                ForEach(PasswordForgeMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if core.config.mode == .random {
                randomConfigRows
            } else {
                passphraseConfigRows
            }
        } header: {
            Text("生成配置")
        }
    }

    private var randomConfigRows: some View {
        Group {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("密码长度")
                    Spacer()
                    Text("\(core.config.length) 位")
                        .foregroundColor(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(core.config.length) },
                        set: { core.setLength(Int($0.rounded())) }
                    ),
                    in: 4...64,
                    step: 1
                )
                Stepper("", value: Binding(
                    get: { core.config.length },
                    set: { core.setLength($0) }
                ), in: 4...64)
                .labelsHidden()
            }

            PasswordForgeToggleRow(
                title: "大写字母", subtitle: "A–Z",
                isOn: Binding(get: { core.config.includeUppercase },
                              set: { _ in core.toggle(.uppercase) })
            )
            PasswordForgeToggleRow(
                title: "小写字母", subtitle: "a–z",
                isOn: Binding(get: { core.config.includeLowercase },
                              set: { _ in core.toggle(.lowercase) })
            )
            PasswordForgeToggleRow(
                title: "数字", subtitle: "0–9",
                isOn: Binding(get: { core.config.includeDigits },
                              set: { _ in core.toggle(.digits) })
            )
            PasswordForgeToggleRow(
                title: "符号", subtitle: "!@#$ 等",
                isOn: Binding(get: { core.config.includeSymbols },
                              set: { _ in core.toggle(.symbols) })
            )
            PasswordForgeToggleRow(
                title: "排除易混字符", subtitle: "剔除 IlO0o1|` 等",
                isOn: Binding(get: { core.config.excludeAmbiguous },
                              set: { _ in core.toggle(.ambiguous) })
            )
            PasswordForgeToggleRow(
                title: "必含所选各类", subtitle: "每类至少出现一次后打乱",
                isOn: Binding(get: { core.config.requireEachClass },
                              set: { _ in core.toggle(.requireEach) })
            )

            HStack {
                Text("自定义符号")
                Spacer()
                TextField("如 €£¥", text: Binding(
                    get: { core.config.customSymbols },
                    set: { core.setCustomSymbols($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 140)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
            }

            if !hasAnyClass {
                Label("请至少启用一个字符类，否则使用默认小写字母。",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
    }

    private var passphraseConfigRows: some View {
        Group {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("单词数量")
                    Spacer()
                    Text("\(core.config.wordCount) 词")
                        .foregroundColor(.secondary)
                }
                Stepper("", value: Binding(
                    get: { core.config.wordCount },
                    set: { core.setWordCount($0) }
                ), in: 2...12)
                .labelsHidden()
            }

            HStack {
                Text("分隔符")
                Spacer()
                TextField("如 -", text: Binding(
                    get: { core.config.wordSeparator },
                    set: { core.setSeparator($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 90)
                .multilineTextAlignment(.center)
                .autocorrectionDisabled()
            }

            PasswordForgeToggleRow(
                title: "随机分隔符", subtitle: "在 - _ . ~ + = 中随机",
                isOn: Binding(get: { core.config.randomSeparator },
                              set: { _ in core.toggle(.randomSeparator) })
            )
            PasswordForgeToggleRow(
                title: "首字母大写", subtitle: "每个单词首字母大写",
                isOn: Binding(get: { core.config.capitalizeWords },
                              set: { _ in core.toggle(.capitalize) })
            )
            PasswordForgeToggleRow(
                title: "追加数字", subtitle: "末尾附加 1 位随机数字",
                isOn: Binding(get: { core.config.includeWordDigit },
                              set: { _ in core.toggle(.wordDigit) })
            )
        }
    }

    // MARK: - 生成操作区

    private var generateSection: some View {
        Section {
            HStack {
                Label("批量数量", systemImage: "number")
                Spacer()
                Stepper("\(core.batchSize)", value: Binding(
                    get: { core.batchSize },
                    set: { core.setBatchSize($0) }
                ), in: 1...50)
            }
            Button {
                core.generateBatch()
                withAnimation { showBatch = true }
            } label: {
                Label("批量生成 \(core.batchSize) 条", systemImage: "square.stack.3d.up.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        } header: {
            Text("批量生成")
        }
    }

    // MARK: - 批量结果区

    @ViewBuilder
    private var batchSection: some View {
        if showBatch && !core.batchResults.isEmpty {
            Section {
                ForEach(core.batchResults) { entry in
                    PasswordForgeBatchRow(entry: entry, core: core, masked: core.maskPreview)
                }
                HStack {
                    Button("收起结果") {
                        withAnimation { showBatch = false }
                    }
                    Spacer()
                    Button("清空批量", role: .destructive) { core.clearBatch() }
                }
                .font(.subheadline)
            } header: {
                Text("本批结果（\(core.batchResults.count)）")
            }
        }
    }

    // MARK: - 统计区

    private var statsSection: some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                PasswordForgeStatCard(title: "累计生成", value: "\(core.totalGenerated)",
                                      symbol: "hammer.circle")
                PasswordForgeStatCard(title: "历史条数", value: "\(core.history.count)",
                                      symbol: "clock.arrow.circlepath")
                PasswordForgeStatCard(title: "已收藏", value: "\(core.favoriteCount)",
                                      symbol: "star.fill")
                PasswordForgeStatCard(title: "平均熵值",
                                      value: String(format: "%.1f", core.averageEntropy),
                                      symbol: "chart.bar.xaxis")
            }
            .padding(.vertical, 4)
        } header: {
            Text("统计")
        }
    }

    // MARK: - 历史区

    private var historySection: some View {
        Section {
            HStack {
                Picker("筛选", selection: $favoritesOnly) {
                    Text("全部").tag(false)
                    Text("收藏").tag(true)
                }
                .pickerStyle(.segmented)
            }

            if filteredHistory.isEmpty {
                HStack {
                    Image(systemName: "tray")
                    Text(core.history.isEmpty ? "暂无历史，先生成一条吧" : "没有匹配的记录")
                }
                .foregroundColor(.secondary)
                .font(.subheadline)
            } else {
                ForEach(filteredHistory) { entry in
                    Button {
                        detailEntry = entry
                    } label: {
                        PasswordForgeHistoryRow(entry: entry, masked: core.maskPreview)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            core.deleteEntry(id: entry.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        Button {
                            core.duplicateEntry(id: entry.id)
                        } label: {
                            Label("副本", systemImage: "plus.square.on.square")
                        }
                        .tint(.indigo)
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            core.toggleFavorite(id: entry.id)
                        } label: {
                            Label(entry.isFavorite ? "取消收藏" : "收藏",
                                  systemImage: entry.isFavorite ? "star.slash" : "star.fill")
                        }
                        .tint(.orange)
                    }
                    .contextMenu {
                        Button {
                            core.copyToPasteboard(entry.password)
                        } label: {
                            Label("复制密码", systemImage: "doc.on.doc")
                        }
                        Button {
                            core.toggleFavorite(id: entry.id)
                        } label: {
                            Label(entry.isFavorite ? "取消收藏" : "收藏",
                                  systemImage: "star")
                        }
                        Button {
                            core.keepBatchEntry(entry)
                        } label: {
                            Label("复制为新记录", systemImage: "plus.square.on.square")
                        }
                    }
                }
            }
        } header: {
            Text("历史记录（\(core.history.count)）")
        } footer: {
            Text("左滑收藏 / 复制副本，右滑删除；长按可复制密码或编辑备注。")
        }
    }

    // MARK: - 隐私区

    private var privacySection: some View {
        Section {
            PasswordForgeToggleRow(
                title: "本地加密历史", subtitle: "用 AES-GCM 加密落盘密码",
                isOn: Binding(get: { core.encryptionEnabled },
                              set: { core.setEncryption($0) })
            )
            PasswordForgeToggleRow(
                title: "遮挡预览", subtitle: "列表与结果中隐藏明文",
                isOn: Binding(get: { core.maskPreview },
                              set: { core.setMask($0) })
            )
            Button(role: .destructive) {
                showClearConfirm = true
            } label: {
                Label("清空全部历史", systemImage: "trash.circle")
            }
        } header: {
            Text("隐私与数据")
        } footer: {
            Text("配置与历史保存在本机 UserDefaults；开启加密后密码字段以 AES-GCM 密文写入。")
        }
    }

    // MARK: - 工具方法

    private func display(_ text: String) -> String {
        core.maskPreview ? String(repeating: "•", count: min(text.count, 28)) : text
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    // MARK: - Toast

    private var toastOverlay: some View {
        Group {
            if !core.toastMessage.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(core.toastMessage)
                        .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut, value: core.toastMessage)
    }
}

// MARK: - 强度分段条

private struct PasswordForgeStrengthBar: View {
    let strength: PasswordForgeStrength
    let entropy: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(1...4, id: \.self) { index in
                    Capsule()
                        .fill(index <= strength.score ? segmentColor : Color.secondary.opacity(0.18))
                        .frame(height: 7)
                }
            }
            HStack {
                Label(strength.label, systemImage: strength.symbol)
                    .foregroundColor(segmentColor)
                Spacer()
                Text(String(format: "%.1f bit", entropy))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
            }
            .font(.caption.weight(.semibold))
        }
    }

    private var segmentColor: Color {
        switch strength {
        case .weak: return .red
        case .fair: return .orange
        case .strong: return .green
        case .excellent: return .teal
        }
    }
}

// MARK: - 熵值仪表

private struct PasswordForgeEntropyGauge: View {
    let entropy: Double

    private var fraction: CGFloat {
        CGFloat(min(1.0, max(0.0, entropy / 128.0)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("熵值")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text("128 bit 标尺")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(LinearGradient(
                            colors: [.blue, .teal, .green],
                            startPoint: .leading, endPoint: .trailing
                        ))
                        .frame(width: max(4, geo.size.width * fraction))
                }
            }
            .frame(height: 10)
        }
    }
}

// MARK: - 开关行

private struct PasswordForgeToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - 历史行

private struct PasswordForgeHistoryRow: View {
    let entry: PasswordForgeEntry
    let masked: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: entry.strength.symbol)
                .foregroundColor(toneColor)
            VStack(alignment: .leading, spacing: 3) {
                Text(shown)
                    .font(.system(.subheadline, design: .monospaced))
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(entry.mode.label)
                    Text("·")
                    Text(String(format: "%.0f bit", entry.entropy))
                    if !entry.note.isEmpty {
                        Text("·")
                        Text(entry.note).lineLimit(1)
                    }
                }
                .font(.caption2)
                .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                if entry.isFavorite {
                    Image(systemName: "star.fill").foregroundColor(.orange).font(.caption)
                }
                Text(time).font(.caption2).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var shown: String {
        masked ? String(repeating: "•", count: min(entry.password.count, 22)) : entry.password
    }

    private var time: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: entry.createdAt)
    }

    private var toneColor: Color {
        switch entry.strength {
        case .weak: return .red
        case .fair: return .orange
        case .strong: return .green
        case .excellent: return .teal
        }
    }
}

// MARK: - 批量结果行

private struct PasswordForgeBatchRow: View {
    let entry: PasswordForgeEntry
    let core: PasswordForgeCore
    let masked: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: entry.strength.symbol)
                .foregroundColor(.teal)
                .font(.caption)
            Text(masked ? String(repeating: "•", count: min(entry.password.count, 18)) : entry.password)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                core.copyToPasteboard(entry.password)
            } label: {
                Image(systemName: "doc.on.doc").font(.caption)
            }
            .buttonStyle(.borderless)
            Button {
                core.keepBatchEntry(entry)
            } label: {
                Image(systemName: "star").font(.caption)
            }
            .buttonStyle(.borderless)
        }
    }
}

// MARK: - 统计卡片

private struct PasswordForgeStatCard: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).foregroundColor(.accentColor)
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - 详情弹层

private struct PasswordForgeDetailSheet: View {
    let entry: PasswordForgeEntry
    @ObservedObject var core: PasswordForgeCore
    @Environment(\.dismiss) private var dismiss

    /// 从 core 按 id 取最新快照，保证备注/收藏修改后界面实时刷新
    private var currentEntry: PasswordForgeEntry {
        core.history.first(where: { $0.id == entry.id }) ?? entry
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(currentEntry.password)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                    Button {
                        core.copyToPasteboard(currentEntry.password)
                    } label: {
                        Label("复制密码", systemImage: "doc.on.doc")
                    }
                } header: {
                    Text("密码明文")
                }

                Section {
                    LabeledContent("强度") {
                        Label(currentEntry.strength.label, systemImage: currentEntry.strength.symbol)
                    }
                    LabeledContent("熵值") {
                        Text(String(format: "%.1f bit", currentEntry.entropy)).monospacedDigit()
                    }
                    LabeledContent("破解估计") {
                        Text(core.crackTimeDescription(bits: currentEntry.entropy))
                    }
                    LabeledContent("模式") { Text(currentEntry.mode.label) }
                    LabeledContent("长度") { Text("\(currentEntry.length)") }
                } header: {
                    Text("安全信息")
                }

                Section {
                    TextField("备注", text: Binding(
                        get: { currentEntry.note },
                        set: { core.updateNote(id: entry.id, note: $0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    Button {
                        core.toggleFavorite(id: entry.id)
                    } label: {
                        Label(currentEntry.isFavorite ? "取消收藏" : "收藏",
                              systemImage: currentEntry.isFavorite ? "star.fill" : "star")
                    }
                    Button(role: .destructive) {
                        core.deleteEntry(id: entry.id)
                        dismiss()
                    } label: {
                        Label("删除记录", systemImage: "trash")
                    }
                } header: {
                    Text("管理")
                }
            }
            .navigationTitle("密码详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
