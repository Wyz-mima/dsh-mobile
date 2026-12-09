import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 导出文档

/// 用 fileExporter 导出 Markdown 剧本所需的 FileDocument。
struct RolePlayMarkdownDocument: FileDocument {
    static var readableContentTypes: [UTType] { return [.plainText] }

    var text: String

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents {
            self.text = String(decoding: data, as: UTF8.self)
        } else {
            self.text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        return FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

// MARK: - 编辑目标

/// 角色编辑表单的呈现目标；character 为 nil 表示新增。
struct RolePlayCharacterEditorTarget: Identifiable {
    let id = UUID()
    let character: RolePlayCharacter?
}

// MARK: - 角色编辑表单

/// 新增 / 编辑角色卡的表单。
struct RolePlayCharacterEditorView: View {
    let target: RolePlayCharacterEditorTarget
    let core: RolePlayTheaterCore

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var avatarEmoji: String
    @State private var systemPrompt: String
    @State private var toneTag: String

    private let toneOptions = ["温和", "沉稳", "好奇", "傲娇", "夸张", "神秘", "紧张", "欢快"]

    init(target: RolePlayCharacterEditorTarget, core: RolePlayTheaterCore) {
        self.target = target
        self.core = core
        if let character = target.character {
            _name = State(initialValue: character.name)
            _avatarEmoji = State(initialValue: character.avatarEmoji)
            _systemPrompt = State(initialValue: character.systemPrompt)
            _toneTag = State(initialValue: character.toneTag)
        } else {
            _name = State(initialValue: "")
            _avatarEmoji = State(initialValue: "🙂")
            _systemPrompt = State(initialValue: "")
            _toneTag = State(initialValue: "温和")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    HStack(spacing: 12) {
                        Text(avatarEmoji.isEmpty ? "🙂" : avatarEmoji)
                            .font(.system(size: 34))
                            .frame(width: 44, height: 44)
                        TextField("头像 emoji", text: $avatarEmoji)
                            .autocapitalization(.none)
                    }
                    TextField("角色名称", text: $name)
                    Picker("语气标签", selection: $toneTag) {
                        ForEach(toneOptions, id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                }

                Section("人设 system prompt") {
                    TextEditor(text: $systemPrompt)
                        .frame(minHeight: 120)
                    Text("描述角色的身份、性格与说话方式，API 会据此生成对白。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let character = target.character {
                    Section {
                        Button(role: .destructive) {
                            core.deleteCharacter(id: character.id)
                            dismiss()
                        } label: {
                            Label("删除此角色", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.character == nil ? "添加角色" : "编辑角色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
    }

    /// 保存编辑结果并关闭表单。
    private func save() {
        if let character = target.character {
            core.updateCharacter(id: character.id,
                                 name: name,
                                 avatarEmoji: avatarEmoji,
                                 systemPrompt: systemPrompt,
                                 toneTag: toneTag)
        } else {
            core.addCharacter(name: name,
                              avatarEmoji: avatarEmoji,
                              systemPrompt: systemPrompt,
                              toneTag: toneTag)
        }
        dismiss()
    }
}

// MARK: - 对白时间线行

/// 时间线中的单条对白：头像 + 角色名 + 情绪标签 + 正文。
struct RolePlayLineRow: View {
    let line: RolePlayLine

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(line.avatarEmoji)
                .font(.title2)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color.accentColor.opacity(0.12)))

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(line.characterName)
                        .font(.subheadline.weight(.semibold))
                    Text("\(line.emotion.emoji) \(line.emotion.displayName)")
                        .font(.caption2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.purple.opacity(0.15)))
                    if line.usedFallback {
                        Text("本地")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                Text(line.text)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                Text(timelineTag)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }

    /// 轮次与时间说明。
    private var timelineTag: String {
        let time = formatTime(line.timestamp)
        return line.isOpening ? "开场 · \(time)" : "第 \(line.round) 轮 · \(time)"
    }

    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 主视图

/// 角色扮演剧场入口，可无参初始化：RolePlayTheaterView()。
struct RolePlayTheaterView: View {
    @StateObject private var core = RolePlayTheaterCore()
    @State private var editorTarget: RolePlayCharacterEditorTarget? = nil
    @State private var showingExport = false
    @State private var exportDocument = RolePlayMarkdownDocument(text: "")

    var body: some View {
        NavigationStack {
            TabView {
                charactersTab
                    .tabItem { Label("角色", systemImage: "person.3.fill") }
                settingsTab
                    .tabItem { Label("设置", systemImage: "gearshape.fill") }
                stageTab
                    .tabItem { Label("剧场", systemImage: "theatermasks.fill") }
            }
            .navigationTitle("角色扮演剧场")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        exportDocument = RolePlayMarkdownDocument(text: core.exportMarkdown())
                        showingExport = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            .sheet(item: $editorTarget) { target in
                RolePlayCharacterEditorView(target: target, core: core)
            }
            .fileExporter(isPresented: $showingExport,
                          document: exportDocument,
                          contentType: .plainText,
                          defaultFilename: "剧场剧本") { _ in
                // 导出结果由系统处理，这里不需要额外动作。
            }
        }
    }

    // MARK: 角色卡标签页

    private var charactersTab: some View {
        List {
            Section {
                ForEach(core.store.characters) { character in
                    HStack(spacing: 10) {
                        Text(character.avatarEmoji)
                            .font(.title2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(character.name)
                                .font(.subheadline.weight(.semibold))
                            Text("语气：\(character.toneTag)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(character.systemPrompt.isEmpty ? "未设人设" : "已设人设")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        editorTarget = RolePlayCharacterEditorTarget(character: character)
                    }
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        core.deleteCharacter(id: core.store.characters[index].id)
                    }
                }
                .onMove { source, destination in
                    core.moveCharacter(from: source, to: destination)
                }
            } header: {
                Text("出场角色（\(core.store.characters.count)）")
            } footer: {
                Text("拖动可调整出场顺序；点击角色可编辑人设与语气。")
            }

            Section {
                Button {
                    editorTarget = RolePlayCharacterEditorTarget(character: nil)
                } label: {
                    Label("添加角色", systemImage: "plus.circle.fill")
                }
            }
        }
    }

    // MARK: 剧场设置标签页

    private var settingsTab: some View {
        Form {
            Section("场景") {
                TextField("场景主题", text: Binding(
                    get: { return core.store.settings.sceneTheme },
                    set: { core.updateSceneTheme($0) }
                ))
                TextField("开场白", text: Binding(
                    get: { return core.store.settings.openingLine },
                    set: { core.updateOpeningLine($0) }
                ), axis: .vertical)
                .lineLimit(4)
            }

            Section("演出") {
                Picker("轮流发言轮数", selection: Binding(
                    get: { return core.store.settings.totalRounds },
                    set: { core.updateTotalRounds($0) }
                )) {
                    ForEach(1...12, id: \.self) { round in
                        Text("\(round) 轮").tag(round)
                    }
                }
                Picker("情绪基调", selection: Binding(
                    get: { return core.store.settings.emotionBaseline },
                    set: { core.updateEmotionBaseline($0) }
                )) {
                    ForEach(RolePlayEmotion.allCases) { emotion in
                        Text("\(emotion.emoji) \(emotion.displayName)").tag(emotion)
                    }
                }
            }

            Section("数据") {
                Button(role: .destructive) {
                    core.resetPerformance()
                } label: {
                    Label("清空对白记录", systemImage: "trash")
                }
            }
        }
    }

    // MARK: 剧场标签页

    private var stageTab: some View {
        VStack(spacing: 0) {
            controlBar
            Divider()
            progressBar
            Divider()
            timeline
        }
    }

    /// 演出控制条：开始/暂停/继续/单步/停止/重置。
    private var controlBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    if core.isPerforming {
                        core.pausePerformance()
                    } else {
                        core.startPerformance()
                    }
                } label: {
                    Label(core.isPerforming ? "暂停" : "开始演出",
                          systemImage: core.isPerforming ? "pause.circle" : "play.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.store.characters.isEmpty)

                Button {
                    core.stepOnce()
                } label: {
                    Label("单步", systemImage: "forward.frame")
                }
                .buttonStyle(.bordered)
                .disabled(core.store.characters.isEmpty)

                Button {
                    core.stopPerformance()
                } label: {
                    Label("停止", systemImage: "stop.circle")
                }
                .buttonStyle(.bordered)
                .disabled(!core.isPerforming)
            }

            HStack(spacing: 8) {
                if core.isPerforming && core.isPaused {
                    Button {
                        core.resumePerformance()
                    } label: {
                        Label("继续", systemImage: "play.fill")
                    }
                    .buttonStyle(.bordered)
                }
                Button {
                    core.resetPerformance()
                } label: {
                    Label("重置", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
            }

            Text(core.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    /// 演出进度条。
    private var progressBar: some View {
        VStack(spacing: 4) {
            ProgressView(value: core.progress)
            HStack {
                Text("已完成 \(core.spokenLineCount) / \(core.plannedLineCount) 条")
                Spacer()
                Text("共 \(core.store.lines.count) 条记录")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    /// 对白时间线。
    private var timeline: some View {
        ScrollView {
            if core.store.lines.isEmpty {
                emptyState
                    .padding(.top, 60)
            } else {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(core.store.lines) { line in
                        RolePlayLineRow(line: line)
                    }
                }
                .padding()
            }
        }
    }

    /// 无对白时的占位视图。
    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "theatermasks")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text("剧场尚未开演")
                .font(.headline)
            Text("点击「开始演出」自动轮流对白，或点「单步」逐句推进。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}
