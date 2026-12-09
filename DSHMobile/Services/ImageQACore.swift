import Foundation
import SwiftUI
import UIKit
import CoreImage

// MARK: - 模型与枚举

/// 回答来源：用于区分匿名 API 结果与本地模板降级结果。
enum ImageQAAnswerSource: String, Codable, Equatable {
    case remote = "remote"
    case local = "local"

    /// 展示用中文标签。
    var label: String {
        switch self {
        case .remote: return "匿名 API"
        case .local: return "本地模板"
        }
    }
}

/// 问答消息的角色。
enum ImageQARole: String, Codable, Equatable {
    case user = "user"
    case assistant = "assistant"
}

/// 单条问答消息。
struct ImageQAMessage: Identifiable, Codable, Equatable {
    var id: UUID
    var role: ImageQARole
    var text: String
    /// 仅助手消息有值，用于标记回答来源。
    var source: ImageQAAnswerSource?
    var createdAt: Date

    init(id: UUID = UUID(),
         role: ImageQARole,
         text: String,
         source: ImageQAAnswerSource? = nil,
         createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.source = source
        self.createdAt = createdAt
    }
}

/// 本地图像分析得到的元数据。
/// 注意：图片本体保存在 Documents 目录，绝不写入 UserDefaults。
struct ImageQAMetadata: Codable, Equatable {
    var width: Int = 0
    var height: Int = 0
    var averageColorHex: String = "#000000"
    var dominantColorHex: String = "#000000"
    /// 归一化到 0...1 的平均亮度。
    var brightness: Double = 0
    /// 归一化到 0...1 的亮度标准差（近似对比度）。
    var contrast: Double = 0
    /// 四段亮度直方图百分比：暗 / 中暗 / 中亮 / 亮。
    var histogramBins: [Int] = [0, 0, 0, 0]
    var histogramSummary: String = ""
    /// 由本地统计拼接而成的图像描述，作为问答上下文。
    var descriptionText: String = ""
    var analyzedAt: Date = Date()
    /// 图片在 Documents/ImageQAImages 下的相对文件名。
    var imageFileName: String?

    /// 亮度档位中文描述。
    var brightnessWord: String {
        if brightness < 0.3 { return "偏暗" }
        if brightness > 0.7 { return "明亮" }
        return "适中"
    }

    /// 对比度档位中文描述。
    var contrastWord: String {
        if contrast < 0.2 { return "较柔和" }
        if contrast > 0.5 { return "层次分明" }
        return "中等"
    }
}

/// 一次「图片 + 元数据 + 问答历史」会话。
struct ImageQASession: Identifiable, Codable {
    var id: UUID
    var metadata: ImageQAMetadata
    var messages: [ImageQAMessage]
    var createdAt: Date

    init(id: UUID = UUID(),
         metadata: ImageQAMetadata = ImageQAMetadata(),
         messages: [ImageQAMessage] = [],
         createdAt: Date = Date()) {
        self.id = id
        self.metadata = metadata
        self.messages = messages
        self.createdAt = createdAt
    }
}

/// 写入 UserDefaults 的完整数据结构（只含元数据与文本，不含图片二进制）。
struct ImageQAStore: Codable {
    var sessions: [ImageQASession] = []
    var activeSessionID: UUID? = nil
}

/// 一次问答的结果。不使用 Result<String, String>（String 不符合 Error）。
struct ImageQAAnswerResult {
    var text: String
    var source: ImageQAAnswerSource
}

// MARK: - 本地图像分析

/// 纯本地图像统计工具：Core Image 求平均色，CoreGraphics 缩略采样求主色/亮度/对比度/直方图。
enum ImageQAAnalyzer {
    /// 图片解码失败时的空元数据。
    static func emptyMetadata() -> ImageQAMetadata {
        return ImageQAMetadata()
    }

