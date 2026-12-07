import Foundation
import SwiftUI
import UIKit
import PhotosUI

// MARK: - 图生图 / 图片编辑（独立功能包，不改动工程原文件）
// 复用：CustomEndpoint（kind = .image，path 可指向 /images/edits）+ MediaAttachment + MediaDetector + ImageUtils。
// 兼容 OpenAI /images/edits（multipart）及多数自建绘图服务；产物统一回写为 image 附件。

enum ImageEditService {

    struct Result {
        var attachments: [MediaAttachment] = []
        var text: String = ""
        var error: String? = nil
    }

    struct ReferenceImage {
        var data: Data
        var name: String
        var mime: String
    }

    /// imageField 默认 "image[]"（gpt-image-1 多图）；单图服务可在接入处传 "image"。
    static func edit(prompt: String,
                     references: [ReferenceImage],
                     endpoint: CustomEndpoint,
                     imageField: String = "image[]") async -> Result {
        guard let url = URL(string: endpoint.fullURL) else {
            return Result(error: "URL 无效：\(endpoint.fullURL)")
        }
        guard !references.isEmpty else { return Result(error: "请至少添加一张参考图") }

        let boundary = "----DSHEdit\(UUID().uuidString)"
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }

        field("model", endpoint.model.isEmpty ? "gpt-image-1" : endpoint.model)
        field("prompt", prompt)
        field("n", "1")

        // 把 endpoint.extraBody 的标量字段合并进 multipart（size / quality / style 等）
        if !endpoint.extraBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let d = endpoint.extraBody.data(using: .utf8),
           let extra = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            for (k, v) in extra {
                if let s = v as? String {
                    field(k, s)
                } else if let n = v as? NSNumber {
                    // JSON 布尔桥接为 char，区分 true/false 与 1/0
                    let isBool = String(cString: n.objCType) == "c"
                    field(k, isBool ? (n.boolValue ? "true" : "false") : n.stringValue)
                } else if let json = try? JSONSerialization.data(withJSONObject: v),
                          let s = String(data: json, encoding: .utf8) {
                    field(k, s)
                }
            }
        }

        for ref in references {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(imageField)\"; filename=\"\(ref.name)\"\r\n".utf8))
            body.append(Data("Content-Type: \(ref.mime)\r\n\r\n".utf8))
            body.append(ref.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !endpoint.apiKey.isEmpty { req.setValue("Bearer \(endpoint.apiKey)", forHTTPHeaderField: "Authorization") }
        req.httpBody = body
        req.timeoutInterval = 300

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                let msg = String(data: data, encoding: .utf8)?.prefix(300) ?? ""
                return Result(error: "HTTP \(http.statusCode) \(msg)")
            }
            // 部分服务直接返回图片二进制
            let ctype = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
            if !ctype.contains("json"), !data.isEmpty {
                let mime = ctype.isEmpty ? "image/png" : ctype
                return Result(attachments: [MediaAttachment(kind: .image,
                                                            base64: data.base64EncodedString(),
                                                            mime: mime, alt: "编辑结果")])
            }
            var result = Result()
            if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                result.attachments = MediaDetector.detect(fromJSON: obj)
                if result.attachments.isEmpty, let u = firstURL(in: obj), !u.isEmpty {
                    result.attachments = [MediaAttachment(kind: .image, url: u, alt: "编辑结果")]
                } else if result.attachments.isEmpty, let b64 = firstBase64(in: obj), b64.count > 64 {
                    result.attachments = [MediaAttachment(kind: .image, base64: b64,
                                                          mime: "image/png", alt: "编辑结果")]
                }
                if let choices = obj["choices"] as? [[String: Any]],
                   let msg = choices.first?["message"] as? [String: Any],
                   let text = msg["content"] as? String { result.text = text }
                if result.attachments.isEmpty && result.text.isEmpty {
                    result.text = String(String(data: data, encoding: .utf8)?.prefix(1000) ?? "（已生成，无法识别图片）")
                }
            }
            return result
        } catch {
            return Result(error: "网络错误：\(error.localizedDescription)")
        }
    }

    private static func firstURL(in value: Any, depth: Int = 0) -> String? {
        guard depth < 12 else { return nil }
        if let s = value as? String {
            return (s.hasPrefix("http://") || s.hasPrefix("https://") || s.hasPrefix("data:")) ? s : nil
        }
        if let dict = value as? [String: Any] {
            for k in ["url", "image_url", "output", "href", "download_url", "b64_json"] {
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
            for k in ["b64_json", "base64", "image_b64", "data"] {
                if let s = dict[k] as? String, s.count > 64, !s.hasPrefix("http") { return s }
            }
            for (_, v) in dict { if let b = firstBase64(in: v, depth: depth + 1) { return b } }
        } else if let arr = value as? [Any] {
            for v in arr { if let b = firstBase64(in: v, depth: depth + 1) { return b } }
        }
        return nil
    }
}

