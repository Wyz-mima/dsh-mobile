//
//  PDFStudioCore.swift
//  PDFStudio —— PDF 标注与页面工作台（Core 层）
//
//  编译环境：Swift 5.9 / iOS 17+ / Xcode 16.4（iPhoneOS18.5 SDK）
//  所有 PDFKit 相关符号均由 #if canImport(PDFKit) 包裹，保证无 PDFKit 环境下可编译。
//

import Foundation
import UIKit

#if canImport(PDFKit)
import PDFKit
#endif

// MARK: - 自定义错误（不使用 Result<_, String>）

enum PDFStudioError: Error, LocalizedError {
    case emptyDocument
    case invalidPage(Int)
    case importFailed
    case exportFailed
    case emptySelection
    case dataUnavailable

    var errorDescription: String? {
        switch self {
        case .emptyDocument:
            return "PDF 文档没有任何页面。"
        case .invalidPage(let index):
            return "页码无效：\(index + 1)。"
        case .importFailed:
            return "无法读取该 PDF 文件，可能已损坏或受保护。"
        case .exportFailed:
            return "导出 PDF 失败，未能生成有效数据。"
        case .emptySelection:
            return "请先选择至少一个页面。"
        case .dataUnavailable:
            return "文件数据不可用。"
        }
    }
}

// MARK: - 批注模型（归一化坐标 0...1）

struct PDFStudioAnnotation: Identifiable, Codable, Equatable {
    var id: UUID
    var pageIndex: Int
    var text: String
    var normalizedX: Double
    var normalizedY: Double

    init(
        id: UUID = UUID(),
        pageIndex: Int,
        text: String,
        normalizedX: Double,
        normalizedY: Double
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.text = text
        self.normalizedX = min(max(normalizedX, 0), 1)
        self.normalizedY = min(max(normalizedY, 0), 1)
    }
}

// MARK: - 页面信息（只读快照，供 UI 展示）

struct PDFStudioPageInfo: Identifiable, Equatable {
    let id: UUID
    let index: Int
    let width: Double
    let height: Double
    let rotation: Int
}

#if canImport(PDFKit)

// MARK: - 文档状态与页面操作（ObservableObject）

@MainActor
final class PDFStudioDocument: ObservableObject {
    @Published private(set) var annotations: [PDFStudioAnnotation] = []
    @Published private(set) var pageInfos: [PDFStudioPageInfo] = []
    @Published private(set) var pageCount: Int = 0
    @Published private(set) var documentTitle: String = "未命名文档"
    @Published private(set) var fileSizeText: String = "—"
    @Published private(set) var hasDocument: Bool = false

    private var pdfDocument: PDFDocument?

    // MARK: 载入

    func load(data: Data) throws {
        guard let document = PDFDocument(data: data) else {
            throw PDFStudioError.importFailed
        }
        guard document.pageCount > 0 else {
            throw PDFStudioError.emptyDocument
        }
        pdfDocument = document
        documentTitle = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String ?? "未命名文档"
        fileSizeText = PDFStudioDocument.formatBytes(data.count)
        annotations.removeAll()
        refreshPages()
        hasDocument = true
    }

    func loadSample() throws {
        let data = PDFStudioDocument.makeSamplePDFData()
        try load(data: data)
        documentTitle = "PDF Studio 示例文档"
    }

    // MARK: 页面快照