    /// 对一张图片执行全部本地统计。
    static func analyze(image: UIImage) -> ImageQAMetadata {
        var result = ImageQAMetadata()
        result.width = Int(image.size.width * image.scale)
        result.height = Int(image.size.height * image.scale)
        result.analyzedAt = Date()

        // 平均色：CIAreaAverage 输出 1x1 图像后读回像素。
        if let ciImage = CIImage(image: image) {
            let context = CIContext(options: nil)
            if let color = averageColor(of: ciImage, context: context) {
                result.averageColorHex = hexString(of: color)
            }
        }

        // 主色 / 亮度 / 对比度 / 直方图：统一在 32x32 缩略采样上计算，口径一致。
        if let pixels = samplePixels(of: image, side: 32) {
            let stats = statistics(from: pixels)
            result.dominantColorHex = stats.dominantHex
            result.brightness = stats.brightness
            result.contrast = stats.contrast
            result.histogramBins = stats.histogramBins
            result.histogramSummary = stats.histogramText
        }

        result.descriptionText = describe(result)
        return result
    }

    /// 根据十六进制色值推断中文色相名（供描述文本与模板回答复用）。
    static func colorName(of hex: String) -> String {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let color = UIColor(red: CGFloat((value >> 16) & 0xFF) / 255.0,
                            green: CGFloat((value >> 8) & 0xFF) / 255.0,
                            blue: CGFloat(value & 0xFF) / 255.0,
                            alpha: 1.0)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightnessValue: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightnessValue, alpha: nil)
        if saturation < 0.12 {
            if brightnessValue < 0.25 { return "深灰黑" }
            if brightnessValue > 0.85 { return "浅灰白" }
            return "灰色"
        }
        let degrees = hue * 360.0
        if degrees < 15 || degrees >= 345 { return "红色" }
        if degrees < 45 { return "橙色" }
        if degrees < 70 { return "黄色" }
        if degrees < 160 { return "绿色" }
        if degrees < 200 { return "青色" }
        if degrees < 255 { return "蓝色" }
        if degrees < 290 { return "紫色" }
        return "粉红色"
    }

    // MARK: 平均色

    private static func averageColor(of image: CIImage, context: CIContext) -> UIColor? {
        guard let filter = CIFilter(name: "CIAreaAverage") else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: image.extent), forKey: "inputExtent")
        guard let output = filter.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(output,
                       toBitmap: &pixel,
                       rowBytes: 4,
                       bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8,
                       colorSpace: nil)
        return UIColor(red: CGFloat(pixel[0]) / 255.0,
                       green: CGFloat(pixel[1]) / 255.0,
                       blue: CGFloat(pixel[2]) / 255.0,
                       alpha: 1.0)
    }

    private static func hexString(of color: UIColor) -> String {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return String(format: "#%02X%02X%02X",
                      min(max(Int(red * 255.0), 0), 255),
                      min(max(Int(green * 255.0), 0), 255),
                      min(max(Int(blue * 255.0), 0), 255))
    }

    // MARK: 缩略采样与统计

    private static func samplePixels(of image: UIImage, side: Int) -> [UInt8]? {
        guard let cgImage = image.cgImage else { return nil }
        let safeSide = max(4, side)
        var pixels = [UInt8](repeating: 0, count: safeSide * safeSide * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: &pixels,
                                      width: safeSide,
                                      height: safeSide,
                                      bitsPerComponent: 8,
                                      bytesPerRow: safeSide * 4,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: safeSide, height: safeSide))
        return pixels
    }

    private static func statistics(from pixels: [UInt8]) -> (dominantHex: String,
                                                              brightness: Double,
                                                              contrast: Double,
                                                              histogramBins: [Int],
                                                              histogramText: String) {
        let count = pixels.count / 4
        // 量化到 4bit/通道作为主色桶，兼顾速度与稳定性。
        var buckets: [Int: (r: Int, g: Int, b: Int, n: Int)] = [:]
        var luminanceSum = 0.0
        var luminanceSquareSum = 0.0
        var histogram = [0, 0, 0, 0]

        for index in 0..<count {
            let red = Int(pixels[index * 4])
            let green = Int(pixels[index * 4 + 1])
            let blue = Int(pixels[index * 4 + 2])
            let key = ((red >> 4) << 8) | ((green >> 4) << 4) | (blue >> 4)
            if var entry = buckets[key] {
                entry.r += red
                entry.g += green
                entry.b += blue
                entry.n += 1
                buckets[key] = entry
            } else {
                buckets[key] = (red, green, blue, 1)
            }

            let luminance = 0.299 * Double(red) + 0.587 * Double(green) + 0.114 * Double(blue)
            luminanceSum += luminance
            luminanceSquareSum += luminance * luminance
            let bin = min(Int(luminance / 64.0), 3)
            histogram[bin] += 1
        }

        let total = Double(max(count, 1))
        let mean = luminanceSum / total
        let variance = max(luminanceSquareSum / total - mean * mean, 0)
        let brightness = min(max(mean / 255.0, 0), 1)
        let contrast = min(max(sqrt(variance) / 128.0, 0), 1)

        var bestKey = -1
        var bestCount = 0
        for (key, entry) in buckets {
            if entry.n > bestCount {
                bestCount = entry.n
                bestKey = key
            }
        }
        var dominantHex = "#000000"
        if bestKey >= 0, let entry = buckets[bestKey], entry.n > 0 {
            dominantHex = String(format: "#%02X%02X%02X",
                                 entry.r / entry.n,
                                 entry.g / entry.n,
                                 entry.b / entry.n)
        }

        let bins = histogram.map { min(max(Int(Double($0) / total * 100.0), 0), 100) }
        let names = ["暗", "中暗", "中亮", "亮"]
        let parts = zip(names, bins).map { "\($0.0) \($0.1)%" }
        return (dominantHex, brightness, contrast, bins, parts.joined(separator: " / "))
    }

    // MARK: 描述文本

    private static func describe(_ metadata: ImageQAMetadata) -> String {
        let tone = colorName(of: metadata.dominantColorHex)
        return "这是一张 \(metadata.width)×\(metadata.height) 像素的图片，整体色调偏\(tone)，"
            + "主色调为 \(metadata.dominantColorHex)，平均色为 \(metadata.averageColorHex)。"
            + "画面亮度约 \(Int(metadata.brightness * 100))%（\(metadata.brightnessWord)），"
            + "对比度约 \(Int(metadata.contrast * 100))%（\(metadata.contrastWord)）。"
            + "亮度直方图分布：\(metadata.histogramSummary)。"
            + "以上结果均由本机 Core Image 与像素统计计算得出，未上传原始图片。"
    }
}

