import SwiftUI
import UIKit

// MARK: - 主视图（无参构造，可直接 .sheet { BreathingView() } 接入）
struct BreathingView: View {
    @StateObject private var core = BreathingCore()
    @State private var circleScale: CGFloat = 0.55
    @State private var timer: Timer?
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            TabView(selection: $tab) {
                PracticePanel(core: core, circleScale: $circleScale).tag(0)
                MethodPanel(core: core).tag(1)
                BreathingHistoryPanel(core: core).tag(2)
            }
            .navigationTitle("呼吸引导")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear(perform: startTimer)
            .onDisappear(perform: stopTimer)
            // 阶段/会话变化时用 withAnimation 驱动圆形缩放
            .onChange(of: core.currentStepIndex) { _, _ in syncScale() }
            .onChange(of: core.completedCycles) { _, _ in syncScale() }
            .onChange(of: core.isRunning) { _, _ in syncScale() }
            .onChange(of: core.selectedMethodID) { _, _ in syncScale() }
        }
    }

    private func syncScale() {
        guard core.isRunning else {
            withAnimation(.easeInOut(duration: 0.5)) { circleScale = 0.55 }
            return
        }
        let duration = max(0.2, Double(core.currentStepSeconds))
        withAnimation(.easeInOut(duration: duration)) {
            circleScale = targetScale(for: core.currentPhase)
        }
    }

    private func targetScale(for phase: BreathingPhase) -> CGFloat {
        switch phase {
        case .inhale, .hold: return 1.0
        case .exhale, .rest: return 0.55
        }
    }

    private func startTimer() {
        timer?.invalidate()
        let c = core
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak c] _ in
            c?.refresh()
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

// MARK: - 练习面板
struct PracticePanel: View {
    @ObservedObject var core: BreathingCore
    @Binding var circleScale: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(.systemBackground),
                    Color.mint.opacity(0.12),
                    Color.indigo.opacity(0.10)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    headerCard
                    if let summary = core.lastSummary {
                        summaryBanner(summary)
                    }
                    breathingCircle
                    stepTimeline
                    statsRow
                    controlRow
                    cycleSetting
                }
                .padding()
            }
        }
        .tabItem { Label("练习", systemImage: "wind") }
    }

    private var headerCard: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: core.currentMethod.icon).foregroundStyle(.teal)
                Text(core.currentMethod.name)
                    .font(.title3.weight(.bold))
            }
            Text(core.currentMethod.desc)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(RoundedRectangle(cornerRadius: 18).fill(.ultraThinMaterial))
    }

    private func summaryBanner(_ s: BreathingSummary) -> some View {
        VStack(spacing: 8) {
            Label("练习完成", systemImage: "party.popper.fill")
                .font(.headline).foregroundStyle(.teal)
            Text("完成 \(s.cycles) 轮 · 用时 \(core.formatDuration(s.duration))")
                .font(.subheadline)
            Text(s.methodName).font(.caption2).foregroundStyle(.secondary)
            Button("知道了") { core.dismissSummary() }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(.teal)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(RoundedRectangle(cornerRadius: 18).fill(.ultraThinMaterial))
    }

    private var breathingCircle: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        gradient: Gradient(colors: [
                            Color.mint.opacity(0.28), Color.mint.opacity(0.0)
                        ]),
                        center: .center, startRadius: 20, endRadius: 130
                    )
                )
                .scaleEffect(circleScale * 1.18)

            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.mint.opacity(0.70), Color.teal.opacity(0.82)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .scaleEffect(circleScale)
                .shadow(color: Color.teal.opacity(0.30), radius: 20, y: 10)

            VStack(spacing: 6) {
                Text(core.isRunning ? core.phaseText : "准备")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(core.isRunning ? "\(core.stepRemainingText) 秒" : "点击开始")
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .monospacedDigit()
            }
        }
        .frame(width: 260, height: 260)
    }

    private var stepTimeline: some View {
        HStack(spacing: 10) {
            ForEach(core.currentMethod.steps.indices, id: \.self) { i in
                let step = core.currentMethod.steps[i]
                let active = core.isRunning && i == core.currentStepIndex
                VStack(spacing: 4) {
                    Circle()
                        .fill(active ? Color.teal : Color.secondary.opacity(0.3))
                        .frame(width: 9, height: 9)
                    Text("\(step.phase.rawValue) \(step.seconds)")
                        .font(.caption2)
                        .foregroundStyle(active ? AnyShapeStyle(Color.teal) : AnyShapeStyle(Color.secondary))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            statCard(title: "已完成轮数",
                     value: "\(core.completedCycles)/\(core.cycleTarget)",
                     icon: "checkmark.circle")
            statCard(title: "总时长",
                     value: core.formatDuration(core.elapsedTotal),
                     icon: "clock")
        }
    }

    private func statCard(title: String, value: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(.teal)
            Text(value)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial))
    }

    private var controlRow: some View {
        HStack(spacing: 14) {
            Button(action: core.toggleSession) {
                HStack(spacing: 8) {
                    Image(systemName: sessionIcon)
                    Text(sessionTitle).font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(RoundedRectangle(cornerRadius: 16).fill(sessionColor.opacity(0.18)))
                .foregroundStyle(sessionColor)
            }
            .buttonStyle(.plain)

            Button(action: core.endSession) {
                Image(systemName: "stop.fill")
                    .font(.title3)
                    .frame(width: 52, height: 52)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.red.opacity(0.15)))
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .disabled(!core.isRunning)
        }
    }

    private var sessionIcon: String {
        if !core.isRunning { return "play.fill" }
        return core.isPaused ? "play.fill" : "pause.fill"
    }

    private var sessionTitle: String {
        if !core.isRunning { return "开始练习" }
        return core.isPaused ? "继续" : "暂停"
    }

    private var sessionColor: Color {
        if !core.isRunning { return .mint }
        return core.isPaused ? .orange : .teal
    }

    private var cycleSetting: some View {
        Stepper(value: Binding(
            get: { core.cycleTarget },
            set: { core.updateCycleTarget($0) }
        ), in: 1...20) {
            HStack {
                Label("循环轮数", systemImage: "repeat")
                Spacer()
                Text("\(core.cycleTarget) 轮").foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 16).fill(.ultraThinMaterial))
        .disabled(core.isRunning)
    }
}

