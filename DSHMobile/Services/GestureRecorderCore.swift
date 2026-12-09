import Foundation
import SwiftUI
import CoreGraphics

// MARK: - 数据模型

/// 单个轨迹采样点。坐标使用画布归一化比例（0...1），便于跨尺寸回放与导出。
/// - x / y: 归一化坐标。
/// - pressure: 压力值（0...1）；DragGesture 无法稳定读取压力时记为 0，仅作预留。
/// - t: 距录制起点的相对时间（秒），回放时按此字段逐点还原。
struct GesturePoint: Codable, Identifiable, Equatable {
    var id: UUID
    var x: Double
    var y: Double
    var pressure: Double
    var t: Double

    init(id: UUID = UUID(),
         x: Double = 0,
         y: Double = 0,
         pressure: Double = 0,
         t: Double = 0) {
        self.id = id
        self.x = x
        self.y = y
        self.pressure = pressure
        self.t = t
    }
}

/// 一条已保存的手势轨迹。
struct GestureTrack: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var points: [GesturePoint]
    /// 轨迹总时长（秒）。
    var duration: Double

    init(id: UUID = UUID(),
         name: String = "",
         createdAt: Date = Date(),
         points: [GesturePoint] = [],
         duration: Double = 0) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.points = points
        self.duration = duration
    }

    /// 点数文案。
    var pointCountText: String {
        return "\(points.count) 点"
    }
}

/// 写入 UserDefaults 的完整数据。
struct GestureRecorderStore: Codable {
    var tracks: [GestureTrack] = []
}

// MARK: - 错误类型

/// 自定义错误：String 不符合 Error，故不把字符串直接当作失败类型使用。
enum GestureRecorderError: Error {
    case encodingFailed
    case invalidTrack
}

// MARK: - 状态管理

/// 手势轨迹录放核心：录制采样、本地持久化、查询、导出与回放进度计算。
/// 纯本地实现，不访问网络。
class GestureRecorderCore: ObservableObject {
    /// 全部已保存轨迹（只读对外）。
    @Published private(set) var store: GestureRecorderStore = GestureRecorderStore()
    /// 是否处于录制状态。
    @Published var isRecording: Bool = false
    /// 录制是否已暂停。
    @Published var isPaused: Bool = false
    /// 当前正在录制的实时点位（用于画布预览）。
    @Published private(set) var livePoints: [GesturePoint] = []

    private let storageKey = "GestureRecorder.Store.v1"