// MARK: - 状态管理

/// 图像问答工作坊核心：图片会话管理、本地分析、匿名 API 问答与本地降级、本地持久化。
class ImageQACore: ObservableObject {
    /// 全部会话（只读对外）。
    @Published private(set) var store: ImageQAStore = ImageQAStore()
    /// 当前图片的内存缓存，避免每次 cell 重建都读磁盘。
    @Published var currentImage: UIImage? = nil
    @Published var isAnalyzing: Bool = false
    @Published var isAnswering: Bool = false
    @Published var statusText: String = ""

    private let storageKey = "ImageQA.Store.v1"
    private let imageFolderName = "ImageQAImages"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(ImageQAStore.self, from: data) {
            self.store = decoded
        }
        refreshCurrentImage()
    }

    // MARK: 计算属性

    /// 当前会话；若记录中的 activeSessionID 失效则回退到第一条。
    var activeSession: ImageQASession? {
        if let id = store.activeSessionID,
           let found = store.sessions.first(where: { $0.id == id }) {
            return found
        }
        return store.sessions.first
    }

    /// 当前图片的元数据。
    var activeMetadata: ImageQAMetadata? {
        return activeSession?.metadata
    }

    /// 当前会话的问答消息。
    var activeMessages: [ImageQAMessage] {
        return activeSession?.messages ?? []
    }

    // MARK: 本地持久化

    /// 将元数据与问答文本写入 UserDefaults（不含图片二进制）。
    private func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// Documents 下的图片目录，不存在时创建。
    private func imageDirectory() -> URL? {
        let fileManager = FileManager.default
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = documents.appendingPathComponent(imageFolderName, isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        }
        return directory
    }

    /// 将图片数据写入 Documents，返回相对文件名。
    @discardableResult
    private func saveImage(_ data: Data) -> String? {
        guard let directory = imageDirectory() else { return nil }
        let fileName = "image-\(UUID().uuidString).jpg"
        let url = directory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    /// 按文件名读取图片数据。
    private func loadImageData(fileName: String?) -> Data? {
        guard let fileName = fileName, let directory = imageDirectory() else { return nil }
        return try? Data(contentsOf: directory.appendingPathComponent(fileName))
    }

    /// 删除指定图片文件。
    private func removeImageFile(fileName: String?) {
        guard let fileName = fileName, let directory = imageDirectory() else { return }
        let url = directory.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 根据当前会话刷新内存图片缓存。
    private func refreshCurrentImage() {
        if let session = activeSession,
           let data = loadImageData(fileName: session.metadata.imageFileName) {
            currentImage = UIImage(data: data)
        } else {
            currentImage = nil
        }
    }

    // MARK: 会话管理

    /// 使用一张新图片创建会话：本地分析 + 图片落盘 + 重置该图问答。
    @discardableResult
    func createSession(with data: Data) -> UUID {
        let metadata: ImageQAMetadata
        if let image = UIImage(data: data) {
            metadata = ImageQAAnalyzer.analyze(image: image)
        } else {
            metadata = ImageQAAnalyzer.emptyMetadata()
        }
        var finalMetadata = metadata
        finalMetadata.imageFileName = saveImage(data)

        let session = ImageQASession(id: UUID(),
                                     metadata: finalMetadata,
                                     messages: [],
                                     createdAt: Date())
        store.sessions.insert(session, at: 0)
        store.activeSessionID = session.id
        refreshCurrentImage()
        statusText = "图像分析完成，已保存本地记录"
        save()
        return session.id
    }

    /// 切换到历史会话。
    func activateSession(id: UUID) {
        store.activeSessionID = id
        refreshCurrentImage()
        save()
    }

    /// 删除会话并清理对应图片文件。
    func deleteSession(id: UUID) {
        if let session = store.sessions.first(where: { $0.id == id }) {
            removeImageFile(fileName: session.metadata.imageFileName)
        }
        store.sessions.removeAll { $0.id == id }
        if store.activeSessionID == id {
            store.activeSessionID = store.sessions.first?.id
        }
        refreshCurrentImage()
        save()
    }

    /// 清空全部记录与图片文件。
    func clearAll() {
        for session in store.sessions {
            removeImageFile(fileName: session.metadata.imageFileName)
        }
        store = ImageQAStore()
        currentImage = nil
        statusText = ""
        save()
    }

    /// 在当前会话中追加消息并持久化。
    private func updateActive(_ change: (inout ImageQASession) -> Void) {
        guard let id = activeSession?.id else { return }
        if let index = store.sessions.firstIndex(where: { $0.id == id }) {
            change(&store.sessions[index])
            save()
        }
    }

    /// 追加用户提问。
    func appendUserMessage(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let message = ImageQAMessage(id: UUID(),
                                     role: .user,
                                     text: clean,
                                     source: nil,
                                     createdAt: Date())
        updateActive { $0.messages.append(message) }
    }

    /// 追加助手回答。
    func appendAssistantMessage(_ text: String, source: ImageQAAnswerSource) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let message = ImageQAMessage(id: UUID(),
                                     role: .assistant,
                                     text: clean,
                                     source: source,
                                     createdAt: Date())
        updateActive { $0.messages.append(message) }
    }

    // MARK: 问答

    /// 就当前图片提问：优先匿名 API，失败时回落到本地模板。
    /// 闭包会逃逸，必须标注 @escaping；所有完成回调均切回主线程。
    func ask(question: String, completion: @escaping (ImageQAAnswerResult) -> Void) {
        let cleanQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = activeMetadata?.descriptionText ?? "暂无本地图像分析结果。"
        let fallback = ImageQAAnswerResult(text: localAnswer(for: cleanQuestion, context: context),
                                           source: .local)

        guard let url = URL(string: "https://api.apisfreellm.com/v1/chat/completions") else {
            DispatchQueue.main.async { completion(fallback) }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer free", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 12

        let systemPrompt = "你是一个严谨的图像问答助手。只能依据下面这份本地图像分析描述回答用户问题；"
            + "描述中没有的信息请明确说明无法从图像统计中判断。\n图像分析：\(context)"
        let body: [String: Any] = [
            "model": "free-ai",
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": cleanQuestion]
            ],
            "temperature": 0.6
        ]

        let httpBody: Data
        do {
            httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
        } catch {
            DispatchQueue.main.async { completion(fallback) }
            return
        }
        request.httpBody = httpBody

        URLSession.shared.dataTask(with: request) { data, _, error in
            if error != nil {
                DispatchQueue.main.async { completion(fallback) }
                return
            }
            guard let data = data else {
                DispatchQueue.main.async { completion(fallback) }
                return
            }

            var dictionary: [String: Any]? = nil
            do {
                let jsonObject = try JSONSerialization.jsonObject(with: data, options: [])
                dictionary = jsonObject as? [String: Any]
            } catch {
                DispatchQueue.main.async { completion(fallback) }
                return
            }

            guard let response = dictionary,
                  let choices = response["choices"] as? [[String: Any]],
                  let firstChoice = choices.first,
                  let message = firstChoice["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                DispatchQueue.main.async { completion(fallback) }
                return
            }
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                DispatchQueue.main.async { completion(fallback) }
                return
            }
            let result = ImageQAAnswerResult(text: trimmed, source: .remote)
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    /// 基于图像统计的本地模板回答，网络失败或无图片时使用。
    func localAnswer(for question: String, context: String) -> String {
        let lowered = question.lowercased()
        let meta = activeMetadata
        let prefix = "【本地模板回答·未调用网络】"

        if lowered.contains("颜色") || lowered.contains("色调") || lowered.contains("主色") {
            let dominant = meta?.dominantColorHex ?? "#000000"
            return prefix + "这张图的主色调为 \(dominant)，平均色为 \(meta?.averageColorHex ?? "未知")，"
                + "整体色调偏\(ImageQAAnalyzer.colorName(of: dominant))。"
        }
        if lowered.contains("亮") || lowered.contains("暗") || lowered.contains("曝光") {
            let value = meta?.brightness ?? 0
            let word = value < 0.3 ? "偏暗" : (value > 0.7 ? "明亮" : "适中")
            return prefix + "图像亮度约为 \(Int(value * 100))%，属于\(word)区间。"
                + "亮度直方图分布：\(meta?.histogramSummary ?? context)。"
        }
        if lowered.contains("尺寸") || lowered.contains("分辨率") || lowered.contains("大小") || lowered.contains("像素") {
            return prefix + "图像尺寸为 \(meta?.width ?? 0) × \(meta?.height ?? 0) 像素。"
        }
        if lowered.contains("对比") || lowered.contains("层次") {
            let value = meta?.contrast ?? 0
            let word = value < 0.2 ? "较柔和" : (value > 0.5 ? "较分明" : "中等")
            return prefix + "图像对比度约为 \(Int(value * 100))%，画面层次\(word)。"
        }
        if lowered.contains("描述") || lowered.contains("什么") || lowered.contains("内容") {
            return prefix + "本地分析结果：\(meta?.descriptionText ?? context)"
        }
        return prefix + "根据本地统计：\(meta?.descriptionText ?? context) "
            + "关于“\(question)”，当前无法从像素统计中进一步判断，以上仅供参考。"
    }
}
