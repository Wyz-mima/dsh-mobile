import Foundation
import SwiftUI
import UIKit
import AVFoundation
import PhotosUI
import CoreMedia
import CoreGraphics
import QuartzCore

// MARK: - 时间格式工具

/// 视频剪辑工作台的时间换算工具：所有时间统一用秒（Double）表示。
enum VideoCutTime {
    /// 把秒数限制在 [0, upperBound] 区间内，非有限值按 0 处理。
    static func clamp(_ value: Double, upperBound: Double) -> Double {
        let upper = max(0, upperBound)
        let safe = value.isFinite ? value : 0
        return min(max(safe, 0), upper)
    }

    /// 格式化为 mm:ss 或 hh:mm:ss（不含小数）。
    static func format(_ seconds: Double) -> String {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        let total = Int(safe)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    /// 格式化为带一位小数的秒数，便于剪辑点精调展示。
    static func precise(_ seconds: Double) -> String {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        return String(format: "%.1f s", safe)
    }
}

// MARK: - 错误类型

/// 本地加载错误。不使用 Result<_, String>（String 不 conforms Error）。
enum VideoCutStudioError: Error, LocalizedError {
    case emptyData
    case fileUnavailable
    case noVideoTrack
    case metadataUnavailable

    var errorDescription: String? {
        switch self {
        case .emptyData: return "所选视频内容为空，无法读取"
        case .fileUnavailable: return "无法创建临时视频文件"
        case .noVideoTrack: return "该素材中没有视频轨道"
        case .metadataUnavailable: return "视频元信息读取失败"
        }
    }
}

// MARK: - 数据模型

/// 视频基础元信息（可持久化；缩略图本体以 JPEG 文件形式存放于 Documents，不塞进 UserDefaults）。
struct VideoCutMeta: Identifiable, Codable, Equatable {
    var id: UUID
    var displayName: String
    /// 时长（秒）。
    var durationSeconds: Double
    /// 原始像素宽。
    var widthPixels: Int
    /// 原始像素高。
    var heightPixels: Int
    /// 标称帧率。
    var frameRate: Double
    /// 方向描述（由 preferredTransform 推导）。
    var orientationText: String
    /// Documents/VideoCutStudioThumbnails 下的缩略图文件名。
    var thumbnailFileName: String?
    var createdAt: Date

    init(id: UUID = UUID(),
         displayName: String = "未命名视频",
         durationSeconds: Double = 0,
         widthPixels: Int = 0,
         heightPixels: Int = 0,
         frameRate: Double = 0,
         orientationText: String = "未知",
         thumbnailFileName: String? = nil,
         createdAt: Date = Date()) {
        self.id = id
        self.displayName = displayName
        self.durationSeconds = durationSeconds
        self.widthPixels = widthPixels
        self.heightPixels = heightPixels
        self.frameRate = frameRate
        self.orientationText = orientationText
        self.thumbnailFileName = thumbnailFileName
        self.createdAt = createdAt
    }

    /// 分辨率文案。
    var resolutionText: String {
        return "\(widthPixels) × \(heightPixels)"
    }

    /// 帧率文案。
    var frameRateText: String {
        return String(format: "%.2f fps", frameRate)
    }

    /// 时长文案。
    var durationText: String {
        return VideoCutTime.format(durationSeconds)
    }
}

/// 剪辑点：时间轴上的一个标记（用于分割区间）。
struct VideoCutMarker: Identifiable, Codable, Equatable {
    var id: UUID
    var timeSeconds: Double
    var label: String

    init(id: UUID = UUID(), timeSeconds: Double = 0, label: String = "") {
        self.id = id
        self.timeSeconds = timeSeconds
        self.label = label
    }

    /// 标记时间文案。
    var timeText: String {
        return VideoCutTime.format(timeSeconds) + " (" + VideoCutTime.precise(timeSeconds) + ")"
    }
}

/// 裁剪区间：一段保留或舍弃的时间范围。
struct VideoCutSegment: Identifiable, Codable, Equatable {
    var id: UUID
    var startSeconds: Double
    var endSeconds: Double
    var title: String
    /// 是否纳入最终成片（用于统计总时长）。
    var isIncluded: Bool

    init(id: UUID = UUID(),
         startSeconds: Double = 0,
         endSeconds: Double = 0,
         title: String = "",
         isIncluded: Bool = true) {
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.title = title
        self.isIncluded = isIncluded
    }

    /// 区间时长（秒）。
    var durationSeconds: Double {
        return max(0, endSeconds - startSeconds)
    }

