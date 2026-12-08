//
//  FocusTimerView.swift
//  DSHMobile
//
//  专注番茄钟主界面，可独立 .sheet 呈现。
//  剩余时间始终由精确截止时刻 endDate 反推，scenePhase 回前台重算，避免后台累加漂移。
//  Swift 5.9 / iOS 17+；不用 iOS 26 API；无第三方依赖。

import SwiftUI
import UIKit
import Foundation
import AudioToolbox // Apple 系统框架：可选完成提示音，非第三方依赖

// MARK: - 标签外观

extension FocusTag {
    var symbol: String {
        switch self {
        case .reading: return "book.fill"
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .writing: return "pencil.line"
        case .study: return "graduationcap.fill"
        }
    }

    var color: Color {
        switch self {
        case .reading: return .blue
        case .coding: return .purple
        case .writing: return .orange
        case .study: return .green
        }
    }
}

enum FocusPhase: String {
    case focus
    case rest
}

enum FocusTimerFormat {
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    static func dateTime(_ date: Date) -> String {
        let formatter = DateFormatter(); formatter.dateFormat = "MM/dd HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 主视图

@MainActor
struct FocusTimerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var store = FocusTimerStore.shared

    // 用 Timer.publish + onReceive，避免 scheduledTimer 闭包捕获 @MainActor self 的坑
    @State private var timer = Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()
    @State private var phase: FocusPhase = .focus
    @State private var isRunning = false
    @State private var deadline: Date?
    @State private var startedAt: Date?
    @State private var remaining: TimeInterval = 25 * 60
    @State private var selectedTag: FocusTag = .reading

    init() {
        _remaining = State(initialValue: TimeInterval(FocusTimerStore.shared.focusMinutes * 60))
    }

    private var totalSeconds: TimeInterval {
        TimeInterval((phase == .focus ? store.focusMinutes : store.breakMinutes) * 60)
    }

    private var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return min(1, max(0, remaining / totalSeconds))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    phaseSwitch
                    FocusRingView(progress: progress,
                                  time: FocusTimerFormat.clock(remaining),
                                  caption: phase == .focus ? "专注时间" : "休息时间",
                                  tint: phase == .focus ? selectedTag.color : .green)
                    controls
                    FocusTagPicker(selected: $selectedTag)
                    stats
                    settings
                    history
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("专注番茄钟")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onReceive(timer) { _ in tick() }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active { tick() }
            }
            .onAppear {
                if remaining <= 0 { resetTimer() }
            }
        }
    }

    private var phaseSwitch: some View {
        Picker("模式", selection: $phase) {
            Text("专注").tag(FocusPhase.focus)
            Text("休息").tag(FocusPhase.rest)
        }
        .pickerStyle(.segmented)
        .disabled(isRunning)
        .onChange(of: phase) { _, _ in resetTimer() }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button { if isRunning { pauseTimer() } else { startTimer() } } label: {
                Label(isRunning ? "暂停" : "开始",
                      systemImage: isRunning ? "pause.fill" : "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(phase == .focus ? selectedTag.color : Color.green, in: Capsule())
                    .foregroundStyle(.white)
            }
            Button { resetTimer() } label: {
                Label("重置", systemImage: "arrow.counterclockwise")
                    .font(.subheadline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    .foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
    }

    private var stats: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("今日概览").font(.headline)
            HStack(spacing: 10) {
                FocusStatCard(title: "专注次数", value: "\(store.todayCount)", tint: .blue)
                FocusStatCard(title: "专注分钟", value: "\(store.todaySeconds / 60)", tint: .purple)
                FocusStatCard(title: "连续天数", value: "\(store.streakDays)", tint: .orange)
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("计时设置").font(.headline)
            Stepper(value: Binding(get: { store.focusMinutes },
                                   set: { store.setFocusMinutes($0); resetTimer() }), in: 1...120) {
                Text("专注 \(store.focusMinutes) 分钟").font(.subheadline)
            }
            Stepper(value: Binding(get: { store.breakMinutes },
                                   set: { store.setBreakMinutes($0); resetTimer() }), in: 1...60) {
                Text("休息 \(store.breakMinutes) 分钟").font(.subheadline)
            }
            Toggle("完成提示音", isOn: Binding(get: { store.soundEnabled },
                                             set: { store.setSoundEnabled($0) })).font(.subheadline)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("历史记录").font(.headline)
                Spacer()
                if !store.sessions.isEmpty {
                    Button("清空") { store.clearHistory() }
                        .font(.caption).foregroundStyle(.red)
                }
            }
            if store.sessions.isEmpty {
                Text("还没有专注记录，完成一轮专注后会自动记录。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(store.sessions.prefix(8))) { session in
                    FocusHistoryRow(session: session)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 计时状态机（全部以 deadline 为准）

    private func startTimer() {
        let now = Date()
        if startedAt == nil { startedAt = now }
        deadline = now.addingTimeInterval(remaining > 0 ? remaining : totalSeconds)
        isRunning = true
        tick()
    }

    private func pauseTimer() {
        remaining = max(0, deadline?.timeIntervalSince(Date()) ?? remaining)
        isRunning = false
        deadline = nil
    }

    private func resetTimer() {
        isRunning = false
        deadline = nil
        startedAt = nil
        remaining = totalSeconds
    }

    private func tick() {
        guard isRunning, let deadline else { return }
        remaining = max(0, deadline.timeIntervalSince(Date()))
        if remaining <= 0 { finish() }
    }

    private func finish() {
        isRunning = false
        deadline = nil
        notifyCompletion()
        if phase == .focus {
            let seconds = Int(totalSeconds.rounded())
            store.addSession(startedAt: startedAt ?? Date().addingTimeInterval(-TimeInterval(seconds)),
                              durationSeconds: seconds,
                              tag: selectedTag)
            phase = .rest
        } else {
            phase = .focus
        }
        startedAt = nil
        remaining = totalSeconds
    }

    private func notifyCompletion() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if store.soundEnabled { AudioServicesPlaySystemSound(1005) }
    }
}

// MARK: - 圆环

@MainActor
private struct FocusRingView: View {
    let progress: Double
    let time: String
    let caption: String
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.14), lineWidth: 16)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: progress)
            VStack(spacing: 6) {
                Text(time).font(.system(size: 42, weight: .semibold, design: .monospaced))
                Text(caption).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(width: 240, height: 240)
    }
}

// MARK: - 标签胶囊 / 统计卡 / 历史行

@MainActor
private struct FocusTagPicker: View {
    @Binding var selected: FocusTag

    var body: some View {
        HStack(spacing: 8) {
            ForEach(FocusTag.allCases) { tag in
                Button { selected = tag } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tag.symbol)
                        Text(tag.rawValue)
                    }
                    .font(.caption)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(selected == tag ? tag.color.opacity(0.18) : Color.secondary.opacity(0.08),
                                in: Capsule())
                    .overlay(Capsule().stroke(selected == tag ? tag.color : Color.clear, lineWidth: 1))
                    .foregroundStyle(selected == tag ? tag.color : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

@MainActor
private struct FocusStatCard: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

@MainActor
private struct FocusHistoryRow: View {
    let session: FocusSession

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: session.tag.symbol)
                .foregroundStyle(session.tag.color)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.tag.rawValue).font(.subheadline)
                Text(FocusTimerFormat.dateTime(session.finishedAt))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(session.durationSeconds / 60) 分钟")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}
