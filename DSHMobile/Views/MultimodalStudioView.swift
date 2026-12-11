import Foundation
import SwiftUI

// 照片权限类框架做 canImport 保护；零权限时用演示图片链接降级，UI 始终可用。
#if canImport(PhotosUI)
import PhotosUI
#endif

struct MultimodalStudioView: View {
    @StateObject private var core = MultimodalStudioCore()

    @State private var segmentContent: String = ""
    @State private var segmentKind: MultimodalStudioSegmentKind = .text
    @State private var saveName: String = ""
    @State private var showSaveSheet: Bool = false
    #if canImport(PhotosUI)
    @State private var photoItem: PhotosPickerItem?
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    noticeBanner
                    composerSection
                    analysisSection
                    librarySection
                }
                .padding()
            }
            .navigationTitle("多模态工作台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { core.resetDraftToDemo() } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .accessibilityLabel("恢复演示草稿")
                }
            }
            .sheet(isPresented: $showSaveSheet) { saveSheet }
        }
    }

    // MARK: - 状态提示

    private var noticeBanner: some View {
        let degraded = core.lastNotice.contains("降级") || core.lastNotice.contains("离线")
        return HStack(spacing: 10) {
            Image(systemName: degraded ? "exclamationmark.triangle.fill" : "sparkles")
                .foregroundStyle(degraded ? .orange : .blue)
            Text(core.lastNotice).font(.footnote)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - 内容编排

    private var composerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "内容编排", symbol: "square.stack.3d.up")

            TextField("方案名称（可选）", text: Binding(
                get: { core.draftName }, set: { core.setDraftName($0) }
            )).textFieldStyle(.roundedBorder)

            if core.draftSegments.isEmpty {
                Text("暂无片段，添加一个文字 / 图片链接 / 音频片段开始。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(core.draftSegments) { segment in segmentRow(segment) }
            }

            Divider()

            Picker("片段类型", selection: $segmentKind) {
                ForEach(MultimodalStudioSegmentKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }.pickerStyle(.segmented)

            TextField(segmentKind.placeholder, text: $segmentContent)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button {
                    core.addSegment(kind: segmentKind, content: segmentContent)
                    segmentContent = ""
                } label: {
                    Label("添加片段", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(segmentContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                #if canImport(PhotosUI)
                photoAttachButton
                #endif
            }

            Toggle("使用在线 AI 分析", isOn: Binding(
                get: { core.onlineEnabled }, set: { core.setOnlineEnabled($0) }
            )).font(.subheadline).toggleStyle(.switch)

            Button {
                Task { await core.analyze() }
            } label: {
                HStack {
                    Image(systemName: "wand.and.stars")
                    Text(core.isAnalyzing ? "分析中…" : "AI 综合分析")
                }.frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(core.isAnalyzing || core.draftSegments.isEmpty)

            Button {
                saveName = core.draftName
                showSaveSheet = true
            } label: {
                Label("保存为本地方案", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(core.draftSegments.isEmpty)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func segmentRow(_ segment: MultimodalStudioSegment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: segment.kind.symbol)
                .foregroundStyle(segment.kind.tint)
                .frame(width: 22)
            TextEditor(text: Binding(
                get: { core.draftSegments.first(where: { $0.id == segment.id })?.content ?? segment.content },
                set: { core.updateSegment(id: segment.id, content: $0) }
            ))
            .font(.body).frame(minHeight: 44)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
            Button(role: .destructive) { core.removeSegment(id: segment.id) } label: {
                Image(systemName: "trash")
            }.buttonStyle(.borderless)
        }
    }

    #if canImport(PhotosUI)
    private var photoAttachButton: some View {
        PhotosPicker(selection: $photoItem, matching: .images) {
            Label("附加本地图片", systemImage: "photo.on.rectangle.angled")
        }
        .buttonStyle(.bordered)
        .onChange(of: photoItem) { newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    await MainActor.run {
                        core.addSegment(kind: .imageLink,
                                        content: "[本地图片已附加，\(data.count) 字节]（图片二进制未持久化，仅演示）")
                        photoItem = nil
                    }
                } else {
                    // 权限拒绝或读取失败：降级为演示图片链接，零权限也能继续。
                    await MainActor.run {
                        core.lastNotice = "照片读取失败，已降级为演示图片链接"
                        core.addSegment(kind: .imageLink, content: "https://example.com/photos/demo.jpg （演示降级链接）")
                        photoItem = nil
                    }
                }
            }
        }
    }
    #endif

    // MARK: - 分析结果

    private var analysisSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "综合理解", symbol: "brain")
            if let analysis = core.draftAnalysis {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(analysis.title).font(.headline)
                        Spacer(minLength: 0)
                        originBadge(analysis.origin)
                    }
                    Text(analysis.summary).font(.subheadline).foregroundStyle(.secondary)
                    if !analysis.tags.isEmpty {
                        Text("内容标签").font(.caption).foregroundStyle(.secondary)
                        FlexibleChipGrid(items: analysis.tags, color: .blue)
                    }
                    if !analysis.seoKeywords.isEmpty {
                        Text("SEO 关键词").font(.caption).foregroundStyle(.secondary)
                        FlexibleChipGrid(items: analysis.seoKeywords, color: .green)
                    }
                }
            } else {
                Text("点击「AI 综合分析」生成标题、摘要、标签与 SEO 关键词。网络失败时自动使用本地分析。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func originBadge(_ origin: String) -> some View {
        let isAI = origin == "ai"
        return Text(isAI ? "在线 AI" : "本地降级")
            .font(.caption2.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background((isAI ? Color.green : Color.orange).gradient, in: Capsule())
    }

    // MARK: - 方案库

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "本地方案库", symbol: "folder")
            if core.briefs.isEmpty {
                Text("还没有保存的方案。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(core.briefs) { brief in
                    Button { core.loadBrief(brief) } label: {
                        HStack {
                            Image(systemName: core.selectedBriefID == brief.id ? "checkmark.circle.fill" : "doc.text")
                                .foregroundStyle(core.selectedBriefID == brief.id ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(brief.name).font(.subheadline.weight(.medium))
                                Text("\(brief.segments.count) 个片段 · \(brief.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }.padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { core.deleteBrief(id: brief.id) } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: - 保存弹层与辅助

    private var saveSheet: some View {
        NavigationStack {
            Form {
                Section("方案名称") { TextField("输入名称", text: $saveName) }
                Section {
                    Button("保存到本地方案库") {
                        core.saveDraftAsBrief(named: saveName)
                        showSaveSheet = false
                    }.disabled(saveName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("保存方案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消") { showSaveSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func sectionHeader(title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.purple)
            Text(title).font(.headline)
            Spacer(minLength: 0)
        }
    }
}

/// 标签流式排布：用 ForEach 构建视图，避免在 @ViewBuilder 中写 for 控制流。
private struct FlexibleChipGrid: View {
    let items: [String]
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(color)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(color.opacity(0.12), in: Capsule())
            }
        }
    }
}
