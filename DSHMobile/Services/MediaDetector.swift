import Foundation

// 从文本 / API 响应里自动识别媒体（图片/视频/音频），供前端直接渲染
struct MediaDetector {

    private static let imageExt = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "avif", "svg"]
    private static let videoExt = ["mp4", "mov", "m4v", "webm", "avi", "mkv"]
    private static let audioExt = ["mp3", "wav", "m4a", "aac", "ogg", "flac", "aiff"]

    // 从任意文本里扫描媒体：markdown 图片、裸链、data URI
    static func detect(from text: String) -> [MediaAttachment] {
        var found: [MediaAttachment] = []
        var seen = Set<String>()

        // 1) data URI（内联 base64）
        let dataPattern = #"data:(image|video|audio)/([a-zA-Z0-9.+-]+);base64,([A-Za-z0-9+/=\s]+)"#
        for m in matches(dataPattern, in: text) {
            let full = m[0]; let top = m[1]; let sub = m[2]; let b64 = m[3].filter { !$0.isWhitespace }
            guard !seen.contains(full), b64.count > 64 else { continue }
            seen.insert(full)
            let kind: MediaKind = top == "image" ? .image : (top == "video" ? .video : .audio)
            found.append(MediaAttachment(kind: kind, base64: b64, mime: "\(top)/\(sub)", alt: "内联\(kind.label)"))
        }

        // 2) markdown 图片 ![alt](url)
        let mdPattern = #"!\[([^\]]*)\]\((https?://[^)\s]+|data:[^)\s]+)\)"#
        for m in matches(mdPattern, in: text) {
            let alt = m[1]; let url = m[2]
            guard !seen.contains(url) else { continue }
            seen.insert(url)
            if url.hasPrefix("data:") {
                if let parsed = parseDataURI(url) { found.append(parsed) }
            } else {
                found.append(MediaAttachment(kind: kind(for: url) ?? .image, url: url, alt: alt))
            }
        }

        // 3) markdown 视频/音频链接 [文字](url) —— 按扩展名判定
        let linkPattern = #"\[([^\]]*)\]\((https?://[^)\s]+)\)"#
        for m in matches(linkPattern, in: text) {
            let url = m[2]
            guard !seen.contains(url), let k = kind(for: url) else { continue }
            seen.insert(url)
            found.append(MediaAttachment(kind: k, url: url, alt: m[1]))
        }

        // 4) 裸链接（带扩展名）
        let barePattern = #"(?<![\]"'])(https?://[^\s<>"')\]]+\.(?:png|jpg|jpeg|gif|webp|heic|avif|mp4|mov|m4v|webm|mp3|wav|m4a|aac|ogg)(?:\?[^\s<>"')\]]*)?)"#
        for m in matches(barePattern, in: text, options: .caseInsensitive) {
            let url = m[1]
            guard !seen.contains(url), let k = kind(for: url) else { continue }
            seen.insert(url)
            found.append(MediaAttachment(kind: k, url: url))
        }

        // 5) 裸链接兜底：无扩展名但路径含 /image(s)/ /video(s)/ /audio/ 等关键词
        let genericPattern = #"(?<![\]"'])(https?://[^\s<>"')\]]+)"#
        for m in matches(genericPattern, in: text) {
            var url = m[1]
            while url.hasSuffix(".") || url.hasSuffix(",") { url.removeLast() }
            guard !seen.contains(url), let k = kind(for: url) else { continue }
            seen.insert(url)
            found.append(MediaAttachment(kind: k, url: url))
        }

        return found
    }

    // 从生成类 API 的 JSON 响应递归提取 url / b64_json
    static func detect(fromJSON json: [String: Any]) -> [MediaAttachment] {
        var found: [MediaAttachment] = []
        var seen = Set<String>()
        walk(json, into: &found, seen: &seen, depth: 0)
        return found
    }

    private static func walk(_ value: Any, into found: inout [MediaAttachment], seen: inout Set<String>, depth: Int) {
        guard depth < 12 else { return }
        if let dict = value as? [String: Any] {
            // 常见字段
            let urlKeys = ["url", "image_url", "video_url", "audio_url", "output", "href", "download_url"]
            let b64Keys = ["b64_json", "base64", "image_b64"]
            for k in urlKeys {
                if let s = dict[k] as? String, isMediaString(s), !seen.contains(s) {
                    seen.insert(s)
                    found.append(attachment(from: s, hint: dict))
                }
            }
            for k in b64Keys {
                if let s = dict[k] as? String, s.count > 64, !seen.contains(s) {
                    seen.insert(s)
                    let mime = (dict["mime"] as? String) ?? ""
                    found.append(MediaAttachment(kind: guessKind(mime: mime, url: ""), base64: s, mime: mime))
                }
            }
            // url 可能是数组里嵌套
            for (_, v) in dict { walk(v, into: &found, seen: &seen, depth: depth + 1) }
        } else if let arr = value as? [Any] {
            for v in arr { walk(v, into: &found, seen: &seen, depth: depth + 1) }
        }
    }

    private static func attachment(from s: String, hint: [String: Any]) -> MediaAttachment {
        if s.hasPrefix("data:") {
            if let p = parseDataURI(s) { return p }
            return MediaAttachment(kind: .image, url: s)
        }
        var kind = kind(for: s) ?? guessKind(mime: hint["mime"] as? String ?? "", url: s)
        if let k = hint["kind"] as? String, let mk = MediaKind(rawValue: k) { kind = mk }
        return MediaAttachment(kind: kind, url: s, alt: hint["alt"] as? String ?? "")
    }

    private static func guessKind(mime: String, url: String) -> MediaKind {
        if mime.hasPrefix("image") || url.hasSuffix(".png") { return .image }
        if mime.hasPrefix("video") { return .video }
        if mime.hasPrefix("audio") { return .audio }
        return kind(for: url) ?? .image
    }

    private static func isMediaString(_ s: String) -> Bool {
        if s.hasPrefix("data:image") || s.hasPrefix("data:video") || s.hasPrefix("data:audio") { return true }
        return kind(for: s) != nil
    }

    private static func kind(for url: String) -> MediaKind? {
        let lower = url.lowercased()
        let cleaned = lower.components(separatedBy: "?").first ?? lower
        if imageExt.contains(where: { cleaned.hasSuffix("." + $0) }) { return .image }
        if videoExt.contains(where: { cleaned.hasSuffix("." + $0) }) { return .video }
        if audioExt.contains(where: { cleaned.hasSuffix("." + $0) }) { return .audio }
        // 无扩展名但路径含关键词
        if lower.contains("/image/") || lower.contains("/images/") { return .image }
        if lower.contains("/video/") || lower.contains("/videos/") { return .video }
        if lower.contains("/audio/") { return .audio }
        return nil
    }

    private static func parseDataURI(_ s: String) -> MediaAttachment? {
        guard s.hasPrefix("data:"), let comma = s.firstIndex(of: ",") else { return nil }
        let head = String(s[s.index(s.startIndex, offsetBy: 5)..<comma])
        let b64 = String(s[s.index(after: comma)...])
        let parts = head.split(separator: ";")
        guard let mimeFull = parts.first else { return nil }
        let mime = String(mimeFull)
        let top = mime.split(separator: "/").first.map(String.init) ?? "image"
        let kind: MediaKind = top == "video" ? .video : (top == "audio" ? .audio : .image)
        return MediaAttachment(kind: kind, base64: b64, mime: mime, alt: "内联\(kind.label)")
    }

    private static func matches(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        return re.matches(in: text, options: [], range: range).map { result in
            (0..<result.numberOfRanges).compactMap { i -> String? in
                let r = result.range(at: i)
                guard r.location != NSNotFound else { return nil }
                return ns.substring(with: r)
            }
        }
    }
}
