import Foundation
import SwiftUI
import CoreImage
import UniformTypeIdentifiers

// MARK: - 条码类型
enum BarcodeType: String, CaseIterable, Identifiable, Codable {
    case qr
    case code128
    case pdf417

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .qr: return "二维码 QR"
        case .code128: return "Code 128"
        case .pdf417: return "PDF417"
        }
    }

    var shortName: String {
        switch self {
        case .qr: return "二维码"
        case .code128: return "Code128"
        case .pdf417: return "PDF417"
        }
    }

    var filterName: String {
        switch self {
        case .qr: return "CIQRCodeGenerator"
        case .code128: return "CICode128BarcodeGenerator"
        case .pdf417: return "CIPDF417BarcodeGenerator"
        }
    }
}

// MARK: - 历史记录条目
struct BarcodeHistoryItem: Identifiable, Codable {
    let id: UUID
    let text: String
    let type: BarcodeType
    let createdAt: Date

    init(id: UUID = UUID(), text: String, type: BarcodeType, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.type = type
        self.createdAt = createdAt
    }
}

// MARK: - 可分享图片（SwiftUI Transferable 包装，避免 UIActivityViewController）
struct ShareableBarcodeImage: Transferable {
    let image: UIImage

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(contentType: UTType.image) { item in
            item.image.pngData() ?? Data()
        } importing: { data in
            ShareableBarcodeImage(image: UIImage(data: data) ?? UIImage())
        }
    }
}

// MARK: - 核心逻辑
final class BarcodeStudioCore {
    static let shared = BarcodeStudioCore()

    private let defaults: UserDefaults
    private let historyKey = "barcode_studio_history_v1"
    private let maxHistoryCount = 50

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: 生成条码
    /// 用 CoreImage 内置 filter 把字符串编码为 CGImage，再转成 UIImage。
    /// outputImage 为 nil 时返回 nil，由界面降级显示占位图。
    func generateImage(text: String,
                       type: BarcodeType,
                       foreground: UIColor,
                       background: UIColor,
                       scale: CGFloat) -> UIImage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let filter = CIFilter(name: type.filterName) else {
            return nil
        }

        filter.setValue(data, forKey: "inputMessage")
        if type == .qr {
            filter.setValue("M", forKey: "inputCorrectionLevel")
        }

        guard var output = filter.outputImage else {
            return nil
        }

        // CIFalseColor：color0 映射背景（浅色），color1 映射条码条/模块（深色）
        if let colorFilter = CIFilter(name: "CIFalseColor") {
            colorFilter.setValue(output, forKey: kCIInputImageKey)
            colorFilter.setValue(CIColor(color: background), forKey: "inputColor0")
            colorFilter.setValue(CIColor(color: foreground), forKey: "inputColor1")
            if let colored = colorFilter.outputImage {
                output = colored
            }
        }

        // 放大到合适尺寸
        let safeScale = max(1, min(scale, 20))
        let transformed = output.transformed(
            by: CGAffineTransform(scaleX: safeScale, y: safeScale)
        )

        let context = CIContext()
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    // MARK: 解码二维码
    func decodeText(from image: UIImage) -> String? {
        guard let ciImage = CIImage(image: image) else { return nil }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: CIContext(),
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: ciImage) ?? []
        for feature in features {
            if let qr = feature as? CIQRCodeFeature,
               let message = qr.messageString,
               !message.isEmpty {
                return message
            }
        }
        return nil
    }

    // MARK: 历史记录（UserDefaults + Codable）
    func loadHistory() -> [BarcodeHistoryItem] {
        guard let data = defaults.data(forKey: historyKey) else { return [] }
        return (try? JSONDecoder().decode([BarcodeHistoryItem].self, from: data)) ?? []
    }

    func saveHistory(_ items: [BarcodeHistoryItem]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: historyKey)
    }

    @discardableResult
    func recordHistory(text: String, type: BarcodeType) -> [BarcodeHistoryItem] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return loadHistory() }
        var items = loadHistory()
        items.insert(BarcodeHistoryItem(text: trimmed, type: type), at: 0)
        if items.count > maxHistoryCount {
            items = Array(items.prefix(maxHistoryCount))
        }
        saveHistory(items)
        return items
    }

    func clearHistory() {
        defaults.removeObject(forKey: historyKey)
    }

    func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