    private func refreshPages() {
        guard let document = pdfDocument else {
            pageInfos = []
            pageCount = 0
            return
        }
        var infos: [PDFStudioPageInfo] = []
        infos.reserveCapacity(document.pageCount)
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            infos.append(
                PDFStudioPageInfo(
                    id: UUID(),
                    index: index,
                    width: Double(bounds.width),
                    height: Double(bounds.height),
                    rotation: page.rotation
                )
            )
        }
        pageInfos = infos
        pageCount = document.pageCount
    }

    func thumbnail(at index: Int, targetSize: CGSize) -> UIImage? {
        guard let page = pdfDocument?.page(at: index) else { return nil }
        return page.thumbnail(of: targetSize, for: .mediaBox)
    }

    func rotationText(at index: Int) -> String {
        guard index >= 0, index < pageInfos.count else { return "—" }
        return "\(pageInfos[index].rotation % 360)°"
    }

    // MARK: 页面管理

    func deletePage(at index: Int) throws {
        guard let document = pdfDocument, index >= 0, index < document.pageCount else {
            throw PDFStudioError.invalidPage(index)
        }
        _ = document.removePage(at: index)
        annotations = annotations.compactMap { annotation in
            if annotation.pageIndex == index { return nil }
            if annotation.pageIndex > index {
                return PDFStudioAnnotation(
                    id: annotation.id,
                    pageIndex: annotation.pageIndex - 1,
                    text: annotation.text,
                    normalizedX: annotation.normalizedX,
                    normalizedY: annotation.normalizedY
                )
            }
            return annotation
        }
        refreshPages()
    }

    func rotatePage(at index: Int) throws {
        guard let document = pdfDocument, let page = document.page(at: index) else {
            throw PDFStudioError.invalidPage(index)
        }
        page.rotation = (page.rotation + 90) % 360
        refreshPages()
    }

    func movePage(from source: Int, to destination: Int) throws {
        guard let document = pdfDocument,
              source >= 0, source < document.pageCount,
              destination >= 0, destination < document.pageCount,
              source != destination else {
            throw PDFStudioError.invalidPage(source)
        }
        guard let page = document.page(at: source),
              let copy = page.copy() as? PDFPage else {
            throw PDFStudioError.exportFailed
        }
        document.removePage(at: source)
        document.insert(copy, at: destination)
        annotations = annotations.map { annotation in
            var adjusted = annotation.pageIndex
            if annotation.pageIndex == source {
                adjusted = destination
            } else if source < destination && annotation.pageIndex > source && annotation.pageIndex <= destination {
                adjusted -= 1
            } else if source > destination && annotation.pageIndex >= destination && annotation.pageIndex < source {
                adjusted += 1
            }
            return PDFStudioAnnotation(
                id: annotation.id,
                pageIndex: adjusted,
                text: annotation.text,
                normalizedX: annotation.normalizedX,
                normalizedY: annotation.normalizedY
            )
        }
        refreshPages()
    }

    // MARK: 导出

    func exportData(range: Range<Int>) throws -> Data {
        guard let source = pdfDocument else { throw PDFStudioError.emptyDocument }
        guard range.lowerBound >= 0, range.upperBound <= source.pageCount, !range.isEmpty else {
            throw PDFStudioError.emptySelection
        }
        let output = PDFDocument()
        for index in range {
            guard let page = source.page(at: index),
                  let copy = page.copy() as? PDFPage else { continue }
            output.insert(copy, at: output.pageCount)
        }
        guard output.pageCount > 0, let data = output.dataRepresentation() else {
            throw PDFStudioError.exportFailed
        }
        return data
    }

    // MARK: 批注增删改

    func addAnnotation(pageIndex: Int, text: String, normalizedX: Double = 0.5, normalizedY: Double = 0.5) {
        let annotation = PDFStudioAnnotation(
            pageIndex: pageIndex,
            text: text,
            normalizedX: normalizedX,
            normalizedY: normalizedY
        )
        annotations.append(annotation)
    }

    func deleteAnnotation(id: UUID) {
        annotations.removeAll { $0.id == id }
    }

    func updateAnnotationText(id: UUID, text: String) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        var annotation = annotations[index]
        annotation.text = text
        annotations[index] = annotation
    }

    func updateAnnotationPosition(id: UUID, normalizedX: Double, normalizedY: Double) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        var annotation = annotations[index]
        annotation.normalizedX = min(max(normalizedX, 0), 1)
        annotation.normalizedY = min(max(normalizedY, 0), 1)
        annotations[index] = annotation
    }

    func annotationCount(on pageIndex: Int) -> Int {
        annotations.reduce(0) { $0 + ($1.pageIndex == pageIndex ? 1 : 0) }
    }

    // MARK: 示例 PDF（UIGraphicsImageRenderer 画图 + UIGraphicsPDFRenderer 合成）

    static func makeSamplePDFData() -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let data = renderer.pdfData { context in
            for index in 0..<3 {
                context.beginPage()
                let image = PDFStudioDocument.renderSampleImage(index: index)
                image.draw(in: CGRect(x: 40, y: 60, width: 515, height: 700))
            }
        }
        return data
    }

    private static func renderSampleImage(index: Int) -> UIImage {
        let size = CGSize(width: 515, height: 700)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let palette: [UIColor] = [.systemBlue, .systemGreen, .systemOrange]
            let color = palette[index % palette.count]
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: 120))
            let title = "PDF Studio 示例页 \(index + 1)"
            (title as NSString).draw(
                at: CGPoint(x: 24, y: 44),
                withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 28),
                    .foregroundColor: UIColor.white
                ]
            )
            let body = "这是自动生成的第 \(index + 1) 页。\n\n你可以在此页面任意位置添加文字批注、旋转页面、调整页面顺序，并导出选中的页面范围。\n\n无需外部 PDF 文件即可体验完整流程。"
            (body as NSString).draw(
                in: CGRect(x: 24, y: 160, width: size.width - 48, height: 300),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 17),
                    .foregroundColor: UIColor.darkGray
                ]
            )
            let footer = "PDFStudio · 第 \(index + 1) / 3 页"
            (footer as NSString).draw(
                at: CGPoint(x: 24, y: 650),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 13),
                    .foregroundColor: UIColor.gray
                ]
            )
        }
    }

    // MARK: 工具

    private static func formatBytes(_ count: Int) -> String {
        if count < 1024 { return "\(count) B" }
        if count < 1024 * 1024 {
            return String(format: "%.1f KB", Double(count) / 1024.0)
        }
        return String(format: "%.1f MB", Double(count) / (1024.0 * 1024.0))
    }
}

#endif