    /// 起止范围文案。
    var rangeText: String {
        return VideoCutTime.format(startSeconds) + " → " + VideoCutTime.format(endSeconds)
    }
}

/// 一次性写入 UserDefaults 的完整数据（Codable）。
struct VideoCutStore: Codable {
    var meta: VideoCutMeta? = nil
    var markers: [VideoCutMarker] = []
    var segments: [VideoCutSegment] = []
}

// MARK: - 状态管理

/// 视频剪辑工作台核心：
/// 负责从 PhotosPickerItem 异步读取视频、用 AVFoundation 提取元信息与缩略图、
/// 管理剪辑点与裁剪区间，并把元信息和剪辑方案持久化到本地。
class VideoCutStudioCore: ObservableObject {
    /// 当前视频元信息。
    @Published private(set) var meta: VideoCutMeta? = nil
    /// 剪辑点（按时间升序）。
    @Published private(set) var markers: [VideoCutMarker] = []
    /// 裁剪区间（按起点升序）。
    @Published private(set) var segments: [VideoCutSegment] = []
    /// 从视频中抽取的缩略图（不参与 Codable，单独存文件）。
    @Published private(set) var thumbnail: UIImage? = nil
    /// 是否正在异步分析视频。
    @Published private(set) var isLoading = false
    /// 面向用户的状态 / 降级提示。
    @Published private(set) var statusMessage = ""

    private let storageKey = "VideoCutStudio.Store.v1"
    private let thumbnailFolderName = "VideoCutStudioThumbnails"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(VideoCutStore.self, from: data) {
            self.meta = decoded.meta
            self.markers = decoded.markers
            self.segments = decoded.segments
            self.thumbnail = VideoCutStudioCore.readThumbnail(named: decoded.meta?.thumbnailFileName)
        }
    }

    // MARK: 本地持久化

    /// 将当前元信息与剪辑方案写入 UserDefaults（保守处理：编码失败直接跳过）。
    private func saveStore() {
        var store = VideoCutStore()
        store.meta = meta
        store.markers = markers
        store.segments = segments
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    /// Documents 下的缩略图目录（不存在则创建，失败返回 nil）。
    private static func thumbnailDirectoryURL() -> URL? {
        let fileManager = FileManager.default
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = documents.appendingPathComponent("VideoCutStudioThumbnails", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory,
                                             withIntermediateDirectories: true,
                                             attributes: nil)
        }
        return directory
    }

