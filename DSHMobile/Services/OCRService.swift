import Foundation
import Vision
import UIKit

// 本地 OCR：从图片里识别文字，喂给纯文本模型（无需权限、全本地）
enum OCRService {
    // 从 UIImage 识别文字
    static func recognize(textFrom image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "" }
        return await withCheckedContinuation { cont in
            let request = VNRecognizeTextRequest { req, _ in
                guard let observations = req.results as? [VNRecognizedTextObservation] else {
                    cont.resume(returning: ""); return
                }
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                cont.resume(returning: lines.joined(separator: "\n"))
            }
            // 中文+英文，准确率优先
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            try? handler.perform([request])
        }
    }

    // 从本地文件 URL 识别
    static func recognize(textFromURL url: URL) async -> String {
        guard let img = UIImage(contentsOfFile: url.path) else { return "" }
        return await recognize(textFrom: img)
    }

    // 从 data URI / base64 图片识别
    static func recognize(base64: String) async -> String {
        guard let d = Data(base64Encoded: stripDataURI(base64)),
              let img = UIImage(data: d) else { return "" }
        return await recognize(textFrom: img)
    }

    private static func stripDataURI(_ s: String) -> String {
        if let i = s.range(of: ",") { return String(s[i.upperBound...]) }
        return s
    }
}
