import SwiftUI
import UIKit
// 仅用于 UIDocumentPicker 的 UTType，系统框架、iOS 18.5 SDK 可用。
import UniformTypeIdentifiers

// MARK: - 代码工作区主界面：文件树 / 高亮预览 / 统计 / 审查清单

struct CodeWorkspaceView: View {
    @State private var document = CWDocument()
    @State private var selectedTab = 0
    @State private var selectedFileID: String?
    @State private var previewFile: CWFile?
    @State private var pickerMode: CWPickerMode?
    @State private var noticeMessage = ""
    @State private var showNotice = false

    var body: some View {
        TabView(selection: self.$selectedTab) {
            NavigationStack { self.filesContent }
                .tabItem { Label("文件", systemImage: "folder") }
                .tag(0)
            NavigationStack { self.statsContent }
                .tabItem { Label("统计", systemImage: "chart.bar") }
                .tag(1)
            NavigationStack { self.reviewContent }
                .tabItem { Label("审查", systemImage: "checkmark.rectangle") }
                .tag(2)
        }
        .sheet(item: self.$pickerMode) { mode in
            CWPicker(mode: mode) { urls in
                self.importURLs(urls)
            }
        }
        .sheet(item: self.$previewFile) { file in
            CWFilePreviewView(file: file)
        }
        .alert("提示", isPresented: self.$showNotice) {
            Button("好", role: .cancel) {}
        } message: {
            Text(self.noticeMessage)
        }
    }

    private var currentFile: CWFile? {
        if let id = self.selectedFileID { return self.document.file(withID: id) }
        return self.document.files.first
    }

    // MARK: - 文件树

