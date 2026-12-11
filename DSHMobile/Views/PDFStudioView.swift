//
//  PDFStudioView.swift
//  PDFStudio —— PDF 标注与页面工作台（View 层）
//
//  编译环境：Swift 5.9 / iOS 17+ / Xcode 16.4（iPhoneOS18.5 SDK）
//  无 PDFKit 时通过 #if 分支显示占位视图，保证任何 SDK 均可编译。
//

import SwiftUI
import UniformTypeIdentifiers

#if canImport(PDFKit)
import PDFKit
#endif

// MARK: - 导出用的 FileDocument（不依赖 PDFKit）

private struct PDFStudioExportDocument: FileDocument {
    var data: Data

    static var readableContentTypes: [UTType] { [.pdf] }

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw PDFStudioError.dataUnavailable
        }
        data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - 元信息小卡片

private struct PDFStudioMetric: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.headline).lineLimit(1)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 无 PDFKit 降级视图

private struct PDFStudioUnsupportedView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 52))
                    .foregroundStyle(Color.orange)
                Text("当前环境不支持 PDFKit")
                    .font(.title2.bold())
                Text("PDFStudio 需要 PDFKit 框架来读取和处理 PDF 文档。请使用包含 PDFKit 的 iOS / iPadOS SDK 重新编译。")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(36)
            .navigationTitle("PDF Studio")
        }
    }
}

// MARK: - 主视图

struct PDFStudioView: View {
    #if canImport(PDFKit)
    @StateObject private var studio = PDFStudioDocument()
    #endif

    @State private var isImporting = false
    @State private var isExporting = false
    @State private var exportDocument = PDFStudioExportDocument(data: Data())
    @State private var activePage = 0
    @State private var exportStart = 0
    @State private var exportEnd = 0
    @State private var alertMessage: String?
    @State private var annotationDraft = ""

