import Foundation
import SwiftUI
import UIKit

// MARK: - 编辑目标

/// 批注编辑表单的呈现目标；annotation 为 nil 表示新增。
struct AnnotationWorkbenchEditTarget: Identifiable {
    let id = UUID()
    let annotation: AnnotationWorkbenchAnnotation?
}

// MARK: - 文本输入包装

/// 包装 UITextView：双向绑定文本与选区，选区变化即回传给 Core。
struct AnnotationWorkbenchTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var selectedRange: NSRange

    func makeCoordinator() -> Coordinator {
        return Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.font = UIFont.systemFont(ofSize: 15)
        view.textColor = UIColor.label
        view.backgroundColor = UIColor.clear
        view.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        view.text = text
        let fullLength = (view.text as NSString).length
        let location = max(0, min(selectedRange.location, fullLength))
        let length = max(0, min(selectedRange.length, fullLength - location))
        view.selectedRange = NSRange(location: location, length: length)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
        if uiView.selectedRange.location != selectedRange.location ||
           uiView.selectedRange.length != selectedRange.length {
            let fullLength = (uiView.text as NSString).length
            let location = max(0, min(selectedRange.location, fullLength))
            let length = max(0, min(selectedRange.length, fullLength - location))
            let safeRange = NSRange(location: location, length: length)
            uiView.selectedRange = safeRange
            if length > 0 {
                uiView.scrollRangeToVisible(safeRange)
                uiView.becomeFirstResponder()
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AnnotationWorkbenchTextView

        init(_ parent: AnnotationWorkbenchTextView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            parent.selectedRange = textView.selectedRange
        }
    }
}

// MARK: - 批注编辑表单

/// 新增 / 编辑批注的表单。
struct AnnotationWorkbenchEditorView: View {
    let target: AnnotationWorkbenchEditTarget
    let core: AnnotationWorkbenchCore

    @Environment(\.dismiss) private var dismiss
    @State private var note: String
    @State private var tag: String
    @State private var color: AnnotationWorkbenchColor

    init(target: AnnotationWorkbenchEditTarget, core: AnnotationWorkbenchCore) {
        self.target = target
        self.core = core
        if let annotation = target.annotation {
            _note = State(initialValue: annotation.note)
            _tag = State(initialValue: annotation.tag)
            _color = State(initialValue: annotation.color)
        } else {
            _note = State(initialValue: "")
            _tag = State(initialValue: "")
            _color = State(initialValue: .yellow)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("选中片段") {
                    Text(excerptText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }

                Section("高亮颜色") {
                    Picker("颜色", selection: $color) {
                        ForEach(AnnotationWorkbenchColor.allCases) { item in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(aw_hex: item.hex))
                                    .frame(width: 12, height: 12)
                                Text(item.displayName)
                            }
                            .tag(item)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section("批注文字与标签") {
                    TextEditor(text: $note)
                        .frame(minHeight: 90)
                    TextField("标签（可选）", text: $tag)
                    if !core.allTags().isEmpty {
                        Text("已有标签：\(core.allTags().joined(separator: "、"))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if let annotation = target.annotation {
                    Section {
                        Button(role: .destructive) {
                            core.deleteAnnotation(id: annotation.id)
                            dismiss()
                        } label: {
                            Label("删除此批注", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(target.annotation == nil ? "添加批注" : "编辑批注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                }
            }
        }
    }

    /// 表单中展示的原文片段。
    private var excerptText: String {
        if let annotation = target.annotation {
            return annotation.excerpt
        }
        return core.selectionExcerpt()
    }

    /// 保存新增或编辑结果并关闭表单。
    private func save() {
        if let annotation = target.annotation {
            core.updateAnnotation(id: annotation.id, note: note, tag: tag, color: color)
        } else {
            core.addAnnotation(note: note, tag: tag, color: color)
        }
        dismiss()
    }
}

// MARK: - 主视图

/// 文本批注工作台入口，可无参初始化：AnnotationWorkbenchView()。
struct AnnotationWorkbenchView: View {
    @StateObject private var core = AnnotationWorkbenchCore()
    /// 0 = 编辑，1 = 预览，2 = 批注列表。
    @State private var mode: Int = 0
    @State private var editingTarget: AnnotationWorkbenchEditTarget? = nil
    @State private var showingClearConfirm = false
    @State private var showExport = false
    @State private var exportText: String = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                keywordBar
                modePicker
                Divider()
                content
            }
            .navigationTitle("文本批注工作台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(item: $editingTarget) { target in
                AnnotationWorkbenchEditorView(target: target, core: core)
            }
            .sheet(isPresented: $showExport) {
                exportSheet
            }
            .alert("清空全部", isPresented: $showingClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    core.clearAll()
                }
            } message: {
                Text("将清空文本、关键词与全部批注，此操作不可撤销。")
            }
        }
    }

    // MARK: 顶部关键词栏

    private var keywordBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("输入关键词，逗号分隔", text: $core.keywordsInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.subheadline)
            }
            let hits = core.keywordHits()
            if hits.isEmpty {
                Text("输入关键词后统计次数，并在「预览」中高亮显示")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(hits) { hit in
                            Text("\(hit.keyword) · \(hit.count) 次")
                                .font(.caption2)
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    // MARK: 模式切换

    private var modePicker: some View {
        Picker("模式", selection: $mode) {
            Text("编辑").tag(0)
            Text("预览").tag(1)
            Text("批注").tag(2)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    // MARK: 内容分发

    @ViewBuilder
    private var content: some View {
        if mode == 0 {
            editorPane
        } else if mode == 1 {
            previewPane
        } else {
            annotationPane
        }
    }

    // MARK: 编辑面板

    private var editorPane: some View {
        VStack(spacing: 10) {
            AnnotationWorkbenchTextView(text: $core.document,
                                        selectedRange: $core.selectedRange)
                .frame(maxWidth: .infinity, minHeight: 240)
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.gray.opacity(0.25), lineWidth: 1)
                )
                .padding(.horizontal)

            HStack(spacing: 8) {
                Text(selectionSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    editingTarget = AnnotationWorkbenchEditTarget(annotation: nil)
                } label: {
                    Label("添加批注", systemImage: "note.text.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(core.selectedRange.length == 0)
            }
            .padding(.horizontal)

            Spacer(minLength: 0)
        }
    }

    /// 选区摘要文案。
    private var selectionSummary: String {
        if core.selectedRange.length == 0 {
            return "在上方文本中长按或拖动选择一段文字"
        }
        let excerpt = core.selectionExcerpt()
        let preview = excerpt.count > 24 ? String(excerpt.prefix(24)) + "…" : excerpt
        return "已选 \(core.selectedRange.length) 字：\(preview)"
    }

    // MARK: 预览面板

    private var previewPane: some View {
        ScrollView {
            let paragraphs = core.paragraphs()
            LazyVStack(alignment: .leading, spacing: 10) {
                if paragraphs.isEmpty {
                    Text("暂无文本，请先在「编辑」中输入。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding()
                } else {
                    ForEach(paragraphs) { paragraph in
                        paragraphRow(paragraph)
                    }
                }
            }
            .padding()
        }
    }

    /// 单个段落行：左侧段号 + 右侧 AttributedString 富文本。
    @ViewBuilder
    private func paragraphRow(_ paragraph: AnnotationWorkbenchParagraph) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(paragraph.id + 1)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .trailing)
            Text(paragraph.attributed)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: 批注列表面板

    private var annotationPane: some View {
        VStack(spacing: 8) {
            filterBar
            let items = core.filteredAnnotations()
            List {
                if items.isEmpty {
                    Text("暂无批注：先在「编辑」中选中文字，再点击“添加批注”。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding()
                } else {
                    ForEach(items) { annotation in
                        annotationRow(annotation)
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    /// 颜色筛选条。
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    core.filterColor = nil
                } label: {
                    Text("全部 \(core.annotations.count)")
                }
                .buttonStyle(.bordered)
                ForEach(AnnotationWorkbenchColor.allCases) { item in
                    Button {
                        core.filterColor = (core.filterColor == item ? nil : item)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(aw_hex: item.hex))
                                .frame(width: 9, height: 9)
                            Text(item.displayName)
                        }
                    }
                    .buttonStyle(.bordered)
                    .foregroundStyle(core.filterColor == item ? .primary : .secondary)
                }
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 4)
    }

    /// 单条批注卡片。
    @ViewBuilder
    private func annotationRow(_ annotation: AnnotationWorkbenchAnnotation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(aw_hex: annotation.color.hex))
                    .frame(width: 10, height: 10)
                Text(annotation.note.isEmpty ? "（无批注文字）" : annotation.note)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Spacer(minLength: 0)
                if !annotation.tag.isEmpty {
                    Text(annotation.tag)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
            Text("原文：\(excerptPreview(annotation.excerpt))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            HStack(spacing: 12) {
                Text(annotation.positionText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("跳转") {
                    core.jump(to: annotation)
                    mode = 0
                }
                .font(.caption)
                Button("编辑") {
                    editingTarget = AnnotationWorkbenchEditTarget(annotation: annotation)
                }
                .font(.caption)
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                core.deleteAnnotation(id: annotation.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    /// 截断原文片段以免列表行过高。
    private func excerptPreview(_ value: String) -> String {
        let flattened = value.replacingOccurrences(of: "\n", with: " ")
        return flattened.count > 40 ? String(flattened.prefix(40)) + "…" : flattened
    }

    // MARK: 工具栏与导出

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button {
                    prepareExport()
                } label: {
                    Label("导出 Markdown", systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) {
                    showingClearConfirm = true
                } label: {
                    Label("清空全部", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }

    /// 生成 Markdown 并弹出导出面板。
    private func prepareExport() {
        exportText = core.exportMarkdown().markdown
        showExport = true
    }

    @ViewBuilder
    private var exportSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: .constant(exportText))
                    .font(.footnote)
                    .padding(4)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal)
                HStack {
                    Button {
                        UIPasteboard.general.string = exportText
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
                .padding(.horizontal)
                Spacer(minLength: 0)
            }
            .navigationTitle("Markdown 导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showExport = false
                    }
                }
            }
        }
    }
}
