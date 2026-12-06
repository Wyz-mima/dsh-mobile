import Foundation

// 通用生成服务：调图像/视频/音频模型（OpenAI 兼容 + 常见变体），返回媒体附件或二进制
struct GenerationService {

    struct Result {
        var attachments: [MediaAttachment] = []
        var text: String = ""
        var error: String? = nil
    }

    // 调用自定义生成端点
    static func generate(prompt: String, endpoint: CustomEndpoint) async -> Result {
        guard let url = URL(string: endpoint.fullURL) else { return Result(error: "URL 无效：\(endpoint.fullURL)") }

        var body: [String: Any]
        switch endpoint.kind {
        case .image:
            body = ["model": endpoint.model.isEmpty ? "dall-e-3" : endpoint.model,
                    "prompt": prompt, "n": 1, "response_format": "url"]
        case .video:
            body = ["model": endpoint.model.isEmpty ? "sora-1" : endpoint.model, "prompt": prompt]
        case .audio:
            body = ["model": endpoint.model.isEmpty ? "tts-1" : endpoint.model,
                    "input": prompt, "voice": "alloy", "response_format": "mp3"]
        case .whisper:
            return Result(error: "语音识别需上传文件，请用文件插件")
        case .embedding:
            body = ["model": endpoint.model, "input": prompt]
        case .chat:
            body = ["model": endpoint.model, "messages": [["role": "user", "content": prompt]], "stream": false]
        }

        // 合并用户额外字段
        if !endpoint.extraBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let d = endpoint.extraBody.data(using: .utf8),
           let extra = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            for (k, v) in extra { body[k] = v }
        }

        guard let json = try? JSONSerialization.data(withJSONObject: body) else { return Result(error: "请求体序列化失败") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !endpoint.apiKey.isEmpty { req.setValue("Bearer \(endpoint.apiKey)", forHTTPHeaderField: "Authorization") }
        req.httpBody = json
        req.timeoutInterval = 300  // 视频生成可能很慢

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                let msg = String(data: data, encoding: .utf8)?.prefix(300) ?? ""
                return Result(error: "HTTP \(http.statusCode) \(msg)")
            }

            // 音频接口常直接返回二进制
            let ctype = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
            if endpoint.kind == .audio && (!ctype.contains("json") || ctype.contains("audio")) {
                let mime = ctype.isEmpty ? "audio/mpeg" : ctype
                let b64 = data.base64EncodedString()
                return Result(attachments: [MediaAttachment(kind: .audio, base64: b64, mime: mime, alt: "语音合成")])
            }

            // JSON 响应：递归找 url / b64，同时保留文本
            var result = Result()
            if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                result.attachments = MediaDetector.detect(fromJSON: obj)
                if let choices = obj["choices"] as? [[String: Any]],
                   let msg = choices.first?["message"] as? [String: Any],
                   let content = msg["content"] as? String {
                    result.text = content
                    result.attachments += MediaDetector.detect(from: content)
                }
                if result.attachments.isEmpty, let s = obj["output"] as? String {
                    result.text = s
                    result.attachments = MediaDetector.detect(from: s)
                }
                // 强制兜底：生成端点的产物类型已知，从 JSON 递归找第一个 http/data URL，
                // 即使无扩展名无关键词也按端点类型渲染，避免"显示了但看不了"。
                if result.attachments.isEmpty {
                    let forcedKind: MediaKind = endpoint.kind == .video ? .video
                        : (endpoint.kind == .audio ? .audio : (endpoint.kind == .image ? .image : .file))
                    if let anyURL = firstURL(in: obj), !anyURL.isEmpty {
                        result.attachments = [MediaAttachment(kind: forcedKind, url: anyURL, alt: "\(endpoint.name)产物")]
                    } else if let b64 = firstBase64(in: obj), b64.count > 64 {
                        result.attachments = [MediaAttachment(kind: forcedKind, base64: b64, mime: mimeFor(forcedKind), alt: "\(endpoint.name)产物")]
                    }
                }
                if result.attachments.isEmpty, result.text.isEmpty {
                    result.text = String(String(data: data, encoding: .utf8)?.prefix(2000) ?? "（已生成，但无法识别产物格式）")
                }
            } else {
                // 非 JSON 二进制兜底
                let b64 = data.base64EncodedString()
                if !b64.isEmpty {
                    let kind: MediaKind = endpoint.kind == .video ? .video : (endpoint.kind == .image ? .image : .audio)
                    result.attachments = [MediaAttachment(kind: kind, base64: b64, mime: "application/octet-stream")]
                }
            }
            return result
        } catch {
            return Result(error: "网络错误：\(error.localizedDescription)")
        }
    }

    // 递归找第一个 http(s)/data URL 字符串
    private static func firstURL(in value: Any, depth: Int = 0) -> String? {
        guard depth < 12 else { return nil }
        if let s = value as? String {
            if s.hasPrefix("http://") || s.hasPrefix("https://") || s.hasPrefix("data:") { return s }
            return nil
        }
        if let dict = value as? [String: Any] {
            for k in ["url", "image_url", "video_url", "audio_url", "output", "href", "download_url", "file_url", "link"] {
                if let s = dict[k] as? String, s.hasPrefix("http") || s.hasPrefix("data:") { return s }
            }
            for (_, v) in dict { if let u = firstURL(in: v, depth: depth + 1) { return u } }
        } else if let arr = value as? [Any] {
            for v in arr { if let u = firstURL(in: v, depth: depth + 1) { return u } }
        }
        return nil
    }

    private static func firstBase64(in value: Any, depth: Int = 0) -> String? {
        guard depth < 12 else { return nil }
        if let dict = value as? [String: Any] {
            for k in ["b64_json", "base64", "image_b64", "data", "video_b64"] {
                if let s = dict[k] as? String, s.count > 64, !s.hasPrefix("http") { return s }
            }
            for (_, v) in dict { if let b = firstBase64(in: v, depth: depth + 1) { return b } }
        } else if let arr = value as? [Any] {
            for v in arr { if let b = firstBase64(in: v, depth: depth + 1) { return b } }
        }
        return nil
    }

    private static func mimeFor(_ kind: MediaKind) -> String {
        switch kind {
        case .image: return "image/png"
        case .video: return "video/mp4"
        case .audio: return "audio/mpeg"
        case .file: return "application/octet-stream"
        }
    }
}