    @ViewBuilder
    private var filesContent: some View {
        Group {
            if self.document.isEmpty {
                self.emptyView
            } else {
                List {
                    Section {
                        Text("共 \(self.document.files.count) 个文件 · 点按文件查看预览")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Section("目录") {
                        OutlineGroup(self.document.rootNodes, children: \.children) { node in
                            self.nodeRow(node)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard !node.isFolder, let fileID = node.fileID else { return }
                                    self.selectedFileID = fileID
                                    self.previewFile = self.document.file(withID: fileID)
                                }
                        }
                    }
                }
            }
        }
        .navigationTitle("代码工作区")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    self.importMenu
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 46))
                .foregroundStyle(.secondary)
            Text("还没有导入代码")
                .font(.headline)
            Text("点击右上角 + 导入文本、文件夹或 ZIP。\n所有内容仅保存在本机，不联网。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    @ViewBuilder
    private var importMenu: some View {
        Button("导入文本文件") { self.pickerMode = .files }
        Button("导入文件夹") { self.pickerMode = .folder }
        Button("导入 ZIP") { self.pickerMode = .zip }
        if !self.document.isEmpty {
            Divider()
            Button("清空工作区", role: .destructive) { self.clearWorkspace() }
        }
    }

    @ViewBuilder
    private func nodeRow(_ node: CWNode) -> some View {
        HStack(spacing: 8) {
            Image(systemName: node.isFolder ? "folder.fill" : "doc.text")
                .foregroundStyle(self.iconColor(for: node))
            VStack(alignment: .leading, spacing: 2) {
                Text(node.name).font(.subheadline)
                if let fileID = node.fileID, let file = self.document.file(withID: fileID) {
                    Text("\(file.language.displayName) · \(file.lineCount) 行")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if node.isFolder {
                    Text("\(node.fileCount) 个文件")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func iconColor(for node: CWNode) -> Color {
        if node.isFolder { return .blue }
        if let fileID = node.fileID, let file = self.document.file(withID: fileID) {
            return file.language.color
        }
        return .secondary
    }

    // MARK: - 统计

    @ViewBuilder
    private var statsContent: some View {
        let stats = CWStats.compute(self.document)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                self.statsSummary(stats)
                Divider()
                self.chartSection(stats)
                if !stats.perLanguage.isEmpty {
                    Divider()
                    self.languageBreakdown(stats)
                }
            }
            .padding()
        }
        .navigationTitle("代码统计")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func statsSummary(_ stats: CWStats) -> some View {
        HStack(spacing: 10) {
            self.statCard(title: "文件", value: "\(stats.fileCount)", color: .blue)
            self.statCard(title: "总行数", value: "\(stats.lineCount)", color: .green)
            self.statCard(title: "有效行", value: "\(stats.nonEmptyLineCount)", color: .orange)
            self.statCard(title: "文件夹", value: "\(stats.folderCount)", color: .purple)
        }
    }

    private func statCard(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3)
                .bold()
                .foregroundStyle(color)
                .lineLimit(1)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func chartSection(_ stats: CWStats) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("语言分布（按行数）").font(.headline)
            if stats.perLanguage.isEmpty {
                Text("导入代码后显示柱状图")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                CWBarChart(items: stats.perLanguage)
            }
        }
    }

    @ViewBuilder
    private func languageBreakdown(_ stats: CWStats) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("明细").font(.headline)
            ForEach(stats.perLanguage) { item in
                HStack {
                    Circle()
                        .fill(item.language.color)
                        .frame(width: 8, height: 8)
                    Text(item.language.displayName).font(.subheadline)
                    Spacer()
                    Text("\(item.fileCount) 文件 / \(item.lineCount) 行")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 审查

    @ViewBuilder
    private var reviewContent: some View {
        let file = self.currentFile
        let issues = file.map { CWReviewer.review($0) } ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                self.filePicker(file)
                self.reviewSummary(file: file, issues: issues)
                self.reviewRules(file: file, issues: issues)
            }
            .padding()
        }
        .navigationTitle("代码审查")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func filePicker(_ current: CWFile?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("审查文件").font(.headline)
            if self.document.isEmpty {
                Text("请先导入代码").font(.caption).foregroundStyle(.secondary)
            } else {
                Picker("文件", selection: Binding(
                    get: { self.currentFile?.id ?? "" },
                    set: { self.selectedFileID = $0 }
                )) {
                    ForEach(self.document.files) { file in
                        Text(file.path).tag(file.id)
                    }
                }
                .pickerStyle(.menu)
                if let current = current {
                    Text("\(current.language.displayName) · \(current.lineCount) 行")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func reviewSummary(file: CWFile?, issues: [CWIssue]) -> some View {
        HStack(spacing: 10) {
            self.statCard(title: "问题", value: "\(issues.count)", color: .red)
            self.statCard(title: "标记", value: "\(issues.filter { $0.kind == .todo }.count)", color: .orange)
            self.statCard(title: "长函数", value: "\(issues.filter { $0.kind == .longFunction }.count)", color: .purple)
            self.statCard(title: "重复行", value: "\(issues.filter { $0.kind == .duplicateLine }.count)", color: .blue)
        }
    }

    @ViewBuilder
    private func reviewRules(file: CWFile?, issues: [CWIssue]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let file = file {
                HStack {
                    Button("复制清单") { self.copyChecklist(file, issues) }
                    Spacer()
                    Button("预览代码") { self.previewFile = file }
                }
                .buttonStyle(.bordered)
            }
            ForEach(CWIssueKind.allCases, id: \.self) { kind in
                self.ruleSection(kind: kind, issues: issues.filter { $0.kind == kind })
            }
        }
    }

    @ViewBuilder
    private func ruleSection(kind: CWIssueKind, issues: [CWIssue]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: kind.icon).foregroundStyle(kind.color)
                Text(kind.title).font(.headline)
                Spacer()
                Text("\(issues.count)").font(.caption).foregroundStyle(.secondary)
            }
            if issues.isEmpty {
                Text("未发现问题")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(issues) { issue in
                    self.issueRow(issue)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func issueRow(_ issue: CWIssue) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("L\(issue.line)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
            Text(issue.detail)
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 动作

    private func importURLs(_ urls: [URL]) {
        let entries = CWImporter.importURLs(urls)
        guard !entries.isEmpty else {
            self.notify("未读取到可识别的文本文件")
            return
        }
        let updated = self.document.adding(entries: entries)
        self.document = updated
        if self.currentFile == nil {
            self.selectedFileID = updated.files.first?.id
        }
        self.notify("已导入 \(entries.count) 个文件")
    }

    private func clearWorkspace() {
        self.document = CWDocument()
        self.selectedFileID = nil
        self.previewFile = nil
        self.notify("工作区已清空")
    }

    private func copyChecklist(_ file: CWFile, _ issues: [CWIssue]) {
        UIPasteboard.general.string = CWReviewer.checklistText(file, issues: issues)
        self.notify("审查清单已复制到剪贴板")
    }

    private func notify(_ message: String) {
        self.noticeMessage = message
        self.showNotice = true
    }
}

// MARK: - 自绘柱状图（SwiftUI Path，避免 Charts 兼容问题）

struct CWBarChart: View {
    let items: [CWLanguageStat]

    var body: some View {
        VStack(spacing: 6) {
            self.bars
            self.labels
        }
    }

    private var bars: some View {
        let maxValue = max(self.items.first?.lineCount ?? 1, 1)
        return GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geo.size.height))
                    path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                }
                .stroke(Color.secondary.opacity(0.4), lineWidth: 1)

                ForEach(self.items.indices, id: \.self) { index in
                    self.bar(item: self.items[index],
                             index: index,
                             width: geo.size.width,
                             height: geo.size.height,
                             maxValue: maxValue)
                }
            }
        }
        .frame(height: 150)
    }

    private func bar(item: CWLanguageStat, index: Int,
                     width: CGFloat, height: CGFloat, maxValue: Int) -> some View {
        let slot = width / CGFloat(max(self.items.count, 1))
        let barWidth = min(slot * 0.62, 46)
        let barHeight = max(CGFloat(item.lineCount) / CGFloat(maxValue) * height, 3)
        let x = slot * CGFloat(index) + (slot - barWidth) / 2
        let y = height - barHeight
        return Path { path in
            let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
            path.addRoundedRect(in: rect, cornerSize: CGSize(width: 5, height: 5))
        }
        .fill(item.language.color.opacity(0.85))
    }

    private var labels: some View {
        HStack(spacing: 0) {
            ForEach(self.items) { item in
                VStack(spacing: 1) {
                    Text(item.language.displayName)
                        .font(.system(size: 9))
                        .lineLimit(1)
                    Text("\(item.lineCount)")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - 文件预览（独立简易高亮）

struct CWFilePreviewView: View {
    let file: CWFile
    @Environment(\.dismiss) private var dismiss
    @State private var showRaw = false
    @State private var maxLines = 300

    private var visibleText: String {
        let all = self.file.lines
        if all.count <= self.maxLines { return self.file.content }
        return all.prefix(self.maxLines).joined(separator: "\n")
            + "\n\n… 仅预览前 \(self.maxLines) 行（共 \(all.count) 行）"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("模式", selection: self.$showRaw) {
                    Text("高亮").tag(false)
                    Text("原文").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)

                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 10) {
                        self.lineNumbers
                        self.codeText
                    }
                    .padding()
                }
            }
            .navigationTitle(self.file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("复制") { UIPasteboard.general.string = self.file.content }
                }
            }
        }
    }

    @ViewBuilder
    private var lineNumbers: some View {
        let count = min(self.file.lines.count, self.maxLines)
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(1...max(count, 1), id: \.self) { number in
                Text("\(number)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private var codeText: some View {
        let text = self.visibleText
        Group {
            if self.showRaw {
                Text(text)
                    .font(.system(size: 12, design: .monospaced))
            } else {
                Text(CWHighlighter.attributed(text, language: self.file.language))
                    .font(.system(size: 12, design: .monospaced))
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - 文档选择器包装

enum CWPickerMode: Identifiable {
    case files, folder, zip

    var id: Int {
        switch self {
        case .files: return 0
        case .folder: return 1
        case .zip: return 2
        }
    }
}

struct CWPicker: UIViewControllerRepresentable {
    let mode: CWPickerMode
    let completion: ([URL]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType]
        switch self.mode {
        case .files:
            types = [.plainText, .sourceCode, .text]
        case .folder:
            types = [.folder]
        case .zip:
            types = [.zip]
        }
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        controller.allowsMultipleSelection = (self.mode == .files)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var parent: CWPicker

        init(_ parent: CWPicker) {
            self.parent = parent
        }

        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            self.parent.completion(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}