    var body: some View {
        #if canImport(PDFKit)
        NavigationStack {
            workspace
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url):
                importPDF(from: url)
            case .failure(let error):
                alertMessage = "导入失败：\(error.localizedDescription)"
            }
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .pdf,
            defaultFilename: "PDFStudio-导出.pdf"
        ) { result in
            switch result {
            case .success:
                break
            case .failure(let error):
                alertMessage = "导出失败：\(error.localizedDescription)"
            }
        }
        .alert(
            "提示",
            isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )
        ) {
            Button("好的", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        #else
        PDFStudioUnsupportedView()
        #endif
    }

    // MARK: - 工作区（仅 PDFKit 环境编译）

    #if canImport(PDFKit)

    private var workspace: some View {
        Group {
            if studio.hasDocument {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        metadataCard
                        thumbnailSection
                        pageManagementSection
                        canvasSection
                        annotationSection
                        exportSection
                    }
                    .padding()
                }
            } else {
                emptyState
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        isImporting = true
                    } label: {
                        Label("导入 PDF", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        generateSample()
                    } label: {
                        Label("生成示例 PDF", systemImage: "wand.and.stars")
                    }
                } label: {
                    Label("操作", systemImage: "ellipsis.circle")
                }
            }
        }
    }

    private var metadataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(studio.documentTitle, systemImage: "doc.text.fill")
                .font(.title3.bold()).lineLimit(1)
            HStack(spacing: 8) {
                PDFStudioMetric(label: "页数", value: "\(studio.pageCount)")
                PDFStudioMetric(label: "文件大小", value: studio.fileSizeText)
                if let first = studio.pageInfos.first {
                    PDFStudioMetric(label: "首页尺寸(pt)", value: "\(Int(first.width))×\(Int(first.height))")
                }
            }
        }
        .padding().frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground)).cornerRadius(12)
    }

    private var thumbnailSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("页面缩略图").font(.headline)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 88), spacing: 12)],
                spacing: 12
            ) {
                ForEach(0..<studio.pageCount, id: \.self) { index in
                    thumbnailCell(at: index)
                }
            }
        }
    }

    private func thumbnailCell(at index: Int) -> some View {
        Button {
            activePage = index
        } label: {
            VStack(spacing: 4) {
                if let image = studio.thumbnail(at: index, targetSize: CGSize(width: 160, height: 220)) {
                    Image(uiImage: image).resizable().scaledToFit().frame(height: 108).background(Color.white)
                } else {
                    Rectangle().fill(Color.gray.opacity(0.2)).frame(height: 108)
                }
                Text("第 \(index + 1) 页").font(.caption).foregroundStyle(.primary)
            }
            .padding(6)
            .background(activePage == index ? Color.accentColor.opacity(0.16) : Color(.secondarySystemBackground))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(activePage == index ? Color.accentColor : Color.gray.opacity(0.3),
                            lineWidth: activePage == index ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            let count = studio.annotationCount(on: index)
            if count > 0 {
                Text("\(count)")
                    .font(.caption2.bold())
                    .foregroundStyle(Color.white)
                    .padding(5)
                    .background(Color.orange)
                    .clipShape(Circle())
                    .offset(x: 4, y: -4)
            }
        }
    }

    private var pageManagementSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("页面管理").font(.headline)
                Spacer()
                Text("当前第 \(activePage + 1) 页 · 旋转 \(studio.rotationText(at: activePage))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button("旋转 90°") {
                    try? studio.rotatePage(at: activePage)
                }
                Button("上移") {
                    let target = max(0, activePage - 1)
                    try? studio.movePage(from: activePage, to: target)
                    activePage = target
                }
                Button("下移") {
                    let target = min(max(0, studio.pageCount - 1), activePage + 1)
                    try? studio.movePage(from: activePage, to: target)
                    activePage = target
                }
                Button("删除", role: .destructive) {
                    try? studio.deletePage(at: activePage)
                    activePage = min(activePage, max(0, studio.pageCount - 1))
                    exportEnd = min(exportEnd, max(0, studio.pageCount - 1))
                    exportStart = min(exportStart, exportEnd)
                }
            }
            .buttonStyle(.bordered)
            .font(.subheadline)
        }
    }

    private var canvasSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("标注画布 · 第 \(activePage + 1) 页").font(.headline)
            GeometryReader { geometry in
                ZStack {
                    if let image = studio.thumbnail(at: activePage,
                        targetSize: CGSize(width: max(geometry.size.width * 2, 1),
                                           height: max(geometry.size.height * 2, 1))) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                    ForEach(studio.annotations.filter { $0.pageIndex == activePage }) { annotation in
                        Text(annotation.text.isEmpty ? "批注" : annotation.text)
                            .font(.caption).foregroundStyle(Color.black).padding(6)
                            .background(Color.yellow.opacity(0.88)).cornerRadius(6)
                            .position(x: CGFloat(annotation.normalizedX) * geometry.size.width,
                                      y: CGFloat(annotation.normalizedY) * geometry.size.height)
                            .gesture(
                                DragGesture(coordinateSpace: .named("PDFStudioCanvas"))
                                    .onChanged { value in
                                        let nx = min(max(value.location.x / max(geometry.size.width, 1), 0), 1)
                                        let ny = min(max(value.location.y / max(geometry.size.height, 1), 0), 1)
                                        studio.updateAnnotationPosition(id: annotation.id,
                                            normalizedX: Double(nx), normalizedY: Double(ny))
                                    }
                            )
                    }
                }
            }
            .coordinateSpace(name: "PDFStudioCanvas")
            .frame(height: 320)
            .background(Color(.tertiarySystemBackground))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.gray.opacity(0.3), lineWidth: 1)
            )
            HStack(spacing: 8) {
                TextField("输入批注内容", text: $annotationDraft)
                    .textFieldStyle(.roundedBorder)
                Button {
                    studio.addAnnotation(
                        pageIndex: activePage,
                        text: annotationDraft.isEmpty ? "新批注" : annotationDraft
                    )
                    annotationDraft = ""
                } label: {
                    Label("添加", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            Text("提示：拖动画布上的黄色便签可调整位置。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var annotationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("批注列表（\(studio.annotations.count)）").font(.headline)
            if studio.annotations.isEmpty {
                Text("暂无批注。可在上方画布添加文字批注。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(studio.annotations) { annotation in
                    HStack(spacing: 8) {
                        Image(systemName: "note.text").foregroundStyle(Color.orange)
                        TextField("批注内容", text: Binding(
                            get: { annotation.text },
                            set: { newValue in studio.updateAnnotationText(id: annotation.id, text: newValue) }
                        )).textFieldStyle(.roundedBorder)
                        Text("P\(annotation.pageIndex + 1)").font(.caption2).foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            studio.deleteAnnotation(id: annotation.id)
                        } label: {
                            Image(systemName: "trash")
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("导出页面范围").font(.headline)
            HStack(spacing: 16) {
                Stepper("起始：\(exportStart + 1)", value: $exportStart, in: 0...max(0, studio.pageCount - 1))
                Stepper("结束：\(exportEnd + 1)", value: $exportEnd, in: 0...max(0, studio.pageCount - 1))
            }
            .font(.subheadline)
            Button {
                let lower = min(exportStart, exportEnd)
                let upper = max(exportStart, exportEnd)
                do {
                    exportDocument = PDFStudioExportDocument(
                        data: try studio.exportData(range: lower..<(upper + 1))
                    )
                    isExporting = true
                } catch {
                    alertMessage = error.localizedDescription
                }
            } label: {
                Label(
                    "导出第 \(min(exportStart, exportEnd) + 1)–\(max(exportStart, exportEnd) + 1) 页",
                    systemImage: "square.and.arrow.up"
                )
            }
            .buttonStyle(.borderedProminent)
            Button {
                do {
                    exportDocument = PDFStudioExportDocument(
                        data: try studio.exportData(range: 0..<studio.pageCount)
                    )
                    isExporting = true
                } catch {
                    alertMessage = error.localizedDescription
                }
            } label: {
                Label("导出整份文档", systemImage: "doc.on.doc")
            }
            .buttonStyle(.bordered)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: "doc.badge.plus")
                .font(.system(size: 64))
                .foregroundStyle(Color.accentColor)
            Text("尚无 PDF 文档").font(.title2.bold())
            Text("导入一个 PDF 文件，或直接生成示例 PDF，即可体验页面管理与文字批注工作台。")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("导入 PDF") { isImporting = true }.buttonStyle(.borderedProminent)
                Button("生成示例 PDF") { generateSample() }.buttonStyle(.bordered)
            }
        }
        .padding(40)
    }

    // MARK: - 行为

    private func importPDF(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            try studio.load(data: data)
            resetSelection()
        } catch {
            alertMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    private func generateSample() {
        do {
            try studio.loadSample()
            resetSelection()
        } catch {
            alertMessage = "生成示例失败：\(error.localizedDescription)"
        }
    }

    private func resetSelection() {
        activePage = 0
        exportStart = 0
        exportEnd = max(0, studio.pageCount - 1)
        annotationDraft = ""
    }

    #endif
}
