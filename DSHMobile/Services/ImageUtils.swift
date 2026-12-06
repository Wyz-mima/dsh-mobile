import Foundation
import UIKit
import ImageIO

// 图片工具：下采样（防 OOM）、按 KB 压缩、data URI、多图拼接对比图。
// 均为同步 API；大图处理请放 Task.detached，结果回主线程再更新 UI。
enum ImageUtils {

    // MARK: - 方向归一化
    /// 把 EXIF 方向烘焙进像素，避免后续 draw / 拼接时图片旋转
    static func normalizeOrientation(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    // MARK: - 下采样
    /// 用 ImageIO 直接生成缩略图：只按目标尺寸解码，避免先解出 48MP 原图造成 OOM
    static func downsample(data: Data, toMaxSide maxSide: Int, scale: CGFloat = 1) -> UIImage? {
        guard maxSide > 0,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        // 缩略图已按 EXIF 变换过，方向固定 .up
        return UIImage(cgImage: cg, scale: scale, orientation: .up)
    }

    /// 从 UIImage 下采样：先取高质量 JPEG data 再交给 ImageIO，比 UIGraphics 全尺寸重绘省内存
    static func downsample(_ image: UIImage, toMaxSide maxSide: Int) -> UIImage? {
        guard let data = image.jpegData(compressionQuality: 0.95) else { return nil }
        return downsample(data: data, toMaxSide: maxSide, scale: image.scale)
    }

    // MARK: - 压缩到指定 KB
    /// 二分 jpegQuality + 逐级缩小边长，直到 <= limitKB；都做不到时返回最小质量结果（尽力而为）
    static func compress(_ image: UIImage, toMaxKB limitKB: Int) -> Data? {
        guard limitKB > 0 else { return nil }
        let base = normalizeOrientation(image)
        let maxBytes = limitKB * 1024
        var fallback: Data?

        for side in [2048, 1536, 1024, 768, 512] {
            guard let sized = downsample(base, toMaxSide: side) else { continue }
            var low: CGFloat = 0.05   // 已验证合格的质量下界
            var high: CGFloat = 0.95  // 已验证超标的质量上界
            var best: Data?

            for _ in 0..<8 {
                let mid = (low + high) / 2
                guard let data = sized.jpegData(compressionQuality: mid) else { break }
                if data.count <= maxBytes {
                    best = data
                    low = mid
                } else {
                    high = mid
                }
            }
            if let best { return best }
            fallback = sized.jpegData(compressionQuality: 0.05)
        }
        return fallback
    }

    // MARK: - data URI
    /// base64（无前缀）给 MediaAttachment.base64；需要直接塞 image_url 时用这个
    static func dataURI(_ data: Data, mime: String = "image/jpeg") -> String {
        "data:\(mime);base64,\(data.base64EncodedString())"
    }

    /// 拍照 → 下采样 + 压缩 → data URI 一步到位
    static func dataURI(of image: UIImage, maxKB: Int = 1024, mime: String = "image/jpeg") -> String? {
        guard let data = compress(image, toMaxKB: maxKB) else { return nil }
        return dataURI(data, mime: mime)
    }

    // MARK: - 多图拼接对比图
    /// 按列数拼成网格，aspect-fit 不拉伸；labels 可为每张图加角标（如 "图1"/"图2"）
    static func stitch(
        _ images: [UIImage],
        columns: Int = 2,
        cellSize: CGSize = CGSize(width: 512, height: 512),
        labels: [String]? = nil,
        background: UIColor = .black
    ) -> UIImage? {
        guard !images.isEmpty else { return nil }
        let cols = max(1, columns)
        let rows = Int(ceil(Double(images.count) / Double(cols)))
        let canvas = CGSize(width: cellSize.width * CGFloat(cols),
                            height: cellSize.height * CGFloat(rows))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true

        return UIGraphicsImageRenderer(size: canvas, format: format).image { ctx in
            background.setFill()
            ctx.fill(CGRect(origin: .zero, size: canvas))

            for (i, original) in images.enumerated() {
                let image = normalizeOrientation(original)
                let row = i / cols, col = i % cols
                let cell = CGRect(x: CGFloat(col) * cellSize.width,
                                  y: CGFloat(row) * cellSize.height,
                                  width: cellSize.width, height: cellSize.height)
                let box = cell.insetBy(dx: 8, dy: 8)

                let w = max(1, image.size.width)
                let h = max(1, image.size.height)
                let ratio = min(box.width / w, box.height / h)
                let draw = CGSize(width: w * ratio, height: h * ratio)
                let origin = CGPoint(x: box.midX - draw.width / 2,
                                     y: box.midY - draw.height / 2)
                image.draw(in: CGRect(origin: origin, size: draw))

                if let labels, i < labels.count {
                    let text = labels[i] as NSString
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 20, weight: .semibold),
                        .foregroundColor: UIColor.white,
                        .backgroundColor: UIColor.black.withAlphaComponent(0.6)
                    ]
                    text.draw(at: CGPoint(x: cell.minX + 12, y: cell.minY + 12), withAttributes: attrs)
                }
            }
        }
    }

    /// 默认两列对比图，角标自动写 "图1"、"图2"……
    static func comparisonImage(_ images: [UIImage]) -> UIImage? {
        stitch(images, columns: 2, labels: images.indices.map { "图\($0 + 1)" })
    }
}
