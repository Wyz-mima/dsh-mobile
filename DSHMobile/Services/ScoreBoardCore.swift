import Foundation
import SwiftUI

// MARK: - 队伍配色（可持久化，避免直接使用不可编码的 Color）
struct SBTeamColor: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    /// 供界面使用的系统颜色
    var uiColor: Color {
        Color(red: red, green: green, blue: blue, opacity: alpha)
    }

    /// 内置配色方案
    static let presets: [SBTeamColor] = [
        SBTeamColor(red: 0.20, green: 0.55, blue: 0.95, alpha: 1.0),
        SBTeamColor(red: 0.95, green: 0.35, blue: 0.35, alpha: 1.0),
        SBTeamColor(red: 0.25, green: 0.75, blue: 0.45, alpha: 1.0),
        SBTeamColor(red: 0.95, green: 0.70, blue: 0.20, alpha: 1.0),
        SBTeamColor(red: 0.60, green: 0.40, blue: 0.90, alpha: 1.0),
        SBTeamColor(red: 0.20, green: 0.80, blue: 0.85, alpha: 1.0)
    ]
}

// MARK: - 比赛队伍
struct SBTeam: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var score: Int
    var color: SBTeamColor

    init(name: String, color: SBTeamColor, id: UUID = UUID(), score: Int = 0) {
        self.name = name
        self.color = color
        self.id = id
        self.score = score
    }
}

// MARK: - 比赛记录中的队伍快照（最终比分）
struct SBTeamSnapshot: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var score: Int
    var color: SBTeamColor

    init(name: String, score: Int, color: SBTeamColor, id: UUID = UUID()) {
        self.name = name
        self.score = score
        self.color = color
        self.id = id
    }
}

// MARK: - 历史比赛记录
struct SBMatchRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var date: Date
    var title: String
    var teams: [SBTeamSnapshot]
    var duration: TimeInterval

    init(title: String, date: Date, teams: [SBTeamSnapshot], duration: TimeInterval, id: UUID = UUID()) {
        self.title = title
        self.date = date
        self.teams = teams
        self.duration = duration
        self.id = id
    }

    /// 领先队伍名称（可能并列）
    var winnerNames: String {
        guard let highest = teams.map({ (snapshot: SBTeamSnapshot) in snapshot.score }).max() else {
            return "无"
        }
        let winners = teams.filter { (snapshot: SBTeamSnapshot) in snapshot.score == highest }
        return winners.map({ (snapshot: SBTeamSnapshot) in snapshot.name }).joined(separator: "、")
    }
}

// MARK: - 计时模式
enum SBTimerMode: String, Codable, CaseIterable, Identifiable, Equatable {
    case countUp = "正计时"
    case countdown = "倒计时"

    var id: String { rawValue }
}

// MARK: - 分值档位预设
enum SBScorePreset: String, CaseIterable, Identifiable {
    case small = "小档 +1/+2/+3"
    case medium = "中档 +1/+2/+5"
    case large = "大档 +1/+5/+10"

    var id: String { rawValue }

    var steps: [Int] {
        switch self {
        case .small:
            return [1, 2, 3]
        case .medium:
            return [1, 2, 5]
        case .large:
            return [1, 5, 10]
        }
    }
}

// MARK: - 撤销栈中的一次状态快照（仅会话内有效，不持久化）
private struct SBHistoryEntry {
    let teams: [SBTeam]
    let description: String

    init(teams: [SBTeam], description: String) {
        self.teams = teams
        self.description = description
    }
}

// MARK: - 计分板核心状态与业务逻辑
final class ScoreBoardCore: ObservableObject {

    // MARK: 持久化键
    private let historyKey = "SBScoreBoard.history.v1"
    private let stepsKey = "SBScoreBoard.scoreSteps.v1"
    private let maxUndoCount = 50

    // MARK: 对外状态
    @Published var teams: [SBTeam] = []
    @Published var matchTitle: String = "新比赛"
    @Published var scoreSteps: [Int] = [1, 2, 3]
    @Published var timerMode: SBTimerMode = .countUp
    @Published var elapsedSeconds: Int = 0
    @Published var countdownSeconds: Int = 300
    @Published var countdownRemaining: Int = 300
    @Published var isTimerRunning: Bool = false
    @Published var history: [SBMatchRecord] = []
    @Published var lastOperationDescription: String?

