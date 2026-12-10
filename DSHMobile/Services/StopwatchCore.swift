import Foundation
import AudioToolbox

// MARK: - 计圈记录
struct StopwatchLap: Identifiable, Codable {
    let id: UUID
    let number: Int
    let segment: TimeInterval
    let total: TimeInterval
}

// MARK: - 计时历史
struct TimingRecord: Identifiable, Codable {
    let id: UUID
    let type: String
    let duration: TimeInterval
    let detail: String
    let timestamp: Date
}

// MARK: - 秒表核心
final class StopwatchCore: ObservableObject {
    // 秒表
    @Published var isRunning = false
    @Published var elapsed: TimeInterval = 0
    @Published var laps: [StopwatchLap] = []

    // 倒计时
    @Published var countdownRunning = false
    @Published var countdownRemaining: TimeInterval = 0
    @Published var countdownTotal: TimeInterval = 0
    @Published var hours = 0
    @Published var minutes = 1
    @Published var seconds = 0

    // 历史
    @Published var history: [TimingRecord] = []

    private var stopwatchStart: Date?
    private var stopwatchAccumulated: TimeInterval = 0
    private var countdownEnd: Date?

    private let historyKey = "dshmobile_stopwatch_history_v1"

    init() {
        loadHistory()
        syncCountdownConfig()
    }

    // MARK: 派生显示
    var stopwatchText: String { formatStopwatch(elapsed) }
    var countdownText: String { formatCountdown(countdownRemaining) }

    var countdownProgress: Double {
        guard countdownTotal > 0 else { return 0 }
        return max(0, min(1, countdownRemaining / countdownTotal))
    }

    var fastestLapNumber: Int? {
        guard laps.count >= 2 else { return nil }
        return laps.min { $0.segment < $1.segment }?.number
    }

    var slowestLapNumber: Int? {
        guard laps.count >= 2 else { return nil }
        return laps.max { $0.segment < $1.segment }?.number
    }

    // MARK: 刷新（由 Timer 每 0.05 秒驱动）
    func refresh() {
        if isRunning, let start = stopwatchStart {
            elapsed = stopwatchAccumulated + Date().timeIntervalSince(start)
        }
        if countdownRunning, let end = countdownEnd {
            let remain = end.timeIntervalSince(Date())
            if remain <= 0 {
                countdownRemaining = 0
                countdownRunning = false
                countdownEnd = nil
                let total = countdownTotal
                playAlert()
                addRecord(type: "倒计时", duration: total,
                          detail: "设定 \(formatCountdown(total))")
            } else {
                countdownRemaining = remain
            }
        }
    }

    // MARK: 秒表操作
    func toggleStopwatch() {
        if isRunning { pauseStopwatch() } else { startStopwatch() }
    }

    func startStopwatch() {
        guard !isRunning else { return }
        stopwatchStart = Date()
        isRunning = true
    }

    func pauseStopwatch() {
        guard isRunning, let start = stopwatchStart else { return }
        stopwatchAccumulated += Date().timeIntervalSince(start)
        stopwatchStart = nil
        isRunning = false
        elapsed = stopwatchAccumulated
    }

    func lap() {
        guard isRunning else { return }
        let total = stopwatchAccumulated
            + (stopwatchStart.map { Date().timeIntervalSince($0) } ?? 0)
        let previous = laps.last?.total ?? 0
        let item = StopwatchLap(
            id: UUID(),
            number: laps.count + 1,
            segment: max(0, total - previous),
            total: total
        )
        laps.append(item)
    }

    func resetStopwatch() {
        if elapsed > 0 {
            addRecord(type: "秒表", duration: elapsed, detail: "\(laps.count) 圈")
        }
        isRunning = false
        stopwatchStart = nil
        stopwatchAccumulated = 0
        elapsed = 0
        laps = []
    }

    // MARK: 倒计时配置与操作
    func updateConfig(hours h: Int? = nil, minutes m: Int? = nil, seconds s: Int? = nil) {
        if let h = h { hours = h }
        if let m = m { minutes = m }
        if let s = s { seconds = s }
        guard !countdownRunning else { return }
        syncCountdownConfig()
    }

    private func syncCountdownConfig() {
        countdownTotal = TimeInterval(hours * 3600 + minutes * 60 + seconds)
        countdownRemaining = countdownTotal
    }

    func toggleCountdown() {
        if countdownRunning { pauseCountdown() } else { startCountdown() }
    }

    func startCountdown() {
        if countdownTotal <= 0 { syncCountdownConfig() }
        guard countdownTotal > 0 else { return }
        if countdownRemaining <= 0 { countdownRemaining = countdownTotal }
        countdownEnd = Date().addingTimeInterval(countdownRemaining)
        countdownRunning = true
    }

    func pauseCountdown() {
        guard countdownRunning, let end = countdownEnd else { return }
        countdownRemaining = max(0, end.timeIntervalSince(Date()))
        countdownEnd = nil
        countdownRunning = false
    }

    func resetCountdown() {
        countdownRunning = false
        countdownEnd = nil
        countdownRemaining = countdownTotal
    }

    // MARK: 历史管理
    func addRecord(type: String, duration: TimeInterval, detail: String) {
        let record = TimingRecord(
            id: UUID(), type: type, duration: duration,
            detail: detail, timestamp: Date()
        )
        history.insert(record, at: 0)
        saveHistory()
    }

    func deleteRecords(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveHistory()
    }

    func deleteRecord(_ record: TimingRecord) {
        guard let idx = history.firstIndex(where: { $0.id == record.id }) else { return }
        history.remove(at: idx)
        saveHistory()
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
    }

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let list = try? JSONDecoder().decode([TimingRecord].self, from: data) else {
            history = []
            return
        }
        history = list
    }

    // MARK: 格式化
    func formatStopwatch(_ value: TimeInterval) -> String {
        let hundredths = max(0, Int(value * 100))
        let cs = hundredths % 100
        let totalSeconds = hundredths / 100
        let sec = totalSeconds % 60
        let min = (totalSeconds / 60) % 60
        let hour = totalSeconds / 3600
        if hour > 0 {
            return String(format: "%02d:%02d:%02d.%02d", hour, min, sec, cs)
        }
        return String(format: "%02d:%02d.%02d", min, sec, cs)
    }

    func formatCountdown(_ value: TimeInterval) -> String {
        let total = max(0, Int(ceil(value)))
        let h = total / 3600
        let m = (total / 60) % 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    private func playAlert() {
        AudioServicesPlaySystemSound(1005)
    }
}
