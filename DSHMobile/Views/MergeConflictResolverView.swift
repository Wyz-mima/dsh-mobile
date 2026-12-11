import SwiftUI

// MARK: - 主视图

struct MergeConflictResolverView: View {
    @StateObject private var store = MCRStore()
    @State private var showingInput = false
    @State private var showingResult = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                progressHeader
                Divider()
                if store.totalCount == 0 { emptyState } else { workspace }
            }
            .padding(.horizontal, 12)
            .navigationTitle("冲突解决器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingInput) { MCRInputSheet(store: store) }
            .sheet(isPresented: $showingResult) { MCRResultSheet(text: store.mergedText) }
            .onAppear { store.restoreOnLaunch() }
        }
    }

    private var progressHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("解决进度", systemImage: "checkmark.circle").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(store.resolvedCount) / \(store.totalCount) 块已解决")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ProgressView(value: store.progress)
                .tint(store.allResolved ? Color.green : Color.accentColor)
            if store.totalCount > 0 && !store.allResolved {
                Text("还有 \(store.unresolvedCount) 个冲突未处理，全部解决后才能导出。")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "square.split.2x1").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("没有检测到冲突块").font(.headline)
            Text("粘贴包含 <<<<<<< HEAD / ======= / >>>>>>> branch 标记的文本，或载入示例开始体验。")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("粘贴文本") { showingInput = true }.buttonStyle(.bordered)
                Button("载入示例") { store.loadDemo() }.buttonStyle(.borderedProminent)
            }
            Spacer()
        }
    }

    private var workspace: some View {
        VStack(spacing: 12) {
            conflictStrip
            Divider()
            compareColumns
            Divider()
            decisionBar
            Spacer(minLength: 4)
            exportBar
        }
        .padding(.vertical, 8)
    }

    // MARK: 冲突列表（横向卡片）

    private var conflictStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("冲突列表").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if !store.parsed.warnings.isEmpty {
                    Text("解析提示 \(store.parsed.warnings.count)").font(.caption2).foregroundStyle(.orange)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.conflicts) { block in conflictChip(block) }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func conflictChip(_ block: MCRConflictBlock) -> some View {
        let resolved = store.decision(for: block).isResolved
        let active = store.selectedID == block.id
        return Button { store.selectedID = block.id } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: resolved ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(resolved ? Color.green : Color.secondary)
                    Text(block.title).font(.caption.weight(.semibold))
                }
                Text(store.decision(for: block).shortLabel).font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(active ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(active ? Color.accentColor : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: 三栏对比

    private var compareColumns: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("三方对比").font(.caption).foregroundStyle(.secondary)
            Group {
                if let block = store.selectedConflict {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 10) {
                            MCRTextBlock(title: "OURS · \(block.oursLabel)", lines: block.oursLines, color: .green)
                            MCRTextBlock(title: "THEIRS · \(block.theirsLabel)", lines: block.theirsLines, color: .orange)
                            MCRTextBlock(
                                title: "结果预览 · \(store.decision(for: block).shortLabel)",
                                lines: MCRMerge.previewLines(for: block, decision: store.decision(for: block)),
                                color: .accentColor
                            )
                        }
                        .padding(.vertical, 2)
                    }
                } else {
                    Text("请选择一个冲突块").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(height: 210)
        }
    }

    // MARK: 决策区

    @ViewBuilder
    private var decisionBar: some View {
        if let block = store.selectedConflict {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("处理「\(block.title)」").font(.headline)
                    Text(block.contextSummary).font(.caption2).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    decisionButton(title: "采用 Ours", icon: "arrow.left", decision: .ours, id: block.id)
                    decisionButton(title: "采用 Theirs", icon: "arrow.right", decision: .theirs, id: block.id)
                    decisionButton(title: "两者保留", icon: "square.split.2x1", decision: .both, id: block.id)
                    decisionButton(title: "手动编辑", icon: "pencil",
                                   decision: .manual(manualSeed(for: block)), id: block.id)
                }
                HStack(spacing: 8) {
                    decisionButton(title: "标记未解决", icon: "circle", decision: .unresolved, id: block.id)
                    Spacer()
                }
                manualEditor(for: block)
            }
        } else {
            EmptyView()
        }
    }

    private func decisionButton(title: String, icon: String, decision: MCRDecision, id: String) -> some View {
        let active = store.decision(forID: id) == decision
        return Button { store.setDecision(decision, for: id) } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 17))
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(active ? Color.accentColor.opacity(0.20) : Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(active ? Color.accentColor : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func manualSeed(for block: MCRConflictBlock) -> String {
        MCRMerge.previewLines(for: block, decision: .ours).joined(separator: "\n")
    }

    @ViewBuilder
    private func manualEditor(for block: MCRConflictBlock) -> some View {
        if case .manual = store.decision(for: block) {
            VStack(alignment: .leading, spacing: 6) {
                Text("手动内容（每行一条，可自由编辑）").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: manualBinding(for: block))
                    .font(.system(.footnote, design: .monospaced)).frame(minHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1))
            }
        }
    }

    private func manualBinding(for block: MCRConflictBlock) -> Binding<String> {
        Binding(
            get: {
                switch store.decision(for: block) {
                case .manual(let text): return text
                default: return ""
                }
            },
            set: { store.setDecision(.manual($0), for: block.id) }
        )
    }

    // MARK: 导出与会话

    private var exportBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button { showingResult = true } label: {
                    Label("复制 / 查看结果", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).disabled(!store.allResolved)
                ShareLink(item: store.mergedData,
                          preview: SharePreview("合并结果", image: Image(systemName: "doc.text"))) {
                    Label("分享导出", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(!store.allResolved)
            }
            HStack(spacing: 10) {
                Button { store.saveSession() } label: {
                    Label("保存会话", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered)
                Button(role: .destructive) { store.clearSession() } label: {
                    Label("新建 / 清空", systemImage: "trash").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered)
            }
            if !store.lastMessage.isEmpty {
                Text(store.lastMessage).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { showingInput = true } label: { Image(systemName: "square.and.pencil") }
        }
        ToolbarItem(placement: .topBarTrailing) {
            HStack(spacing: 14) {
                Button { store.loadDemo() } label: { Image(systemName: "sparkles") }
                Button { store.loadSession() } label: { Image(systemName: "square.and.arrow.up") }
            }
        }
    }
}

// MARK: - 单栏文本块（自绘简单分段高亮）

struct MCRTextBlock: View {
    let title: String
    let lines: [String]
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 6).background(color.opacity(0.16))
            VStack(alignment: .leading, spacing: 3) {
                if lines.isEmpty {
                    Text("（空）").font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(lines.indices, id: \.self) { index in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Rectangle().fill(color).frame(width: 3)
                            Text(lines[index].isEmpty ? " " : lines[index])
                                .font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .frame(width: 230, alignment: .top)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.35), lineWidth: 1))
    }
}

// MARK: - 文本输入面板

struct MCRInputSheet: View {
    @ObservedObject var store: MCRStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("粘贴带冲突标记的合并文本：\n<<<<<<< HEAD / ======= / >>>>>>> branch")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: inputBinding)
                    .font(.system(.footnote, design: .monospaced))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1))
                if !store.parsed.warnings.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(store.parsed.warnings, id: \.self) { warning in
                            Text("• \(warning)").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                }
            }
            .padding()
            .navigationTitle("冲突文本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
    }

    private var inputBinding: Binding<String> {
        Binding(get: { store.inputText }, set: { store.setInputText($0) })
    }
}

// MARK: - 结果面板（系统分享含“拷贝”，亦可长按选择复制）

struct MCRResultSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("长按选择可复制；或使用系统分享面板中的“拷贝”。")
                    .font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    Text(text.isEmpty ? "（空）" : text)
                        .font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.secondary.opacity(0.3), lineWidth: 1))
            }
            .padding()
            .navigationTitle("合并结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
    }
}
