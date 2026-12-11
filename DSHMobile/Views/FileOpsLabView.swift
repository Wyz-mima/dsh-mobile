import SwiftUI
import Foundation
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 可分享文本项（文件类框架用 canImport 保护）
#if canImport(UniformTypeIdentifiers)
struct FileOpsLabShareItem: Transferable {
    let text: String
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .plainText) { item in
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(item.fileName)
            try Data(item.text.utf8).write(to: tmp, options: .atomic)
            return TransferredFile(tmp)
        } importing: { received in
            let data = try Data(contentsOf: received.file)
            return FileOpsLabShareItem(
                text: String(data: data, encoding: .utf8) ?? "",
                fileName: received.file.lastPathComponent
            )
        }
    }
}
#endif

// MARK: - 主视图
struct FileOpsLabView: View {
    @StateObject private var core = FileOpsLabCore()
    @State private var showImporter = false
    @State private var manualName = ""
    @State private var manualText = ""
    @State private var showCopied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    importSection
                    recordsSection
                    renameSection
                    conversionSection
                    historySection
                }
                .padding()
            }
            #if canImport(UniformTypeIdentifiers)
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.plainText, .utf8PlainText, .data]) { result in
                // completion 是单个 Result<URL, Error>，直接使用 url，不要 .first
                switch result {
                case .success(let url):  core.importFileURL(url)
                case .failure(let error): core.reportError("导入失败：\(error.localizedDescription)")
                }
            }
            #endif
            .alert("操作提示", isPresented: Binding(
                get: { core.lastError != nil },
                set: { if !$0 { core.clearError() } }
            )) {
                Button("知道了", role: .cancel) { core.clearError() }
            } message: {
                Text(core.lastError ?? "")
            }
            .alert("已复制", isPresented: $showCopied) {
                Button("好", role: .cancel) {}
            } message: {
                Text("文本已复制到剪贴板。")
            }
            .navigationTitle("文件快速操作台")
        }
    }

    // MARK: 导入区
    @ViewBuilder
    private var importSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("导入文件").font(.headline)
            #if canImport(UniformTypeIdentifiers)
            Button { showImporter = true } label: {
                Label("选择本地文本文件", systemImage: "folder.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            #else
            Text("当前环境不支持系统文件选择器，请使用下方手动输入。")
                .font(.footnote).foregroundStyle(.secondary)
            #endif
            HStack {
                TextField("文件名（如 note.txt）", text: $manualName).textFieldStyle(.roundedBorder)
                Button("添加") { commitManual() }
                    .buttonStyle(.bordered)
                    .disabled(manualText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            TextEditor(text: $manualText)
                .frame(height: 80)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func commitManual() {
        let name = manualName.trimmingCharacters(in: .whitespacesAndNewlines)
        core.addManualText(manualText, name: name.isEmpty ? "手动记录.txt" : name)
        manualText = ""
        manualName = ""
    }

    // MARK: 文件列表
    @ViewBuilder
    private var recordsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("文件列表（\(core.records.count)）").font(.headline)
                Spacer()
                Button("清空") { core.clearAll() }.buttonStyle(.bordered).tint(.red)
                    .disabled(core.records.isEmpty)
            }
            if core.records.isEmpty {
                Text("暂无记录，先导入或手动添加一份文本吧。")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(core.records) { record in
                    Button { core.setSelected(record.id) } label: {
                        HStack {
                            Image(systemName: record.isBinaryPlaceholder ? "photo" : "doc.text")
                                .foregroundStyle(record.isBinaryPlaceholder ? .orange : .blue)
                            VStack(alignment: .leading) {
                                Text(record.fileName).font(.subheadline.weight(.medium)).lineLimit(1)
                                Text(record.sourcePath).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if core.selectedRecord?.id == record.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                        }
                        .padding(8)
                        .background(
                            core.selectedRecord?.id == record.id ? Color.blue.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) { core.deleteRecord(record.id) } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 批量重命名
    @ViewBuilder
    private var renameSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("批量重命名预览").font(.headline)
            HStack {
                TextField("前缀", text: $core.renamePrefix).textFieldStyle(.roundedBorder)
                Stepper("起始 \(core.renameStartIndex)", value: $core.renameStartIndex, in: 1...999)
                    .frame(width: 160)
            }
            Button("应用重命名到全部 \(core.records.count) 项") { core.applyBatchRename() }
                .buttonStyle(.borderedProminent).tint(.purple).disabled(core.records.isEmpty)

            ForEach(core.renamePreviewPairs) { pair in
                HStack(spacing: 6) {
                    Text(pair.old).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                    Text(pair.new).font(.caption.weight(.medium)).foregroundStyle(.purple).lineLimit(1)
                }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: 转换与统计
    @ViewBuilder
    private var conversionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("格式转换与统计").font(.headline)
            Picker("模式", selection: $core.conversion) {
                ForEach(FileOpsLabConversion.allCases) { mode in Text(mode.title).tag(mode) }
            }
            .pickerStyle(.segmented)

            if let record = core.selectedRecord {
                let stats = core.stats(for: record)
                HStack(spacing: 10) {
                    statChip("字符", stats.characters)
                    statChip("词", stats.words)
                    statChip("行", stats.lines)
                    statChip("字节", stats.bytes)
                }
                let converted = core.convertedText(for: record)
                ScrollView {
                    Text(converted)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(height: 110)
                .background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))

                HStack {
                    Button("保存为副本") { core.applyConversionAsCopy() }.buttonStyle(.bordered)
                    shareButton(for: record, text: converted)
                }
            } else {
                Text("请先选择一份文件。").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private func statChip(_ title: String, _ value: Int) -> some View {
        VStack {
            Text("\(value)").font(.headline).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func shareButton(for record: FileOpsLabRecord, text: String) -> some View {
        #if canImport(UniformTypeIdentifiers)
        ShareLink(item: FileOpsLabShareItem(text: text, fileName: exportName(for: record)),
                  subject: Text("文件操作台导出")) {
            Label("分享导出", systemImage: "square.and.arrow.up")
        }
        .simultaneousGesture(TapGesture().onEnded { core.recordShare(record.fileName) })
        #else
        Button {
            copyToPasteboard(text)
            core.recordShare(record.fileName)
            showCopied = true
        } label: {
            Label("复制文本", systemImage: "doc.on.doc")
        }
        .buttonStyle(.borderedProminent)
        #endif
    }

    private func exportName(for record: FileOpsLabRecord) -> String {
        let ns = record.fileName as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension
        let suffix: String
        switch core.conversion {
        case .toBase64:   suffix = "_base64"
        case .fromBase64: suffix = "_decoded"
        case .uppercase:  suffix = "_upper"
        case .lowercase:  suffix = "_lower"
        case .none:       suffix = "_converted"
        }
        return ext.isEmpty ? base + suffix + ".txt" : base + suffix + "." + ext
    }

    private func copyToPasteboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
    }

    // MARK: 操作历史
    @ViewBuilder
    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("操作历史（\(core.history.count)）").font(.headline)
                Spacer()
                Button("清除") { core.clearHistory() }.buttonStyle(.bordered)
                    .disabled(core.history.isEmpty)
            }
            if core.history.isEmpty {
                Text("暂无历史记录。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(core.history.prefix(12)) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: FileOpsLabOperation(rawValue: entry.operationRaw)?.symbol ?? "clock")
                            .foregroundStyle(.teal)
                        VStack(alignment: .leading) {
                            Text(entry.detail).font(.caption).lineLimit(2)
                            Text(entry.at.formatted(date: .omitted, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}
