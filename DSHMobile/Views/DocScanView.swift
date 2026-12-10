import SwiftUI
import PhotosUI
import UIKit

// MARK: - 主视图（无参构造，所有 @State 均有默认值）

struct DocScanView: View {

    @StateObject private var core = DocScanCore()
    @State private var selectedItem: PhotosPickerItem? = nil
    @State private var documentName: String = ""
    @State private var keyword: String = ""
    @State private var editingDocument: DocScanDocument? = nil
    @State private var showCopied = false

    private var results: [DocScanDocument] {
        core.matchedDocuments(for: keyword)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    scanCard
                    searchBar
                    documentList
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(
                LinearGradient(
                    colors: [Color.blue.opacity(0.10), Color.purple.opacity(0.06)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            )
            .navigationTitle("文档扫描台")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    ShareLink(
                        item: core.exportMarkdown(),
                        subject: Text("文档扫描台导出"),
                        message: Text("以下是扫描文档的文字内容")
                    ) {
                        Label("导出", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .alert("提示", isPresented: Binding(
                get: { core.errorMessage != nil },
                set: { if !$0 { core.errorMessage = nil } }
            )) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(core.errorMessage ?? "")
            }
            .alert("已复制", isPresented: $showCopied) {
                Button("好的", role: .cancel) {}
            } message: {
                Text("识别文字已复制到剪贴板")
            }
            .sheet(item: $editingDocument) { document in
                DocScanDetailView(document: document)
                    .environmentObject(core)
            }
            .onChange(of: selectedItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    await core.processPickedItem(newItem, name: documentName)
                    selectedItem = nil
                }
            }
        }
    }

    // MARK: 扫描卡片

    private var scanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.viewfinder")
                    .font(.title2)
                    .foregroundStyle(.blue)
                Text("新建扫描")
                    .font(.headline)
            }

            TextField("给这份文档起个名字（可选）", text: $documentName)
                .textFieldStyle(.roundedBorder)

            PhotosPicker(selection: $selectedItem, matching: .images) {
                HStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle")
                    Text("从相册选择图片")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.blue)
            }
            .buttonStyle(.plain)
            .disabled(core.isRecognizing)

            if core.isRecognizing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在识别文字…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("识别全部在本机完成，支持中文与英文，图片不会上传。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.45), lineWidth: 0.5)
        )
    }

    // MARK: 搜索栏

    private var searchBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("在全部文档中搜索关键词", text: $keyword)
                    .textFieldStyle(.plain)
                if !keyword.isEmpty {
                    Button {
                        keyword = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))

            if !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("找到 \(results.count) 篇命中文档")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 文档列表

    private var documentList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("我的文档（\(core.documents.count)）")
                    .font(.headline)
                Spacer()
                if !core.documents.isEmpty {
                    Button("清空") {
                        core.clearAll()
                    }
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }

            if results.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: core.documents.isEmpty ? "doc.text.magnifyingglass" : "magnifyingglass")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                    Text(core.documents.isEmpty ? "还没有扫描文档，选择一张图片试试吧" : "没有找到匹配的文档")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 44)
            } else {
                ForEach(results) { document in
                    Button {
                        editingDocument = document
                    } label: {
                        documentRow(document)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            core.deleteDocument(id: document.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        Button {
                            copyText(document.text)
                        } label: {
                            Label("复制文字", systemImage: "doc.on.doc")
                        }
                        Button {
                            editingDocument = document
                        } label: {
                            Label("查看与重命名", systemImage: "pencil")
                        }
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: results.count)
            }
        }
    }

    private func documentRow(_ document: DocScanDocument) -> some View {
        HStack(spacing: 12) {
            thumbnailView(document)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(document.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if isHit(document) {
                        Text("命中")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.18), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }
                Text(highlight(document.text.replacingOccurrences(of: "\n", with: " ")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text(Self.dateFormatter.string(from: document.createdAt))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func thumbnailView(_ document: DocScanDocument) -> some View {
        if let data = document.thumbnail, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 52, height: 52)
                .clipped()
                .cornerRadius(8)
        } else {
            Image(systemName: "doc.text")
                .font(.title2)
                .foregroundStyle(.blue)
                .frame(width: 52, height: 52)
                .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: 命中高亮

    private func highlight(_ text: String) -> AttributedString {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return AttributedString(text) }

        // 用 NSString 逐段定位命中区间，重建 AttributedString，规避 AttributedString.range API 差异
        var result = AttributedString()
        var pos = 0
        let ns = text as NSString
        while pos < ns.length {
            let remaining = ns.substring(from: pos)
            let hit = remaining.range(of: key, options: [.caseInsensitive])
            if let hit {
                let start = pos + remaining.distance(from: remaining.startIndex, to: hit.lowerBound)
                let end = pos + remaining.distance(from: remaining.startIndex, to: hit.upperBound)
                let plain = AttributedString(ns.substring(with: NSRange(location: pos, length: start - pos)))
                result.append(plain)
                var marked = AttributedString(ns.substring(with: NSRange(location: start, length: end - start)))
                marked.foregroundColor = .orange
                marked.backgroundColor = .yellow.opacity(0.35)
                result.append(marked)
                pos = end
            } else {
                result.append(AttributedString(ns.substring(from: pos)))
                break
            }
        }
        return result
    }

    private func isHit(_ document: DocScanDocument) -> Bool {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return false }
        return document.name.localizedCaseInsensitiveContains(key) ||
               document.text.localizedCaseInsensitiveContains(key)
    }

    private func copyText(_ text: String) {
        UIPasteboard.general.string = text
        showCopied = true
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter
    }()
}

// MARK: - 文档详情

struct DocScanDetailView: View {

    @EnvironmentObject private var core: DocScanCore
    @Environment(\.dismiss) private var dismiss

    let document: DocScanDocument
    @State private var name: String

    init(document: DocScanDocument) {
        self.document = document
        _name = State(initialValue: document.name)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("文档名称", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: name) { _, newValue in
                            core.renameDocument(id: document.id, to: newValue)
                        }

                    HStack {
                        Label("识别文字", systemImage: "text.alignleft")
                            .font(.headline)
                        Spacer()
                        Button {
                            UIPasteboard.general.string = document.text
                        } label: {
                            Label("一键复制", systemImage: "doc.on.doc")
                                .font(.caption)
                        }
                    }

                    Text(document.text)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))

                    Text("共 \(document.text.count) 个字符")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(16)
            }
            .navigationTitle("文档详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    ShareLink(
                        item: core.exportMarkdown(),
                        subject: Text("文档扫描台导出")
                    ) {
                        Label("导出全部", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }
}
