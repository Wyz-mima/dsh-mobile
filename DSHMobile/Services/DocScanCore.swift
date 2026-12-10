import Foundation
import SwiftUI
import PhotosUI
import Vision
import CoreImage
import UIKit

// MARK: - 文档模型（Codable → UserDefaults）

struct DocScanDocument: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var text: String
    var createdAt: Date
    var thumbnail: Data?

    init(id: UUID = UUID(),
         name: String,
         text: String,
         createdAt: Date = Date(),
         thumbnail: Data? = nil) {
        self.id = id
        self.name = name
        self.text = text
        self.createdAt = createdAt
        self.thumbnail = thumbnail
    }
}

// MARK: - 错误类型（遵循规范：失败类型使用自定义 Error）

enum DocScanError: Error, LocalizedError {
    case imageLoadFailed
    case imageConversionFailed
    case noTextFound
    case ocrFailed(String)

    var errorDescription: String? {
        switch self {
        case .imageLoadFailed:
            return "无法读取所选图片，请检查相册权限后重试"
        case .imageConversionFailed:
            return "图片格式无法识别，请换一张图片"
        case .noTextFound:
            return "未识别到文字，请换一张更清晰的图片"
        case .ocrFailed(let detail):
            return "文字识别失败：\(detail)"
        }
    }
}

// MARK: - 核心逻辑

@MainActor
final class DocScanCore: ObservableObject {

    @Published var documents: [DocScanDocument] = []
    @Published var isRecognizing = false
    @Published var errorMessage: String?

    private let storageKey = "docscan.documents.v1"

    init() {
        load()
    }

    // MARK: 本地 OCR（Vision，中文 + 英文，accurate）

    /// 在后台队列执行识别，通过回调返回结果，避免阻塞界面。
    nonisolated static func recognizeLines(
        from image: UIImage,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let cgImage = image.cgImage else {
                completion(.failure(DocScanError.imageConversionFailed))
                return
            }
            let ciImage = CIImage(cgImage: cgImage)
            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
            do {
                try handler.perform([request])
                // 回调中取回识别结果
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let lines: [String] = observations.compactMap { observation in
                    observation.topCandidates(1).first?.string
                }
                completion(.success(lines))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// 把回调式识别包装为 async/await。
    nonisolated private static func recognizeLinesAsync(from image: UIImage) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            recognizeLines(from: image) { result in
                continuation.resume(with: result)
            }
        }
    }

    /// 生成缩略图 JPEG，控制 UserDefaults 体积。
    nonisolated private static func makeThumbnail(from image: UIImage) -> Data? {
        let maxSide: CGFloat = 320
        let side = max(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let scale = min(1, maxSide / side)
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: target)
        let thumbnail = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return thumbnail.jpegData(compressionQuality: 0.6)
    }

    // MARK: 扫描流程

    func processPickedItem(_ item: PhotosPickerItem, name: String) async {
        isRecognizing = true
        errorMessage = nil
        defer { isRecognizing = false }

        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw DocScanError.imageLoadFailed
            }
            guard let image = UIImage(data: data) else {
                throw DocScanError.imageConversionFailed
            }
            let lines = try await Self.recognizeLinesAsync(from: image)
            guard !lines.isEmpty else {
                throw DocScanError.noTextFound
            }

            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let document = DocScanDocument(
                name: trimmedName.isEmpty ? "未命名文档" : trimmedName,
                text: lines.joined(separator: "\n"),
                thumbnail: Self.makeThumbnail(from: image)
            )
            documents.insert(document, at: 0)
            save()
        } catch let error as DocScanError {
            errorMessage = error.errorDescription
        } catch {
            errorMessage = "扫描失败：\(error.localizedDescription)"
        }
    }

    // MARK: 文档管理

    func deleteDocument(id: UUID) {
        documents.removeAll { $0.id == id }
        save()
    }

    func deleteDocuments(at offsets: IndexSet) {
        documents.remove(atOffsets: offsets)
        save()
    }

    func renameDocument(id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let index = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[index].name = trimmed
        save()
    }

    func clearAll() {
        documents.removeAll()
        save()
    }

    // MARK: 全文搜索

    func matchedDocuments(for keyword: String) -> [DocScanDocument] {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return documents }
        return documents.filter { document in
            document.name.localizedCaseInsensitiveContains(key) ||
            document.text.localizedCaseInsensitiveContains(key)
        }
    }

    // MARK: Markdown 导出

    func exportMarkdown() -> String {
        guard !documents.isEmpty else {
            return "# 文档扫描台\n\n暂无扫描文档。\n"
        }
        var markdown = "# 文档扫描台导出\n\n共 \(documents.count) 篇文档\n\n"
        for document in documents {
            markdown += "## \(document.name)\n\n"
            markdown += "> 扫描时间：\(Self.dateFormatter.string(from: document.createdAt))\n\n"
            markdown += document.text
            markdown += "\n\n---\n\n"
        }
        return markdown
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter
    }()

    // MARK: 持久化

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return }
        do {
            documents = try JSONDecoder().decode([DocScanDocument].self, from: data)
        } catch {
            documents = []
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(documents)
            UserDefaults.standard.set(data, forKey: storageKey)
        } catch {
            // 存储失败时保持界面可用，仅忽略
        }
    }
}