// MARK: - 呼吸法面板
struct MethodPanel: View {
    @ObservedObject var core: BreathingCore

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            List {
                Section("选择呼吸法") {
                    ForEach(core.methods) { method in
                        methodRow(method)
                    }
                }
                Section("节奏提示") {
                    Toggle("阶段切换轻震动", isOn: Binding(
                        get: { core.preferences.hapticsEnabled },
                        set: { core.setHaptics($0) }
                    ))
                }
            }
        }
        .tabItem { Label("呼吸法", systemImage: "books.vertical") }
    }

    private func methodRow(_ method: BreathingMethod) -> some View {
        let selected = core.selectedMethodID == method.id
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: method.icon)
                    .foregroundStyle(selected ? Color.teal : Color.secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(method.name).font(.subheadline.weight(.semibold))
                    Text(method.desc).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.teal)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { core.selectMethod(id: method.id) }

            HStack(spacing: 6) {
                ForEach(method.steps.indices, id: \.self) { i in
                    let step = method.steps[i]
                    VStack(spacing: 3) {
                        Text(step.phase.rawValue)
                            .font(.caption2).foregroundStyle(.secondary)
                        HStack(spacing: 2) {
                            Button {
                                core.updateStepSeconds(methodID: method.id,
                                                       stepIndex: i,
                                                       seconds: step.seconds - 1)
                            } label: {
                                Image(systemName: "minus").font(.caption2)
                            }
                            .buttonStyle(.borderless)
                            Text("\(step.seconds)秒")
                                .font(.caption.weight(.semibold))
                                .frame(minWidth: 32)
                            Button {
                                core.updateStepSeconds(methodID: method.id,
                                                       stepIndex: i,
                                                       seconds: step.seconds + 1)
                            } label: {
                                Image(systemName: "plus").font(.caption2)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            Button("恢复默认时长") {
                core.resetMethodDurations(methodID: method.id)
            }
            .font(.caption)
            .foregroundStyle(.teal)
        }
        .padding(.vertical, 8)
        .opacity(core.isRunning ? 0.6 : 1)
    }
}

// MARK: - 历史面板
struct BreathingHistoryPanel: View {
    @ObservedObject var core: BreathingCore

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
        .tabItem { Label("记录", systemImage: "clock.arrow.circlepath") }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "leaf")
                .font(.system(size: 44))
                .foregroundStyle(.teal)
            Text("暂无练习记录").font(.headline)
            Text("完成或结束一次呼吸练习后会自动记录")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func recordRow(_ record: BreathingRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "wind")
                .font(.title3)
                .foregroundStyle(.teal)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(record.methodName)
                    .font(.subheadline.weight(.semibold))
                Text("完成 \(record.cycles) 轮 · \(core.formatDuration(record.duration))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(core.formatDate(record.date))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
