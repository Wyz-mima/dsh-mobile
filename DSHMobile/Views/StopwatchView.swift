import SwiftUI

// MARK: - 主视图
struct StopwatchView: View {
    @StateObject private var core = StopwatchCore()
    @State private var timer: Timer?
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            TabView(selection: $tab) {
                StopwatchPanel(core: core).tag(0)
                CountdownPanel(core: core).tag(1)
                HistoryPanel(core: core).tag(2)
            }
            .navigationTitle("秒表计时实验室")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: startTimer)
            .onDisappear(perform: stopTimer)
        }
    }

    private func startTimer() {
        timer?.invalidate()
        let c = core
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak c] _ in
            c?.refresh()
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

// MARK: - 秒表面板
struct StopwatchPanel: View {
    @ObservedObject var core: StopwatchCore

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(.systemBackground), Color(.secondarySystemBackground)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    timeDisplay
                    controlRow
                    lapSection
                }
                .padding()
            }
        }
        .tabItem { Label("秒表", systemImage: "stopwatch") }
    }

    private var timeDisplay: some View {
        VStack(spacing: 8) {
            Text(core.isRunning ? "计时中" : (core.elapsed > 0 ? "已暂停" : "准备就绪"))
                .font(.subheadline)
                .foregroundStyle(core.isRunning ? Color.green : Color.secondary)
            Text(core.stopwatchText)
                .font(.system(size: 52, weight: .light, design: .monospaced))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
    }

    private var controlRow: some View {
        HStack(spacing: 14) {
            controlButton(title: core.isRunning ? "暂停" : "开始",
                          color: core.isRunning ? .orange : .green,
                          icon: core.isRunning ? "pause.fill" : "play.fill") {
                core.toggleStopwatch()
            }
            controlButton(title: "计圈", color: .blue, icon: "flag.fill",
                          enabled: core.isRunning) {
                core.lap()
            }
            controlButton(title: "重置", color: .red, icon: "arrow.counterclockwise",
                          enabled: core.elapsed > 0) {
                core.resetStopwatch()
            }
        }
    }

    private func controlButton(title: String, color: Color, icon: String,
                               enabled: Bool = true,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(color.opacity(enabled ? 0.15 : 0.06))
            .foregroundStyle(enabled ? AnyShapeStyle(color) : AnyShapeStyle(Color.gray))
            .cornerRadius(16)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .animation(.spring(response: 0.3), value: enabled)
    }

    private var lapSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("计圈记录").font(.headline)
                Spacer()
                Text("共 \(core.laps.count) 圈")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if core.laps.isEmpty {
                Text("点击「计圈」记录分段时间")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 30)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(core.laps) { lap in
                        lapRow(lap)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(.secondarySystemBackground)))
    }

    private func lapRow(_ lap: StopwatchLap) -> some View {
        let isFastest = core.fastestLapNumber == lap.number
        let isSlowest = core.slowestLapNumber == lap.number
        return HStack(spacing: 8) {
            Text("第 \(lap.number) 圈")
                .font(.subheadline.weight(.semibold))
            if isFastest {
                Label("最快", systemImage: "bolt.fill")
                    .font(.caption2).foregroundStyle(.green)
            }
            if isSlowest {
                Label("最慢", systemImage: "tortoise.fill")
                    .font(.caption2).foregroundStyle(.red)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(core.formatStopwatch(lap.segment))
                    .font(.system(.body, design: .monospaced)).monospacedDigit()
                Text("累计 \(core.formatStopwatch(lap.total))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(lapColor(isFastest: isFastest, isSlowest: isSlowest))
        )
    }

    private func lapColor(isFastest: Bool, isSlowest: Bool) -> Color {
        if isFastest { return Color.green.opacity(0.14) }
        if isSlowest { return Color.red.opacity(0.14) }
        return Color(.systemBackground)
    }
}

// MARK: - 倒计时面板
struct CountdownPanel: View {
    @ObservedObject var core: StopwatchCore

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(.systemBackground), Color(.secondarySystemBackground)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    ringView
                    pickerView
                    controlRow
                }
                .padding()
            }
        }
        .tabItem { Label("倒计时", systemImage: "timer") }
    }

    private var ringView: some View {
        ZStack {
            Circle()
                .stroke(Color(.systemGray4), lineWidth: 14)
            Path { path in
                let center = CGPoint(x: 120, y: 120)
                let start = Angle.degrees(-90)
                let end = Angle.degrees(-90 + 360 * core.countdownProgress)
                path.addArc(center: center, radius: 100,
                            startAngle: start, endAngle: end, clockwise: false)
            }
            .stroke(core.countdownRunning ? Color.accentColor : Color.orange,
                    style: StrokeStyle(lineWidth: 14, lineCap: .round))
            VStack(spacing: 8) {
                Text(core.countdownText)
                    .font(.system(size: 38, weight: .light, design: .monospaced))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(ringCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 240, height: 240)
        .animation(.linear(duration: 0.05), value: core.countdownProgress)
    }

    private var ringCaption: String {
        if core.countdownRunning { return "倒计时中" }
        if core.countdownRemaining > 0 && core.countdownRemaining < core.countdownTotal {
            return "已暂停"
        }
        return "设定时长"
    }

    private var pickerView: some View {
        HStack(spacing: 8) {
            timePicker(title: "时", range: 0...23,
                       value: Binding(get: { core.hours },
                                      set: { core.updateConfig(hours: $0) }))
            timePicker(title: "分", range: 0...59,
                       value: Binding(get: { core.minutes },
                                      set: { core.updateConfig(minutes: $0) }))
            timePicker(title: "秒", range: 0...59,
                       value: Binding(get: { core.seconds },
                                      set: { core.updateConfig(seconds: $0) }))
        }
        .disabled(core.countdownRunning)
        .padding()
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemBackground)))
    }

    private func timePicker(title: String, range: ClosedRange<Int>,
                            value: Binding<Int>) -> some View {
        VStack(spacing: 2) {
            Picker(title, selection: value) {
                ForEach(range, id: \.self) { n in
                    Text("\(n)").tag(n)
                }
            }
            .pickerStyle(.wheel)
            .frame(width: 92, height: 108)
            .clipped()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var controlRow: some View {
        HStack(spacing: 16) {
            countButton(title: core.countdownRunning ? "暂停" : "开始",
                        color: core.countdownRunning ? .orange : .green,
                        icon: core.countdownRunning ? "pause.fill" : "play.fill") {
                core.toggleCountdown()
            }
            countButton(title: "重置", color: .blue, icon: "arrow.counterclockwise") {
                core.resetCountdown()
            }
        }
    }

    private func countButton(title: String, color: Color, icon: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .cornerRadius(16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 历史面板
struct HistoryPanel: View {
    @ObservedObject var core: StopwatchCore

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            List {
                if core.history.isEmpty {
                    emptyView
                } else {
                    ForEach(core.history) { record in
                        recordRow(record)
                    }
                    .onDelete(perform: core.deleteRecords(at:))
                    Section {
                        Button("清空全部记录", role: .destructive) {
                            core.clearHistory()
                        }
                    }
                }
            }
        }
        .tabItem { Label("历史", systemImage: "clock.arrow.circlepath") }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("暂无计时记录").font(.headline)
            Text("完成秒表或倒计时后会自动记录")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func recordRow(_ record: TimingRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: record.type == "秒表" ? "stopwatch" : "timer")
                .font(.title2)
                .foregroundStyle(record.type == "秒表" ? Color.blue : Color.orange)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(record.type) · \(core.formatStopwatch(record.duration))")
                    .font(.subheadline.weight(.semibold))
                Text(record.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(formatDate(record.timestamp))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
