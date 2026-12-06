import Foundation
import UIKit
import UniformTypeIdentifiers

// 把用户从"文件"App 选的任意文件转成内联附件（base64）。
// 图片会按最长边压缩并转 JPEG，避免一张照片把请求撑爆；其它类型原样 base64。
struct FileAttachmentService {

    static let maxBytes = 25 * 1024 * 1024   // 单文件上限 25MB（再大会让请求/内存吃紧）

    static func from(url: URL) async -> (attachment: MediaAttachment?, error: String?) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let name = url.lastPathComponent
        let ext = (name as NSString).pathExtension.lowercased()
        let ut = UTType(filenameExtension: ext)
        let mime = ut?.preferredMIMEType ?? "application/octet-stream"

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return (nil, "读取失败：\(error.localizedDescription)")
        }
        if data.count > maxBytes {
            return (nil, "文件太大（\(data.count / 1024 / 1024)MB），上限 25MB")
        }

        let isImage = ut?.conforms(to: .image) ?? ["jpg", "jpeg", "png", "heic", "gif", "webp", "bmp"].contains(ext)
        let isVideo = ut?.conforms(to: .movie) ?? ["mp4", "mov", "m4v", "avi", "mkv"].contains(ext)
        let isAudio = ut?.conforms(to: .audio) ?? ["mp3", "wav", "m4a", "aac", "flac"].contains(ext)

        var kind: MediaKind = .file
        var payload = data
        var outMime = mime

        if isImage, let img = UIImage(data: data) {
            // 图片压缩：最长边 2048，JPEG 0.7
            payload = compressImage(img) ?? data
            outMime = "image/jpeg"
            kind = .image
        } else if isVideo {
            kind = .video
        } else if isAudio {
            kind = .audio
        }

        let b64 = payload.base64EncodedString()
        let att = MediaAttachment(kind: kind, url: "", base64: b64, mime: outMime, name: name, alt: "")
        return (att, nil)
    }

    private static func compressImage(_ img: UIImage) -> Data? {
        let maxSide: CGFloat = 2048
        let w = img.size.width, h = img.size.height
        let scale = min(1, maxSide / max(w, h))
        let size = CGSize(width: w * scale, height: h * scale)
        UIGraphicsBeginImageContextWithOptions(size, false, 1)
        img.draw(in: CGRect(origin: .zero, size: size))
        let resized = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        guard let r = resized else { return nil }
        return r.jpegData(compressionQuality: 0.7)
    }

    // 供上传给模型用：图片走 data URI，其它类型给一段可读描述（含 base64）
    static func multimodalContent(text: String, attachments: [MediaAttachment]) -> Any {
        if attachments.isEmpty { return text }
        var parts: [[String: Any]] = [["type": "text", "text": text]]
        for a in attachments {
            if a.kind == .image && !a.base64.isEmpty {
                let url = "data:\(a.mime.isEmpty ? "image/jpeg" : a.mime);base64,\(a.base64)"
                parts.append(["type": "image_url", "image_url": ["url": url, "detail": "auto"]])
            } else if !a.base64.isEmpty {
                // 非图片文件：模型大多不支持二进制，给 base64 让它自己判断（截断防撑爆）
                let cap = 200_000
                let b = a.base64.count > cap ? String(a.base64.prefix(cap)) + "…(已截断)" : a.base64
                parts.append(["type": "text", "text": "\n[附件 \(a.name) · \(a.mime)]\n\(b)"])
            }
        }
        return parts
    }
}