    /// 保存缩略图为 JPEG 文件，返回是否成功。
    @discardableResult
    private static func saveThumbnail(_ image: UIImage, fileName: String) -> Bool {
        guard let data = image.jpegData(compressionQuality: 0.7),
              let directory = thumbnailDirectoryURL() else { return false }
        let url = directory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// 从 Documents 读取缩略图，失败返回 nil（降级为占位图）。
    private static func readThumbnail(named fileName: String?) -> UIImage? {
        guard let fileName = fileName, let directory = thumbnailDirectoryURL() else { return nil }
        let url = directory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    /// 删除指定缩略图文件。
    private static func deleteThumbnail(named fileName: String?) {
        guard let fileName = fileName, let directory = thumbnailDirectoryURL() else { return }
        let url = directory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: 视频载入

    /// 从 PhotosPickerItem 异步载入视频并生成元信息。
    /// 全部 @Published 写入都通过 MainActor 切回主线程；任何异常都走本地降级。
    func loadVideo(from item: PhotosPickerItem) async {
        await MainActor.run {
            self.isLoading = true
            self.statusMessage = "正在读取所选视频..."
        }

        do {
            // 异步读取视频数据；失败或为空时抛出自定义错误。
            guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
                throw VideoCutStudioError.emptyData
            }
            let result = try await VideoCutStudioCore.buildResult(from: data)

            let fileName = result.meta.id.uuidString + ".jpg"
            if let image = result.thumbnail {
                VideoCutStudioCore.saveThumbnail(image, fileName: fileName)
            }
            var finalMeta = result.meta
            finalMeta.thumbnailFileName = result.thumbnail == nil ? nil : fileName

            await MainActor.run {
                self.meta = finalMeta
                // 换视频后，旧的剪辑点与区间不再适用，重置为空。
                self.markers = []
                self.segments = []
                self.thumbnail = result.thumbnail
                self.isLoading = false
                self.statusMessage = "已载入 \(finalMeta.durationText) 视频；可开始标记剪辑点。"
                self.saveStore()
            }
        } catch let error as VideoCutStudioError {
            await MainActor.run {
                self.isLoading = false
                self.statusMessage = error.errorDescription ?? "视频载入失败"
            }
        } catch {
            await MainActor.run {
                self.isLoading = false
                self.statusMessage = "视频载入失败：\(error.localizedDescription)"
            }
        }
    }

    /// 异步构建元信息与缩略图。AVAsset 的异步 load 在其内部队列完成，不阻塞 UI。
    private static func buildResult(from data: Data) async throws -> (meta: VideoCutMeta, thumbnail: UIImage?) {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vcs_" + UUID().uuidString + ".mov")
        do {
            try data.write(to: tempURL, options: .atomic)
        } catch {
            throw VideoCutStudioError.fileUnavailable
        }
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let asset = AVAsset(url: tempURL)
        let duration: CMTime
        let tracks: [AVAssetTrack]
        do {
            duration = try await asset.load(.duration)
            tracks = try await asset.load(.tracks)
        } catch {
            throw VideoCutStudioError.metadataUnavailable
        }

        guard let videoTrack = tracks.first(where: { $0.mediaType == .video }) else {
            throw VideoCutStudioError.noVideoTrack
        }

        // 分辨率 / 帧率 / 方向逐项降级：单项失败不影响其余信息展示。
        var naturalSize = CGSize.zero
        var frameRate: Double = 0
        var transform = CGAffineTransform.identity
        do {
            naturalSize = try await videoTrack.load(.naturalSize)
            let nominal = try await videoTrack.load(.nominalFrameRate)
            frameRate = Double(nominal)
            transform = try await asset.load(.preferredTransform)
        } catch {
            // 保守降级：保留默认值 0 / identity。
        }

        let seconds = duration.seconds.isFinite ? max(0, duration.seconds) : 0
        let meta = VideoCutMeta(displayName: "已选视频 \(VideoCutTime.format(seconds))",
                                durationSeconds: seconds,
                                widthPixels: max(0, Int(naturalSize.width.rounded())),
                                heightPixels: max(0, Int(naturalSize.height.rounded())),
                                frameRate: frameRate,
                                orientationText: orientationText(from: transform))

        // 缩略图失败不抛错，界面以占位图降级。
        let thumbnail = makeThumbnail(from: asset, durationSeconds: seconds)
        return (meta, thumbnail)
    }

    /// 抽取一帧生成缩略图：CGImage → UIImage。
    private static func makeThumbnail(from asset: AVAsset, durationSeconds: Double) -> UIImage? {
        guard durationSeconds > 0 else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        let atSeconds = min(max(durationSeconds * 0.1, 0.1), 3.0)
        let time = CMTime(seconds: atSeconds, preferredTimescale: 600)
        do {
            let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
            return UIImage(cgImage: cgImage)
        } catch {
            return nil
        }
    }

    /// 根据 transformation 矩阵推导方向描述（四舍五入避免浮点误差）。
    private static func orientationText(from transform: CGAffineTransform) -> String {
        let a = transform.a.rounded()
        let b = transform.b.rounded()
        let c = transform.c.rounded()
        let d = transform.d.rounded()
        if a == 1 && b == 0 && c == 0 && d == 1 { return "正常" }
        if a == 0 && b == 1 && c == -1 && d == 0 { return "顺时针 90°" }
        if a == -1 && b == 0 && c == 0 && d == -1 { return "旋转 180°" }
        if a == 0 && b == -1 && c == 1 && d == 0 { return "逆时针 90°" }
        return "自定义方向"
    }

    // MARK: 查询

    /// 当前视频总时长（秒）。
    private func currentDuration() -> Double {
        return meta?.durationSeconds ?? 0
    }

    /// 纳入成片的区间总时长（秒）。
    var totalIncludedDuration: Double {
        return segments.filter { $0.isIncluded }.reduce(0) { $0 + $1.durationSeconds }
    }

    /// 纳入成片的总时长文案。
    var totalDurationText: String {
        return VideoCutTime.format(totalIncludedDuration)
    }

    // MARK: 剪辑点增删改

    /// 新增剪辑点（自动按时间升序排列）。
    func addMarker(at seconds: Double, label: String) {
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let marker = VideoCutMarker(timeSeconds: VideoCutTime.clamp(seconds, upperBound: currentDuration()),
                                    label: clean)
        markers.append(marker)
        markers.sort { $0.timeSeconds < $1.timeSeconds }
        statusMessage = "已添加剪辑点 \(marker.timeText)"
        saveStore()
    }

    /// 修改剪辑点。
    func updateMarker(id: UUID, seconds: Double, label: String) {
        guard let index = markers.firstIndex(where: { $0.id == id }) else { return }
        markers[index].timeSeconds = VideoCutTime.clamp(seconds, upperBound: currentDuration())
        markers[index].label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        markers.sort { $0.timeSeconds < $1.timeSeconds }
        statusMessage = "剪辑点已更新"
        saveStore()
    }

    /// 删除剪辑点。
    func deleteMarker(id: UUID) {
        markers.removeAll { $0.id == id }
        statusMessage = "剪辑点已删除"
        saveStore()
    }

    /// 清空全部剪辑点。
    func clearMarkers() {
        markers.removeAll()
        statusMessage = "剪辑点已清空"
        saveStore()
    }

    // MARK: 裁剪区间增删改

    /// 新增裁剪区间；起点终点互换后仍需有最小长度才生效。
    func addSegment(start: Double, end: Double, title: String, isIncluded: Bool) {
        let duration = currentDuration()
        var lower = VideoCutTime.clamp(start, upperBound: duration)
        var upper = VideoCutTime.clamp(end, upperBound: duration)
        if upper < lower {
            let tmp = lower
            lower = upper
            upper = tmp
        }
        guard upper - lower > 0.05 else { return }
        let segment = VideoCutSegment(startSeconds: lower,
                                      endSeconds: upper,
                                      title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                      isIncluded: isIncluded)
        segments.append(segment)
        segments.sort { $0.startSeconds < $1.startSeconds }
        statusMessage = "已添加区间 \(segment.rangeText)"
        saveStore()
    }

    /// 修改裁剪区间。
    func updateSegment(id: UUID, start: Double, end: Double, title: String, isIncluded: Bool) {
        guard let index = segments.firstIndex(where: { $0.id == id }) else { return }
        let duration = currentDuration()
        var lower = VideoCutTime.clamp(start, upperBound: duration)
        var upper = VideoCutTime.clamp(end, upperBound: duration)
        if upper < lower {
            let tmp = lower
            lower = upper
            upper = tmp
        }
        guard upper - lower > 0.05 else { return }
        segments[index].startSeconds = lower
        segments[index].endSeconds = upper
        segments[index].title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        segments[index].isIncluded = isIncluded
        segments.sort { $0.startSeconds < $1.startSeconds }
        statusMessage = "区间已更新"
        saveStore()
    }

    /// 切换区间是否纳入成片。
    func toggleSegment(id: UUID) {
        guard let index = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[index].isIncluded.toggle()
        saveStore()
    }

    /// 删除裁剪区间。
    func deleteSegment(id: UUID) {
        segments.removeAll { $0.id == id }
        statusMessage = "区间已删除"
        saveStore()
    }

    /// 清空全部裁剪区间。
    func clearSegments() {
        segments.removeAll()
        statusMessage = "区间已清空"
        saveStore()
    }

    /// 由剪辑点生成区间：在 0 与末尾时长之间按剪辑点切分，全部默认纳入成片。
    func generateSegmentsFromMarkers() {
        let duration = currentDuration()
        guard duration > 0 else {
            statusMessage = "请先载入视频再生成区间"
            return
        }
        var boundaries: [Double] = [0]
        boundaries.append(contentsOf: markers.map { VideoCutTime.clamp($0.timeSeconds, upperBound: duration) })
        boundaries.append(duration)

        // 去重（容差 0.05 秒），避免极近的剪辑点生成零长度区间。
        var unique: [Double] = []
        for value in boundaries.sorted() {
            if let last = unique.last, abs(value - last) < 0.05 { continue }
            unique.append(value)
        }
        guard unique.count >= 2 else { return }

        var generated: [VideoCutSegment] = []
        for index in 0..<(unique.count - 1) {
            let lower = unique[index]
            let upper = unique[index + 1]
            guard upper - lower > 0.05 else { continue }
            generated.append(VideoCutSegment(startSeconds: lower,
                                             endSeconds: upper,
                                             title: "片段 \(index + 1)",
                                             isIncluded: true))
        }
        segments = generated
        statusMessage = "已按 \(markers.count) 个剪辑点生成 \(segments.count) 个区间"
        saveStore()
    }

    /// 清空当前方案（含缩略图文件），回到未载入状态。
    func resetAll() {
        VideoCutStudioCore.deleteThumbnail(named: meta?.thumbnailFileName)
        meta = nil
        markers = []
        segments = []
        thumbnail = nil
        statusMessage = "方案已清空"
        saveStore()
    }
}