    // MARK: 内部状态
    private var undoStack: [SBHistoryEntry] = []
    private var timer: Timer?

    var canUndo: Bool {
        !undoStack.isEmpty
    }

    /// 本场比赛已用时（倒计时模式下为已经过去的时间）
    var matchDuration: Int {
        switch timerMode {
        case .countUp:
            return elapsedSeconds
        case .countdown:
            return max(0, countdownSeconds - countdownRemaining)
        }
    }

    // MARK: - 生命周期
    init() {
        loadHistory()
        loadScoreSteps()
        countdownRemaining = countdownSeconds
    }

    deinit {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - 时间格式化
    static func formatTime(_ totalSeconds: Int) -> String {
        let seconds = max(0, totalSeconds)
        let minutes = seconds / 60
        let rest = seconds % 60
        return String(format: "%02d:%02d", minutes, rest)
    }

    // MARK: - 队伍管理
    func addTeam(name: String, color: SBTeamColor) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "队伍 \(teams.count + 1)" : trimmed
        pushUndo(description: "添加队伍「\(finalName)」")
        teams.append(SBTeam(name: finalName, color: color))
    }

    func deleteTeam(id: UUID) {
        guard let index = teams.firstIndex(where: { (team: SBTeam) in team.id == id }) else {
            return
        }
        let name = teams[index].name
        pushUndo(description: "删除队伍「\(name)」")
        teams.remove(at: index)
    }

    func renameTeam(id: UUID, to newName: String) {
        guard let index = teams.firstIndex(where: { (team: SBTeam) in team.id == id }) else {
            return
        }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != teams[index].name else {
            return
        }
        pushUndo(description: "将「\(teams[index].name)」改名为「\(trimmed)」")
        teams[index].name = trimmed
    }

    /// 切换到下一个内置颜色
    func cycleTeamColor(id: UUID) {
        guard let index = teams.firstIndex(where: { (team: SBTeam) in team.id == id }) else {
            return
        }
        pushUndo(description: "更改「\(teams[index].name)」的颜色")
        let current = teams[index].color
        if let presetIndex = SBTeamColor.presets.firstIndex(where: { (color: SBTeamColor) in color == current }) {
            let next = (presetIndex + 1) % SBTeamColor.presets.count
            teams[index].color = SBTeamColor.presets[next]
        } else {
            teams[index].color = SBTeamColor.presets[0]
        }
    }

    // MARK: - 计分
    func addScore(_ points: Int, to teamID: UUID) {
        guard let index = teams.firstIndex(where: { (team: SBTeam) in team.id == teamID }) else {
            return
        }
        pushUndo(description: "给「\(teams[index].name)」加 \(points) 分")
        teams[index].score += points
    }

    func subtractScore(_ points: Int, from teamID: UUID) {
        guard let index = teams.firstIndex(where: { (team: SBTeam) in team.id == teamID }) else {
            return
        }
        pushUndo(description: "给「\(teams[index].name)」减 \(points) 分")
        teams[index].score -= points
    }

    // MARK: - 撤销与重置
    func undoLastOperation() {
        guard let entry = undoStack.popLast() else {
            lastOperationDescription = "没有可撤销的操作"
            return
        }
        teams = entry.teams
        lastOperationDescription = "已撤销：\(entry.description)"
    }

    func resetMatch() {
        pushUndo(description: "重置比分与计时")
        stopTimer()
        for index in teams.indices {
            teams[index].score = 0
        }
        elapsedSeconds = 0
        countdownRemaining = countdownSeconds
        lastOperationDescription = "已重置本场比赛"
    }

    // MARK: - 新建比赛
    func startNewMatch(title: String, teamNames: [String], colors: [SBTeamColor]) {
        stopTimer()
        undoStack.removeAll()
        lastOperationDescription = nil
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        matchTitle = trimmedTitle.isEmpty ? "新比赛" : trimmedTitle
        elapsedSeconds = 0
        countdownRemaining = countdownSeconds
        teams = []

        for (index, rawName) in teamNames.enumerated() {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else {
                continue
            }
            let color: SBTeamColor
            if index < colors.count {
                color = colors[index]
            } else {
                color = SBTeamColor.presets[index % SBTeamColor.presets.count]
            }
            teams.append(SBTeam(name: name, color: color))
        }
    }

