import Foundation
import SwiftUI

// MARK: - 计分板主界面（可直接无参初始化：ScoreBoardView()）
struct ScoreBoardView: View {
    @StateObject private var core = ScoreBoardCore()
    @State private var showingNewMatch = false
    @State private var showingHistory = false
    @State private var showingAddTeam = false
    @State private var newTeamName = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    SBTimerBarView(core: core)
                    scoreBoardSection
                    actionBar
                    if let description = core.lastOperationDescription {
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
            .navigationTitle("比赛计分板")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("新建") {
                        showingNewMatch = true
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        Button {
                            core.undoLastOperation()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .disabled(!core.canUndo)
                        Button {
                            showingHistory = true
                        } label: {
                            Image(systemName: "clock")
                        }
                    }
                }
            }
            .sheet(isPresented: $showingNewMatch) {
                SBNewMatchView(core: core)
            }
            .sheet(isPresented: $showingHistory) {
                SBHistoryView(core: core)
            }
            .alert("添加队伍", isPresented: $showingAddTeam, actions: {
                TextField("队伍名称", text: $newTeamName)
                Button("取消", role: .cancel) {}
                Button("添加") {
                    let count = SBTeamColor.presets.count
                    core.addTeam(name: newTeamName, color: SBTeamColor.presets[core.teams.count % count])
                }
            }, message: {
                Text("输入队名后即可加入当前比赛。")
            })
        }
    }

    // MARK: 顶部信息卡
    @ViewBuilder
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(core.matchTitle)
                    .font(.title2.bold())
                    .lineLimit(1)
                Spacer()
                Menu {
                    ForEach(SBScorePreset.allCases) { (preset: SBScorePreset) in
                        Button(preset.rawValue) {
                            core.applyPreset(preset)
                        }
                    }
                } label: {
                    Label(
                        "分值 \(core.scoreSteps.map({ (step: Int) in String(step) }).joined(separator: "/"))",
                        systemImage: "slider.horizontal.3"
                    )
                    .font(.caption)
                }
            }
            Text(leaderText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.08)))
    }

    private var leaderText: String {
        guard let highest = core.teams.map({ (team: SBTeam) in team.score }).max(), highest > 0 else {
            return "暂无得分，开始为队伍加分吧"
        }
        let leaders = core.teams.filter { (team: SBTeam) in team.score == highest }
        let names = leaders.map({ (team: SBTeam) in team.name }).joined(separator: "、")
        return "领先：\(names) · \(highest) 分"
    }

    // MARK: 计分区
    @ViewBuilder
    private var scoreBoardSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("计分板")
                    .font(.headline)
                Spacer()
                Button("添加队伍") {
                    newTeamName = ""
                    showingAddTeam = true
                }
                .font(.subheadline)
            }
            if core.teams.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                    ForEach(core.teams) { (team: SBTeam) in
                        SBTeamCardView(team: team, core: core, scoreSteps: core.scoreSteps)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "trophy")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("还没有队伍")
                .font(.headline)
            Text("点击右上角「新建」创建比赛，或直接添加一支队伍。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("新建比赛") {
                showingNewMatch = true
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.06)))
    }

    // MARK: 底部操作栏
    private var actionBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    core.undoLastOperation()
                } label: {
                    Label("撤销上一步", systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!core.canUndo)

                Button {
                    core.resetMatch()
                } label: {
                    Label("重置比分", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            Button {
                core.finishMatch()
            } label: {
                Label("保存本场比赛", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(core.teams.isEmpty)
        }
    }
}

// MARK: - 单支队伍卡片
struct SBTeamCardView: View {
    let team: SBTeam
    @ObservedObject var core: ScoreBoardCore
    let scoreSteps: [Int]
    @State private var isRenaming = false
    @State private var renameText = ""

    init(team: SBTeam, core: ScoreBoardCore, scoreSteps: [Int]) {
        self.team = team
        self.core = core
        self.scoreSteps = scoreSteps
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(team.color.uiColor)
                    .frame(width: 14, height: 14)
                Text(team.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Menu {
                    Button("重命名") {
                        renameText = team.name
                        isRenaming = true
                    }
                    Button("切换颜色") {
                        core.cycleTeamColor(id: team.id)
                    }
                    Button("删除队伍", role: .destructive) {
                        core.deleteTeam(id: team.id)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.secondary)
                }
            }

            Text("\(team.score)")
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(team.color.uiColor)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(scoreSteps, id: \.self) { (step: Int) in
                        Button {
                            core.subtractScore(step, from: team.id)
                        } label: {
                            Text("−\(step)")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(team.color.uiColor)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(scoreSteps, id: \.self) { (step: Int) in
                        Button {
                            core.addScore(step, to: team.id)
                        } label: {
                            Text("+\(step)")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(team.color.uiColor)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(team.color.uiColor.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(team.color.uiColor.opacity(0.25), lineWidth: 1))
        .alert("重命名队伍", isPresented: $isRenaming, actions: {
            TextField("队伍名称", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("确定") {
                core.renameTeam(id: team.id, to: renameText)
            }
        }, message: {
            Text("给队伍起一个便于识别的名字。")
        })
    }
}

// MARK: - 计时器控制条
struct SBTimerBarView: View {
    @ObservedObject var core: ScoreBoardCore

    init(core: ScoreBoardCore) {
        self.core = core
    }

    private var modeBinding: Binding<SBTimerMode> {
        Binding(
            get: { core.timerMode },
            set: { (mode: SBTimerMode) in core.setTimerMode(mode) }
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            Picker("计时模式", selection: modeBinding) {
                ForEach(SBTimerMode.allCases) { (mode: SBTimerMode) in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text(displayTime)
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .monospacedDigit()

            if core.timerMode == .countdown {
                Menu {
                    ForEach([3, 5, 10, 15], id: \.self) { (minutes: Int) in
                        Button("\(minutes) 分钟") {
                            core.setCountdownMinutes(minutes)
                        }
                    }
                } label: {
                    Label("倒计时 \(core.countdownSeconds / 60) 分钟", systemImage: "clock")
                        .font(.subheadline)
                }
            }

            HStack(spacing: 10) {
                Button {
                    if core.isTimerRunning {
                        core.pauseTimer()
                    } else {
                        core.startTimer()
                    }
                } label: {
                    Label(
                        core.isTimerRunning ? "暂停" : "开始",
                        systemImage: core.isTimerRunning ? "pause.fill" : "play.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    core.resetTimer()
                } label: {
                    Label("重置计时", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.secondary.opacity(0.08)))
    }

    private var displayTime: String {
        if core.timerMode == .countUp {
            return ScoreBoardCore.formatTime(core.elapsedSeconds)
        }
        return ScoreBoardCore.formatTime(core.countdownRemaining)
    }
}

// MARK: - 新建比赛表单
private struct SBDraftTeam: Identifiable {
    var id: UUID
    var name: String
    var colorIndex: Int

    init(name: String, colorIndex: Int, id: UUID = UUID()) {
        self.name = name
        self.colorIndex = colorIndex
        self.id = id
    }
}

struct SBNewMatchView: View {
    @ObservedObject var core: ScoreBoardCore
    @Environment(\.dismiss) private var dismiss
    @State private var title: String = ""
    @State private var draftTeams: [SBDraftTeam] = [
        SBDraftTeam(name: "队伍 1", colorIndex: 0),
        SBDraftTeam(name: "队伍 2", colorIndex: 1)
    ]

    init(core: ScoreBoardCore) {
        self.core = core
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("比赛名称") {
                    TextField("例如：周末篮球赛", text: $title)
                }
                Section("参赛队伍（\(draftTeams.count) 支）") {
                    ForEach(draftTeams) { (draft: SBDraftTeam) in
                        if let index = draftTeams.firstIndex(where: { (item: SBDraftTeam) in item.id == draft.id }) {
                            HStack(spacing: 10) {
                                TextField("队伍名称", text: Binding(
                                    get: { draftTeams[index].name },
                                    set: { (value: String) in draftTeams[index].name = value }
                                ))
                                Button {
                                    let count = SBTeamColor.presets.count
                                    draftTeams[index].colorIndex = (draftTeams[index].colorIndex + 1) % count
                                } label: {
                                    Circle()
                                        .fill(SBTeamColor.presets[draft.colorIndex % SBTeamColor.presets.count].uiColor)
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.plain)
                                Button(role: .destructive) {
                                    if draftTeams.count > 1 {
                                        draftTeams.remove(at: index)
                                    }
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .disabled(draftTeams.count <= 1)
                            }
                        }
                    }
                    Button("添加队伍") {
                        let count = SBTeamColor.presets.count
                        draftTeams.append(SBDraftTeam(
                            name: "队伍 \(draftTeams.count + 1)",
                            colorIndex: draftTeams.count % count
                        ))
                    }
                }
            }
            .navigationTitle("新建比赛")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("开始") {
                        let names = draftTeams.map({ (draft: SBDraftTeam) in draft.name })
                        let colors = draftTeams.map({ (draft: SBDraftTeam) in
                            SBTeamColor.presets[draft.colorIndex % SBTeamColor.presets.count]
                        })
                        core.startNewMatch(title: title, teamNames: names, colors: colors)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - 比赛历史列表
struct SBHistoryView: View {
    @ObservedObject var core: ScoreBoardCore
    @Environment(\.dismiss) private var dismiss

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    init(core: ScoreBoardCore) {
        self.core = core
    }

    var body: some View {
        NavigationStack {
            Group {
                if core.history.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text("暂无比赛记录")
                            .font(.headline)
                        Text("保存一场比赛后，记录会显示在这里。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(core.history) { (record: SBMatchRecord) in
                            historyRow(record: record)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        core.deleteHistoryRecord(id: record.id)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }
            }
            .navigationTitle("比赛历史")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") {
                        core.clearHistory()
                    }
                    .disabled(core.history.isEmpty)
                }
            }
        }
    }

    @ViewBuilder
    private func historyRow(record: SBMatchRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(record.title)
                    .font(.headline)
                Spacer()
                Text(SBHistoryView.dateFormatter.string(from: record.date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(record.teams) { (snapshot: SBTeamSnapshot) in
                HStack(spacing: 8) {
                    Circle()
                        .fill(snapshot.color.uiColor)
                        .frame(width: 10, height: 10)
                    Text(snapshot.name)
                        .font(.subheadline)
                    Spacer()
                    Text("\(snapshot.score)")
                        .font(.subheadline.bold())
                        .monospacedDigit()
                }
            }
            HStack {
                Text("胜出：\(record.winnerNames)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("用时 \(ScoreBoardCore.formatTime(Int(record.duration)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