// MARK: - ViewModel（主线程隔离：网络 await 返回后仍在 MainActor 更新 UI）

@MainActor
final class ImageEditViewModel: ObservableObject {
    @Published var prompt = ""
    @Published var references: [ImageEditService.ReferenceImage] = []
    @Published var isBusy = false
    @Published var errorMessage = ""
    @Published var result: ImageEditService.Result?

    var canSubmit: Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !references.isEmpty && !isBusy
    }

    func addUIImage(_ image: UIImage) {
        // 复用 ImageUtils 做下采样 + 压缩，避免大图撑爆 multipart
        let data = ImageUtils.compress(image, toMaxKB: 1024) ?? Data()
        guard !data.isEmpty else { errorMessage = "图片压缩失败"; return }
        errorMessage = ""
        references.append(ImageEditService.ReferenceImage(
            data: data, name: "参考图-\(references.count + 1).jpg", mime: "image/jpeg"))
    }

    func remove(at index: Int) {
        guard references.indices.contains(index) else { return }
        references.remove(at: index)
    }

    func submit(endpoint: CustomEndpoint, imageField: String = "image[]") async {
        guard endpoint.kind == .image else { errorMessage = "请选择绘图（image）端点"; return }
        guard canSubmit else { return }
        isBusy = true; errorMessage = ""; result = nil
        defer { isBusy = false }
        let r = await ImageEditService.edit(prompt: prompt, references: references,
                                            endpoint: endpoint, imageField: imageField)
        if let e = r.error { errorMessage = e } else { result = r }
    }
}

// MARK: - View

struct ImageEditView: View {
    let endpoints: [CustomEndpoint]
    let onComplete: ([MediaAttachment]) -> Void
    var imageField: String = "image[]"   // 单图服务（dall-e-2 / 多数国产接口）传 "image"
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ImageEditViewModel()
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var endpointID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section("参考图（最多 4 张）") {
                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 4, matching: .images) {
                        Label("从相册选择参考图", systemImage: "photo.on.rectangle.angled")
                    }
                    if !model.references.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(model.references.indices, id: \.self) { i in
                                    if let img = UIImage(data: model.references[i].data) {
                                        Image(uiImage: img).resizable().scaledToFill()
                                            .frame(width: 72, height: 72).clipped().cornerRadius(8)
                                            .overlay(alignment: .topTrailing) {
                                                Button { model.remove(at: i) } label: {
                                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                                                }.buttonStyle(.plain)
                                            }
                                    }
                                }
                            }
                        }
                    }
                }
                Section("提示词") {
                    TextEditor(text: $model.prompt).frame(minHeight: 90)
                }
                Section("绘图端点") {
                    if endpoints.isEmpty {
                        Text("没有可用的绘图端点。请先在「能力」里添加 image 端点，并把路径改成 /images/edits。")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Picker("端点", selection: $endpointID) {
                            ForEach(endpoints) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                }
                if !model.errorMessage.isEmpty {
                    Section { Text(model.errorMessage).font(.caption).foregroundStyle(.red) }
                }
                if let r = model.result, !r.attachments.isEmpty {
                    Section("生成结果") {
                        ForEach(r.attachments) { att in MediaAttachmentView(att: att) }
                    }
                }
            }
            .navigationTitle("图生图 / 图片编辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        guard let ep = endpoints.first(where: { $0.id == endpointID }) else { return }
                        Task {
                            await model.submit(endpoint: ep, imageField: imageField)
                            let atts = model.result?.attachments ?? []
                            if !atts.isEmpty { onComplete(atts) }
                        }
                    } label: {
                        if model.isBusy { ProgressView().scaleEffect(0.7) } else { Text("生成") }
                    }.disabled(!model.canSubmit || endpointID == nil)
                }
            }
            // 只依赖 String 数组判断变化，避免 PhotosPickerItem 的 Equatable 版本差异
            .onChange(of: pickerItems.map(\.itemIdentifier)) { _, _ in
                Task { @MainActor in
                    let items = pickerItems
                    pickerItems = []
                    for item in items {
                        guard let data = try? await item.loadTransferable(type: Data.self),
                              let img = UIImage(data: data) else { continue }
                        model.addUIImage(img)
                    }
                }
            }
        }
    }
}