    // MARK: - 分值档位设置
    func setScoreSteps(_ steps: [Int]) {
        let valid = steps.filter { (step: Int) in step > 0 }
        guard !valid.isEmpty else {
            return
        }
        scoreSteps = valid
        persistScoreSteps()
    }

    func applyPreset(_ preset: SBScorePreset) {
        setScoreSteps(preset.steps)
    }

    // MARK: - 计时控制（Timer 置于主运行循环，@Published 更新回到主线程）
    func startTimer() {
        guard !isTimerRunning else {
            return
        }
        isTimerRunning = true
        let newTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] (_: Timer) in
            DispatchQueue.main.async {
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    func pauseTimer() {
        stopTimer()
    }

    func resetTimer() {
        stopTimer()
        elapsedSeconds = 0
        countdownRemaining = countdownSeconds
    }

    func setTimerMode(_ mode: SBTimerMode) {
        stopTimer()
        timerMode = mode
        elapsedSeconds = 0
        countdownRemaining = countdownSeconds
    }

    func setCountdownMinutes(_ minutes: Int) {
        let validMinutes = max(1, minutes)
        stopTimer()
        countdownSeconds = validMinutes * 60
        countdownRemaining = countdownSeconds
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        isTimerRunning = false
    }

    private func tick() {
        guard isTimerRunning else {
            return
        }
        switch timerMode {
        case .countUp:
            elapsedSeconds += 1
        case .countdown:
            if countdownRemaining > 0 {
                countdownRemaining -= 1
            }
            if countdownRemaining <= 0 {
                stopTimer()
                lastOperationDescription = "倒计时结束"
            }
        }
    }

    // MARK: - 历史记录
    @discardableResult
    func finishMatch() -> SBMatchRecord? {
        guard !teams.isEmpty else {
            return nil
        }
        stopTimer()
        let snapshots = teams.map { (team: SBTeam) in
            SBTeamSnapshot(name: team.name, score: team.score, color: team.color)
        }
        let record = SBMatchRecord(
            title: matchTitle,
            date: Date(),
            teams: snapshots,
            duration: TimeInterval(matchDuration)
        )
        history.insert(record, at: 0)
        persistHistory()
        lastOperationDescription = "已保存比赛「\(record.title)」"
        return record
    }

    func deleteHistoryRecord(id: UUID) {
        history.removeAll { (record: SBMatchRecord) in record.id == id }
        persistHistory()
    }

    func clearHistory() {
        history.removeAll()
        persistHistory()
    }

    // MARK: - 撤销栈
    private func pushUndo(description: String) {
        undoStack.append(SBHistoryEntry(teams: teams, description: description))
        if undoStack.count > maxUndoCount {
            undoStack.removeFirst()
        }
        lastOperationDescription = description
    }

    // MARK: - 本地持久化
    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: historyKey) else {
            return
        }
        do {
            let decoded = try JSONDecoder().decode([SBMatchRecord].self, from: data)
            history = decoded
        } catch {
            history = []
        }
    }

    private func persistHistory() {
        do {
            let data = try JSONEncoder().encode(history)
            UserDefaults.standard.set(data, forKey: historyKey)
        } catch {
            // 编码失败时保留内存中的状态，不影响继续使用
        }
    }

    private func loadScoreSteps() {
        guard let data = UserDefaults.standard.data(forKey: stepsKey) else {
            return
        }
        do {
            let decoded = try JSONDecoder().decode([Int].self, from: data)
            if !decoded.isEmpty {
                scoreSteps = decoded
            }
        } catch {
            scoreSteps = [1, 2, 3]
        }
    }

    private func persistScoreSteps() {
        do {
            let data = try JSONEncoder().encode(scoreSteps)
            UserDefaults.standard.set(data, forKey: stepsKey)
        } catch {
            // 编码失败时保留内存中的状态
        }
    }
}