    // 录制计时状态：暂停区间不计入轨迹时间轴。
    private var recordingStart: Date? = nil
    private var pauseBegan: Date? = nil
    private var pausedDuration: TimeInterval = 0

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(GestureRecorderStore.self, from: data) {
            self.store = decoded
        }
    }

    // MARK: 本地持久化

    /// 将当前数据写入 UserDefaults。
    func save() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    // MARK: 录制控制

    /// 开始一段新录制；若上一段未结束则先丢弃。
    func startRecording() {
        recordingStart = Date()
        pauseBegan = nil
        pausedDuration = 0
        livePoints = []
        isPaused = false
        isRecording = true
    }

    /// 暂停录制，暂停期间的点位与时长都会被忽略。
    func pauseRecording() {
        guard isRecording, !isPaused else { return }
        isPaused = true
        pauseBegan = Date()
    }

    /// 继续录制，把暂停时长累加进补偿量。
    func resumeRecording() {
        guard isRecording, isPaused else { return }
        if let began = pauseBegan {
            pausedDuration += Date().timeIntervalSince(began)
        }
        pauseBegan = nil
        isPaused = false
    }

    /// 当前录制已进行的有效秒数（扣除暂停时间）。
    func elapsedSeconds() -> Double {
        guard let start = recordingStart else { return 0 }
        let now = Date()
        let paused = pausedDuration + (pauseBegan.map { now.timeIntervalSince($0) } ?? 0)
        return max(0, now.timeIntervalSince(start) - paused)
    }

    /// 采样一个点位。坐标会被裁剪到 0...1；过密的点会被节流丢弃。
    /// - Parameters:
    ///   - x: 归一化横坐标。
    ///   - y: 归一化纵坐标。
    ///   - pressure: 压力值，默认 0 表示未知。
    func recordPoint(x: Double, y: Double, pressure: Double = 0) {
        guard isRecording, !isPaused else { return }
        let safeX = min(max(x, 0), 1)
        let safeY = min(max(y, 0), 1)
        let safePressure = min(max(pressure, 0), 1)
        let time = elapsedSeconds()
        if let last = livePoints.last, time - last.t < 0.008 {
            return
        }
        let point = GesturePoint(id: UUID(),
                                 x: safeX,
                                 y: safeY,
                                 pressure: safePressure,
                                 t: time)
        livePoints.append(point)
    }

    /// 结束录制并保存为一条轨迹；点数不足 2 个时丢弃。
    /// - Parameter name: 轨迹名称，空字符串时自动生成。
    /// - Returns: 保存成功的轨迹，失败返回 nil。
    @discardableResult
    func finishRecording(name: String) -> GestureTrack? {
        guard isRecording else { return nil }
        let duration = elapsedSeconds()
        let points = livePoints

        recordingStart = nil
        pauseBegan = nil
        pausedDuration = 0
        livePoints = []
        isPaused = false
        isRecording = false

        guard points.count >= 2 else { return nil }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let track = GestureTrack(id: UUID(),
                                 name: cleanName.isEmpty ? makeDefaultName() : cleanName,
                                 createdAt: Date(),
                                 points: points,
                                 duration: duration)
        store.tracks.insert(track, at: 0)
        save()
        return track
    }

    /// 放弃当前录制，不保存任何点位。
    func cancelRecording() {
        recordingStart = nil
        pauseBegan = nil
        pausedDuration = 0
        livePoints = []
        isPaused = false
        isRecording = false
    }

    // MARK: 查询与增删改

    /// 按标识查找轨迹。
    func track(withID id: UUID) -> GestureTrack? {
        return store.tracks.first { $0.id == id }
    }

    /// 统一修改轨迹数组并持久化。
    private func updateTracks(_ change: (inout [GestureTrack]) -> Void) {
        var tracks = store.tracks
        change(&tracks)
        store.tracks = tracks
        save()
    }

    /// 重命名轨迹；空名称忽略。
    func renameTrack(id: UUID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        updateTracks { tracks in
            if let index = tracks.firstIndex(where: { $0.id == id }) {
                tracks[index].name = clean
            }
        }
    }

    /// 删除指定轨迹。
    func deleteTrack(id: UUID) {
        updateTracks { $0.removeAll { $0.id == id } }
    }

    /// 清空全部轨迹。
    func clearAllTracks() {
        updateTracks { $0.removeAll() }
    }

    /// 自动生成轨迹名称。
    private func makeDefaultName() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm:ss"
        return "轨迹 " + formatter.string(from: Date())
    }

    // MARK: 展示文案

    /// 时长文案。
    func durationText(for track: GestureTrack) -> String {
        return String(format: "%.2f 秒", track.duration)
    }

    /// 缩略描述：起点 → 终点，便于在列表里快速识别。
    func summaryText(for track: GestureTrack) -> String {
        guard let first = track.points.first, let last = track.points.last else {
            return "空轨迹"
        }
        return String(format: "起(%.2f,%.2f) → 终(%.2f,%.2f)", first.x, first.y, last.x, last.y)
    }

    // MARK: 回放

    /// 根据已播放秒数，返回应当显示的采样点数量。
    /// - Parameters:
    ///   - track: 目标轨迹。
    ///   - elapsedSeconds: 已播放的秒数。
    func visiblePointCount(for track: GestureTrack, elapsedSeconds: Double) -> Int {
        guard !track.points.isEmpty else { return 0 }
        let time = max(0, elapsedSeconds)
        var count = 0
        for point in track.points {
            if point.t <= time {
                count += 1
            } else {
                break
            }
        }
        return max(count, 1)
    }

    // MARK: 导出

    /// 生成 SVG path 的 d 属性字符串（一次性折线）。
    /// - Parameter size: 导出画布尺寸，用于把归一化坐标换算为像素。
    func svgPathData(for track: GestureTrack,
                     size: CGSize = CGSize(width: 300, height: 300)) -> String {
        if track.points.isEmpty { return "" }
        var parts: [String] = []
        for (index, point) in track.points.enumerated() {
            let command = index == 0 ? "M" : "L"
            let px = point.x * Double(size.width)
            let py = point.y * Double(size.height)
            parts.append(String(format: "%@ %.1f %.1f", command, px, py))
        }
        return parts.joined(separator: " ")
    }

    /// 生成完整的 SVG 文档字符串。属性使用单引号，避免转义引号带来的语法风险。
    func svgDocument(for track: GestureTrack,
                     size: CGSize = CGSize(width: 300, height: 300)) -> String {
        let pathData = svgPathData(for: track, size: size)
        let width = Int(size.width)
        let height = Int(size.height)
        var lines: [String] = []
        lines.append("<svg xmlns='http://www.w3.org/2000/svg' width='\(width)' height='\(height)' viewBox='0 0 \(width) \(height)'>")
        lines.append("  <path d='\(pathData)' fill='none' stroke='#4F7CFF' stroke-width='3' stroke-linecap='round' stroke-linejoin='round'/>")
        lines.append("</svg>")
        return lines.joined(separator: "\n")
    }

    /// 将单条轨迹编码为 JSON Data；失败时抛出自定义错误。
    func jsonData(for track: GestureTrack) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            return try encoder.encode(track)
        } catch {
            throw GestureRecorderError.encodingFailed
        }
    }

    /// 将单条轨迹编码为可读 JSON 字符串；失败返回空串。
    func jsonText(for track: GestureTrack) -> String {
        guard let data = try? jsonData(for: track),
              let text = String(data: data, encoding: .utf8) else {
            return ""
        }
        return text
    }

    /// 导出全部轨迹的 JSON 字符串；失败返回空串。
    func allTracksJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(store),
              let text = String(data: data, encoding: .utf8) else {
            return ""
        }
        return text
    }
}
