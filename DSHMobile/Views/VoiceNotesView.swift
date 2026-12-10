import SwiftUI
import Foundation

// MARK: - 语音速记本界面
//
// 纯 SwiftUI + Foundation + Speech（识别逻辑在 VoiceNotesCore 中）。
// 无参构造：@StateObject private var core = VoiceNotesCore.shared。
// 交互覆盖：语音录制、实时上屏、手动降级输入、编辑修正、标签增删、
// 搜索筛选、收藏、复制、删除、统计与 Markdown 分享。

struct VoiceNotesView: View {
    @StateObject private var core = VoiceNotesCore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var showCompose = false
    @State private var showDetail = false
    @State private var showExport = false
    @State private var pendingDeleteID: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                captureSection
                Divider()
                filterBar
                notesList
                statsFooter
            }
            .navigationTitle("语音速记本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showCompose = true
                        } label: {
                            Label("手动新建速记", systemImage: "square.and.pencil")
                        }
                        Button {
                            core.generateExport()
                            showExport = true
                        } label: {
                            Label("导出全部 Markdown", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            core.refreshAuthorizationStatus()
                            core.requestPermissions()
                        } label: {
                            Label("重新检查权限", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .onAppear { core.requestPermissions() }
            .onDisappear { core.abortRecording() }
            .sheet(isPresented: $showCompose) { composeSheet }
            .sheet(isPresented: $showDetail) { detailSheet }
            .sheet(isPresented: $showExport) { exportSheet }
            .alert("删除这条速记？", isPresented: Binding(
                get: { pendingDeleteID != nil },
                set: { value in if !value { pendingDeleteID = nil } }
            )) {
                Button("取消", role: .cancel) { pendingDeleteID = nil }
                Button("删除", role: .destructive) {
                    if let id = pendingDeleteID { core.deleteNote(id: id) }
                    pendingDeleteID = nil
                }
            } message: {
                Text("删除后无法恢复。")
            }
        }
    }

    // MARK: - 录制区

    @ViewBuilder
    private var captureSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                recordButton
                VStack(alignment: .leading, spacing: 4) {
                    Text(core.isRecording ? "正在聆听…" : "开始语音速记")
                        .font(.headline)
                    Text(core.isRecording
                         ? "已录 \(VoiceNotesTime.text(core.elapsed)) · 点圆钮完成"
                         : "边说边转文字，完成后可编辑整理")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if core.isRecording { waveform }
                }
                Spacer(minLength: 0)
            }

            if !core.liveText.isEmpty {
                Text(core.liveText)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            }

            if needsManualFallback { manualFallbackBox }

            if !core.errorMessage.isEmpty {
                Text(core.errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if !core.statusMessage.isEmpty {
                Text(core.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color.blue.opacity(0.04))
    }

    /// 需要展示手动降级输入的条件
    private var needsManualFallback: Bool {
        if core.isManualMode { return true }
        if core.speechStatus == .denied || core.speechStatus == .restricted { return true }
        if core.speechStatus == .authorized && !core.micGranted { return true }
        return false
    }

    private var recordButton: some View {
        Button {
            if core.isRecording {
                core.stopRecording()
            } else {
                core.startRecording()
            }
        } label: {
            ZStack {
                Circle()
                    .fill(core.isRecording ? Color.red : Color.blue)
                    .frame(width: 56, height: 56)
                Image(systemName: core.isRecording ? "stop.fill" : "mic.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(core.isRecording ? 1.05 : 1.0)
        .animation(.easeInOut(duration: 0.2), value: core.isRecording)
        .accessibilityLabel(core.isRecording ? "完成录音" : "开始语音速记")
    }

    private var waveform: some View {
        HStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(Color.blue.opacity(0.75))
                    .frame(width: 4, height: CGFloat(8 + (index * 7) % 18))
            }
        }
    }

    @ViewBuilder
    private var manualFallbackBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("手动输入速记", systemImage: "pencil")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("重新授权") { core.requestPermissions() }
                    .font(.caption)
            }
            TextField("标题（可选）", text: $core.manualTitle)
                .textFieldStyle(.roundedBorder)
            TextEditor(text: $core.manualBody)
                .frame(height: 70)
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.gray.opacity(0.3), lineWidth: 1))
            TextField("标签，用逗号分隔", text: $core.manualTags)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("保存速记") { core.addManualNote() }
                    .buttonStyle(.borderedProminent)
                Button("打开编辑面板") { showCompose = true }
                    .buttonStyle(.bordered)
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 筛选栏

    @ViewBuilder
    private var filterBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索标题、正文或标签", text: $core.searchText)
                        .textFieldStyle(.plain)
                    if !core.searchText.isEmpty {
                        Button {
                            core.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))

                Button {
                    core.setShowFavoritesOnly(!core.showFavoritesOnly)
                } label: {
                    Image(systemName: core.showFavoritesOnly ? "star.fill" : "star")
                        .foregroundStyle(core.showFavoritesOnly ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("仅看收藏")

                Menu {
                    ForEach(VoiceNotesSortMode.allCases) { mode in
                        Button { core.setSortMode(mode) } label: {
                            HStack {
                                Text(mode.label)
                                if core.sortMode == mode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    tagChip("全部", selected: core.activeTag.isEmpty) {
                        core.setActiveTag("全部")
                    }
                    ForEach(core.allTags, id: \.self) { tag in
                        tagChip(tag, selected: core.activeTag == tag) {
                            core.setActiveTag(tag)
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func tagChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    selected ? Color.blue : Color.gray.opacity(0.15),
                    in: Capsule()
                )
                .foregroundStyle(selected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 速记列表

    private var notesList: some View {
        List {
            if core.filteredNotes.isEmpty {
                emptySection
                    .listRowBackground(Color.clear)
            } else {
                ForEach(core.filteredNotes) { note in
                    noteRow(note)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            core.beginEditing(noteID: note.id)
                            showDetail = true
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingDeleteID = note.id
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private func noteRow(_ note: VoiceNotesNote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: note.source.symbol)
                    .font(.caption)
                    .foregroundStyle(note.source == .voice ? .blue : .orange)
                Text(note.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if note.isFavorite {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                }
                Text(note.shortDate)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Text(note.preview)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack(spacing: 8) {
                ForEach(Array(note.tags.prefix(3)), id: \.self) { tag in
                    Text("#\(tag)").font(.caption2).foregroundStyle(.blue)
                }
                Spacer(minLength: 0)
                Text("\(note.characterCount) 字 · \(note.segmentCount) 段")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private var emptySection: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("还没有速记")
                .font(.headline)
            Text("点击上方麦克风开始语音速记，或在菜单里手动新建。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    // MARK: - 统计栏

    private var statsFooter: some View {
        HStack(spacing: 0) {
            statCell("速记", value: core.totalNotes)
            statCell("字数", value: core.totalCharacters)
            statCell("收藏", value: core.favoriteCount)
            statCell("标签", value: core.tagCount)
        }
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private func statCell(_ label: String, value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.headline.monospacedDigit())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 手动新建面板

    @ViewBuilder
    private var composeSheet: some View {
        NavigationStack {
            Form {
                Section("新建手动速记") {
                    TextField("标题（可选）", text: $core.manualTitle)
                    TextEditor(text: $core.manualBody)
                        .frame(height: 140)
                    TextField("标签，用逗号分隔", text: $core.manualTags)
                }
                Section {
                    Button("保存速记") {
                        core.addManualNote()
                        showCompose = false
                    }
                    Button("取消", role: .cancel) { showCompose = false }
                }
            }
            .navigationTitle("手动速记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        core.addManualNote()
                        showCompose = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 编辑面板（手动修正识别文本）

    @ViewBuilder
    private var detailSheet: some View {
        NavigationStack {
            Form {
                Section("标题") {
                    TextField("标题", text: $core.editTitle)
                }
                Section("正文（可直接修正识别文本）") {
                    TextEditor(text: $core.editBody)
                        .frame(minHeight: 180)
                }
                Section("标签") {
                    TextField("新增标签，用逗号分隔", text: $core.editTags)
                    if let note = core.selectedNote {
                        tagChipsRow(note)
                        Button("应用标签") {
                            core.addTag(id: note.id, rawTag: core.editTags)
                            core.editTags = ""
                        }
                    }
                }
                Section("信息") {
                    if let note = core.selectedNote {
                        Label("来源：\(note.source.label)", systemImage: note.source.symbol)
                        Label("创建：\(VoiceNotesTime.full(note.createdAt))", systemImage: "clock")
                        Label("字数：\(note.characterCount) · 分段：\(note.segmentCount)",
                              systemImage: "textformat.size")
                    }
                }
                Section("操作") {
                    Button("复制为副本") {
                        if let note = core.selectedNote { core.duplicateNote(id: note.id) }
                    }
                    Button("导出此条 Markdown") {
                        if let note = core.selectedNote {
                            core.generateExport(for: note.id)
                            showExport = true
                        }
                    }
                    Button("收藏 / 取消收藏") {
                        if let note = core.selectedNote { core.toggleFavorite(id: note.id) }
                    }
                    Button("删除", role: .destructive) {
                        if let note = core.selectedNote {
                            pendingDeleteID = note.id
                            showDetail = false
                        }
                    }
                }
            }
            .navigationTitle("编辑速记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        core.cancelEditing()
                        showDetail = false
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        core.commitEditing()
                        showDetail = false
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    /// 可点击移除的标签芯片
    private func tagChipsRow(_ note: VoiceNotesNote) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(note.tags, id: \.self) { tag in
                    Button {
                        core.removeTag(id: note.id, tag: tag)
                    } label: {
                        HStack(spacing: 2) {
                            Text("#\(tag)")
                            Image(systemName: "xmark")
                        }
                        .font(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.12), in: Capsule())
                        .foregroundStyle(.blue)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 导出面板

    @ViewBuilder
    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("以下为 Markdown 文本，可通过系统分享保存或发送。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ScrollView {
                    Text(core.exportedMarkdown)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))

                ShareLink(item: core.exportedMarkdown) {
                    Label("分享 Markdown", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .navigationTitle("导出 Markdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { showExport = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
